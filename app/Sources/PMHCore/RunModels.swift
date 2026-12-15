// 실행 상태·결과 값 타입과 실행 버튼을 켤 수 있는지 판단하는 코드. 화면 값은 ResultPresentation.swift가 만든다.

import Foundation

public enum Termination: Equatable {
    case exit(Int32)
    case signal(Int32)
    /// 앱이 띄우지 않은 프로세스라 종료 코드를 알 수 없고 사라진 것만 안다.
    case unknown

    public var text: String {
        switch self {
        case .unknown: return "프로세스 종료됨(종료 코드 모름)"
        case .exit(let code): return "종료 코드 \(code)"
        case .signal(let n):
            let names: [Int32: String] = [1: "HUP", 2: "INT", 6: "ABRT", 9: "KILL", 11: "SEGV", 15: "TERM"]
            return "시그널 \(n)" + (names[n].map { "(\($0))" } ?? "")
        }
    }
}

/// 집계기 JSON의 `{path, line}`. pytest가 위치를 주지 못하면 둘 다 null일 수 있다.
public struct SourceLocation: Equatable, Decodable {
    public var path: String?
    public var line: Int?

    public init(path: String?, line: Int?) { self.path = path; self.line = line }
}

/// 집계기 JSON의 `failure: {path, line, message, detail}`. 어느 필드든 null일 수 있다.
public struct FailureInfo: Equatable, Decodable {
    public var path: String?
    public var line: Int?
    public var message: String?
    public var detail: String?

    public init(path: String? = nil, line: Int? = nil, message: String? = nil, detail: String? = nil) {
        self.path = path; self.line = line; self.message = message; self.detail = detail
    }
}

/// 화면이 쓰는 필드만 디코드한다. 모르는 키는 무시된다.
public struct PhaseReport: Equatable, Decodable {
    /// passed / failed / skipped.
    public var outcome: String?
    /// 초.
    public var duration: Double?
    public var location: SourceLocation?
    /// 실패한 단계만 값이 있다.
    public var failure: FailureInfo?

    public init(outcome: String?, duration: Double? = nil, location: SourceLocation? = nil, failure: FailureInfo? = nil) {
        self.outcome = outcome; self.duration = duration; self.location = location; self.failure = failure
    }
}

/// 집계기 JSON의 `tests[]`. status는 집계기 값을 그대로 쓰고 Swift는 판정을 다시 하지 않는다.
public struct TestResult: Equatable, Decodable {
    public var nodeid: String
    /// 1부터. 이전 이벤트에는 없을 수 있어 1로 본다.
    public var occurrence: Int
    public var status: String
    /// 보고되지 않은 단계는 키가 없다.
    public var phases: [String: PhaseReport]
    /// skip 이유("Skipped: " 접두어를 뗀 것) 또는 xfail 이유. 그 밖의 상태와 이전 집계 결과에는 nil이다.
    public var reason: String?

    public static let phaseOrder = ["setup", "call", "teardown"]

    enum CodingKeys: String, CodingKey { case nodeid, occurrence, status, phases, reason }

    public init(nodeid: String, occurrence: Int = 1, status: String, phases: [String: PhaseReport] = [:],
                reason: String? = nil) {
        self.nodeid = nodeid; self.occurrence = occurrence; self.status = status; self.phases = phases
        self.reason = reason
    }

    /// 필수는 nodeid와 status뿐이다. 빠뜨리면 이전 형식 기록 하나 때문에 결과 전체가 "해석하지 못했습니다"로 바뀐다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nodeid = try c.decode(String.self, forKey: .nodeid)
        status = try c.decode(String.self, forKey: .status)
        occurrence = try c.decodeIfPresent(Int.self, forKey: .occurrence) ?? 1
        phases = try c.decodeIfPresent([String: PhaseReport].self, forKey: .phases) ?? [:]
        // reason은 참고 정보라 키가 없거나 모양이 틀려도 nil로 둔다. try?를 빼면 이유 하나 때문에 결과 전체가 깨진다.
        reason = (try? c.decodeIfPresent(String.self, forKey: .reason)) ?? nil
    }

    /// 단계마다 같은 값이 들어 있어 먼저 보이는 것을 쓴다.
    public var location: SourceLocation? {
        Self.phaseOrder.lazy.compactMap { self.phases[$0]?.location }.first
    }

    /// 보고된 단계가 없으면 nil.
    public var duration: Double? {
        let values = Self.phaseOrder.compactMap { phases[$0]?.duration }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    /// 오류(error)는 setup·teardown 실패라 call이 아닌 단계에 실패가 있을 수 있다.
    public var failures: [(phase: String, failure: FailureInfo)] {
        Self.phaseOrder.compactMap { name in phases[name]?.failure.map { (name, $0) } }
    }

    /// call은 setup이 skip·실패하면 원래 없으므로 setup·teardown 누락만 센다.
    public var missingPhases: [String] {
        ["setup", "teardown"].filter { phases[$0] == nil }
    }
}

