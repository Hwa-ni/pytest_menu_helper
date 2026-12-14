// 12단계 프로젝트 맵: 스캔한 정의(정적)에 한 실행의 테스트 결과(관측)를 맞추고, 맵 창이 그릴 값을 만드는 순수 코드.
// 맵은 "정의가 어느 파일·클래스 안에 있는가"와 "어느 테스트가 어떤 순서로 실행됐나"만 보인다. 함수 호출 관계는 알 수 없다.
// 정적 값(ProjectScan)과 관측 값(RunSummary)은 MapMatch로만 잇고, 서로의 필드에 써 넣지 않는다(설계 3.6).
// 판정은 집계기 값을 그대로 옮긴다(ComparisonCell).

import Foundation

public struct PhaseStep: Equatable {
    public var phase: String
    public var outcome: String?

    public init(phase: String, outcome: String?) { self.phase = phase; self.outcome = outcome }
}

public struct ObservedCase: Equatable, Identifiable {
    /// "nodeid#occurrence". 환경 비교·이력과 같은 키다.
    public var id: String
    public var nodeid: String
    public var occurrence: Int
    /// 미실행은 .notRun.
    public var cell: ComparisonCell
    /// 실행 순서(1부터). 미실행은 nil.
    public var order: Int?
    /// setup, call, teardown 중 보고된 것만, 그 순서.
    public var phases: [PhaseStep]
    public var duration: Double?
}

public enum MatchMethod: Equatable { case location, name }

public enum UnmatchedReason: Equatable {
    case noLocation, outsideRoot, excludedDir(String), fileNotScanned, fileNotRead(ScanFileStatus), definitionNotFound
}

public struct UnmatchedCase: Equatable {
    public var observed: ObservedCase
    public var reason: UnmatchedReason
}

public struct MapMatch: Equatable {
    /// 노드 id → 실행 순서, 미실행은 뒤.
    public var nodeCases: [String: [ObservedCase]] = [:]
    /// 사례 id → 맞춘 방법.
    public var methods: [String: MatchMethod] = [:]
    /// 사례 id → 노드 id.
    public var caseNode: [String: String] = [:]
    /// 실행 순서, 미실행은 뒤.
    public var unmatched: [UnmatchedCase] = []
    /// 상대 경로 → 메시지.
    public var fileCollectionErrors: [String: [String]] = [:]
    /// 스캔한 파일에 붙이지 못한 수집 오류(경로 또는 nodeid · 메시지).
    public var looseCollectionErrors: [String] = []
    /// 실행한 것만, 실행 순서. 맞추지 못한 테스트도 들어 있다(실행된 것은 사실이다).
    public var runOrder: [ObservedCase] = []
    /// 사례 id → nodeid의 파일을 스캔 루트 기준으로 바꾼 상대 경로. 루트 밖이면 키가 없다.
    /// 다른 파일이 import한 클래스가 다시 수집되면 이 값이 맞춘 노드의 파일과 다르다.
    public var caseFiles: [String: String] = [:]
}

