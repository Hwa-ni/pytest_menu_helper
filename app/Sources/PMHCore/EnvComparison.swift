// "환경 비교" 절의 값을 만드는 순수 코드. 열은 환경, 행은 테스트, 칸은 그 환경에서의 결과다.
// 없음·미실행·미완료·수집 오류는 통과로 세지 않는다. 칸 값을 그대로 비교해 통과와 없음도 "다름"이다.
// 같은 시점의 환경 간 비교일 뿐이다. 결과가 환경 id로만 저장되어 다른 환경 결과가 회복으로 보일 경로가 없다.
// 판정은 집계기 값을 그대로 옮기고 여기서는 맞대어 보여 주기만 한다.

import Foundation

public enum ComparisonCell: Equatable {
    case passed, failed, error, skipped, xfailed, xpassed
    /// 일부 단계만 보고됨.
    case incomplete
    /// 수집됐지만 시작도 못 함.
    case notRun
    /// 그 환경의 테스트 목록에 아예 없음.
    case absent
    /// 그 테스트의 파일이 수집 오류(import 실패 등)로 빠짐.
    case collectionError
    /// 집계기가 새로 만든 모르는 status. 그대로 보여 주고 통과로 세지 않는다.
    case other(String)

    /// 모르는 값은 other로 남긴다(통과로 오인하지 않게).
    public init(status: String) {
        switch status {
        case "passed": self = .passed
        case "failed": self = .failed
        case "error": self = .error
        case "skipped": self = .skipped
        case "xfailed": self = .xfailed
        case "xpassed": self = .xpassed
        case "incomplete": self = .incomplete
        default: self = .other(status)
        }
    }

    /// 팝오버 세부 건수와 같은 말을 쓴다.
    public var label: String {
        switch self {
        case .passed: return "통과"
        case .failed: return "실패"
        case .error: return "오류"
        case .skipped: return "skip"
        case .xfailed: return "xfail"
        case .xpassed: return "xpass"
        case .incomplete: return "미완료"
        case .notRun: return "미실행"
        case .absent: return "없음"
        case .collectionError: return "수집 오류"
        case .other(let s): return s
        }
    }

    /// 실패·오류·수집 오류는 빨강, 시작 못 함·없음은 중립, 나머지는 주의.
    public var tone: StatusTone {
        switch self {
        case .passed: return .passed
        case .failed, .error, .collectionError: return .failed
        case .skipped, .xfailed, .xpassed, .incomplete, .other: return .attention
        case .notRun, .absent: return .idle
        }
    }
}

public struct ComparisonColumn: Equatable, Identifiable {
    public var id: String
    public var name: String
    /// 검사 전이면 "검사 중", 버전을 읽지 못했으면 "Python -".
    public var pythonText: String
    /// "앱" 또는 "터미널".
    public var sourceText: String
    /// 끝난 시각을 모르면 "끝난 시각 모름".
    public var finishedText: String
    /// 화면이 열 머리를 강조할 때 쓴다.
    public var isSelected: Bool
}

/// 테스트 하나 또는 수집 오류 하나.
public struct ComparisonRow: Equatable, Identifiable {
    /// 테스트는 "nodeid#반복 번호", 수집 오류만 있는 행은 "collect:nodeid".
    public var id: String
    /// 반복 실행이면 "(2번째)", 수집 오류 행이면 "(수집)"을 덧붙인다.
    public var title: String
    /// 열 순서와 같다.
    public var cells: [ComparisonCell]

    /// 없음·미실행과 통과도 다른 값이다.
    public var differs: Bool { Set(cells.map(\.label)).count > 1 }
}

public struct EnvComparisonModel: Equatable {
    /// 테스트별 결과가 있는 환경(등록 순서). 2개 미만이면 표를 그리지 않고 notes만 보인다.
    public var columns: [ComparisonColumn]
    /// 처음 보인 순서(열 순서, 그 안에서 집계기 순서)를 지킨다.
    public var differingRows: [ComparisonRow]
    /// 화면은 기본으로 "모두 같음 N건" 한 줄로 접는다.
    public var sameRows: [ComparisonRow]
    /// "함께 실행" 또는 "따로 실행 · 시작 차이 12분". 열이 2개 미만이면 nil.
    public var relationText: String?
    /// 실행 인수가 서로 다를 때 표 맨 위에 보일 경고.
    public var warning: String?
    /// 비교에서 뺀 환경, 실행 조건을 모르는 환경 등.
    public var notes: [String]

    public var sameSummary: String? { sameRows.isEmpty ? nil : "모두 같음 \(sameRows.count)건" }
}

public enum EnvComparison {
    /// 테스트와 화면 확인이 이 문장을 찾는다.
    public static let argsDifferWarning = "실행 조건이 달라 일부 테스트가 빠졌을 수 있습니다"
    public static let togetherText = "함께 실행"
    public static let needTwoNote = "테스트별 결과가 있는 환경이 2개 이상이어야 비교합니다."

