// "실행 이력" 절의 값을 만드는 순수 코드. 같은 환경의 마지막 기록을 비교할 수 있는 지난 기록과 맞대어 본다.
// 새 실패와 회복은 양쪽 모두 실제로 돌아 통과·실패로 끝난 테스트에만 쓴다. 미실행·사라짐·skip 계열은 회복이 아니다.
// 비교 결과는 저장하지 않고 화면을 만들 때마다 기록에서 다시 계산한다(낡은 비교가 남지 않게).

import Foundation

public enum HistoryChange: String, Equatable {
    case newFailure, recovered, stillFailing, stillPassing, newTest, disappeared, excluded
}

public struct HistoryEntry: Equatable, Identifiable {
    /// "nodeid#반복 번호".
    public var id: String
    public var title: String
    public var previous: ComparisonCell
    public var current: ComparisonCell
    public var change: HistoryChange
}

public struct HistoryDiff: Equatable {
    /// 이번 실행 순서, 그 뒤 사라진 테스트(지난 실행 순서).
    public var entries: [HistoryEntry]

    public func entries(_ change: HistoryChange) -> [HistoryEntry] { entries.filter { $0.change == change } }
    public func count(_ change: HistoryChange) -> Int { entries.filter { $0.change == change }.count }

    /// 비교 범위. 이 숫자를 화면에 보여 삭제·미실행이 섞인 줄 모르고 안심하지 않게 한다.
    public var comparedCount: Int {
        count(.newFailure) + count(.recovered) + count(.stillFailing) + count(.stillPassing)
    }
}

public enum HistoryBaseline: Equatable {
    case found(previous: RunRecord, skippedNotCompleted: Int, skippedOtherArgs: Int)
    case currentNotCompleted(statusText: String)
    case firstRun
    case noCompletedPrevious(skipped: Int)
    case noSameArgs(args: [String])
    case argsUnknown
    case environmentChanged(String)
    case environmentUnknown
}

enum EnvironmentDifference: Equatable {
    case unknown
    /// "Python 3.12.9 → 3.13.1, pytest 8.4.2 → 9.2.0, 가상환경 경로 바뀜" 중 해당 부분.
    case changed(String)
}

public enum HistoryComparison {
    /// 정상 완료만 비교한다. 중단·미완료는 뒤쪽 테스트가 미실행이라 회복처럼 보일 수 있고,
    /// 수집 오류는 빠진 테스트를 사라짐과 구분하지 못한다.
    public static func isComparable(_ record: RunRecord) -> Bool {
        record.kind == .finished && record.state == "completed"
    }

    public static func baseline(for current: RunRecord, earlier: [RunRecord]) -> HistoryBaseline {
        guard isComparable(current) else { return .currentNotCompleted(statusText: current.statusText) }
        guard let currentArgs = current.args else { return .argsUnknown }
        var skippedNotCompleted = 0, skippedOtherArgs = 0
        for candidate in earlier.reversed() {
            guard isComparable(candidate) else { skippedNotCompleted += 1; continue }
            // 환경이 바뀌면 거기서 멈춘다. 바뀌기 전의 더 오래된 기록으로 건너뛰면 다른 환경 결과가 기준이 된다.
            if let difference = environmentDifference(candidate.env, current.env) {
                switch difference {
                case .unknown: return .environmentUnknown
                case .changed(let text): return .environmentChanged(text)
                }
            }
            if candidate.args == currentArgs {
                return .found(previous: candidate, skippedNotCompleted: skippedNotCompleted,
                              skippedOtherArgs: skippedOtherArgs)
            }
            skippedOtherArgs += 1
        }
        if earlier.isEmpty { return .firstRun }
        if skippedOtherArgs > 0 { return .noSameArgs(args: currentArgs) }
        return .noCompletedPrevious(skipped: skippedNotCompleted)
    }