public enum MapMatching {
    public static func match(scan: ProjectScan, summary: RunSummary) -> MapMatch {
        let root = trimmedRoot(normalize(scan.root))
        let filesByPath = Dictionary(scan.files.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        var nodesByID: [String: ScanNode] = [:]
        for file in scan.files { for node in file.nodes where nodesByID[node.id] == nil { nodesByID[node.id] = node } }
        let nameRoot = trimmedRoot(normalize(summary.projectRoot ?? scan.root))

        func byName(_ nodeid: String) -> String? {
            let parts = nodeidParts(nodeid)
            guard !parts.names.isEmpty,
                  let rel = relativePath(normalize(nameRoot + "/" + parts.file), root: root) else { return nil }
            let id = ([rel] + parts.names).joined(separator: "::")
            guard let node = nodesByID[id], node.kind != .classDef else { return nil }
            return node.id
        }

        func locate(_ nodeid: String, location: SourceLocation?) -> (node: String?, method: MatchMethod?, reason: UnmatchedReason?) {
            guard let path = location?.path, !path.isEmpty else {
                if let n = byName(nodeid) { return (n, .name, nil) }
                return (nil, nil, .noLocation)
            }
            guard let rel = relativePath(normalize(path), root: root) else {
                if let n = byName(nodeid) { return (n, .name, nil) }
                return (nil, nil, .outsideRoot)
            }
            if let dir = scan.excludedDirs.first(where: { rel == $0.path || rel.hasPrefix($0.path + "/") }) {
                return (nil, nil, .excludedDir(dir.path))
            }
            guard let file = filesByPath[rel] else {
                if let n = byName(nodeid) { return (n, .name, nil) }
                return (nil, nil, .fileNotScanned)
            }
            if file.status != .ok { return (nil, nil, .fileNotRead(file.status)) }
            if let line = location?.line,
               let node = file.nodes.first(where: { $0.kind != .classDef && ($0.line == line || $0.startLine == line) }) {
                return (node.id, .location, nil)
            }
            // 스캔 뒤 줄만 밀렸으면 이름으로는 맞는다.
            if let n = byName(nodeid) { return (n, .name, nil) }
            return (nil, nil, .definitionNotFound)
        }

        var result = MapMatch()
        func place(_ observed: ObservedCase, location: SourceLocation?) {
            let file = nodeidParts(observed.nodeid).file
            if let rel = relativePath(normalize(nameRoot + "/" + file), root: root) { result.caseFiles[observed.id] = rel }
            let r = locate(observed.nodeid, location: location)
            if let node = r.node, let method = r.method {
                result.nodeCases[node, default: []].append(observed)
                result.methods[observed.id] = method
                result.caseNode[observed.id] = node
            } else {
                result.unmatched.append(UnmatchedCase(observed: observed, reason: r.reason ?? .definitionNotFound))
            }
        }

        var seen: [String: Int] = [:]
        for (i, test) in summary.tests.enumerated() {
            let observed = ObservedCase(
                id: "\(test.nodeid)#\(test.occurrence)", nodeid: test.nodeid, occurrence: test.occurrence,
                cell: ComparisonCell(status: test.status), order: i + 1,
                phases: TestResult.phaseOrder.compactMap { name in test.phases[name].map { PhaseStep(phase: name, outcome: $0.outcome) } },
                duration: test.duration)
            seen[test.nodeid] = max(seen[test.nodeid] ?? 0, test.occurrence)
            result.runOrder.append(observed)
            place(observed, location: test.location)
        }
        // not_run에는 반복 번호가 없어 EnvComparison.rows와 같은 방법으로 센다. 위치도 없어 이름으로만 맞는다.
        for nodeid in summary.notRun {
            let occurrence = (seen[nodeid] ?? 0) + 1
            seen[nodeid] = occurrence
            let observed = ObservedCase(id: "\(nodeid)#\(occurrence)", nodeid: nodeid, occurrence: occurrence,
                                        cell: .notRun, order: nil, phases: [], duration: nil)
            place(observed, location: nil)
        }

        for error in summary.collectionErrors {
            let message = error.failure?.message ?? "수집 오류"
            var rel: String?
            if let path = error.failure?.path, !path.isEmpty { rel = relativePath(normalize(path), root: root) }
            if rel == nil || filesByPath[rel!] == nil, let nodeid = error.nodeid, !nodeid.isEmpty {
                let file = nodeidParts(nodeid).file
                rel = relativePath(normalize(nameRoot + "/" + file), root: root)
            }
            if let rel = rel, filesByPath[rel] != nil {
                result.fileCollectionErrors[rel, default: []].append(message)
            } else {
                let where_ = error.nodeid ?? error.failure?.path ?? "-"
                result.looseCollectionErrors.append("\(where_) · \(message)")
            }
        }
        return result
    }

    /// 점 구간만 정리한다. 심볼릭 링크를 풀지 않는다. standardizingPath는 /private/tmp를 /tmp로 바꿔 실제 경로 비교를 깬다.
    static func normalize(_ path: String) -> String {
        let absolute = path.hasPrefix("/")
        var out: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." {
                if let last = out.last, last != ".." { out.removeLast() } else if !absolute { out.append(part) }
                continue
            }
            out.append(part)
        }
        let joined = out.joined(separator: "/")
        return absolute ? "/" + joined : joined
    }

    /// root 아래가 아니면 nil. root 자체도 파일이 아니므로 nil.
    static func relativePath(_ absolute: String, root: String) -> String? {
        let r = trimmedRoot(root)
        let prefix = r == "/" ? "/" : r + "/"
        guard absolute.hasPrefix(prefix), absolute.count > prefix.count else { return nil }
        return String(absolute.dropFirst(prefix.count))
    }

    /// parametrize id("[...]")를 떼고 "::"로 나눈다. id 안에 "::"가 있어도 대괄호 앞에서 자르므로 섞이지 않는다.
    static func nodeidParts(_ nodeid: String) -> (file: String, names: [String]) {
        let base = nodeid.split(separator: "[", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? nodeid
        let parts = base.components(separatedBy: "::")
        return (parts.first ?? "", Array(parts.dropFirst()))
    }

    private static func trimmedRoot(_ root: String) -> String {
        root.count > 1 && root.hasSuffix("/") ? String(root.dropLast()) : root
    }
}

