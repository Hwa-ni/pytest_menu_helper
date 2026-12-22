// pytest 실행을 시작·감시·중지하고 결과를 모은다.
// 프로세스 실행, 이벤트 파일 읽기, 집계 호출은 모두 work 큐 하나에서 한다. 메인 스레드에서 이 작업을 기다리면 메뉴가 멈춘다.
// work 큐가 하나라 한 실행의 집계 호출(최대 30초) 동안 다른 실행의 진행 갱신이 멈출 수 있다.
// 예외는 앱 종료 때의 stopForTermination이다. work 큐를 기다리지 않고 잠금으로 보호한 프로세스 참조만 쓴다.

import Foundation

/// 한 환경에는 동시에 1건, 앱 전체로는 `maxConcurrentRuns`개까지 실행한다. 알림은 `notifyQueue`로만 보낸다.
public final class RunController {
    public static let pollInterval: TimeInterval = 0.25
    public static let stopGrace: TimeInterval = 5
    /// 이 Mac의 코어 수(10)에 맞췄다. 터미널에서 띄운 실행은 앱이 띄우지 않았으므로 세지 않는다.
    public static let maxConcurrentRuns = 10

    private let paths: AppPaths
    private let runner: ProcessRunning
    private let pollInterval: TimeInterval
    private let stopGrace: TimeInterval
    private let keep: Int
    /// 테스트에서 줄여 대기 줄을 확인한다.
    private let runLimit: Int
    private let notifyQueue: DispatchQueue
    private let onChange: (RunSnapshot) -> Void

    private let work = DispatchQueue(label: "pmh.run", qos: .userInitiated)
    private let lock = NSLock()
    /// 실행 상태 전체. `lock`으로 보호한다.
    private var state = RunSnapshot()
    /// work 큐에서만 읽고 쓴다(잠금 없음).
    private var contexts: [String: Context] = [:]
    /// `lock`으로 보호한다. work 큐 전용인 `contexts`와 따로 두어, 앱 종료 때 메인 스레드가
    /// work 큐(집계 중이면 최대 30초)를 기다리지 않고 바로 신호를 보낸다.
    private var runningProcesses: [String: Process] = [:]
    /// 먼저 넣은 것이 앞. `lock`으로 보호한다. 각 항목은 state.actives에 .queued로도 들어 있다.
    private var pending: [PendingRun] = []
    /// `lock`으로 보호한다. 켜진 뒤에는 새 자식을 띄우지 않고 대기 줄도 풀지 않는다.
    /// 빠뜨리면 start 직후 종료할 때 work 큐가 종료 처리 뒤에 pytest를 띄워 앱보다 오래 남는다.
    private var terminating = false
    /// 이 앱이 시작한 실행 ID(끝난 것 포함). `lock`으로 보호한다. 외부 실행 감시기가 앱 실행을 두 번 세지 않게 한다.
    /// 끝난 뒤에도 지우지 않는다. 파일은 폴더에 남아 감시기가 나중에 처음 볼 수 있다.
    private var appRunIDs: Set<String> = []

    /// 바로 시작할 때와 대기 줄에서 꺼낼 때 같은 값을 launch에 넘긴다.
    private struct PendingRun {
        let runID: String
        let envID: String
        let pythonPath: String
        let projectPath: String
        let batchID: String?
    }

    /// work 큐에서만 쓴다.
    private final class Context {
        let runID: String
        let envID: String
        let batchID: String?
        let process = Process()
        var tail: EventTail
        var progress: RunProgress
        var timer: DispatchSourceTimer?
        var stopRequested = false
        var logHandle: FileHandle?
        var launchedAt: Date?
        init(runID: String, envID: String, batchID: String?, eventsFile: URL) {
            self.runID = runID; self.envID = envID; self.batchID = batchID
            tail = EventTail(url: eventsFile)
            progress = RunProgress(runID: runID)
        }
    }

