// 끝난 실행의 기록(실행 이력)을 만들고 history.json에 저장하는 코드. 비교와 화면 값은 HistoryComparison.swift가 맡는다.
// 기록은 (프로젝트, 등록 환경 id) 단위다. 집계기의 env.id는 앱 실행(UUID)과 터미널 실행(prefix 해시)이 달라 키로 쓰지 않는다.

import Foundation

public enum RecordSource: String, Codable, Equatable {
    case app, terminal
}

/// 기록 종류. finished만 테스트별 결과가 있다.
public enum RecordKind: String, Codable, Equatable {
    case finished, incomplete
    case collectionFailed = "collection_failed"
    case aggregationFailed = "aggregation_failed"
    case eventsMixed = "events_mixed"
    case launchFailed = "launch_failed"
}

/// 실패 메시지와 traceback은 담지 않는다. 파일 크기를 줄이려는 것이다.
public struct RecordedTest: Codable, Equatable {
    public var nodeid: String
    public var occurrence: Int
    public var status: String

    public init(nodeid: String, occurrence: Int = 1, status: String) {
        self.nodeid = nodeid; self.occurrence = occurrence; self.status = status
    }
}

public struct RunRecord: Codable, Equatable {
    public var runID: String
    public var projectID: UUID
    /// 등록 환경 id(RunSnapshot 키). 집계기의 env.id가 아니다.
    public var envID: String
    public var finishedAt: Date
    public var source: RecordSource
    public var kind: RecordKind
    /// 기록 시점의 화면 문구. 재시작 뒤 목록에 그대로 보인다.
    public var statusText: String
    public var state: String?
    public var verdict: String?
    public var exitCode: Int?
    public var counts: [String: Int]
    /// nil은 "모름", []는 "인수 없음". 섞으면 비교 조건이 틀어진다.
    public var args: [String]?
    public var env: RunEnvironmentInfo?
    public var tests: [RecordedTest]
    public var notRun: [String]

    enum CodingKeys: String, CodingKey {
        case runID = "run_id", projectID = "project_id", envID = "env_id", finishedAt = "finished_at"
        case source, kind
        case statusText = "status_text"
        case state, verdict
        case exitCode = "exit_code"
        case counts, args, env, tests
        case notRun = "not_run"
    }

    public init(runID: String, projectID: UUID, envID: String, finishedAt: Date, source: RecordSource,
                kind: RecordKind, statusText: String, state: String? = nil, verdict: String? = nil,
                exitCode: Int? = nil, counts: [String: Int] = [:], args: [String]? = nil,
                env: RunEnvironmentInfo? = nil, tests: [RecordedTest] = [], notRun: [String] = []) {
        self.runID = runID; self.projectID = projectID; self.envID = envID; self.finishedAt = finishedAt
        self.source = source; self.kind = kind; self.statusText = statusText
        self.state = state; self.verdict = verdict; self.exitCode = exitCode; self.counts = counts
        self.args = args; self.env = env; self.tests = tests; self.notRun = notRun
    }
}

public struct RunHistory: Codable, Equatable {
    public static let currentVersion = 1
    /// 환경마다 남기는 기록 수. 사이에 낀 부분 실행·중단 기록이 19건까지는 정상 기준을 잃지 않는다.
    public static let keepPerEnvironment = 20

    public var version: Int
    /// 기록한 순서이며 오래된 것이 앞이다. "직전"은 이 순서로 정한다.
    public var runs: [RunRecord]

    public init(version: Int = RunHistory.currentVersion, runs: [RunRecord] = []) {
        self.version = version; self.runs = runs
    }

    /// 오래된 순.
    public func records(projectID: UUID, envID: String) -> [RunRecord] {
        runs.filter { $0.projectID == projectID && $0.envID == envID }
    }

    /// 등록에 있는 환경의 결과 중 실행 ID가 있고 아직 기록하지 않은 것만 더한다. 더한 것이 없으면 added가 비어 있다.
    /// pushPopoverState가 진행 갱신마다 부르므로 새 실행 ID가 없으면 바로 돌아온다.
    public func recording(registry: Registry, snapshot: RunSnapshot, now: Date = Date(),
                          keep: Int = RunHistory.keepPerEnvironment) -> (history: RunHistory, added: [RunRecord]) {
        var known = Set(runs.map(\.runID))
        // 등록 환경 확인은 새 실행 ID가 있을 때만 한다. 색인 만들기를 매 갱신마다 하지 않으려는 것이다.
        let fresh = snapshot.results.keys.filter { envID in
            snapshot.runIDs[envID].map { !known.contains($0) } ?? false
        }
        guard !fresh.isEmpty else { return (self, []) }
        let index = registry.environmentIndex()
        var added: [RunRecord] = []
        for envID in fresh.sorted() {
            guard let entry = index[envID], let outcome = snapshot.results[envID],
                  let runID = snapshot.runIDs[envID], !known.contains(runID) else { continue }
            known.insert(runID)
            added.append(Self.record(runID: runID, projectID: entry.project.id, envID: envID, outcome: outcome,
                                     finishedAt: snapshot.finishedAt[envID] ?? now,
                                     source: snapshot.sources[envID] == .terminal ? .terminal : .app))
        }
        guard !added.isEmpty else { return (self, []) }
        // 한 번에 여럿이 더해지면 끝난 순으로 붙인다. 같으면 환경 id 순이라 결과가 흔들리지 않는다.
        added.sort { $0.finishedAt != $1.finishedAt ? $0.finishedAt < $1.finishedAt : $0.envID < $1.envID }
        var next = self
        next.runs.append(contentsOf: added)
        // 정리는 더한 환경 것만 한다. 다른 환경 기록은 건드리지 않는다.
        for key in Set(added.map { "\($0.projectID.uuidString)|\($0.envID)" }) {
            let own = next.runs.indices.filter { "\(next.runs[$0].projectID.uuidString)|\(next.runs[$0].envID)" == key }
            if own.count > keep {
                let drop = Set(own.prefix(own.count - keep))
                next.runs = next.runs.enumerated().filter { !drop.contains($0.offset) }.map(\.element)
            }
        }
        return (next, added)
    }