// MARK: 화면 값

public struct ObservedChip: Equatable, Identifiable {
    public var id: String
    /// "#5 실패 [BROKEN-0]", "미실행 [x]".
    public var text: String
    public var tone: StatusTone
    /// 단계 순서 · 시간 · 맞춘 방법.
    public var help: String
}

public enum MapRowKind: Equatable { case file, classDef, function, method }

public struct MapNodeRow: Equatable, Identifiable {
    /// 파일 행은 상대 경로, 정의 행은 노드 id. 노드 id에는 "::"가 있어 둘이 겹치지 않는다.
    public var id: String
    public var fileID: String
    public var depth: Int
    public var kind: MapRowKind
    // 정적(스캔)
    public var title: String
    public var lineText: String?
    public var staticTags: [String]
    /// 파일 행만. 읽기 실패(판정이 아니다).
    public var fileProblem: String?
    // 관측(실행)
    public var observed: [ObservedChip]
    /// 예: "테스트로 보이지만 이 실행에서 수집되지 않음".
    public var observedNote: String?
}

public struct ReplayAvailability: Equatable {
    public var enabled: Bool
    public var help: String
}

public struct MapInput: Equatable {
    public var projectName: String
    public var projectPath: String
    public var folderMissing: Bool
    public var scanState: MapScanState
    /// nil이면 [스캔]을 누를 수 있다. MapPresentation.scanBlockedReason으로 만든다.
    public var scanBlockedReason: String?
    public var envID: String?
    public var envName: String?
    public var outcome: RunOutcome?
    public var runID: String?
    public var source: RunSource?
    public var finishedAt: Date?
    public var liveRunning: Bool
    public var characterVisible: Bool

    public init(projectName: String, projectPath: String, folderMissing: Bool = false, scanState: MapScanState,
                scanBlockedReason: String? = nil, envID: String?, envName: String?, outcome: RunOutcome?,
                runID: String?, source: RunSource?, finishedAt: Date?, liveRunning: Bool = false,
                characterVisible: Bool = true) {
        self.projectName = projectName; self.projectPath = projectPath; self.folderMissing = folderMissing
        self.scanState = scanState; self.scanBlockedReason = scanBlockedReason; self.envID = envID
        self.envName = envName; self.outcome = outcome; self.runID = runID; self.source = source
        self.finishedAt = finishedAt; self.liveRunning = liveRunning; self.characterVisible = characterVisible
    }
}

