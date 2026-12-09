// 다른 터미널에서 실행한 pytest(외부 실행)를 이벤트 폴더에서 찾아 등록 환경에 연결하고 진행과 결과를 모은다.
// 자세한 이유는 docs/EVENTS.md "다른 터미널의 실행".
// 0.5초마다 폴더 목록을 읽는다. FSEvents는 파일 내용 추가를 알리지 않고, 파일이 50여 개뿐이라 목록 읽기가 싸다.
// parent_run_id가 있으면 테스트 안에서 다시 띄운 중첩 pytest라 바깥 실행의 일부로 보고 숨긴다.
// 환경은 python 실제 경로가 아니라 env.prefix로 맞춘다. uv 가상환경은 기반 Python으로 풀려 여러 환경이 같은 값이 된다.
// pid가 없는(구버전 플러그인) 실행은 "상태 확인 불가"로 남기고, 시간이 지났다고 실패로 처리하지 않는다.

import CryptoKit
import Darwin
import Foundation

// MARK: 이벤트 시각

/// Python datetime.isoformat(UTC) 형식이다.
public enum EventTime {
    /// 마이크로초가 0이면 소수 없이 온다. ISO8601DateFormatter는 소수 6자리와 소수 없는 형식을 한 설정으로 함께 받지 못해
    /// 소수점 아래를 직접 떼어 더한다.
    public static func parse(_ text: String) -> Date? {
        var main = text
        var fraction = 0.0
        if let dot = text.firstIndex(of: ".") {
            // 점 뒤 숫자들이 소수 부분이고, 그 뒤(+00:00 또는 Z)는 시간대라 다시 붙인다.
            let afterDot = text[text.index(after: dot)...]
            let digits = afterDot.prefix(while: \.isNumber)
            guard !digits.isEmpty else { return nil }
            fraction = Double("0." + digits) ?? 0
            main = String(text[..<dot]) + String(afterDot.dropFirst(digits.count))
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let base = formatter.date(from: main) else { return nil }
        return base.addingTimeInterval(fraction)
    }
}

// MARK: session_start 정보

/// 0.3.0 미만 플러그인은 pid·invocationDir·envPrefix·parentRunID가 없어 nil이다.
public struct SessionStartInfo: Equatable {
    public var runID: String
    public var timestamp: Date?
    public var pid: Int32?
    public var invocationDir: String?
    public var projectRoot: String?
    public var envID: String?
    public var envPrefix: String?
    public var pythonPath: String?
    public var parentRunID: String?

    public init(runID: String, timestamp: Date? = nil, pid: Int32? = nil, invocationDir: String? = nil,
                projectRoot: String? = nil, envID: String? = nil, envPrefix: String? = nil,
                pythonPath: String? = nil, parentRunID: String? = nil) {
        self.runID = runID; self.timestamp = timestamp; self.pid = pid; self.invocationDir = invocationDir
        self.projectRoot = projectRoot; self.envID = envID; self.envPrefix = envPrefix
        self.pythonPath = pythonPath; self.parentRunID = parentRunID
    }

    /// session_start가 아니거나 run_id가 없으면 nil.
    /// 숫자 pid는 JSONSerialization이 NSNumber로 주므로 Int로 받은 뒤 범위를 확인해 Int32로 바꾼다.
    public static func parse(_ object: [String: Any]) -> SessionStartInfo? {
        guard object["event"] as? String == "session_start", let runID = object["run_id"] as? String else { return nil }
        let env = object["env"] as? [String: Any]
        let pid = (object["pid"] as? Int).flatMap { $0 > 0 && $0 <= Int(Int32.max) ? Int32($0) : nil }
        return SessionStartInfo(
            runID: runID, timestamp: (object["timestamp"] as? String).flatMap(EventTime.parse), pid: pid,
            invocationDir: object["invocation_dir"] as? String, projectRoot: object["project_root"] as? String,
            envID: env?["id"] as? String, envPrefix: env?["prefix"] as? String,
            pythonPath: env?["python_path"] as? String, parentRunID: object["parent_run_id"] as? String)
    }
}

// MARK: 경로

public enum PathTools {
    /// POSIX realpath. 풀 수 없으면 표준화한 경로를 돌려준다.
    /// resolvingSymlinksInPath는 "/private/tmp"를 "/tmp"로 바꾸는 등 Python os.path.realpath와 달라 플러그인 경로와 비교가 어긋난다.
    public static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return (path as NSString).standardizingPath }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// 끝에 "/"를 붙여 비교해 "/a/proj"가 "/a/project"에 맞지 않게 한다.
    public static func isInside(_ dir: String, folder: String) -> Bool {
        if dir == folder { return true }
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return dir.hasPrefix(prefix)
    }
}