/// 집계기 JSON의 `collection_errors[]`. import 실패 등이라 tests에는 없다.
public struct CollectionErrorRecord: Equatable, Decodable {
    public var nodeid: String?
    public var failure: FailureInfo?

    public init(nodeid: String?, failure: FailureInfo?) { self.nodeid = nodeid; self.failure = failure }
}

/// 집계기 JSON의 `env`. 어느 필드든 null일 수 있다. 실행 이력이 "같은 환경인가"를 판단하는 데 쓴다.
public struct RunEnvironmentInfo: Codable, Equatable {
    public var id: String?
    public var prefix: String?
    public var pythonVersion: String?
    public var pytestVersion: String?
    public var pluginVersion: String?

    enum CodingKeys: String, CodingKey {
        case id, prefix
        case pythonVersion = "python_version"
        case pytestVersion = "pytest_version"
        case pluginVersion = "plugin_version"
    }

    public init(id: String? = nil, prefix: String? = nil, pythonVersion: String? = nil,
                pytestVersion: String? = nil, pluginVersion: String? = nil) {
        self.id = id; self.prefix = prefix; self.pythonVersion = pythonVersion
        self.pytestVersion = pytestVersion; self.pluginVersion = pluginVersion
    }

    /// 필드 하나의 모양이 틀려도 나머지는 살린다. try?를 빼면 필드 하나 때문에 env 전체가 사라져 "환경 모름"이 된다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil
        prefix = (try? c.decodeIfPresent(String.self, forKey: .prefix)) ?? nil
        pythonVersion = (try? c.decodeIfPresent(String.self, forKey: .pythonVersion)) ?? nil
        pytestVersion = (try? c.decodeIfPresent(String.self, forKey: .pytestVersion)) ?? nil
        pluginVersion = (try? c.decodeIfPresent(String.self, forKey: .pluginVersion)) ?? nil
    }
}

/// Swift는 집계기 값을 옮겨 담기만 한다.
public struct RunSummary: Equatable, Decodable {
    public var state: String
    public var verdict: String?
    public var exitCode: Int?
    public var counts: [String: Int]
    public var runID: String?
    /// 실패 위치를 이 폴더 기준 상대 경로로 보여 줄 때 쓴다.
    public var projectRoot: String?
    /// 보고된 순서.
    public var tests: [TestResult]
    /// 수집됐지만 어느 단계도 보고되지 않은 테스트(수집 순서).
    public var notRun: [String]
    public var collectionErrors: [CollectionErrorRecord]
    /// 명령줄에 준 인수만 들어 있고 설정 파일 addopts는 빠진다.
    /// nil은 "알 수 없음", []는 "인수 없이 실행함"이다. 둘을 섞으면 환경 비교가 실행 조건을 잘못 같거나 다르다고 본다.
    public var args: [String]?
    /// 실행 이력의 환경 지문 재료. 참고 정보라 없거나 모양이 틀리면 nil이다.
    public var env: RunEnvironmentInfo?

    enum CodingKeys: String, CodingKey {
        case state, verdict, counts, tests, args, env
        case exitCode = "exit_code"
        case runID = "run_id"
        case projectRoot = "project_root"
        case notRun = "not_run"
        case collectionErrors = "collection_errors"
    }