public struct ProjectMapModel: Equatable {
    public var title: String
    public var bannerText: String
    public var legendText: String
    public var scanText: String
    public var scanTone: StatusTone
    public var canScan: Bool
    public var scanButtonTitle: String
    /// 지금 [스캔]을 누를 수 없는 이유.
    public var scanBlockedText: String?
    public var resultText: String?
    public var resultEmptyText: String?
    public var rows: [MapNodeRow]
    public var partialFailureTitle: String?
    public var partialFailures: [String]
    public var unreadFiles: [String]
    public var truncatedText: String?
    public var excludedText: String?
    /// 관측을 겹쳤을 때만 값이 있다("맵에 없는 테스트 0"도 보인다).
    public var unmatchedTitle: String?
    public var unmatched: [String]
    public var notes: [String]
    public var replay: ReplayAvailability
    /// 테스트 파일, 관측·문제가 있는 파일, 최대 50개.
    public var defaultExpandedFiles: Set<String>
    /// 재생 계획을 만들 때 다시 맞추지 않으려고 둔다.
    public var match: MapMatch?
    /// 이 모델을 만든 결과의 run_id. 재생을 시작할 때 지금 결과와 같은지 본다(MapSessionRules.modelIsCurrent).
    public var runID: String?
}

public enum MapPresentation {
    public static let titlePrefix = "프로젝트 맵"
    public static let bannerText = "이 맵은 파일·정의를 스캔한 결과(정적)와 한 실행에서 관측한 테스트 결과를 겹쳐 보입니다. 들여쓰기는 정의가 들어 있는 위치일 뿐이고, 실제 함수 호출 경로가 아닙니다."
    public static let legendText = "회색 = 코드를 실행하지 않고 읽은 정의 · 색 = 이 실행에서 관측한 결과"
    public static let staticColumnTitle = "정적 정의(스캔)"
    public static let observedColumnTitle = "관측한 실행"
    public static let notScannedText = "아직 스캔하지 않았습니다. [스캔]을 누르면 파일을 읽기만 하고 실행하지 않습니다."
    public static let noResultText = "이 환경은 이번 앱 실행 중 끝난 결과가 없습니다. 팝오버에서 ▶로 실행하면 결과가 겹쳐 보입니다."
    public static let noEnvironmentText = "이 프로젝트에 등록한 환경이 없습니다. 팝오버에서 환경을 추가하면 스캔하고 결과를 겹칠 수 있습니다."
    public static let notCollectedText = "테스트로 보이지만 이 실행에서 수집되지 않음"
    public static let replayHelp = "고른 실행의 테스트를 실행된 순서대로 캐릭터가 하나씩 보여 줍니다(호출 경로 아님)."
    public static let replayBlockedRunning = "실행 중에는 재생할 수 없습니다."
    public static let replayBlockedNoTests = "재생할 테스트 결과가 없습니다."
    public static let replayBlockedNotScanned = "먼저 스캔하세요."
    public static let characterHiddenSuffix = " 캐릭터가 숨겨져 있어 맵에서만 재생 위치가 보입니다."
    public static let unmatchedSuffix = " · 맵에 없는 테스트"
    public static let openButtonHelp = "파일·테스트 맵 창을 엽니다. 실제 함수 호출 경로가 아닙니다."
    static let maxExpandedFiles = 50
    static let maxExcludedShown = 10

    public static func scanningText(_ envName: String) -> String { "스캔 중… (\(envName))" }

    /// pmh-run [맵 스캔] 줄도 이 함수를 쓴다.
    public static func scanCountsText(_ scan: ProjectScan) -> String {
        var text = "파일 \(scan.files.count) · 정의 \(scan.nodeCount) · 제외 폴더 \(scan.excludedDirCount)"
        let failed = scan.failedFiles.count
        if failed > 0 { text += " · 부분 실패 \(failed)" }
        return text
    }

    public static func partialFailureTitle(_ n: Int) -> String {
        "부분 스캔 실패 \(n): 아래 파일은 정의를 읽지 못해 맵에서 빠졌습니다."
    }

    public static func noPerTestResultText(_ status: String) -> String {
        "마지막 결과(\(status))에는 테스트별 결과가 없어 관측 정보를 겹치지 않습니다."
    }

    public static func unmatchedTitle(_ n: Int) -> String { "맵에 없는 테스트 \(n)" }

    /// 스캔 버튼을 막는 이유. 앞의 것이 먼저다(폴더가 없으면 환경이 멀쩡해도 스캔할 수 없다).
    public static func scanBlockedReason(folderMissing: Bool, scriptAvailable: Bool, hasEnvironment: Bool,
                                         check: EnvCheck?) -> String? {
        if folderMissing { return ProjectFolderCheck.missingMessage }
        if !scriptAvailable { return ProjectScanner.scriptMissingText }
        if !hasEnvironment { return noEnvironmentText }
        return ProjectScanner.unavailableReason(check: check)
    }