    /// maxConcurrentRuns가 1보다 작으면 1로 본다. 0이면 아무것도 시작하지 못해 대기 줄이 영원히 남는다.
    public init(paths: AppPaths = .default, runner: ProcessRunning = SystemProcessRunner(),
                pollInterval: TimeInterval = RunController.pollInterval,
                stopGrace: TimeInterval = RunController.stopGrace, keep: Int = FileCleaner.defaultKeep,
                maxConcurrentRuns: Int = RunController.maxConcurrentRuns,
                notifyQueue: DispatchQueue = .main, onChange: @escaping (RunSnapshot) -> Void) {
        self.paths = paths; self.runner = runner; self.pollInterval = pollInterval
        self.stopGrace = stopGrace; self.keep = keep
        self.runLimit = max(1, maxConcurrentRuns)
        self.notifyQueue = notifyQueue; self.onChange = onChange
        state.runLimit = runLimit
    }

    public var snapshot: RunSnapshot { lock.lock(); defer { lock.unlock() }; return state }

    /// 정리 직전에 실행 중인 ID를 다시 읽어 보호한다. 앱 시작 직후 사용자가 바로 ▶를 누를 수 있어서다.
    public func cleanup() {
        work.async { FileCleaner.pruneAll(self.paths, keep: self.keep, protecting: self.protectedRunIDs()) }
    }

    /// runID는 플러그인이 이벤트 파일 이름에 쓴다. 거절(.alreadyRunning, .limitReached)하면 아무것도 바꾸지 않는다.
    /// 확인과 "실행 중" 표시를 같은 잠금 안에서 하므로 두 번 연달아 눌러도 1건만 시작된다.
    /// 낱개 ▶는 대기 줄에 넣지 않는다. 누른 순간 시작하지 않는 실행은 사용자가 예상하지 못한다.
    public func start(envID: String, pythonPath: String, projectPath: String,
                      runID: String = UUID().uuidString.lowercased()) -> StartResult {
        lock.lock()
        if state.actives[envID] != nil { lock.unlock(); return .alreadyRunning }
        if state.runningCount >= runLimit { lock.unlock(); return .limitReached }
        // 파일이 생기기 전에 등록해야 감시기가 이 실행을 외부 실행으로 오인하지 않는다.
        appRunIDs.insert(runID)
        state.actives[envID] = ActiveRun(runID: runID, envID: envID, projectPath: projectPath,
                                         phase: .waitingForEvents, stopping: false, startedAt: Date())
        let request = PendingRun(runID: runID, envID: envID, pythonPath: pythonPath, projectPath: projectPath, batchID: nil)
        // launchOrderRule 참고. work.async는 넣기만 하므로 잠금을 쥔 채 불러도 교착이 없다.
        work.async { self.launch(request) }
        lock.unlock()
        publish()
        return .started(runID: runID)
    }

    /// [모두 실행]. 실행 가능 여부(검사 통과, 플러그인 있음)는 부르는 쪽이 미리 거른다.
    /// 상한을 넘는 환경은 .queued로 actives와 대기 줄에 넣고, 앞 실행이 끝나면 complete가 꺼내 시작한다.
    /// 시작하거나 대기 줄에 넣은 환경이 없으면 묶음을 만들지 않는다(batchID nil).
    @discardableResult
    public func startAll(envs: [RunTarget], projectPath: String,
                         batchID: String = UUID().uuidString.lowercased()) -> BatchStartResult {
        var result = BatchStartResult(batchID: nil, started: [], queued: [], alreadyRunning: [], runIDs: [:])
        var toLaunch: [PendingRun] = []
        lock.lock()
        for target in envs {
            if state.actives[target.envID] != nil { result.alreadyRunning.append(target.envID); continue }
            let runID = UUID().uuidString.lowercased()
            appRunIDs.insert(runID)
            result.runIDs[target.envID] = runID
            let request = PendingRun(runID: runID, envID: target.envID, pythonPath: target.pythonPath,
                                     projectPath: projectPath, batchID: batchID)
            // runningCount는 방금 actives에 넣은 실행도 센다.
            let canRun = state.runningCount < runLimit
            state.actives[target.envID] = ActiveRun(runID: runID, envID: target.envID, projectPath: projectPath,
                                                    phase: canRun ? .waitingForEvents : .queued, stopping: false,
                                                    startedAt: Date(), batchID: batchID)
            if canRun {
                toLaunch.append(request)
                result.started.append(target.envID)
            } else {
                pending.append(request)
                result.queued.append(target.envID)
            }
        }
        let members = result.started + result.queued
        if !members.isEmpty {
            result.batchID = batchID
            state.batches[batchID] = BatchState(envIDs: members, runIDs: result.runIDs,
                                                projectPath: projectPath, startedAt: Date())
        }
        // launchOrderRule. 잠금을 푼 뒤에 넣으면 그 틈에 stop(envID:)가 launch보다 먼저 들어가 중지가 사라진다.
        for request in toLaunch { work.async { self.launch(request) } }
        lock.unlock()
        if !members.isEmpty { publish() }
        return result
    }