    /// nil이면 같다. 어느 쪽이든 경로·Python·pytest 버전 중 하나라도 모르면 .unknown이다.
    /// plugin_version은 보지 않는다(집계 규칙은 환경의 플러그인이 정하고 지금은 한 버전뿐이다).
    static func environmentDifference(_ a: RunEnvironmentInfo?, _ b: RunEnvironmentInfo?) -> EnvironmentDifference? {
        func known(_ value: String?) -> String? { value.flatMap { $0.isEmpty ? nil : $0 } }
        guard let a = a, let b = b,
              let aPrefix = known(a.prefix), let bPrefix = known(b.prefix),
              let aPython = known(a.pythonVersion), let bPython = known(b.pythonVersion),
              let aPytest = known(a.pytestVersion), let bPytest = known(b.pytestVersion) else { return .unknown }
        var parts: [String] = []
        if aPython != bPython { parts.append("Python \(aPython) → \(bPython)") }
        if aPytest != bPytest { parts.append("pytest \(aPytest) → \(bPytest)") }
        if aPrefix != bPrefix { parts.append("가상환경 경로 바뀜") }
        return parts.isEmpty ? nil : .changed(parts.joined(separator: ", "))
    }

    private enum Side { case pass, fail, other, notRun, absent }

    private static func side(_ cell: ComparisonCell) -> Side {
        switch cell {
        case .passed: return .pass
        case .failed, .error: return .fail
        case .notRun: return .notRun
        case .absent: return .absent
        default: return .other
        }
    }

    /// 전환표는 설계 문서 3.4와 같다. 오류(error)는 실패 쪽이다.
    static func change(from: ComparisonCell, to: ComparisonCell) -> HistoryChange {
        switch (side(from), side(to)) {
        case (.absent, .absent): return .excluded
        case (.absent, _): return .newTest
        case (_, .absent): return .disappeared
        case (.pass, .pass): return .stillPassing
        case (.pass, .fail): return .newFailure
        case (.fail, .pass): return .recovered
        case (.fail, .fail): return .stillFailing
        default: return .excluded
        }
    }

    /// 키는 "nodeid#반복 번호"다. not_run에는 반복 번호가 없어 같은 nodeid가 몇 번째인지 세어 붙인다.
    /// 이 규칙은 EnvComparison.rows와 같다. 9단계 코드를 고치지 않으려고 여기에 따로 둔다.
    private static func cells(_ record: RunRecord) -> (order: [(key: String, nodeid: String, occurrence: Int)],
                                                       cells: [String: ComparisonCell]) {
        var map: [String: ComparisonCell] = [:]
        var order: [(key: String, nodeid: String, occurrence: Int)] = []
        var seen: [String: Int] = [:]
        var listed = Set<String>()
        for test in record.tests {
            let key = "\(test.nodeid)#\(test.occurrence)"
            map[key] = ComparisonCell(status: test.status)
            seen[test.nodeid] = max(seen[test.nodeid] ?? 0, test.occurrence)
            if listed.insert(key).inserted { order.append((key, test.nodeid, test.occurrence)) }
        }
        for nodeid in record.notRun {
            let occurrence = (seen[nodeid] ?? 0) + 1
            seen[nodeid] = occurrence
            let key = "\(nodeid)#\(occurrence)"
            // 같은 키로 이미 보고된 결과가 있으면 그쪽이 더 정확해 덮어쓰지 않는다.
            if map[key] == nil { map[key] = .notRun }
            if listed.insert(key).inserted { order.append((key, nodeid, occurrence)) }
        }
        return (order, map)
    }

    public static func diff(previous: RunRecord, current: RunRecord) -> HistoryDiff {
        let old = cells(previous), new = cells(current)
        var entries: [HistoryEntry] = []
        for item in new.order {
            let from = old.cells[item.key] ?? .absent
            let to = new.cells[item.key] ?? .absent
            entries.append(HistoryEntry(id: item.key,
                                        title: ResultPresentation.testTitle(nodeid: item.nodeid, occurrence: item.occurrence),
                                        previous: from, current: to, change: change(from: from, to: to)))
        }
        for item in old.order where new.cells[item.key] == nil {
            let from = old.cells[item.key] ?? .absent
            entries.append(HistoryEntry(id: item.key,
                                        title: ResultPresentation.testTitle(nodeid: item.nodeid, occurrence: item.occurrence),
                                        previous: from, current: .absent, change: .disappeared))
        }
        return HistoryDiff(entries: entries)
    }
}