    public init(state: String, verdict: String?, exitCode: Int?, counts: [String: Int], runID: String? = nil,
                projectRoot: String? = nil, tests: [TestResult] = [], notRun: [String] = [],
                collectionErrors: [CollectionErrorRecord] = [], args: [String]? = nil,
                env: RunEnvironmentInfo? = nil) {
        self.state = state; self.verdict = verdict; self.exitCode = exitCode; self.counts = counts; self.runID = runID
        self.projectRoot = projectRoot; self.tests = tests; self.notRun = notRun; self.collectionErrors = collectionErrors
        self.args = args; self.env = env
    }

    /// 목록 필드가 없는 옛 형식도 읽는다. state·counts가 없으면 판정할 수 없어 디코드 실패(집계 오류)로 둔다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = try c.decode(String.self, forKey: .state)
        verdict = try c.decodeIfPresent(String.self, forKey: .verdict)
        exitCode = try c.decodeIfPresent(Int.self, forKey: .exitCode)
        counts = try c.decode([String: Int].self, forKey: .counts)
        runID = try c.decodeIfPresent(String.self, forKey: .runID)
        projectRoot = try c.decodeIfPresent(String.self, forKey: .projectRoot)
        tests = try c.decodeIfPresent([TestResult].self, forKey: .tests) ?? []
        notRun = try c.decodeIfPresent([String].self, forKey: .notRun) ?? []
        collectionErrors = try c.decodeIfPresent([CollectionErrorRecord].self, forKey: .collectionErrors) ?? []
        // args는 판정에 쓰지 않는 참고 정보라 모양이 틀려도 nil로 둔다. try?를 빼면 args 하나 때문에 결과 전체가 깨진다.
        args = (try? c.decodeIfPresent([String].self, forKey: .args)) ?? nil
        // env도 참고 정보라 args와 같은 이유로 try?를 쓴다.
        env = (try? c.decodeIfPresent(RunEnvironmentInfo.self, forKey: .env)) ?? nil
    }

    public var title: String {
        if let verdict = verdict {
            switch verdict {
            case "passed": return "성공"
            case "failed": return "실패"
            default: return "확인 필요"
            }
        }
        switch state {
        case "no_tests": return "테스트 없음"
        case "collection_error": return "수집 오류"
        case "interrupted": return "중단됨"
        case "incomplete": return "미완료"
        case "waiting": return "대기"
        case "running": return "실행 중"
        default: return state
        }
    }

    /// 통과·실패는 항상, 나머지는 0이 아닐 때만 보인다.
    public var countsText: String {
        func n(_ key: String) -> Int { counts[key] ?? 0 }
        var parts = ["통과 \(n("passed"))", "실패 \(n("failed"))"]
        for (key, label) in [("error", "오류"), ("skipped", "skip"), ("xfailed", "xfail"),
                             ("xpassed", "xpass"), ("incomplete", "미완료"),
                             // not_run: 수집됐지만 시작도 못 한 테스트(중지·-x 등)
                             ("not_run", "미실행")] where n(key) > 0 {
            parts.append("\(label) \(n(key))")
        }
        return parts.joined(separator: " · ")
    }
}

public enum RunOutcome: Equatable {
    case finished(RunSummary)
    /// 프로세스는 끝났는데 session_finish가 없다(강제 종료 등).
    case incomplete(termination: Termination, stopped: Bool, done: Int, total: Int?)
    case collectionFailed(termination: Termination, logTail: String?)
    /// 집계 호출 실패(구버전 플러그인 등). 판정이 아니라 오류다.
    case aggregationFailed(message: String)
    case eventsMixed(foreign: Int)
    case launchFailed(message: String)

    public var title: String {
        switch self {
        case .finished(let s): return "\(s.title) · \(s.countsText)"
        case .incomplete(let t, let stopped, let done, let total):
            let progress = total.map { " · \(done)/\($0) 끝남" } ?? (done > 0 ? " · \(done)건 끝남" : "")
            return "미완료 · \(t.text)" + (stopped ? " · 중지함" : "") + progress
        case .collectionFailed(let t, _): return "수집 실패 · \(t.text)"
        case .aggregationFailed: return "집계 오류"
        case .eventsMixed(let n): return "집계 오류 · 다른 실행 이벤트 \(n)건 섞임"
        case .launchFailed: return "실행 오류"
        }
    }