    /// 다른 환경은 건드리지 않는다. 차례를 기다리는 중이면 대기만 취소하고(묶음에는 "취소함"),
    /// 실행 중이면 SIGINT 뒤 `stopGrace`초 안에 안 끝나면 SIGKILL한다.
    public func stop(envID: String) {
        lock.lock()
        guard let active = state.actives[envID] else { lock.unlock(); return }
        if active.isQueued {
            cancelQueuedLocked(active)
            lock.unlock()
            publish()
            return
        }
        lock.unlock()
        let runID = active.runID
        work.async {
            // 문맥이 없으면 이미 끝난 실행이다. 띄우기 전이라 없는 경우는 launchOrderRule 때문에 생기지 않는다.
            guard let ctx = self.contexts[runID], ctx.process.isRunning, !ctx.stopRequested else { return }
            ctx.stopRequested = true
            // 그 사이 같은 환경에 새 실행이 들어왔으면 새 실행을 건드리면 안 된다.
            if self.mutate({ s in if s.actives[envID]?.runID == runID { s.actives[envID]?.stopping = true } }) {
                self.publish()
            }
            kill(ctx.process.processIdentifier, SIGINT)
            self.work.asyncAfter(deadline: .now() + self.stopGrace) {
                if ctx.process.isRunning { kill(ctx.process.processIdentifier, SIGKILL) }
            }
        }
    }

    /// 대기 줄을 먼저 비운다. 실행 중인 것을 먼저 멈추면 그 실행이 끝날 때 대기 줄의 다음 환경이 시작된다.
    public func stopAll() {
        lock.lock()
        let queued = pending.compactMap { state.actives[$0.envID] }.filter { $0.isQueued }
        for active in queued { cancelQueuedLocked(active) }
        let running = state.actives.values.filter { !$0.isQueued }.map(\.envID)
        lock.unlock()
        if !queued.isEmpty { publish() }
        for envID in running { stop(envID: envID) }
    }

    /// `lock`을 쥔 채로 부른다. 실행 ID는 appRunIDs에 남지만 파일이 없으니 해가 없다.
    private func cancelQueuedLocked(_ active: ActiveRun) {
        pending.removeAll { $0.runID == active.runID }
        state.actives[active.envID] = nil
        if let batchID = active.batchID { markBatchLocked(batchID, envID: active.envID, cancelled: true) }
        pruneBatchesLocked()
    }