// MARK: 화면 값

public struct HistoryRowModel: Equatable, Identifiable {
    public var id: String
    /// "14:05:10 끝남 · 앱 · 실패 1 · 새 실패 1 · 회복 1".
    public var text: String
}

public struct HistorySectionModel: Equatable {
    /// 기록이 없을 때만 값이 있고, 그러면 나머지는 비어 있다.
    public var emptyText: String?
    public var latestText: String?
    public var scopeText: String?
    /// 환경 바뀜만 .attention, 나머지는 .idle.
    public var scopeTone: StatusTone
    /// 이름은 오류면 " · 오류"가 붙어 있다. 최대 attentionMaxShown개.
    public var newFailures: [String]
    public var recovered: [String]
    /// 목록을 자르기 전의 건수. 제목 숫자에 쓴다.
    public var newFailureCount: Int = 0
    public var recoveredCount: Int = 0
    /// 목록이 잘렸을 때만 "N건 더 있음".
    public var newFailuresMoreText: String? = nil
    public var recoveredMoreText: String? = nil
    public var summaryText: String?
    public var notes: [String]
    public var recent: [HistoryRowModel]
}

public enum HistoryPresentation {
    /// 테스트와 화면 확인이 이 문장들을 찾는다.
    public static let emptyText = "아직 기록한 실행이 없습니다. 실행이 끝나면 여기에 남고 앱을 다시 시작해도 유지됩니다."
    /// 이력 파일을 읽지 못했거나 저장에 실패한 세션. 기록은 보이지만 재시작하면 사라진다.
    public static let notSavingEmptyText = "아직 기록한 실행이 없습니다. 이력 파일 문제로 지금은 저장하지 않아, 앱을 다시 시작하면 이번 기록은 사라집니다."
    public static let notSavingNote = "이력 파일 문제로 지금은 저장하지 않습니다. 앱을 다시 시작하면 이번 기록은 사라집니다."
    public static let firstRunText = "비교하지 않음: 이 환경의 첫 기록입니다."
    public static let argsUnknownText = "비교하지 않음: 이번 실행의 실행 조건 기록이 없습니다(이전 형식 이벤트)."
    public static let environmentUnknownText = "비교하지 않음: 환경 정보(경로·Python·pytest 버전)를 알 수 없습니다."
    public static let noChangeText = "새 실패와 회복이 없습니다."
    public static let excludedNote = "skip·xfail·xpass·미실행은 통과·실패 전환으로 세지 않습니다."
    public static let errorSuffix = " · 오류"
    public static let recentCount = 5
    static let nameLimit = 5

    public static func notCompletedText(_ statusText: String) -> String {
        "비교하지 않음: 이번 실행이 정상 완료되지 않았습니다(\(statusText)). 정상 완료된 실행만 비교합니다."
    }
    public static func noCompletedPreviousText(skipped: Int) -> String {
        "비교하지 않음: 정상 완료된 지난 실행이 없습니다(건너뛴 실행 \(skipped)건)."
    }
    public static func noSameArgsText(args: [String]) -> String {
        "비교하지 않음: 실행 조건이 같은 지난 실행이 없습니다(이번 조건: \(argsText(args))). 부분 실행은 같은 조건끼리만 비교합니다."
    }
    public static func environmentChangedText(_ difference: String) -> String {
        "비교하지 않음: 환경이 바뀌었습니다(\(difference)). 지난 결과와의 차이를 새 실패·회복으로 보지 않습니다."
    }
    public static func skippedText(notCompleted: Int, otherArgs: Int) -> String? {
        var parts: [String] = []
        if notCompleted > 0 { parts.append("정상 완료 아님 \(notCompleted)건") }
        if otherArgs > 0 { parts.append("조건 다름 \(otherArgs)건") }
        return parts.isEmpty ? nil : "건너뛴 지난 실행: " + parts.joined(separator: " · ")
    }

    static func argsText(_ args: [String]) -> String { args.isEmpty ? "인수 없음" : args.joined(separator: " ") }
    static func sourceText(_ source: RecordSource) -> String { source == .terminal ? "터미널" : "앱" }