    public static func build(_ input: MapInput, now: Date = Date(), timeZone: TimeZone = .current) -> ProjectMapModel {
        var model = ProjectMapModel(
            title: "\(titlePrefix) · \(input.projectName)", bannerText: bannerText, legendText: legendText,
            scanText: notScannedText, scanTone: .idle, canScan: false, scanButtonTitle: "스캔",
            scanBlockedText: nil, resultText: nil, resultEmptyText: nil, rows: [], partialFailureTitle: nil,
            partialFailures: [], unreadFiles: [], truncatedText: nil, excludedText: nil, unmatchedTitle: nil,
            unmatched: [], notes: [], replay: ReplayAvailability(enabled: false, help: replayBlockedNotScanned),
            defaultExpandedFiles: [], match: nil, runID: input.runID)

        let blocked = input.folderMissing ? ProjectFolderCheck.missingMessage : input.scanBlockedReason
        var scan: ProjectScan?
        switch input.scanState {
        case .notScanned:
            model.scanText = notScannedText
        case .scanning(let envName):
            model.scanText = scanningText(envName)
            model.scanTone = .running
        case .scanned(let s, let at, _):
            scan = s
            model.scanText = "스캔: \(clockText(at, now: now, timeZone: timeZone)) · Python \(s.pythonVersion) · \(scanCountsText(s))"
            model.scanTone = s.failedFiles.isEmpty && s.truncated == nil ? .idle : .attention
            model.scanButtonTitle = "다시 스캔"
        case .failed(let message, _):
            model.scanText = message
            model.scanTone = .failed
            model.scanButtonTitle = "다시 스캔"
        }
        if case .scanning = input.scanState {
            model.canScan = false
        } else {
            model.canScan = blocked == nil
            model.scanBlockedText = blocked
        }

        // 관측
        var summary: RunSummary?
        if input.envID == nil {
            model.resultEmptyText = noEnvironmentText
        } else if let outcome = input.outcome {
            let status = ResultPresentation.resultStatusText(outcome, source: nil)
            if case .finished(let s) = outcome {
                summary = s
                let env = input.envName ?? "-"
                let finished = input.finishedAt.map { EnvComparison.finishedText($0, now: now, timeZone: timeZone) } ?? "끝난 시각 모름"
                let source = input.source == .terminal ? "터미널" : "앱"
                var text = "\(env) · \(finished) · \(source) · \(status) · 실행 순서 \(s.tests.count)건"
                if !s.notRun.isEmpty { text += " · 미실행 \(s.notRun.count)" }
                model.resultText = text
            } else {
                model.resultEmptyText = noPerTestResultText(status)
            }
        } else {
            model.resultEmptyText = noResultText
        }

        if let scan = scan {
            let match = summary.map { MapMatching.match(scan: scan, summary: $0) }
            model.match = match
            model.rows = rows(scan: scan, match: match, args: summary?.args)
            fillScanNotes(&model, scan: scan)
            model.defaultExpandedFiles = defaultExpanded(scan: scan, match: match)
            if let match = match {
                model.unmatchedTitle = unmatchedTitle(match.unmatched.count)
                model.unmatched = match.unmatched.map { "\($0.observed.nodeid) · \(reasonText($0.reason))" }
                model.notes += match.looseCollectionErrors.map { "수집 오류(맵의 파일에 붙이지 못함): \($0)" }
            }
        }

        model.replay = replayAvailability(input: input, scanned: scan != nil, summary: summary)
        return model
    }

    static func replayAvailability(input: MapInput, scanned: Bool, summary: RunSummary?) -> ReplayAvailability {
        if input.liveRunning { return ReplayAvailability(enabled: false, help: replayBlockedRunning) }
        guard let summary = summary, !summary.tests.isEmpty else {
            return ReplayAvailability(enabled: false, help: replayBlockedNoTests)
        }
        guard scanned else { return ReplayAvailability(enabled: false, help: replayBlockedNotScanned) }
        return ReplayAvailability(enabled: true, help: replayHelp + (input.characterVisible ? "" : characterHiddenSuffix))
    }