    /// 앱 종료 전용 동기 중지. 일반 stop(envID:)은 work 큐에 넘기기만 해서, 앱이 바로 끝나면 신호가 나가기 전에 사라진다.
    /// 여러 자식을 하나의 마감 시각까지 함께 기다린다. 자식마다 따로 기다리면 3개일 때 종료가 최대 16초 멈춘다.
    /// 메인 스레드에서 불러도 안전하다. work 큐를 기다리지 않고, 기다리는 동안 잠금을 쥐지 않는다.
    /// timeout은 `maxTerminationWait`(5초)로 줄이고, SIGKILL 뒤 `killWait`(0.5초)를 더해 전체 상한은 약 5.5초다.
    /// 부른 뒤에는 새 실행이 시작되지 않는다.
    @discardableResult
    public func stopForTermination(timeout: TimeInterval = RunController.terminationWait) -> Bool {
        lock.lock()
        terminating = true
        // 실행하지 않았고 앱이 곧 끝나므로 결과는 남기지 않는다.
        let hadQueue = !pending.isEmpty
        for request in pending where state.actives[request.envID]?.runID == request.runID {
            state.actives[request.envID] = nil
        }
        pending.removeAll()
        let processes = Array(runningProcesses.values)
        lock.unlock()
        if hadQueue { publish() }
        let alive = processes.filter { $0.isRunning }
        guard !alive.isEmpty else { return true }
        for process in alive { kill(process.processIdentifier, SIGINT) }
        let wait = min(max(timeout, 0), Self.maxTerminationWait)
        if Self.waitForExit(alive, until: Date().addingTimeInterval(wait)) { return true }
        // 이미 회수된 pid는 다른 프로세스가 재사용할 수 있어 isRunning을 다시 확인한다.
        for process in alive where process.isRunning { kill(process.processIdentifier, SIGKILL) }
        return Self.waitForExit(alive, until: Date().addingTimeInterval(Self.killWait))
    }

    /// 보통 pytest가 중단 이벤트를 남기고 끝나기에 충분하다.
    public static let terminationWait: TimeInterval = 2.5
    /// 메인 스레드를 오래 막지 않게 둔 상한.
    public static let maxTerminationWait: TimeInterval = 5
    static let killWait: TimeInterval = 0.5

    /// 런루프나 work 큐 대신 sleep을 쓴다. 메인 스레드에서 불려도 다른 큐의 도움 없이 끝나야 한다.
    private static func waitForExit(_ processes: [Process], until deadline: Date) -> Bool {
        while processes.contains(where: { $0.isRunning }) {
            if Date() >= deadline { return false }
            usleep(20_000)
        }
        return true
    }

    /// 외부 실행 감시기가 부른다(어느 스레드에서든 안전).
    public func isAppRun(_ runID: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return appRunIDs.contains(runID)
    }

    /// 테스트용: 대기 줄에서 꺼낸 직후(잠금 밖, 정리·알림 전)에 불린다. 앱에서는 nil이다.
    var testHookAfterPromote: (([String]) -> Void)?

    /// 테스트용: 실행 ID별 자식 pid.
    var childPIDs: [String: pid_t] {
        lock.lock(); defer { lock.unlock() }
        return runningProcesses.mapValues { $0.processIdentifier }
    }

    /// 테스트용.
    func childPID(envID: String) -> pid_t? {
        lock.lock(); defer { lock.unlock() }
        guard let runID = state.actives[envID]?.runID else { return nil }
        return runningProcesses[runID]?.processIdentifier
    }

    // MARK: 내부(work 큐에서만)

    // launchOrderRule: start·startAll·complete 모두 "실행 중"을 적는 잠금 구간 안에서 launch를 work 큐에 넣는다.
    // 그러면 stop(envID:)가 실행 중 표시를 본 순간 launch가 이미 큐에 있어, 중지 작업이 언제나 launch 다음에 돈다.
    // "띄우기 전 중지 요청" 집합은 두지 않는다. 비우는 시점마다 관리할 곳이 늘어난다.