    public var detail: String? {
        switch self {
        case .collectionFailed(_, let tail):
            return tail.map { "로그 마지막 줄: \($0)" } ?? "이벤트가 없습니다. 로그 파일을 확인하세요."
        case .aggregationFailed(let m), .launchFailed(let m): return m
        default: return nil
        }
    }
}

public enum RunPhase: Equatable {
    /// 동시 실행 수가 다 차서 프로세스를 아직 띄우지 않았다. 앞 실행이 끝나면 RunController가 시작한다.
    /// 터미널 실행에는 쓰지 않는다. 앱이 띄우지 않은 실행에는 대기 줄이 없다.
    case queued
    case waitingForEvents                    // 프로세스는 살아 있고 이벤트 파일이 아직 없다
    case running(done: Int, total: Int?)

    public var text: String {
        switch self {
        case .queued: return "차례 기다림"
        case .waitingForEvents: return "수집 대기"
        case .running(let done, let total): return "실행 중 \(done)/\(total.map(String.init) ?? "?")"
        }
    }
}

/// RunSnapshot.actives의 값. 실행 중이거나 차례를 기다리는 중이다.
public struct ActiveRun: Equatable {
    public var runID: String
    public var envID: String
    public var projectPath: String
    public var phase: RunPhase
    public var stopping: Bool
    /// 테스트에서 만든 값은 nil일 수 있다. 차례를 기다리던 실행은 실제로 시작할 때 그 시각으로 바뀐다.
    public var startedAt: Date?
    /// 낱개 ▶로 시작했으면 nil.
    public var batchID: String?

    public init(runID: String, envID: String, projectPath: String, phase: RunPhase, stopping: Bool,
                startedAt: Date? = nil, batchID: String? = nil) {
        self.runID = runID; self.envID = envID; self.projectPath = projectPath
        self.phase = phase; self.stopping = stopping; self.startedAt = startedAt; self.batchID = batchID
    }

    public var isQueued: Bool { phase == .queued }
}

/// [모두 실행]으로 함께 시작한 묶음. 캐릭터·알림·환경 비교가 "같이 돌린 결과"를 묶는 기준이다.
public struct BatchState: Equatable {
    /// 시작을 요청한 순서. 이미 실행 중이라 빠진 환경은 없다.
    public var envIDs: [String]
    /// 알림이 묶음의 실행 ID를 모두 "처리함"으로 넣을 때 쓴다.
    public var runIDs: [String: String]
    public var projectPath: String
    public var startedAt: Date
    /// 정상 종료·중지·실행 오류 모두 포함.
    public var completedEnvIDs: Set<String> = []
    /// 차례를 기다리다 ■로 취소해 결과가 없는 환경.
    public var cancelledEnvIDs: Set<String> = []
    /// 아직 남은 환경이 있으면 nil.
    public var finishedAt: Date?

    public init(envIDs: [String], runIDs: [String: String], projectPath: String, startedAt: Date,
                completedEnvIDs: Set<String> = [], cancelledEnvIDs: Set<String> = [], finishedAt: Date? = nil) {
        self.envIDs = envIDs; self.runIDs = runIDs; self.projectPath = projectPath; self.startedAt = startedAt
        self.completedEnvIDs = completedEnvIDs; self.cancelledEnvIDs = cancelledEnvIDs; self.finishedAt = finishedAt
    }

    public var isFinished: Bool {
        envIDs.allSatisfy { completedEnvIDs.contains($0) || cancelledEnvIDs.contains($0) }
    }
}