    // MARK: 행

    static func rows(scan: ProjectScan, match: MapMatch?, args: [String]?) -> [MapNodeRow] {
        var rows: [MapNodeRow] = []
        for file in scan.files {
            var tags: [String] = []
            if file.isTestFile { tags.append("테스트 파일") }
            if file.status == .ok { tags.append("정의 \(file.nodes.count)") }
            let errors = match?.fileCollectionErrors[file.path] ?? []
            let chips = errors.enumerated().map { i, message in
                ObservedChip(id: "\(file.path)#collection\(i)", text: ComparisonCell.collectionError.label,
                             tone: ComparisonCell.collectionError.tone, help: message)
            }
            rows.append(MapNodeRow(id: file.path, fileID: file.path, depth: 0, kind: .file, title: file.path,
                                   lineText: nil, staticTags: tags, fileProblem: fileProblem(file),
                                   observed: chips, observedNote: nil))
            var depthByID: [String: Int] = [:]
            for node in file.nodes {
                let depth = node.parent.flatMap { depthByID[$0] }.map { $0 + 1 } ?? 1
                depthByID[node.id] = depth
                let cases = match?.nodeCases[node.id] ?? []
                var note: String?
                // 파일 자체가 수집 오류면 이유가 이미 파일 행에 있다.
                if let _ = match, cases.isEmpty, errors.isEmpty, node.testLike, node.kind != .classDef {
                    note = notCollectedText
                    if let args = args, !args.isEmpty { note! += "(실행 조건 \(args.joined(separator: " ")))" }
                }
                rows.append(MapNodeRow(
                    id: node.id, fileID: file.path, depth: depth, kind: rowKind(node.kind), title: node.name,
                    lineText: "\(node.line)행", staticTags: staticTags(node), fileProblem: nil,
                    observed: cases.map { chip($0, node: node, method: match?.methods[$0.id], ranInFile: match?.caseFiles[$0.id]) },
                    observedNote: note))
            }
        }
        return rows
    }

    static func rowKind(_ kind: ScanNodeKind) -> MapRowKind {
        switch kind {
        case .classDef: return .classDef
        case .function: return .function
        case .method: return .method
        }
    }

    /// 데코레이터는 끝 이름만, "@"를 붙여 코드로 읽히게 한다(pytest.mark.skip → @skip). 붙이지 않으면 skip이 판정처럼 보인다.
    static func staticTags(_ node: ScanNode) -> [String] {
        var tags = node.isAsync ? ["async"] : []
        tags += node.decorators.map { "@" + ($0.split(separator: ".").last.map(String.init) ?? $0) }
        return tags
    }

    /// 판정 단어를 쓰지 않는다. 읽기 실패는 테스트 결과가 아니다.
    static func fileProblem(_ file: ScannedFile) -> String? {
        switch file.status {
        case .ok: return nil
        case .syntaxError: return "구문 오류" + (file.error?.line.map { " \($0)행" } ?? "")
        case .parseFailed: return "해석하지 못함"
        case .unreadable: return "읽지 못함"
        case .tooLarge: return "1MB가 넘어 읽지 않음"
        case .symlink: return "심볼릭 링크라 읽지 않음"
        case .other(let s): return "읽지 못함(\(s))"
        }
    }