    /// 실패하면 그 환경만 launchFailed로 끝낸다.
    private func launch(_ request: PendingRun) {
        let runID = request.runID, envID = request.envID, pythonPath = request.pythonPath
        let projectPath = request.projectPath
        let ctx = Context(runID: runID, envID: envID, batchID: request.batchID,
                          eventsFile: paths.eventsFile(runID: runID))
        contexts[runID] = ctx
        do {
            try paths.ensureDirectories()
            let logURL = paths.logFile(runID: runID)
            guard FileManager.default.createFile(atPath: logURL.path, contents: nil,
                                                 attributes: [.posixPermissions: 0o600]),
                  let log = FileHandle(forWritingAtPath: logURL.path) else {
                throw CocoaError(.fileWriteUnknown)
            }
            ctx.logHandle = log
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: projectPath, isDirectory: &isDir), isDir.boolValue else {
                throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "프로젝트 폴더가 없습니다: \(projectPath)"])
            }
            let p = ctx.process
            p.executableURL = URL(fileURLWithPath: pythonPath)
            p.arguments = ["-m", "pytest"]
            p.currentDirectoryURL = URL(fileURLWithPath: projectPath)
            p.environment = Self.childEnvironment(envID: envID, runID: runID, eventsDir: paths.eventsDir,
                                                   pythonPath: pythonPath)
            p.standardInput = FileHandle.nullDevice
            // 파이프가 아니라 파일로 보낸다. 읽는 쪽이 없으면 파이프가 차서 자식이 멈춘다.
            p.standardOutput = log
            p.standardError = log
            p.terminationHandler = { [weak self] _ in self?.work.async { self?.finish(ctx, pythonPath: pythonPath) } }
            // 종료 여부 확인, 시작, 참조 등록을 한 잠금 안에서 한다. 따로 하면 그 틈에 stopForTermination이
            // 등록 전 자식을 놓친 채 앱이 끝난다.
            lock.lock()
            if terminating {
                lock.unlock()
                throw CocoaError(.userCancelled, userInfo: [NSLocalizedDescriptionKey: "앱이 종료되는 중입니다."])
            }
            do { try p.run() } catch { lock.unlock(); throw error }
            ctx.launchedAt = Date()
            runningProcesses[runID] = p
            lock.unlock()
        } catch {
            try? ctx.logHandle?.close()
            contexts[runID] = nil
            complete(ctx, outcome: .launchFailed(message: "실행하지 못했습니다: \(error.localizedDescription)"), elapsed: nil)
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: work)
        timer.schedule(deadline: .now() + pollInterval, repeating: pollInterval)
        timer.setEventHandler { [weak self] in self?.poll(ctx) }
        ctx.timer = timer
        timer.resume()
    }

    /// 플러그인을 끄는 변수는 지운다. 사용자가 꺼 둔 채로 앱에서 실행하면 결과가 남지 않는다.
    /// 테스트가 부르는 명령(그 환경의 console script 등)을 찾도록 python이 있는 폴더를 PATH 맨 앞에 둔다.
    /// 심볼릭 링크를 풀면 가상환경 밖의 bin이 되므로 경로 그대로 쓴다.
    public static func childEnvironment(envID: String, runID: String, eventsDir: URL, pythonPath: String,
                                        base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        env.removeValue(forKey: "PYTEST_DISABLE_PLUGIN_AUTOLOAD")
        env.removeValue(forKey: "PYTEST_MENU_DISABLE")
        env["PMH_ENV_ID"] = envID
        env["PMH_RUN_ID"] = runID
        env["PYTEST_MENU_EVENTS_DIR"] = eventsDir.path
        let bin = (pythonPath as NSString).deletingLastPathComponent
        // ':'가 든 폴더는 PATH에 넣으면 둘로 쪼개져 엉뚱한 항목이 생긴다.
        guard !bin.isEmpty, !bin.contains(":") else { return env }
        var path = env["PATH"] ?? ""
        if path.isEmpty { path = "/usr/bin:/bin:/usr/sbin:/sbin" }
        if path.split(separator: ":", omittingEmptySubsequences: false).first.map(String.init) != bin {
            path = "\(bin):\(path)"
        }
        env["PATH"] = path
        return env
    }

    /// 파일이 아직 없으면 실패가 아니라 "수집 대기"로 둔다.
    /// 같은 환경의 다음 실행을 건드리지 않게 실행 ID가 같을 때만 바꾼다.
    private func poll(_ ctx: Context) {
        for line in ctx.tail.read() { ctx.progress.ingest(line) }
        let phase: RunPhase = ctx.progress.matchedEvents > 0
            ? .running(done: ctx.progress.done, total: ctx.progress.total)
            : (ctx.tail.fileSeen ? .running(done: 0, total: nil) : .waitingForEvents)
        let envID = ctx.envID, runID = ctx.runID
        if mutate({ s in
            if s.actives[envID]?.runID == runID, s.actives[envID]?.phase != phase { s.actives[envID]?.phase = phase }
        }) { publish() }
    }

    /// 순서가 중요하다: 다른 run_id 섞임, 이벤트 없음, 종료 이벤트 없음, 그다음에야 집계기.
    /// 종료 이벤트 없는 실행은 집계기에 넘기지 않는다. 강제 종료로 마지막 줄이 잘려 집계가 오류를 낼 수 있다.
    private func finish(_ ctx: Context, pythonPath: String) {
        // 같은 실행 ID의 다른 참조를 지우지 않게 같은 객체일 때만 지운다.
        lock.lock()
        if runningProcesses[ctx.runID] === ctx.process { runningProcesses[ctx.runID] = nil }
        lock.unlock()
        // 집계 호출(최대 30초)은 pytest 실행 시간이 아니므로 그 전에 잰다.
        let elapsed = ctx.launchedAt.map { Date().timeIntervalSince($0) }
        ctx.timer?.cancel()
        ctx.timer = nil
        poll(ctx) // 종료 직전에 쓰인 마지막 이벤트까지 읽는다
        try? ctx.logHandle?.close()
        let p = ctx.process
        let termination: Termination = p.terminationReason == .uncaughtSignal
            ? .signal(p.terminationStatus) : .exit(p.terminationStatus)
        let progress = ctx.progress
        let outcome: RunOutcome
        if progress.foreignEvents > 0 {
            outcome = .eventsMixed(foreign: progress.foreignEvents)
        } else if progress.matchedEvents == 0 {
            outcome = .collectionFailed(termination: termination, logTail: Self.lastLogLine(paths.logFile(runID: ctx.runID)))
        } else if !progress.sawFinish {
            outcome = .incomplete(termination: termination, stopped: ctx.stopRequested,
                                  done: progress.done, total: progress.total)
        } else {
            outcome = aggregate(pythonPath: pythonPath, runID: ctx.runID)
        }
        contexts[ctx.runID] = nil
        complete(ctx, outcome: outcome, elapsed: elapsed)
    }

    private func aggregate(pythonPath: String, runID: String) -> RunOutcome {
        Aggregation.run(runner: runner, pythonPath: pythonPath, eventsFile: paths.eventsFile(runID: runID), runID: runID)
    }

    /// elapsed가 nil이면 이전 값도 지운다. 남기면 새 결과 옆에 지난 실행의 시간이 보인다.
    /// 바꾸는 것은 ctx.envID 키뿐이다.
    private func complete(_ ctx: Context, outcome: RunOutcome, elapsed: TimeInterval?) {
        let envID = ctx.envID, runID = ctx.runID
        lock.lock()
        state.results[envID] = outcome
        // 완료 알림이 같은 실행을 한 번만 보내는 기준.
        state.runIDs[envID] = runID
        // 낱개 실행 결과면 지운다. 남기면 지난 묶음 ID가 새 결과에 붙어 "함께 실행한 결과"로 잘못 묶인다.
        state.batchIDs[envID] = ctx.batchID
        state.elapsed[envID] = elapsed
        // RunSnapshot.merged가 외부 실행 결과와 어느 쪽이 최신인지 비교한다.
        state.finishedAt[envID] = Date()
        if state.actives[envID]?.runID == runID { state.actives[envID] = nil }
        if let batchID = ctx.batchID { markBatchLocked(batchID, envID: envID, cancelled: false) }
        let next = promoteQueuedLocked()
        // 여기서 바로 launch를 부르면, 그 실행도 launchFailed일 때 complete와 launch가 재귀로 깊어진다.
        // 꺼낸 것과 같은 잠금 안에서 넣어야 한다(launchOrderRule). 잠금 밖에서 넣으면 그 틈의 ■, [모두 중지]가
        // 문맥 없는 중지로 먼저 돌고 뒤이어 pytest가 떠서 중지가 사라진다.
        for request in next { work.async { self.launch(request) } }
        pruneBatchesLocked()
        // 방금 끝난 실행과 실행 중·대기 중인 실행을 모두 보호한다.
        let protected = Set(state.actives.values.map(\.runID)).union([runID])
        lock.unlock()
        testHookAfterPromote?(next.map(\.envID))
        FileCleaner.pruneAll(paths, keep: keep, protecting: protected)
        publish()
    }

    /// `lock`을 쥔 채로 부른다. 앱 종료 중이면 꺼내지 않는다(종료 뒤에 뜬 pytest는 앱보다 오래 남는다).
    private func promoteQueuedLocked() -> [PendingRun] {
        guard !terminating else { return [] }
        var out: [PendingRun] = []
        while state.runningCount < runLimit, !pending.isEmpty {
            let request = pending.removeFirst()
            // 취소됐으면 actives에서 이미 빠져 있다.
            guard state.actives[request.envID]?.runID == request.runID else { continue }
            state.actives[request.envID]?.phase = .waitingForEvents
            // 경과 시간이 대기한 시간까지 세지 않게 한다.
            state.actives[request.envID]?.startedAt = Date()
            out.append(request)
        }
        return out
    }

    /// 모두 정해지면 끝난 시각을 남긴다. `lock`을 쥔 채로 부른다.
    private func markBatchLocked(_ batchID: String, envID: String, cancelled: Bool) {
        guard var batch = state.batches[batchID] else { return }
        if cancelled { batch.cancelledEnvIDs.insert(envID) } else { batch.completedEnvIDs.insert(envID) }
        if batch.finishedAt == nil && batch.isFinished { batch.finishedAt = Date() }
        state.batches[batchID] = batch
    }

    /// `lock`을 쥔 채로 부른다. 지우지 않으면 [모두 실행]마다 묶음이 쌓인다.
    /// 결과가 가리키는 동안은 남겨 캐릭터·알림·비교가 묶음 정보를 읽게 한다.
    private func pruneBatchesLocked() {
        let referenced = Set(state.batchIDs.values).union(state.actives.values.compactMap(\.batchID))
        state.batches = state.batches.filter { id, batch in !batch.isFinished || referenced.contains(id) }
    }

    private func protectedRunIDs() -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        return Set(state.actives.values.map(\.runID))
    }

    @discardableResult
    private func mutate(_ change: (inout RunSnapshot) -> Void) -> Bool {
        lock.lock()
        let before = state
        change(&state)
        let changed = before != state
        lock.unlock()
        return changed
    }

    /// 잠금을 쥔 채로 부르면 안 된다(NSLock은 재진입하지 않는다).
    /// 상태 읽기와 큐에 넣기를 한 잠금 안에서 한다. 따로 하면 메인과 work 큐의 publish가 겹칠 때 옛 상태가
    /// 마지막 알림이 되어, 끝난 환경이 "실행 중"으로 남는다. notifyQueue가 직렬이어야 이 순서가 유지된다.
    private func publish() {
        lock.lock()
        let snap = state
        notifyQueue.async { self.onChange(snap) }
        lock.unlock()
    }

    static func lastLogLine(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 4096 ? size - 4096 : 0)
        guard let data = try? handle.readToEnd() else { return nil }
        let text = String(decoding: data, as: UTF8.self) // 읽기 경계에서 잘린 바이트는 대체 문자가 된다
        guard let line = text.split(whereSeparator: \.isNewline)
            .last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        let s = line.trimmingCharacters(in: .whitespaces)
        return s.count > 160 ? String(s.prefix(160)) + "…" : s
    }
}