    public static func record(runID: String, projectID: UUID, envID: String, outcome: RunOutcome,
                              finishedAt: Date, source: RecordSource) -> RunRecord {
        let text = ResultPresentation.outcomeStatus(outcome).text
        func base(_ kind: RecordKind) -> RunRecord {
            RunRecord(runID: runID, projectID: projectID, envID: envID, finishedAt: finishedAt, source: source,
                      kind: kind, statusText: text)
        }
        switch outcome {
        case .finished(let s):
            var r = base(.finished)
            r.state = s.state; r.verdict = s.verdict; r.exitCode = s.exitCode; r.counts = s.counts
            r.args = s.args; r.env = s.env
            r.tests = s.tests.map { RecordedTest(nodeid: $0.nodeid, occurrence: $0.occurrence, status: $0.status) }
            r.notRun = s.notRun
            return r
        case .incomplete: return base(.incomplete)
        case .collectionFailed: return base(.collectionFailed)
        case .aggregationFailed: return base(.aggregationFailed)
        case .eventsMixed: return base(.eventsMixed)
        case .launchFailed: return base(.launchFailed)
        }
    }
}

public struct HistoryLoadOutcome: Equatable {
    public var history: RunHistory
    /// 정상이면 nil.
    public var warning: String?
    /// false면 저장하지 않는다. 읽지 못한 원본이나 더 새로운 버전을 덮어쓰지 않으려는 것이다.
    public var writable: Bool
}

/// 앱이 홈에 쓰는 두 번째 파일이다. 규칙은 ProjectStore와 같고, 읽기 실패 때 저장하지 않는 점만 다르다
/// (이력은 사용자가 다시 만들 수 없다).
public struct HistoryStore {
    public let fileURL: URL

    public init(fileURL: URL) { self.fileURL = fileURL }

    private static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        // 인코더와 날짜 전략이 다르면 다시 읽을 때 모든 파일이 깨짐으로 처리된다.
        d.dateDecodingStrategy = .iso8601
        return d
    }

    /// 던지지 않는다.
    public func load() -> HistoryLoadOutcome {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            return HistoryLoadOutcome(history: RunHistory(), warning: nil, writable: true)
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            return HistoryLoadOutcome(
                history: RunHistory(),
                warning: "실행 이력 파일을 읽지 못해 이번에는 이력을 저장하지 않습니다: \(error.localizedDescription)",
                writable: false)
        }
        // 버전을 먼저 본다. 더 새로운 형식은 모양이 달라 전체 디코드가 실패할 수 있고, 그러면 깨진 파일로 오해해 옮겨 버린다.
        struct Probe: Decodable { var version: Int }
        if let probe = try? JSONDecoder().decode(Probe.self, from: data), probe.version > RunHistory.currentVersion {
            return HistoryLoadOutcome(
                history: RunHistory(),
                warning: "실행 이력 파일이 더 새로운 버전(\(probe.version))입니다. 덮어쓰지 않도록 이력을 저장하지 않습니다.",
                writable: false)
        }
        do {
            let history = try Self.makeDecoder().decode(RunHistory.self, from: data)
            return HistoryLoadOutcome(history: history, warning: nil, writable: true)
        } catch {
            let backup = fileURL.appendingPathExtension("broken")
            try? fm.removeItem(at: backup)
            let moved = (try? fm.moveItem(at: fileURL, to: backup)) != nil
            let note = moved ? "원본은 \(backup.lastPathComponent)로 옮겨 두었습니다." : "원본을 옮기지 못했습니다."
            // 옮기지 못했으면 저장하지 않는다. 저장하면 사용자가 다시 만들 수 없는 원본을 덮어쓴다.
            return HistoryLoadOutcome(
                history: RunHistory(),
                warning: "실행 이력 파일이 깨져 있어 빈 이력으로 시작합니다. \(note)",
                writable: moved)
        }
    }

    public func save(_ history: RunHistory) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        // 크기를 줄이려고 prettyPrinted는 쓰지 않는다.
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(history).write(to: fileURL, options: .atomic)
    }
}