// MARK: 매칭

/// prefix는 검사 결과의 sys.prefix 실제 경로이며 검사 전이면 nil이다.
public struct EnvTarget: Equatable {
    public var id: String
    public var pythonPath: String
    public var prefix: String?
    public init(id: String, pythonPath: String, prefix: String?) {
        self.id = id; self.pythonPath = pythonPath; self.prefix = prefix
    }
}

/// path는 실제 경로로 풀어 둔 값이다. 플러그인이 남기는 경로도 실제 경로다.
public struct ProjectTarget: Equatable {
    public var id: UUID
    public var path: String
    public var environments: [EnvTarget]
    public init(id: UUID, path: String, environments: [EnvTarget]) {
        self.id = id; self.path = path; self.environments = environments
    }
}

public enum MatchResult: Equatable {
    case matched(projectID: UUID, envID: String)
    /// 검사가 끝나지 않아 prefix를 모르는 환경이 있어 아직 판단할 수 없다.
    case waitingForCheck(projectID: UUID)
    case unregisteredEnvironment(projectID: UUID)
    case noProject
}

public enum ExternalMatching {
    /// 플러그인이 PMH_ENV_ID 없이 쓰는 기본 환경 id(sys.prefix 실제 경로의 SHA-256 앞 12자리)와 같은 방식이다.
    /// 0.3.0 전 플러그인은 env.prefix를 남기지 않아 이 값으로 환경을 맞춘다.
    public static func defaultEnvID(prefix: String) -> String {
        SHA256.hash(data: Data(prefix.utf8)).map { String(format: "%02x", $0) }.joined().prefix(12).description
    }

    /// invocation_dir을 먼저 보고, 맞는 프로젝트가 없을 때만 project_root를 본다. 상위 폴더에 pytest 설정이 있으면
    /// rootdir가 프로젝트보다 위라 더 바깥 프로젝트에 맞을 수 있다. 맞는 것이 여럿이면 가장 안쪽 경로.
    public static func project(for start: SessionStartInfo, in projects: [ProjectTarget]) -> ProjectTarget? {
        for dir in [start.invocationDir, start.projectRoot].compactMap({ $0 }) {
            let hits = projects.filter { PathTools.isInside(dir, folder: $0.path) }
            if let best = hits.max(by: { $0.path.count < $1.path.count }) { return best }
        }
        return nil
    }

    /// 환경 판단 순서: env.id가 등록 환경 id와 같음(PMH_ENV_ID를 직접 준 경우), env.prefix가 검사 prefix와 같음,
    /// env.prefix가 없으면(구버전) env.id가 prefix 해시와 같음.
    /// 맞지 않는데 검사 전인 환경이 있으면 판단을 미룬다. 앱 시작 직후 검사가 끝나기 전에 실행이 보일 수 있다.
    public static func match(_ start: SessionStartInfo, projects: [ProjectTarget]) -> MatchResult {
        guard let project = project(for: start, in: projects) else { return .noProject }
        let envs = project.environments
        if let id = start.envID, let env = envs.first(where: { $0.id == id }) {
            return .matched(projectID: project.id, envID: env.id)
        }
        if let prefix = start.envPrefix, let env = envs.first(where: { $0.prefix == prefix }) {
            return .matched(projectID: project.id, envID: env.id)
        }
        if start.envPrefix == nil, let id = start.envID,
           let env = envs.first(where: { $0.prefix.map(defaultEnvID) == id }) {
            return .matched(projectID: project.id, envID: env.id)
        }
        if envs.contains(where: { $0.prefix == nil }) { return .waitingForCheck(projectID: project.id) }
        return .unregisteredEnvironment(projectID: project.id)
    }