    /// ranInFile은 nodeid 파일의 스캔 루트 기준 경로(MapMatch.caseFiles). nil이면 루트 밖이라 파일이 다르다고 본다.
    static func chip(_ c: ObservedCase, node: ScanNode, method: MatchMethod?, ranInFile: String?) -> ObservedChip {
        let parts = MapMatching.nodeidParts(c.nodeid)
        let idParts = node.id.components(separatedBy: "::")
        // 같은 이름이 두 번 나온 정의는 id에 "@줄"이 붙는다. 떼지 않으면 같은 정의를 돈 사례도 다른 이름으로 보인다.
        let nodeNames = idParts.dropFirst().map(stripLineSuffix).joined(separator: "::")
        var text = c.order.map { "#\($0) \(c.cell.label)" } ?? c.cell.label
        let ranAs = parts.names.joined(separator: "::")
        if ranInFile != idParts[0] && !parts.file.isEmpty {
            // 다른 파일이 import한 클래스가 거기서 다시 수집됐다. 파일을 빼면 #1과 똑같은 칩이 된다.
            text += " \(parts.file)" + (ranAs.isEmpty ? "" : "::\(ranAs)")
        } else if !ranAs.isEmpty && ranAs != nodeNames {
            // 상속한 테스트는 다른 클래스 이름으로 돌았으므로 어느 클래스였는지 보인다.
            text += " \(ranAs)"
        }
        if let bracket = c.nodeid.firstIndex(of: "[") { text += " " + c.nodeid[bracket...] }
        if c.occurrence > 1 { text += " (\(c.occurrence)번째)" }
        return ObservedChip(id: c.id, text: text, tone: c.cell.tone, help: chipHelp(c, method: method))
    }

    /// "test_d@5" → "test_d". 이름 자체에 "@"가 있을 수 없어(파이썬 식별자) 끝의 "@숫자"만 뗀다.
    static func stripLineSuffix(_ name: String) -> String {
        guard let at = name.lastIndex(of: "@") else { return name }
        let digits = name[name.index(after: at)...]
        return !digits.isEmpty && digits.allSatisfy(\.isNumber) ? String(name[..<at]) : name
    }

    static func chipHelp(_ c: ObservedCase, method: MatchMethod?) -> String {
        var parts = [c.nodeid]
        if !c.phases.isEmpty {
            parts.append(c.phases.map { "\($0.phase) \(phaseOutcomeText($0.outcome))" }.joined(separator: " → "))
        }
        if let d = c.duration { parts.append(durationText(d)) }
        switch method {
        case .location: parts.append("위치로 맞춤")
        case .name: parts.append("이름으로 맞춤")
        case nil: break
        }
        return parts.joined(separator: " · ")
    }

    static func phaseOutcomeText(_ outcome: String?) -> String {
        switch outcome {
        case "passed": return "통과"
        case "failed": return "실패"
        case "skipped": return "skip"
        case let other?: return other
        case nil: return "결과 모름"
        }
    }

    static func durationText(_ seconds: Double) -> String {
        seconds < 1 ? String(format: "%.2f초", max(seconds, 0)) : ResultPresentation.formatElapsed(seconds)
    }

    // MARK: 아래 안내

    static func fillScanNotes(_ model: inout ProjectMapModel, scan: ProjectScan) {
        let failed = scan.failedFiles
        if !failed.isEmpty {
            model.partialFailureTitle = partialFailureTitle(failed.count)
            model.partialFailures = failed.map(partialFailureLine)
        }
        model.unreadFiles = scan.files.compactMap { file in
            switch file.status {
            case .tooLarge: return "\(file.path) · 1MB가 넘어 읽지 않음"
            case .symlink: return "\(file.path) · 심볼릭 링크라 읽지 않음"
            default: return nil
            }
        }
        model.truncatedText = truncatedText(scan)
        model.excludedText = excludedText(scan)
    }

    static func partialFailureLine(_ file: ScannedFile) -> String {
        let message = file.error?.message ?? ""
        switch file.status {
        case .syntaxError:
            var at = ""
            if let line = file.error?.line {
                at = " \(line)행" + (file.error?.column.map { " \($0)열" } ?? "")
            }
            return "\(file.path) · 구문 오류\(at): \(message)"
        case .parseFailed: return "\(file.path) · 해석하지 못함: \(message)"
        default: return "\(file.path) · 읽지 못함: \(message)"
        }
    }

    static func truncatedText(_ scan: ProjectScan) -> String? {
        switch scan.truncated {
        case nil: return nil
        case "max_files"?:
            let n = scan.limits.maxFiles
            return "파일이 \(n)개를 넘어 앞의 \(n)개만 스캔했습니다(경로 이름순)."
        case "max_nodes"?: return "정의가 \(scan.limits.maxNodes)개를 넘어 거기서 멈췄습니다."
        case let other?: return "스캔이 한도(\(other))에 닿아 멈췄습니다."
        }
    }