    /// 이름 최대 nameLimit개와 " 외 k건".
    private static func nameList(_ names: [String]) -> String {
        let shown = names.prefix(nameLimit).joined(separator: ", ")
        return names.count > nameLimit ? "\(shown) 외 \(names.count - nameLimit)건" : shown
    }

    /// saving이 false면 "다시 시작해도 유지된다"는 약속 대신 사라진다고 알린다.
    public static func section(history: RunHistory, projectID: UUID, envID: String, saving: Bool = true,
                               now: Date = Date(), timeZone: TimeZone = .current) -> HistorySectionModel {
        var model = section(records: history.records(projectID: projectID, envID: envID), now: now, timeZone: timeZone)
        if !saving {
            if model.emptyText != nil { model.emptyText = notSavingEmptyText } else { model.notes.append(notSavingNote) }
        }
        return model
    }

    static func section(records: [RunRecord], now: Date, timeZone: TimeZone) -> HistorySectionModel {
        var model = HistorySectionModel(emptyText: nil, latestText: nil, scopeText: nil, scopeTone: .idle,
                                        newFailures: [], recovered: [], summaryText: nil, notes: [], recent: [])
        guard let current = records.last else {
            model.emptyText = emptyText
            return model
        }
        func time(_ r: RunRecord) -> String { EnvComparison.finishedText(r.finishedAt, now: now, timeZone: timeZone) }

        model.latestText = "마지막 기록: \(time(current)) · \(sourceText(current.source)) · \(current.statusText)"

        let baseline = HistoryComparison.baseline(for: current, earlier: Array(records.dropLast()))
        switch baseline {
        case .found(let previous, let skippedNotCompleted, let skippedOtherArgs):
            let diff = HistoryComparison.diff(previous: previous, current: current)
            model.scopeText = "비교 기준: \(time(previous)) 실행(\(sourceText(previous.source))) · 조건 \(argsText(previous.args ?? [])) · 비교한 테스트 \(diff.comparedCount)건"
            fill(&model, diff: diff, skippedNotCompleted: skippedNotCompleted, skippedOtherArgs: skippedOtherArgs)
        case .currentNotCompleted(let text): model.scopeText = notCompletedText(text)
        case .firstRun: model.scopeText = firstRunText
        case .noCompletedPrevious(let skipped): model.scopeText = noCompletedPreviousText(skipped: skipped)
        case .noSameArgs(let args): model.scopeText = noSameArgsText(args: args)
        case .argsUnknown: model.scopeText = argsUnknownText
        case .environmentChanged(let text):
            model.scopeText = environmentChangedText(text)
            model.scopeTone = .attention
        case .environmentUnknown: model.scopeText = environmentUnknownText
        }

        // 최신이 앞. 줄마다 그 기록 시점까지의 기록으로 다시 비교한다.
        for index in records.indices.reversed().prefix(recentCount) {
            let r = records[index]
            model.recent.append(HistoryRowModel(
                id: r.runID,
                text: "\(time(r)) · \(sourceText(r.source)) · \(r.statusText) · \(changeText(for: r, earlier: Array(records[..<index])))"))
        }
        return model
    }