    /// 결과가 없거나 prefix를 읽지 못한 환경은 prefix가 nil이다.
    public static func targets(registry: Registry, checks: [String: EnvCheck],
                               realPath: (String) -> String = PathTools.realPath) -> [ProjectTarget] {
        registry.projects.map { project in
            ProjectTarget(id: project.id, path: realPath(project.path), environments: project.environments.map {
                EnvTarget(id: $0.id, pythonPath: $0.pythonPath, prefix: checks[$0.id]?.report?.prefix.map(realPath))
            })
        }
    }
}

// MARK: 프로세스 생존 확인

public enum Liveness: Equatable {
    case alive
    case dead
}

public enum ProcessLiveness {
    /// 프로세스가 없거나, 좀비거나, 시작 시각이 session_start보다 2초 넘게 늦으면(같은 pid 재사용) dead.
    /// kill(pid, 0) 대신 sysctl을 쓴다. 시작 시각과 좀비 상태를 함께 얻어 pid 재사용을 가리고,
    /// 다른 사용자 프로세스여도 정보를 주어 권한 문제로 dead로 잘못 보지 않는다.
    public static func check(pid: Int32, startedBy: Date?) -> Liveness {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return .dead }
        // 없는 pid는 sysctl이 성공하면서 크기 0을 돌려준다.
        if info.kp_proc.p_stat == SZOMB { return .dead }
        if let startedBy = startedBy {
            let tv = info.kp_proc.p_un.__p_starttime
            let started = Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1_000_000)
            if started > startedBy.addingTimeInterval(2) { return .dead }
        }
        return .alive
    }
}

// MARK: 외부 실행 상태 값

/// 팝오버가 "터미널" 표시를 붙일 때 쓴다.
public enum RunSource: Equatable {
    case app
    case terminal
}

public struct ExternalActive: Equatable {
    public var runID: String
    public var envID: String
    public var projectID: UUID
    /// 수집 전이면 total이 nil.
    public var phase: RunPhase
    public var startedAt: Date?
    public var pid: Int32?
    /// false면 구버전 플러그인이라 끝났는지 알 수 없다("상태 확인 불가").
    public var statusKnown: Bool

    public init(runID: String, envID: String, projectID: UUID, phase: RunPhase, startedAt: Date?,
                pid: Int32?, statusKnown: Bool) {
        self.runID = runID; self.envID = envID; self.projectID = projectID; self.phase = phase
        self.startedAt = startedAt; self.pid = pid; self.statusKnown = statusKnown
    }
}

public struct ExternalResult: Equatable {
    public var runID: String
    public var envID: String
    public var outcome: RunOutcome
    /// 이벤트 시각 기준. 종료 이벤트가 없으면 nil.
    public var elapsed: TimeInterval?
    /// 앱 실행 결과와 어느 쪽이 최신인지 가릴 때 쓴다.
    public var finishedAt: Date

    public init(runID: String, envID: String, outcome: RunOutcome, elapsed: TimeInterval?, finishedAt: Date) {
        self.runID = runID; self.envID = envID; self.outcome = outcome
        self.elapsed = elapsed; self.finishedAt = finishedAt
    }
}

/// 등록한 프로젝트에서 등록하지 않은 Python 환경으로 실행한 pytest. "환경을 추가하세요" 안내에 쓴다.
public struct UnregisteredRun: Equatable {
    public var runID: String
    public var projectID: UUID
    /// 구버전이면 python 실제 경로를 대신 쓴다.
    public var environmentPath: String
    public var seenAt: Date

    public init(runID: String, projectID: UUID, environmentPath: String, seenAt: Date) {
        self.runID = runID; self.projectID = projectID; self.environmentPath = environmentPath; self.seenAt = seenAt
    }
}

public struct ExternalSnapshot: Equatable {
    /// 시작 시각 순. 같은 환경에서 둘 이상 돌 수도 있다.
    public var active: [ExternalActive]
    /// 나중에 끝난 것이 이긴다.
    public var results: [String: ExternalResult]
    /// 최신 5건, 최신이 앞.
    public var unregistered: [UnregisteredRun]

    public init(active: [ExternalActive] = [], results: [String: ExternalResult] = [:],
                unregistered: [UnregisteredRun] = []) {
        self.active = active; self.results = results; self.unregistered = unregistered
    }
}

// MARK: 집계 호출(앱 실행과 공용)