    /// 프로젝트에 결과(종류 무관)가 있는 환경이 2개 미만이면 nil(절을 보이지 않는다).
    /// 결과는 있지만 테스트별 결과가 있는 환경이 2개 미만이면 표 없이 안내만 담는다.
    public static func build(project: Project, checks: [String: EnvCheck], snapshot: RunSnapshot,
                             selectedEnvID: String?, now: Date = Date(),
                             timeZone: TimeZone = .current) -> EnvComparisonModel? {
        let withResult = project.environments.filter { snapshot.results[$0.id] != nil }
        guard withResult.count >= 2 else { return nil }

        // 열은 집계기 결과가 있는 환경만. 미완료·실행 오류는 테스트별 결과가 없어, 모든 칸을 "없음"으로 넣으면
        // 모든 테스트가 "다름"이 되어 진짜 차이가 묻힌다.
        var columns: [ComparisonColumn] = []
        var summaries: [RunSummary] = []
        var excluded: [String] = []
        for env in withResult {
            guard case .finished(let summary)? = snapshot.results[env.id] else {
                let text = snapshot.results[env.id].map { ResultPresentation.outcomeStatus($0).text } ?? "-"
                excluded.append("\(env.name)(\(text))")
                continue
            }
            columns.append(column(env: env, check: checks[env.id], snapshot: snapshot,
                                  selected: env.id == selectedEnvID, now: now, timeZone: timeZone))
            summaries.append(summary)
        }
        var notes: [String] = []
        if !excluded.isEmpty {
            notes.append("테스트별 결과가 없어 비교에서 뺐습니다: \(excluded.joined(separator: ", "))")
        }
        guard columns.count >= 2 else {
            notes.append(needTwoNote)
            return EnvComparisonModel(columns: columns, differingRows: [], sameRows: [], relationText: nil,
                                      warning: nil, notes: notes)
        }

        let rows = self.rows(summaries)
        let ids = columns.map(\.id)
        let argsCheck = argsDifference(summaries.map(\.args), names: columns.map(\.name))
        if let unknown = argsCheck.unknownNote { notes.append(unknown) }
        return EnvComparisonModel(columns: columns,
                                  differingRows: rows.filter(\.differs),
                                  sameRows: rows.filter { !$0.differs },
                                  relationText: relation(envIDs: ids, snapshot: snapshot),
                                  warning: argsCheck.differ ? argsDifferWarning : nil,
                                  notes: notes)
    }

    static func column(env: PMHEnvironment, check: EnvCheck?, snapshot: RunSnapshot, selected: Bool,
                       now: Date, timeZone: TimeZone) -> ComparisonColumn {
        let python = check.map { c in c.pythonVersionText.map { "Python \($0)" } ?? "Python -" } ?? "검사 중"
        let source = snapshot.sources[env.id] == .terminal ? "터미널" : "앱"
        let finished = snapshot.finishedAt[env.id].map { finishedText($0, now: now, timeZone: timeZone) } ?? "끝난 시각 모름"
        return ComparisonColumn(id: env.id, name: env.name, pythonText: python, sourceText: source,
                                finishedText: finished, isSelected: selected)
    }

    /// 오늘이 아니면 날짜를 붙인다. 어제 결과와 오늘 결과가 같은 시각 모양이면 같은 시점 결과로 오해한다.
    static func finishedText(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.timeZone = timeZone
        formatter.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm:ss" : "M월 d일 HH:mm"
        return formatter.string(from: date) + " 끝남"
    }