    /// 새 실패·회복 목록, 요약 줄, 안내 줄을 채운다.
    private static func fill(_ model: inout HistorySectionModel, diff: HistoryDiff,
                             skippedNotCompleted: Int, skippedOtherArgs: Int) {
        func names(_ change: HistoryChange, errorOn: (HistoryEntry) -> ComparisonCell) -> [String] {
            diff.entries(change).map { $0.title + (errorOn($0) == .error ? errorSuffix : "") }
        }
        let failures = names(.newFailure) { $0.current }
        let recoveries = names(.recovered) { $0.previous }
        let max = ResultPresentation.attentionMaxShown
        model.newFailureCount = failures.count
        model.recoveredCount = recoveries.count
        model.newFailures = Array(failures.prefix(max))
        model.recovered = Array(recoveries.prefix(max))
        if failures.count > max { model.newFailuresMoreText = "\(failures.count - max)건 더 있음" }
        if recoveries.count > max { model.recoveredMoreText = "\(recoveries.count - max)건 더 있음" }

        var summary = "계속 실패 \(diff.count(.stillFailing)) · 계속 통과 \(diff.count(.stillPassing))"
        for (change, label) in [(HistoryChange.newTest, "새 테스트"), (.disappeared, "사라진 테스트"), (.excluded, "비교 제외")] {
            let n = diff.count(change)
            if n > 0 { summary += " · \(label) \(n)" }
        }
        model.summaryText = summary

        if let skipped = skippedText(notCompleted: skippedNotCompleted, otherArgs: skippedOtherArgs) {
            model.notes.append(skipped)
        }
        if failures.isEmpty && recoveries.isEmpty { model.notes.append(noChangeText) }
        let gone = diff.entries(.disappeared)
        if !gone.isEmpty {
            model.notes.append("사라진 테스트 \(gone.count)건은 이번 실행에 없어 회복으로 세지 않습니다(이름 변경·삭제 등): \(nameList(gone.map(\.title)))")
        }
        let excluded = diff.entries(.excluded)
        if !excluded.isEmpty {
            // 같은 상태끼리(skip → skip)는 바뀐 것이 아니라 뺀다.
            let moved = excluded.filter { $0.previous.label != $0.current.label }
                .map { "\($0.title)(\($0.previous.label) → \($0.current.label))" }
            model.notes.append(excludedNote + (moved.isEmpty ? "" : " 상태가 바뀐 것: \(nameList(moved))"))
        }
        let newFailing = diff.entries(.newTest).filter { $0.current == .failed || $0.current == .error }
        if !newFailing.isEmpty {
            model.notes.append("새 테스트 중 실패 \(newFailing.count)건(지난 실행에 없던 테스트라 새 실패로 세지 않습니다): \(nameList(newFailing.map(\.title)))")
        }
    }

    /// 최근 기록 줄 끝. 첫 기록, 비교 안 함, 변화 없음, 새 실패·회복 건수 중 하나다.
    private static func changeText(for record: RunRecord, earlier: [RunRecord]) -> String {
        switch HistoryComparison.baseline(for: record, earlier: earlier) {
        case .firstRun: return "첫 기록"
        case .found(let previous, _, _):
            let diff = HistoryComparison.diff(previous: previous, current: record)
            let f = diff.count(.newFailure), r = diff.count(.recovered)
            return f == 0 && r == 0 ? "변화 없음" : "새 실패 \(f) · 회복 \(r)"
        default: return "비교 안 함"
        }
    }
}

/// 진행 갱신마다 팝오버를 다시 만들 때 이력 절을 처음부터 다시 비교하지 않으려고 둔다(메인 스레드).
/// 결과가 바뀌는 조건은 그 환경의 기록 목록, 저장 여부, 날짜다. 시각 문구는 오늘이면 시:분:초, 아니면 날짜라 날짜만 보면 된다.
public final class HistorySectionCache {
    private struct Key: Equatable {
        var projectID: UUID; var envID: String; var runIDs: [String]; var saving: Bool; var day: DateComponents; var timeZone: TimeZone
    }
    private var key: Key?
    private var value: HistorySectionModel?
    public private(set) var computeCount = 0

    public init() {}

    public func section(history: RunHistory, projectID: UUID, envID: String, saving: Bool = true,
                        now: Date = Date(), timeZone: TimeZone = .current) -> HistorySectionModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let records = history.records(projectID: projectID, envID: envID)
        // 보존 정리로 오래된 기록이 빠져도 목록이 달라지므로 run_id 전체를 키에 넣는다(환경당 최대 20개).
        let next = Key(projectID: projectID, envID: envID, runIDs: records.map(\.runID), saving: saving,
                       day: calendar.dateComponents([.year, .month, .day], from: now), timeZone: timeZone)
        if next == key, let value { return value }
        computeCount += 1
        let model = HistoryPresentation.section(history: history, projectID: projectID, envID: envID,
                                                saving: saving, now: now, timeZone: timeZone)
        key = next; value = model
        return model
    }
}