/// 결과는 메모리에만 있어 앱을 다시 시작하면 사라진다.
/// RunController는 앱 실행 값만 채우고, 외부 실행 값(external, sources, unregistered)은 merged(external:)가 채운다.
public struct RunSnapshot: Equatable {
    /// 한 환경에는 동시에 1건만 있다. 같은 가상환경을 동시에 두 번 돌리면 결과 키가 겹치고 비교 의미도 없다.
    public var actives: [String: ActiveRun]
    public var results: [String: RunOutcome]
    /// pytest 프로세스 시작부터 종료까지(집계 호출 시간 제외). 시작하지 못한 실행은 값이 없다.
    public var elapsed: [String: TimeInterval]
    /// 앱 실행과 외부 실행 중 최신 결과를 고를 때 쓴다.
    public var finishedAt: [String: Date] = [:]
    /// 키가 없으면 앱 실행이다.
    public var sources: [String: RunSource] = [:]
    /// 완료 알림을 실행마다 한 번만 보내는 데 쓴다. results와 함께 바뀌어야 한다.
    public var runIDs: [String: String] = [:]
    /// 낱개 ▶나 터미널 결과면 키가 없다. results와 함께 바뀌어야 한다.
    public var batchIDs: [String: String] = [:]
    /// 끝나지 않았거나, 어느 환경의 결과가 아직 가리키는 묶음만 남는다.
    public var batches: [String: BatchState] = [:]
    /// 화면이 ▶를 끌지와 도움말 숫자를 이 값으로 정한다.
    public var runLimit: Int = RunController.maxConcurrentRuns
    /// 같은 환경에 여럿이면 가장 나중에 시작한 것.
    public var external: [String: ExternalActive] = [:]
    public var unregistered: [UnregisteredRun] = []

    public init(actives: [String: ActiveRun] = [:], results: [String: RunOutcome] = [:],
                elapsed: [String: TimeInterval] = [:]) {
        self.actives = actives; self.results = results; self.elapsed = elapsed
    }

    /// 동시 실행 제한은 프로세스를 띄운(차례 기다림이 아닌) 실행 수로 센다.
    public var runningCount: Int { actives.values.filter { !$0.isQueued }.count }

    public var isAtRunLimit: Bool { runningCount >= runLimit }

    /// 환경·프로젝트 제거 막기에 쓴다. 차례 기다림도 넣는다. 대기 중인 환경을 지우면 ■(대기 취소)가 사라져
    /// 취소할 수 없고, 나중에 등록에 없는 환경이 저절로 실행된다.
    public var runningEnvIDs: Set<String> { Set(actives.keys) }

    /// 시작 시각이 없는 값은 가장 늦은 것으로 본다. 같으면 환경 id 순서로 정해 결과가 흔들리지 않게 한다.
    public var latestActive: ActiveRun? {
        actives.values.filter { !$0.isQueued }.max {
            let l = $0.startedAt ?? .distantFuture, r = $1.startedAt ?? .distantFuture
            return l != r ? l < r : $0.envID > $1.envID
        }
    }

    /// 환경마다 앱 실행과 외부 실행 중 나중에 끝난 결과를 마지막 결과로 둔다.
    /// 앱 결과가 없거나, 앱 결과 시각을 모르거나(이전 형식 값), 외부 결과가 더 늦으면 외부 결과를 쓴다.
    /// 감시기가 앱 실행 ID를 처음부터 제외하므로 한 실행은 한쪽에만 있어 두 번 보이지 않는다.
    public func merged(external ext: ExternalSnapshot) -> RunSnapshot {
        var s = self
        for (envID, r) in ext.results {
            if let appTime = finishedAt[envID], results[envID] != nil, appTime >= r.finishedAt { continue }
            s.results[envID] = r.outcome
            s.elapsed[envID] = r.elapsed
            s.finishedAt[envID] = r.finishedAt
            s.sources[envID] = .terminal
            // 결과와 실행 ID를 같이 바꾼다. 빠뜨리면 터미널 결과에 앱 실행 ID가 붙어 알림이 중복되거나 빠진다.
            s.runIDs[envID] = r.runID
            // 터미널 결과는 묶음에 속하지 않으므로 묶음 ID를 지운다. 남기면 따로 돌린 결과를 "함께 실행한 결과"로 센다.
            // batches는 지우지 않는다. 묶음이 끝났는지는 앱 실행 기준이다.
            s.batchIDs[envID] = nil
        }
        // active는 시작 시각 순이라 뒤의 것이 덮어써 가장 나중에 시작한 실행이 남는다.
        for a in ext.active { s.external[a.envID] = a }
        s.unregistered = ext.unregistered
        return s
    }
}

public enum StartResult: Equatable {
    case started(runID: String)
    /// 이미 실행 중이거나 차례를 기다리는 중이다.
    case alreadyRunning
    /// 낱개 ▶는 대기 줄에 넣지 않고 거절한다.
    case limitReached
}

public struct RunTarget: Equatable {
    /// 결과와 실행 상태의 키이며 자식 프로세스의 PMH_ENV_ID다.
    public var envID: String
    /// 앱은 이 python의 `-m pytest`만 실행한다.
    public var pythonPath: String