    /// 처음 보인 순서의 행 전체(다름·같음을 나누기 전). 수집 오류만 있는 행은 맨 뒤.
    static func rows(_ summaries: [RunSummary]) -> [ComparisonRow] {
        // key는 "nodeid#반복 번호"라 같은 nodeid를 두 번 수집한 실행도 반복끼리 맞대어 본다.
        var cellMaps: [[String: ComparisonCell]] = []
        var keyInfo: [String: (nodeid: String, occurrence: Int)] = [:]
        var order: [String] = []
        func remember(_ key: String, _ nodeid: String, _ occurrence: Int) {
            if keyInfo[key] == nil { keyInfo[key] = (nodeid, occurrence); order.append(key) }
        }
        for summary in summaries {
            var map: [String: ComparisonCell] = [:]
            // not_run에는 반복 번호가 없어 같은 nodeid의 몇 번째인지 여기서 센다.
            var seen: [String: Int] = [:]
            for test in summary.tests {
                let key = "\(test.nodeid)#\(test.occurrence)"
                map[key] = ComparisonCell(status: test.status)
                seen[test.nodeid] = max(seen[test.nodeid] ?? 0, test.occurrence)
                remember(key, test.nodeid, test.occurrence)
            }
            for nodeid in summary.notRun {
                // 집계기는 tests와 not_run이 겹치지 않게 준다. 그래도 겹치면 실제로 보고된 결과가 더 정확하므로 덮어쓰지 않는다.
                let occurrence = (seen[nodeid] ?? 0) + 1
                seen[nodeid] = occurrence
                let key = "\(nodeid)#\(occurrence)"
                if map[key] == nil { map[key] = .notRun }
                remember(key, nodeid, occurrence)
            }
            cellMaps.append(map)
        }
        let errorSets: [[String]] = summaries.map { $0.collectionErrors.compactMap(\.nodeid) }

        var result: [ComparisonRow] = order.map { key in
            let info = keyInfo[key]!
            let cells = cellMaps.indices.map { i -> ComparisonCell in
                if let cell = cellMaps[i][key] { return cell }
                // 수집 오류와 없음을 나눈다. 수집 오류는 고쳐야 할 실패이고, 없음은 실행 조건 차이일 수 있다.
                return errorSets[i].contains { covers(error: $0, nodeid: info.nodeid) } ? .collectionError : .absent
            }
            let title = info.occurrence > 1 ? "\(info.nodeid) (\(info.occurrence)번째)" : info.nodeid
            return ComparisonRow(id: key, title: title, cells: cells)
        }
                // 어느 환경의 테스트로도 이어지지 않는 수집 오류는 따로 행을 만든다. 빠뜨리면 모든 환경에서
                // 파일이 빠진 경우 비교 표에서 흔적이 사라진다.
        var errorOrder: [String] = []
        for errors in errorSets { for e in errors where !errorOrder.contains(e) { errorOrder.append(e) } }
        for error in errorOrder where !order.contains(where: { covers(error: error, nodeid: keyInfo[$0]!.nodeid) }) {
            let cells = errorSets.map { $0.contains(error) ? ComparisonCell.collectionError : .absent }
            result.append(ComparisonRow(id: "collect:\(error)", title: "\(error) (수집)", cells: cells))
        }
        return result
    }

    /// 수집 오류 nodeid는 파일, 폴더, 루트("")다. 테스트 nodeid의 파일 부분과 같거나 그 폴더 아래면 덮는다.
    /// 끝에 "/"를 붙여 비교해 "tests"가 "tests_other/test_b.py"에 맞지 않게 한다.
    static func covers(error: String, nodeid: String) -> Bool {
        if error.isEmpty || error == "." { return true }
        let file = nodeid.components(separatedBy: "::").first ?? nodeid
        if file == error || nodeid == error { return true }
        let folder = error.hasSuffix("/") ? error : error + "/"
        return file.hasPrefix(folder)
    }

    /// 모르는 값(nil)을 "인수 없음"([])으로 보지 않는다. 그러면 -k로 돌린 옛 실행을 같은 조건이라고 잘못 말한다.
    /// 그렇다고 경고를 띄우면 조건이 같아도 늘 떠서 따로 안내만 한다.
    static func argsDifference(_ args: [[String]?], names: [String]) -> (differ: Bool, unknownNote: String?) {
        let known = args.compactMap { $0 }
        let differ = Set(known).count > 1
        let unknown = zip(args, names).filter { $0.0 == nil }.map(\.1)
        let note = unknown.isEmpty ? nil
            : "실행 조건을 알 수 없는 결과가 있어 같은 조건인지 확인하지 못했습니다: \(unknown.joined(separator: ", "))"
        return (differ, note)
    }

    /// 시작 시각은 끝난 시각에서 소요 시간을 빼서 구한다. 따로 돌린 결과는 그 사이 코드가 바뀌었을 수 있어 차이를 보여 준다.
    /// "같은 코드"를 보장하는 것은 함께 실행한 묶음뿐이다.
    static func relation(envIDs: [String], snapshot: RunSnapshot) -> String {
        let batches = envIDs.map { snapshot.batchIDs[$0] }
        if let first = batches.first, let id = first, batches.allSatisfy({ $0 == id }) { return togetherText }
        let starts = envIDs.compactMap { env in
            snapshot.finishedAt[env].map { $0.addingTimeInterval(-(snapshot.elapsed[env] ?? 0)) }
        }
        guard starts.count >= 2, let lo = starts.min(), let hi = starts.max() else { return "따로 실행 · 시작 시각 모름" }
        return "따로 실행 · 시작 차이 \(gapText(hi.timeIntervalSince(lo)))"
    }

    static func gapText(_ seconds: TimeInterval) -> String {
        let whole = Int(max(seconds, 0))
        if whole < 60 { return "1분 미만" }
        if whole < 3600 { return "\(whole / 60)분" }
        return "\(whole / 3600)시간 \((whole % 3600) / 60)분"
    }
}