public enum Aggregation {
    public static let timeout: TimeInterval = 30

    /// 실패는 판정이 아니라 오류로 돌려준다. 결과의 run_id가 runID와 다르면 섞인 것으로 본다.
    public static func run(runner: ProcessRunning, pythonPath: String, eventsFile: URL, runID: String) -> RunOutcome {
        let out = runner.run(executable: pythonPath,
                             arguments: ["-I", "-m", "pytest_menu_helper.aggregate", eventsFile.path],
                             workingDirectory: "/", timeout: timeout)
        if out.timedOut { return .aggregationFailed(message: "집계가 \(Int(timeout))초 안에 끝나지 않았습니다.") }
        if out.exitCode != 0 {
            let tail = out.stderr.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
            return .aggregationFailed(message: "집계 호출에 실패했습니다(종료 코드 \(out.exitCode)). 플러그인이 오래됐을 수 있습니다. \(tail)")
        }
        guard let summary = try? JSONDecoder().decode(RunSummary.self, from: out.stdout) else {
            return .aggregationFailed(message: "집계 결과를 해석하지 못했습니다.")
        }
        if let id = summary.runID, id != runID { return .eventsMixed(foreign: 1) }
        return .finished(summary)
    }
}

// MARK: 감시기

/// 파일 읽기·집계 호출은 내부 직렬 큐(work)에서 한다. 공개 함수는 어느 스레드에서 불러도 된다.
public final class ExternalRunWatcher {
    public static let scanInterval: TimeInterval = 0.5
    static let unregisteredLimit = 5

    private let eventsDir: URL
    private let runner: ProcessRunning
    private let interval: TimeInterval
    private let liveness: (Int32, Date?) -> Liveness
    private let isAppRun: (String) -> Bool
    private let notifyQueue: DispatchQueue
    private let onChange: (ExternalSnapshot) -> Void
    private let onLog: (String) -> Void
    private let now: () -> Date

    private let work = DispatchQueue(label: "pmh.external", qos: .utility)
    private let lock = NSLock()
    /// lock으로 보호한다(snapshot 읽기는 다른 스레드에서 올 수 있다).
    private var published = ExternalSnapshot()
    // 아래는 work 큐 전용.
    private var state = ExternalSnapshot()
    private var targets: [ProjectTarget] = []
    private var files: [String: Tracked] = [:]
    private var firstScanDone = false
    private var timer: DispatchSourceTimer?

    private final class Tracked {
        enum Stage { case pending, active, finished, ignored }
        let runID: String
        var tail: EventTail
        var progress: RunProgress
    /// 앱을 켜기 전에 끝난 실행을 결과로 보이지 않게 하는 데 쓴다.
        let baseline: Bool
        var baselineDecided = false
        var stage: Stage = .pending
        var unregisteredRecorded = false
        init(runID: String, url: URL, baseline: Bool) {
            self.runID = runID
            tail = EventTail(url: url)
            progress = RunProgress(runID: runID)
            self.baseline = baseline
        }
    }

    /// eventsDir는 앱이 읽는 폴더와 같아야 한다. isAppRun이 맞다고 하는 파일은 RunController가 읽는다.
    public init(eventsDir: URL, runner: ProcessRunning = SystemProcessRunner(),
                interval: TimeInterval = ExternalRunWatcher.scanInterval,
                liveness: @escaping (Int32, Date?) -> Liveness = ProcessLiveness.check,
                isAppRun: @escaping (String) -> Bool, notifyQueue: DispatchQueue = .main,
                onChange: @escaping (ExternalSnapshot) -> Void, onLog: @escaping (String) -> Void = { _ in },
                now: @escaping () -> Date = Date.init) {
        self.eventsDir = eventsDir; self.runner = runner; self.interval = interval; self.liveness = liveness
        self.isAppRun = isAppRun; self.notifyQueue = notifyQueue; self.onChange = onChange
        self.onLog = onLog; self.now = now
    }

    public var snapshot: ExternalSnapshot { lock.lock(); defer { lock.unlock() }; return published }