    static func excludedReasonText(_ reason: String) -> String {
        switch reason {
        case "symlink": return "심볼릭 링크"
        case "virtualenv": return "가상환경"
        case "name": return "빌드·캐시·의존성 폴더"
        case "hidden": return "숨김 폴더"
        case "unreadable": return "읽지 못한 폴더"
        default: return reason
        }
    }

    static func excludedText(_ scan: ProjectScan) -> String? {
        guard scan.excludedDirCount > 0 else { return nil }
        let shown = scan.excludedDirs.prefix(maxExcludedShown)
        var text = "제외한 폴더 \(scan.excludedDirCount): "
            + shown.map { "\($0.path)(\(excludedReasonText($0.reason)))" }.joined(separator: ", ")
        let rest = scan.excludedDirCount - shown.count
        if rest > 0 { text += " 외 \(rest)개" }
        return text
    }

    static func reasonText(_ reason: UnmatchedReason) -> String {
        switch reason {
        case .noLocation: return "위치 정보가 없음"
        case .outsideRoot: return "프로젝트 폴더 밖의 파일"
        case .excludedDir(let p): return "제외한 폴더(\(p)) 안의 파일"
        case .fileNotScanned: return "스캔에 없는 파일(스캔 뒤 새로 생겼을 수 있습니다. [다시 스캔])"
        case .fileNotRead: return "스캔 때 읽지 못한 파일(구문 오류 등)"
        case .definitionNotFound: return "파일은 있지만 같은 정의를 찾지 못함(스캔 뒤 코드가 바뀌었을 수 있습니다)"
        }
    }

    static func defaultExpanded(scan: ProjectScan, match: MapMatch?) -> Set<String> {
        var observedFiles = Set<String>()
        if let match = match {
            observedFiles.formUnion(match.fileCollectionErrors.keys)
            for nodeID in match.nodeCases.keys { observedFiles.insert(nodeID.components(separatedBy: "::")[0]) }
        }
        let picked = scan.files.filter { $0.isTestFile || $0.status != .ok || observedFiles.contains($0.path) }
        return Set(picked.prefix(maxExpandedFiles).map(\.path))
    }

    /// 오늘이면 시각만, 아니면 날짜를 붙인다. 규칙은 EnvComparison.finishedText 하나에 두고 " 끝남"만 뗀다.
    static func clockText(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        let text = EnvComparison.finishedText(date, now: now, timeZone: timeZone)
        return text.hasSuffix(" 끝남") ? String(text.dropLast(3)) : text
    }

    /// 테스트 P-2가 쓰는 고정 문구 목록. 틀 문구는 예시 값을 넣은 것이다.
    static var fixedTexts: [String] {
        [titlePrefix, bannerText, legendText, staticColumnTitle, observedColumnTitle, notScannedText, noResultText,
         noEnvironmentText, notCollectedText, replayHelp, replayBlockedRunning, replayBlockedNoTests,
         replayBlockedNotScanned, characterHiddenSuffix, unmatchedSuffix, openButtonHelp,
         scanningText("pmh-3.13"), partialFailureTitle(1), noPerTestResultText("미완료"), unmatchedTitle(0),
         ProjectScanner.timeoutText, ProjectScanner.invalidOutputText, ProjectScanner.checkingText,
         ProjectScanner.scriptMissingText, ProjectScanner.exitFailureText(code: 2, stderr: "x"),
         ProjectScanner.newerFormatText(2), ProjectScanner.failedText("x"), ProjectScanner.pythonUnusableText("x"),
         ProjectScanner.pythonTooOldText("3.8.0"), MapReplay.stoppedByRunText, MapReplay.notRunEndText(2)]
            + [UnmatchedReason.noLocation, .outsideRoot, .excludedDir("x"), .fileNotScanned,
               .fileNotRead(.syntaxError), .definitionNotFound].map(reasonText)
    }
}