    public init(envID: String, pythonPath: String) { self.envID = envID; self.pythonPath = pythonPath }
}

public struct BatchStartResult: Equatable {
    /// 시작하거나 대기 줄에 넣은 환경이 없으면 nil(묶음을 만들지 않았다).
    public var batchID: String?
    public var started: [String]
    /// 앞 실행이 끝나면 자동으로 시작한다.
    public var queued: [String]
    public var alreadyRunning: [String]
    public var runIDs: [String: String]

    public init(batchID: String?, started: [String], queued: [String], alreadyRunning: [String],
                runIDs: [String: String]) {
        self.batchID = batchID; self.started = started; self.queued = queued
        self.alreadyRunning = alreadyRunning; self.runIDs = runIDs
    }
}

/// 환경 검사 결과로만 판단한다.
public enum RunEligibility {
    public static func reason(for check: EnvCheck?) -> String? {
        guard let check = check else { return "환경 검사 중입니다." }
        if let e = check.issues.first(where: { $0.severity == .error }) { return e.message }
        if let p = check.issues.first(where: { $0.code == .pluginMissing || $0.code == .pluginOutdated }) {
            return p.message
        }
        return nil
    }
}

// MARK: 테스트 키

/// 키 "nodeid#반복 번호"의 재료. 집계 결과(TestResult)와 이력 기록(RecordedTest)이 따른다.
protocol KeyedTest {
    var nodeid: String { get }
    var occurrence: Int { get }
    var status: String { get }
}

extension TestResult: KeyedTest {}
extension RecordedTest: KeyedTest {}

/// 한 실행 안의 테스트 하나. test가 nil이면 not_run(수집됐지만 시작 못 함)이다.
struct NumberedCase<T> {
    let key: String
    let nodeid: String
    let occurrence: Int
    let test: T?
}

/// 환경 비교·실행 이력·프로젝트 맵·진행률·실패 목록이 같은 키를 써야 서로 맞는다.
enum TestKey {
    static func make(nodeid: String, occurrence: Int) -> String { "\(nodeid)#\(occurrence)" }

    /// tests 순서 뒤에 not_run 순서. not_run에는 반복 번호가 없어 같은 nodeid의 tests 최대 번호 다음부터 센다.
    /// 같은 키가 두 번 나와도 거르지 않는다. 거를지는 부르는 쪽이 정한다(맵은 실행 순서를 그대로 보인다).
    static func cases<T: KeyedTest>(tests: [T], notRun: [String]) -> [NumberedCase<T>] {
        var seen: [String: Int] = [:]
        var result = tests.map { test -> NumberedCase<T> in
            seen[test.nodeid] = max(seen[test.nodeid] ?? 0, test.occurrence)
            return NumberedCase(key: make(nodeid: test.nodeid, occurrence: test.occurrence),
                                nodeid: test.nodeid, occurrence: test.occurrence, test: test)
        }
        for nodeid in notRun {
            let occurrence = (seen[nodeid] ?? 0) + 1
            seen[nodeid] = occurrence
            result.append(NumberedCase(key: make(nodeid: nodeid, occurrence: occurrence),
                                       nodeid: nodeid, occurrence: occurrence, test: nil))
        }
        return result
    }

    /// 키별 칸과 키가 처음 나온 순서(같은 키는 한 번). 집계기는 tests와 not_run이 겹치지 않게 주지만,
    /// 겹치면 실제로 보고된 tests 값이 더 정확하므로 not_run이 덮어쓰지 않는다.
    static func cells<T: KeyedTest>(tests: [T], notRun: [String])
        -> (order: [NumberedCase<T>], cells: [String: ComparisonCell]) {
        var cells: [String: ComparisonCell] = [:]
        var order: [NumberedCase<T>] = []
        var listed = Set<String>()
        for item in cases(tests: tests, notRun: notRun) {
            if let test = item.test {
                cells[item.key] = ComparisonCell(status: test.status)
            } else if cells[item.key] == nil {
                cells[item.key] = .notRun
            }
            if listed.insert(item.key).inserted { order.append(item) }
        }
        return (order, cells)
    }
}