    /// 두 번 불러도 타이머는 하나다.
    public func start() {
        work.async {
            guard self.timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: self.work)
            timer.schedule(deadline: .now(), repeating: self.interval)
            timer.setEventHandler { [weak self] in self?.tick() }
            self.timer = timer
            timer.resume()
        }
    }

    public func stop() {
        work.async { self.timer?.cancel(); self.timer = nil }
    }

    /// 다음 읽기부터 반영된다.
    public func updateTargets(_ targets: [ProjectTarget]) {
        work.async { self.targets = targets }
    }

    /// 테스트와 개발 도구용. work 큐 안에서 부르면 교착한다.
    public func scanNow() {
        work.sync { tick() }
    }

    // MARK: 내부(work 큐에서만)

    private func tick() {
        let fm = FileManager.default
        // 폴더가 없으면 빈 폴더로 본다. 첫 읽기 표시는 남겨 다음에 생긴 파일을 새 실행으로 본다.
        let names = (try? fm.contentsOfDirectory(atPath: eventsDir.path)) ?? []
        let runNames = Set(names.filter { FileCleaner.isRunFile($0, ext: "jsonl") })
        for name in runNames where files[name] == nil {
            let url = eventsDir.appendingPathComponent(name)
            // 심볼릭 링크·폴더는 건드리지 않는다(정리 규칙과 같다).
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            let runID = String(name.dropLast(".jsonl".count))
            let tracked = Tracked(runID: runID, url: url, baseline: !firstScanDone)
            if isAppRun(runID) { tracked.stage = .ignored }
            files[name] = tracked
        }
        firstScanDone = true
        // 지워진 파일(정리됨)은 잊는다.
        for name in files.keys where !runNames.contains(name) {
            if let t = files.removeValue(forKey: name) { state.active.removeAll { $0.runID == t.runID } }
        }
        for t in files.values where t.stage == .pending || t.stage == .active {
            process(t)
        }
        publishIfChanged()
    }

    /// 순서: 앱 실행·중첩 제외, 시작 전 파일 판정, 매칭, 끝 판정.
    private func process(_ t: Tracked) {
        for line in t.tail.read() { t.progress.ingest(line) }
        guard let start = t.progress.start else {
            // 앱을 켜기 전 파일이면 시작조차 못 한 오래된 기록이라 무시한다. 새 파일이면 첫 줄이 아직 안 쓰였을 수 있다.
            if t.baseline { t.stage = .ignored }
            return
        }
            // 파일을 찾은 뒤에 앱이 같은 ID로 시작했을 수도 있다.
        if isAppRun(t.runID) { ignore(t, "앱 실행"); return }
        if let parent = start.parentRunID { ignore(t, "중첩 pytest(바깥 실행 \(parent))"); return }
        if t.baseline && !t.baselineDecided {
            t.baselineDecided = true
            // 앱을 켜기 전에 끝난 실행은 보여 주지 않고, 아직 살아 있는 실행만 이어서 본다.
            if t.progress.sawFinish { t.stage = .ignored; return }
            guard let pid = start.pid, liveness(pid, start.timestamp) == .alive else { t.stage = .ignored; return }
            onLog("앱 시작 전부터 실행 중인 외부 pytest를 이어서 봅니다: run=\(t.runID) pid=\(pid)")
        }
        let match = ExternalMatching.match(start, projects: targets)
        // 등록 변경으로 더 이상 맞지 않으면 진행 표시를 거둔다. 빠뜨리면 사라진 환경의 "실행 중"이 끝날 때까지 남는다.
        if case .matched = match {} else if t.stage == .active {
            t.stage = .pending
            state.active.removeAll { $0.runID == t.runID }
        }
        switch match {
        case .matched(let projectID, let envID):
            handleMatched(t, start: start, projectID: projectID, envID: envID)
        case .waitingForCheck:
            // 그 전에 끝난 실행은 어느 환경인지 확정할 수 없어 버린다.
            if isOver(t, start) { ignore(t, "환경 검사 전에 끝남") }
        case .unregisteredEnvironment(let projectID):
            if !t.unregisteredRecorded {
                t.unregisteredRecorded = true
                let path = start.envPrefix ?? start.pythonPath ?? "(알 수 없는 환경)"
                state.unregistered.insert(UnregisteredRun(runID: t.runID, projectID: projectID,
                                                          environmentPath: path, seenAt: now()), at: 0)
                if state.unregistered.count > Self.unregisteredLimit {
                    state.unregistered.removeLast(state.unregistered.count - Self.unregisteredLimit)
                }
                onLog("등록하지 않은 환경의 실행: run=\(t.runID) project=\(projectID) env=\(path)")
            }
            // 그사이 사용자가 환경을 추가하면 연결되므로 끝날 때까지 계속 본다.
            if isOver(t, start) { t.stage = .ignored }
        case .noProject:
            // 그사이 프로젝트가 등록될 수 있어 끝날 때까지 계속 본다.
            if isOver(t, start) { t.stage = .ignored }
        }
    }

    private func ignore(_ t: Tracked, _ reason: String) {
        t.stage = .ignored
        state.active.removeAll { $0.runID == t.runID }
        onLog("외부 실행에서 제외: run=\(t.runID) 이유=\(reason)")
    }

    /// pid가 없으면 알 수 없으므로 false.
    private func isOver(_ t: Tracked, _ start: SessionStartInfo) -> Bool {
        if t.progress.sawFinish { return true }
        guard let pid = start.pid else { return false }
        return liveness(pid, start.timestamp) == .dead
    }

    /// 프로세스가 사라졌으면 파일을 한 번 더 읽는다. 마지막 줄을 쓰고 바로 끝났으면 이 읽기 없이 정상 종료를 미완료로 본다.
    private func handleMatched(_ t: Tracked, start: SessionStartInfo, projectID: UUID, envID: String) {
        if t.stage != .active {
            t.stage = .active
            onLog("외부 실행 연결: run=\(t.runID) project=\(projectID) env=\(envID) pid=\(start.pid.map(String.init) ?? "-")")
        }
        var dead = false
        if !t.progress.sawFinish, let pid = start.pid, liveness(pid, start.timestamp) == .dead {
            dead = true
            for line in t.tail.read() { t.progress.ingest(line) }
        }
        if t.progress.sawFinish {
            let outcome: RunOutcome
            if t.progress.foreignEvents > 0 {
                outcome = .eventsMixed(foreign: t.progress.foreignEvents)
            } else if let python = pythonPath(envID: envID) {
                outcome = Aggregation.run(runner: runner, pythonPath: python, eventsFile: t.tail.url, runID: t.runID)
            } else {
                outcome = .aggregationFailed(message: "환경 등록이 사라져 집계하지 못했습니다.")
            }
            let elapsed = zip2(start.timestamp, t.progress.finishedAt).map { $1.timeIntervalSince($0) }
            finish(t, envID: envID, outcome: outcome, elapsed: elapsed)
        } else if dead {
            // kill -9, 터미널 닫기 등. 종료 코드는 알 수 없다.
            let p = t.progress
            finish(t, envID: envID, outcome: .incomplete(termination: .unknown, stopped: false, done: p.done, total: p.total),
                   elapsed: nil)
        } else {
            let p = t.progress
            let phase: RunPhase = .running(done: p.done, total: p.total)
            let active = ExternalActive(runID: t.runID, envID: envID, projectID: projectID, phase: phase,
                                        startedAt: start.timestamp, pid: start.pid, statusKnown: start.pid != nil)
            if let i = state.active.firstIndex(where: { $0.runID == t.runID }) {
                state.active[i] = active
            } else {
                state.active.append(active)
                state.active.sort { ($0.startedAt ?? .distantPast) < ($1.startedAt ?? .distantPast) }
            }
        }
    }

    private func finish(_ t: Tracked, envID: String, outcome: RunOutcome, elapsed: TimeInterval?) {
        t.stage = .finished
        state.active.removeAll { $0.runID == t.runID }
        state.results[envID] = ExternalResult(runID: t.runID, envID: envID, outcome: outcome,
                                              elapsed: elapsed, finishedAt: now())
        onLog("외부 실행 결과: run=\(t.runID) env=\(envID) 결과=\(outcome.title)")
    }

    private func pythonPath(envID: String) -> String? {
        for p in targets { if let e = p.environments.first(where: { $0.id == envID }) { return e.pythonPath } }
        return nil
    }

    private func publishIfChanged() {
        lock.lock()
        let changed = published != state
        if changed { published = state }
        let snap = published
        lock.unlock()
        if changed { notifyQueue.async { self.onChange(snap) } }
    }
}

private func zip2<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a = a, let b = b else { return nil }
    return (a, b)
}
