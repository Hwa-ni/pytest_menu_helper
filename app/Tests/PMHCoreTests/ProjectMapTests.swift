import Foundation
import Testing
@testable import PMHCore

/// 12단계 맵 테스트가 같이 쓰는 샘플. examples/map_demo를 스캔·실행한 결과와 같은 모양이다(docs/STEP12_DESIGN.md 8절).
enum MapSample {
    static let root = "/Users/me/work/pytest_menu_helper/examples/map_demo"

    /// 설계 문서 2.3의 JSON 블록 그대로. 문서를 고치면 여기도 고친다.
    static let documentedJSON = """
    {
      "version": 1,
      "root": "/Users/me/work/pytest_menu_helper/examples/map_demo",
      "python_version": "3.13.1",
      "limits": {"max_files": 3000, "max_file_bytes": 1000000, "max_nodes": 30000, "max_excluded_listed": 200},
      "truncated": null,
      "excluded_dir_count": 1,
      "excluded_dirs": [
        {"path": "fake_venv", "reason": "virtualenv"}
      ],
      "files": [
        {"path": "drafts/broken_syntax.py", "status": "syntax_error", "is_test_file": false,
         "bytes": 212, "lines": 5,
         "error": {"line": 4, "column": 16, "message": "invalid syntax"},
         "nodes": []},
        {"path": "shop.py", "status": "ok", "is_test_file": false, "bytes": 520, "lines": 24, "error": null,
         "nodes": [
           {"id": "shop.py::price_with_tax", "kind": "function", "name": "price_with_tax", "parent": null,
            "line": 8, "start_line": 8, "end_line": 9, "is_async": false, "test_like": false, "decorators": []},
           {"id": "shop.py::Cart", "kind": "class", "name": "Cart", "parent": null,
            "line": 16, "start_line": 16, "end_line": 24, "is_async": false, "test_like": false, "decorators": []},
           {"id": "shop.py::Cart::add", "kind": "method", "name": "add", "parent": "shop.py::Cart",
            "line": 20, "start_line": 20, "end_line": 21, "is_async": false, "test_like": false, "decorators": []}
         ]},
        {"path": "test_shop.py", "status": "ok", "is_test_file": true, "bytes": 870, "lines": 32, "error": null,
         "nodes": [
           {"id": "test_shop.py::test_apply_coupon", "kind": "function", "name": "test_apply_coupon", "parent": null,
            "line": 12, "start_line": 11, "end_line": 14, "is_async": false, "test_like": true,
            "decorators": ["pytest.mark.parametrize"]},
           {"id": "test_shop.py::TestCart", "kind": "class", "name": "TestCart", "parent": null,
            "line": 17, "start_line": 17, "end_line": 27, "is_async": false, "test_like": true, "decorators": []},
           {"id": "test_shop.py::TestCart::test_add_item", "kind": "method", "name": "test_add_item",
            "parent": "test_shop.py::TestCart", "line": 18, "start_line": 18, "end_line": 21,
            "is_async": false, "test_like": true, "decorators": []}
         ]}
      ]
    }
    """

    static func node(_ file: String, _ names: [String], kind: ScanNodeKind = .function, line: Int, start: Int? = nil,
                     testLike: Bool = false, decorators: [String] = []) -> ScanNode {
        let id = ([file] + names).joined(separator: "::")
        let parent = names.count > 1 ? ([file] + names.dropLast()).joined(separator: "::") : nil
        return ScanNode(id: id, kind: kind, name: names.last!, parent: parent, line: line, startLine: start,
                        testLike: testLike, decorators: decorators)
    }

    /// 실제 map_demo 스캔과 같은 줄 번호(파일 4, 정의 14, 부분 실패 1, 제외 1).
    static func scan(root: String = root) -> ProjectScan {
        ProjectScan(root: root, excludedDirs: [ExcludedDir(path: "fake_venv", reason: "virtualenv")], files: [
            ScannedFile(path: "drafts/broken_syntax.py", status: .syntaxError, bytes: 166, lines: 5,
                        error: ScanFileError(line: 4, column: 16, message: "invalid syntax")),
            ScannedFile(path: "shop.py", nodes: [
                node("shop.py", ["price_with_tax"], line: 7),
                node("shop.py", ["apply_coupon"], line: 11),
                node("shop.py", ["Cart"], kind: .classDef, line: 15),
                node("shop.py", ["Cart", "__init__"], kind: .method, line: 16),
                node("shop.py", ["Cart", "add"], kind: .method, line: 19),
                node("shop.py", ["Cart", "total"], kind: .method, line: 22),
            ]),
            ScannedFile(path: "test_inventory.py", isTestFile: true, nodes: [
                node("test_inventory.py", ["stock"], line: 6, start: 5, decorators: ["pytest.fixture"]),
                node("test_inventory.py", ["test_stock_lookup"], line: 10, testLike: true),
            ]),
            ScannedFile(path: "test_shop.py", isTestFile: true, nodes: [
                node("test_shop.py", ["test_price_with_tax"], line: 7, testLike: true),
                node("test_shop.py", ["test_apply_coupon"], line: 12, start: 11, testLike: true,
                     decorators: ["pytest.mark.parametrize"]),
                node("test_shop.py", ["TestCart"], kind: .classDef, line: 17, testLike: true),
                node("test_shop.py", ["TestCart", "test_add_item"], kind: .method, line: 18, testLike: true),
                node("test_shop.py", ["TestCart", "test_total"], kind: .method, line: 23, testLike: true),
                node("test_shop.py", ["test_refund"], line: 31, start: 30, testLike: true,
                     decorators: ["pytest.mark.skip"]),
            ]),
        ])
    }

    static func test(_ nodeid: String, _ status: String, path: String?, line: Int?, occurrence: Int = 1,
                     root: String = root) -> TestResult {
        let location = path.map { SourceLocation(path: $0.hasPrefix("/") ? $0 : root + "/" + $0, line: line) }
        var phases: [String: PhaseReport] = ["setup": PhaseReport(outcome: status == "skipped" ? "skipped" : "passed",
                                                                  duration: 0.001, location: location)]
        if status != "skipped" {
            phases["call"] = PhaseReport(outcome: status == "failed" ? "failed" : "passed", duration: 0.01, location: location)
            phases["teardown"] = PhaseReport(outcome: "passed", duration: 0.001, location: location)
        }
        return TestResult(nodeid: nodeid, occurrence: occurrence, status: status, phases: phases)
    }

    /// pytest -v 순서와 같은 8건, 실패 1.
    static func summary(root: String = root) -> RunSummary {
        RunSummary(state: "finished", verdict: "failed", exitCode: 1,
                   counts: ["passed": 6, "failed": 1, "skipped": 1], runID: "run-demo", projectRoot: root,
                   tests: [
                    test("test_inventory.py::test_stock_lookup", "passed", path: "test_inventory.py", line: 10, root: root),
                    test("test_shop.py::test_price_with_tax", "passed", path: "test_shop.py", line: 7, root: root),
                    test("test_shop.py::test_apply_coupon[HALF-50]", "passed", path: "test_shop.py", line: 11, root: root),
                    test("test_shop.py::test_apply_coupon[NONE-100]", "passed", path: "test_shop.py", line: 11, root: root),
                    test("test_shop.py::test_apply_coupon[BROKEN-0]", "failed", path: "test_shop.py", line: 11, root: root),
                    test("test_shop.py::TestCart::test_add_item", "passed", path: "test_shop.py", line: 18, root: root),
                    test("test_shop.py::TestCart::test_total", "passed", path: "test_shop.py", line: 23, root: root),
                    test("test_shop.py::test_refund", "skipped", path: "test_shop.py", line: 30, root: root),
                   ], args: [])
    }

    static func input(scanState: MapScanState = .scanned(scan(), at: t(1000), envName: "pmh-3.13"),
                      outcome: RunOutcome? = .finished(summary()), source: RunSource? = nil,
                      liveRunning: Bool = false, characterVisible: Bool = true) -> MapInput {
        MapInput(projectName: "map_demo", projectPath: root, scanState: scanState, envID: "env-13", envName: "pmh-3.13",
                 outcome: outcome, runID: "run-demo", source: source, finishedAt: t(2000),
                 liveRunning: liveRunning, characterVisible: characterVisible)
    }

    static func build(_ input: MapInput) -> ProjectMapModel {
        MapPresentation.build(input, now: t(3000), timeZone: TimeZone(identifier: "UTC")!)
    }
}

final class ScanRecordingRunner: ProcessRunning {
    var calls: [(executable: String, arguments: [String], cwd: String, timeout: TimeInterval)] = []
    func run(executable: String, arguments: [String], workingDirectory: String, timeout: TimeInterval) -> ProcessOutput {
        calls.append((executable, arguments, workingDirectory, timeout))
        return ProcessOutput(exitCode: 0, stdout: Data(MapSample.documentedJSON.utf8), stderr: "", timedOut: false)
    }
}

@Suite struct ProjectScanTests {
    @Test func decodesDocumentedSample() throws {
        let scan = try JSONDecoder().decode(ProjectScan.self, from: Data(MapSample.documentedJSON.utf8))
        #expect(scan.version == 1)
        #expect(scan.pythonVersion == "3.13.1")
        #expect(scan.excludedDirCount == 1)
        #expect(scan.excludedDirs == [ExcludedDir(path: "fake_venv", reason: "virtualenv")])
        #expect(scan.limits.maxExcludedListed == 200)
        #expect(scan.truncated == nil)
        #expect(scan.files.map(\.status) == [.syntaxError, .ok, .ok])
        #expect(scan.files[0].error == ScanFileError(line: 4, column: 16, message: "invalid syntax"))
        #expect(scan.files[0].status.isFailure)
        let coupon = scan.files[2].nodes[0]
        #expect(coupon.kind == .function)
        #expect(coupon.line == 12)
        #expect(coupon.startLine == 11)
        #expect(coupon.decorators == ["pytest.mark.parametrize"])
        #expect(scan.files[1].nodes.map(\.kind) == [.function, .classDef, .method])
        #expect(scan.files[2].nodes[2].parent == "test_shop.py::TestCart")
        #expect(scan.nodeCount == 6)
    }

    @Test func interpretFailures() {
        #expect(ProjectScanner.interpret(exitCode: 0, stdout: Data(), stderr: "", timedOut: true)
                == .failed(ProjectScanner.timeoutText))
        #expect(ProjectScanner.interpret(exitCode: 2, stdout: Data(), stderr: "Traceback\nscan: 폴더가 없습니다: /x\n", timedOut: false)
                == .failed("스캔하지 못했습니다(종료 코드 2): scan: 폴더가 없습니다: /x"))
        #expect(ProjectScanner.interpret(exitCode: 0, stdout: Data("not json".utf8), stderr: "", timedOut: false)
                == .failed(ProjectScanner.invalidOutputText))
        // 버전 2는 나머지 필드가 없어도 "형식이 더 새롭다"로 나와야 한다(전체를 디코드하지 않는다).
        #expect(ProjectScanner.interpret(exitCode: 0, stdout: Data("{\"version\": 2, \"whatever\": []}".utf8), stderr: "", timedOut: false)
                == .failed("스캔 결과 형식(버전 2)을 이 앱이 읽지 못합니다. 앱을 다시 빌드하세요."))
        #expect(ProjectScanner.interpret(exitCode: 0, stdout: Data("{\"version\": 1}".utf8), stderr: "", timedOut: false)
                == .failed(ProjectScanner.invalidOutputText))
        guard case .scanned(let scan) = ProjectScanner.interpret(exitCode: 0, stdout: Data(MapSample.documentedJSON.utf8),
                                                                  stderr: "", timedOut: false) else {
            Issue.record("문서 예시가 스캔으로 해석되지 않았습니다"); return
        }
        #expect(scan.files.count == 3)
    }

    @Test func scannerArgumentsNeverRunPytest() {
        let runner = ScanRecordingRunner()
        let outcome = ProjectScanner.run(runner: runner, pythonPath: "/venv/bin/python",
                                         scriptPath: "/App/Contents/Resources/pmh_scan.py", root: "/proj")
        #expect(runner.calls.count == 1)
        let call = runner.calls[0]
        #expect(call.executable == "/venv/bin/python")
        #expect(call.arguments == ["-I", "-B", "/App/Contents/Resources/pmh_scan.py", "/proj"])
        #expect(call.cwd == "/")
        #expect(call.timeout == 20)
        #expect(!call.arguments.joined(separator: " ").contains("pytest"))
        #expect(!call.arguments.contains("-m"))
        if case .scanned = outcome {} else { Issue.record("스캔 결과가 없습니다") }
    }

    @Test func unavailableReasons() {
        #expect(ProjectScanner.unavailableReason(check: nil) == ProjectScanner.checkingText)
        let missing = Interpreter.pathFailure(.pathMissing, path: "/no/python")
        #expect(ProjectScanner.unavailableReason(check: missing) == "이 환경의 Python을 실행할 수 없어 스캔하지 못합니다: Python 경로가 없습니다: /no/python")
        let old = Interpreter.interpret(report: CheckReport(pythonVersion: [3, 8, 18], pytestVersion: "8", fastapiVersion: nil,
                                                            pluginInstalled: true, pluginVersion: "0.3.0"),
                                        pythonPath: "/p", repoPath: nil)
        #expect(ProjectScanner.unavailableReason(check: old) == "Python 3.8.18은 스캔을 지원하지 않습니다. 3.9 이상인 환경을 고르세요.")
        // 스캔에는 pytest·플러그인이 필요 없다.
        let noPlugin = Interpreter.interpret(report: CheckReport(pythonVersion: [3, 9, 6], pytestVersion: nil, fastapiVersion: nil,
                                                                 pluginInstalled: false), pythonPath: "/p", repoPath: nil)
        #expect(noPlugin.status == .error)
        #expect(ProjectScanner.unavailableReason(check: noPlugin) == nil)
        // 맵 창의 이유 순서: 폴더, 스크립트, 환경 없음, 검사.
        #expect(MapPresentation.scanBlockedReason(folderMissing: true, scriptAvailable: false, hasEnvironment: false, check: nil)
                == ProjectFolderCheck.missingMessage)
        #expect(MapPresentation.scanBlockedReason(folderMissing: false, scriptAvailable: false, hasEnvironment: true, check: noPlugin)
                == ProjectScanner.scriptMissingText)
        #expect(MapPresentation.scanBlockedReason(folderMissing: false, scriptAvailable: true, hasEnvironment: false, check: nil)
                == MapPresentation.noEnvironmentText)
        #expect(MapPresentation.scanBlockedReason(folderMissing: false, scriptAvailable: true, hasEnvironment: true, check: noPlugin) == nil)
    }

    @Test func unknownStatusIsFailureAndUnknownKindSkipped() throws {
        let json = """
        {"version": 1, "root": "/r", "python_version": "3.14.0",
         "limits": {"max_files": 1, "max_file_bytes": 1, "max_nodes": 1, "max_excluded_listed": 1},
         "truncated": null, "excluded_dir_count": 0, "excluded_dirs": [],
         "files": [
           {"path": "a.py", "status": "weird_new_status", "is_test_file": false, "bytes": null, "lines": null,
            "error": {"line": null, "column": null, "message": "?"}, "nodes": []},
           {"path": "b.py", "status": "too_large", "is_test_file": false, "bytes": 9, "lines": null,
            "error": {"line": null, "column": null, "message": "too large"}, "nodes": []},
           {"path": "c.py", "status": "ok", "is_test_file": false, "bytes": 9, "lines": 3, "error": null,
            "nodes": [
              {"id": "c.py::T", "kind": "type_alias", "name": "T", "parent": null, "line": 1, "start_line": 1,
               "end_line": 1, "is_async": false, "test_like": false, "decorators": []},
              {"id": "c.py::f", "kind": "function", "name": "f", "parent": null, "line": 2, "start_line": 2,
               "end_line": 3, "is_async": true, "test_like": false, "decorators": []}
            ]}
         ]}
        """
        let scan = try JSONDecoder().decode(ProjectScan.self, from: Data(json.utf8))
        #expect(scan.files[0].status == .other("weird_new_status"))
        #expect(scan.files[0].status.isFailure)
        #expect(scan.files[0].bytes == nil)
        #expect(!scan.files[1].status.isFailure)
        #expect(scan.files[2].nodes.map(\.id) == ["c.py::f"])
        #expect(scan.files[2].nodes[0].isAsync)
        #expect(scan.failedFiles.map(\.path) == ["a.py"])
    }
}

@Suite struct MapMatchingTests {
    @Test func matchesByDefinitionLine() {
        let m = MapMatching.match(scan: MapSample.scan(), summary: MapSample.summary())
        #expect(m.caseNode["test_inventory.py::test_stock_lookup#1"] == "test_inventory.py::test_stock_lookup")
        #expect(m.methods["test_inventory.py::test_stock_lookup#1"] == .location)
        #expect(m.caseNode["test_shop.py::test_price_with_tax#1"] == "test_shop.py::test_price_with_tax")
        #expect(m.unmatched.isEmpty)
    }

    @Test func matchesDecoratedTestByStartLine() {
        let m = MapMatching.match(scan: MapSample.scan(), summary: MapSample.summary())
        // 위치 줄 30은 데코레이터 줄(start_line)이고 def 줄(line)은 31이다.
        #expect(m.caseNode["test_shop.py::test_refund#1"] == "test_shop.py::test_refund")
        #expect(m.methods["test_shop.py::test_refund#1"] == .location)
        // def 줄로 보고돼도 맞는다(데코레이터 줄 가정이 틀린 Python 대비).
        var s = MapSample.summary()
        s.tests = [MapSample.test("test_shop.py::test_refund", "skipped", path: "test_shop.py", line: 31)]
        #expect(MapMatching.match(scan: MapSample.scan(), summary: s).methods["test_shop.py::test_refund#1"] == .location)
    }

    @Test func parametrizeCasesShareNodeInRunOrder() {
        let m = MapMatching.match(scan: MapSample.scan(), summary: MapSample.summary())
        let cases = m.nodeCases["test_shop.py::test_apply_coupon"] ?? []
        #expect(cases.map(\.nodeid) == ["test_shop.py::test_apply_coupon[HALF-50]", "test_shop.py::test_apply_coupon[NONE-100]",
                                        "test_shop.py::test_apply_coupon[BROKEN-0]"])
        #expect(cases.map(\.order) == [3, 4, 5])
        #expect(cases.map(\.cell) == [.passed, .passed, .failed])
        #expect(cases[2].phases == [PhaseStep(phase: "setup", outcome: "passed"), PhaseStep(phase: "call", outcome: "failed"),
                                    PhaseStep(phase: "teardown", outcome: "passed")])
    }

    @Test func classMethodAndInheritedMethodMapToDefinition() {
        let scan = ProjectScan(root: "/p", files: [ScannedFile(path: "test_a.py", isTestFile: true, nodes: [
            MapSample.node("test_a.py", ["TestA"], kind: .classDef, line: 1, testLike: true),
            MapSample.node("test_a.py", ["TestA", "test_x"], kind: .method, line: 2, testLike: true),
            MapSample.node("test_a.py", ["TestB"], kind: .classDef, line: 5, testLike: true),
        ])])
        let summary = RunSummary(state: "finished", verdict: "passed", exitCode: 0, counts: [:], projectRoot: "/p", tests: [
            MapSample.test("test_a.py::TestA::test_x", "passed", path: "test_a.py", line: 2, root: "/p"),
            MapSample.test("test_a.py::TestB::test_x", "passed", path: "test_a.py", line: 2, root: "/p"),
        ])
        let m = MapMatching.match(scan: scan, summary: summary)
        #expect(m.nodeCases["test_a.py::TestA::test_x"]?.map(\.nodeid) == ["test_a.py::TestA::test_x", "test_a.py::TestB::test_x"])
        let model = MapSample.build(MapInput(projectName: "p", projectPath: "/p", scanState: .scanned(scan, at: t(1), envName: "e"),
                                             envID: "e", envName: "e", outcome: .finished(summary), runID: "r",
                                             source: nil, finishedAt: t(2)))
        let chips = model.rows.first { $0.id == "test_a.py::TestA::test_x" }?.observed.map(\.text)
        // 물려받아 돈 것은 어느 클래스로 돌았는지 칩에 보인다.
        #expect(chips == ["#1 통과", "#2 통과 TestB::test_x"])
    }

    func chips(_ scan: ProjectScan, _ summary: RunSummary, node: String) -> [String]? {
        let model = MapSample.build(MapInput(projectName: "p", projectPath: scan.root, scanState: .scanned(scan, at: t(1), envName: "e"),
                                             envID: "e", envName: "e", outcome: .finished(summary), runID: "r",
                                             source: nil, finishedAt: t(2)))
        return model.rows.first { $0.id == node }?.observed.map(\.text)
    }

    @Test func duplicateDefinitionChipHasNoLineSuffixName() {
        // 같은 이름을 두 번 정의하면 뒤의 id에 "@줄"이 붙는다. pytest는 뒤의 정의만 모은다.
        let scan = ProjectScan(root: "/p", files: [ScannedFile(path: "test_a.py", isTestFile: true, nodes: [
            MapSample.node("test_a.py", ["test_d"], line: 2, testLike: true),
            ScanNode(id: "test_a.py::test_d@5", kind: .function, name: "test_d", line: 5, testLike: true),
            MapSample.node("test_a.py", ["C"], kind: .classDef, line: 8),
            ScanNode(id: "test_a.py::C@12", kind: .classDef, name: "C", line: 12),
            ScanNode(id: "test_a.py::C@12::test_m", kind: .method, name: "test_m", parent: "test_a.py::C@12", line: 13),
        ])])
        let summary = RunSummary(state: "finished", verdict: "passed", exitCode: 0, counts: [:], projectRoot: "/p", tests: [
            MapSample.test("test_a.py::test_d", "passed", path: "test_a.py", line: 5, root: "/p"),
            MapSample.test("test_a.py::C::test_m", "passed", path: "test_a.py", line: 13, root: "/p"),
        ])
        #expect(chips(scan, summary, node: "test_a.py::test_d@5") == ["#1 통과"])
        #expect(chips(scan, summary, node: "test_a.py::C@12::test_m") == ["#2 통과"])
        #expect(MapPresentation.stripLineSuffix("test_d@5") == "test_d")
        #expect(MapPresentation.stripLineSuffix("test_d") == "test_d")
        #expect(MapPresentation.stripLineSuffix("odd@x") == "odd@x")
    }

    @Test func importedClassCollectedElsewhereShowsFile() {
        // sub/test_b.py가 "from test_a import TestA"로 클래스를 가져오면 pytest가 거기서 다시 모은다. 위치는 정의(test_a.py)를 가리킨다.
        let scan = ProjectScan(root: "/p", files: [
            ScannedFile(path: "sub/test_b.py", isTestFile: true),
            ScannedFile(path: "test_a.py", isTestFile: true, nodes: [
                MapSample.node("test_a.py", ["TestA"], kind: .classDef, line: 1, testLike: true),
                MapSample.node("test_a.py", ["TestA", "test_x"], kind: .method, line: 2, testLike: true),
            ]),
        ])
        let summary = RunSummary(state: "finished", verdict: "passed", exitCode: 0, counts: [:], projectRoot: "/p", tests: [
            MapSample.test("sub/test_b.py::TestA::test_x", "passed", path: "test_a.py", line: 2, root: "/p"),
            MapSample.test("test_a.py::TestA::test_x", "passed", path: "test_a.py", line: 2, root: "/p"),
        ])
        #expect(chips(scan, summary, node: "test_a.py::TestA::test_x") == ["#1 통과 sub/test_b.py::TestA::test_x", "#2 통과"])
        // rootdir가 스캔 폴더 위라 nodeid에 하위 폴더가 붙어도 같은 파일이면 파일을 붙이지 않는다.
        var parent = MapSample.summary()
        parent.projectRoot = "/Users/me/work/pytest_menu_helper/examples"
        parent.tests = [TestResult(nodeid: "map_demo/test_shop.py::TestCart::test_total", status: "passed")]
        #expect(chips(MapSample.scan(), parent, node: "test_shop.py::TestCart::test_total") == ["#1 통과"])
    }

    @Test func nameFallbackStripsParamsAndUsesProjectRoot() {
        var s = MapSample.summary()
        s.tests = [TestResult(nodeid: "test_shop.py::test_apply_coupon[a::b-1]", status: "passed")]
        let m = MapMatching.match(scan: MapSample.scan(), summary: s)
        #expect(m.caseNode["test_shop.py::test_apply_coupon[a::b-1]#1"] == "test_shop.py::test_apply_coupon")
        #expect(m.methods["test_shop.py::test_apply_coupon[a::b-1]#1"] == .name)
        // rootdir가 스캔 폴더의 상위면 nodeid 첫 조각에 하위 폴더가 붙는다.
        var parent = MapSample.summary()
        parent.projectRoot = "/Users/me/work/pytest_menu_helper/examples"
        parent.tests = [TestResult(nodeid: "map_demo/test_shop.py::TestCart::test_total", status: "passed")]
        #expect(MapMatching.match(scan: MapSample.scan(), summary: parent).caseNode["map_demo/test_shop.py::TestCart::test_total#1"]
                == "test_shop.py::TestCart::test_total")
    }

    @Test func notRunMatchedByNameWithoutOrder() {
        var s = MapSample.summary()
        s.tests = Array(s.tests.prefix(2))
        s.notRun = ["test_shop.py::TestCart::test_total"]
        let m = MapMatching.match(scan: MapSample.scan(), summary: s)
        let c = m.nodeCases["test_shop.py::TestCart::test_total"]?.first
        #expect(c?.cell == .notRun)
        #expect(c?.order == nil)
        #expect(m.methods[c?.id ?? ""] == .name)
        #expect(m.runOrder.count == 2)
        let row = MapSample.build(MapSample.input(outcome: .finished(s))).rows.first { $0.id == "test_shop.py::TestCart::test_total" }
        #expect(row?.observed.map(\.text) == ["미실행"])
        #expect(row?.observed.first?.tone == .idle)
    }

    @Test func unmatchedReasons() {
        let scan = MapSample.scan()
        let root = MapSample.root
        var s = RunSummary(state: "finished", verdict: "passed", exitCode: 0, counts: [:], projectRoot: root)
        s.tests = [
            TestResult(nodeid: "gone.py::test_a", status: "passed"),                                                  // 위치 없음
            MapSample.test("/elsewhere/test_b.py::test_b", "passed", path: "/elsewhere/test_b.py", line: 1),          // 폴더 밖
            MapSample.test("fake_venv/lib/test_c.py::test_c", "passed", path: "fake_venv/lib/test_c.py", line: 1),    // 제외 폴더
            MapSample.test("test_new.py::test_d", "passed", path: "test_new.py", line: 1),                            // 스캔에 없음
            MapSample.test("drafts/broken_syntax.py::test_e", "passed", path: "drafts/broken_syntax.py", line: 4),    // 읽지 못함
            MapSample.test("test_shop.py::test_moved", "passed", path: "test_shop.py", line: 99),                     // 정의 없음
        ]
        let m = MapMatching.match(scan: scan, summary: s)
        #expect(m.unmatched.map(\.reason) == [.noLocation, .outsideRoot, .excludedDir("fake_venv"), .fileNotScanned,
                                              .fileNotRead(.syntaxError), .definitionNotFound])
        #expect(m.runOrder.count == 6)
        let model = MapSample.build(MapSample.input(outcome: .finished(s)))
        #expect(model.unmatchedTitle == "맵에 없는 테스트 6")
        #expect(model.unmatched[2] == "fake_venv/lib/test_c.py::test_c · 제외한 폴더(fake_venv) 안의 파일")
        #expect(model.unmatched[3].contains("[다시 스캔]"))
    }

    @Test func dotSegmentsNormalizedWithoutResolvingPrivate() {
        #expect(MapMatching.normalize("/private/tmp/a/./b/../c.py") == "/private/tmp/a/c.py")
        #expect(MapMatching.normalize("/a/../../b") == "/b")
        #expect(MapMatching.relativePath("/private/tmp/p/x.py", root: "/private/tmp/p") == "x.py")
        #expect(MapMatching.relativePath("/private/tmp/project/x.py", root: "/private/tmp/p") == nil)
        #expect(MapMatching.relativePath("/tmp/p/x.py", root: "/private/tmp/p") == nil)
        let scan = MapSample.scan(root: "/private/tmp/w/map_demo")
        var s = MapSample.summary(root: "/private/tmp/w/map_demo")
        s.projectRoot = "/private/tmp/w/map_demo/sub"
        s.tests = [TestResult(nodeid: "../test_shop.py::test_price_with_tax", status: "passed")]
        #expect(MapMatching.match(scan: scan, summary: s).caseNode["../test_shop.py::test_price_with_tax#1"]
                == "test_shop.py::test_price_with_tax")
    }

    @Test func repeatedNodeidKeepsSeparateCases() {
        var s = MapSample.summary()
        s.tests = [MapSample.test("test_shop.py::test_price_with_tax", "passed", path: "test_shop.py", line: 7),
                   MapSample.test("test_shop.py::test_price_with_tax", "failed", path: "test_shop.py", line: 7, occurrence: 2)]
        let m = MapMatching.match(scan: MapSample.scan(), summary: s)
        #expect(m.nodeCases["test_shop.py::test_price_with_tax"]?.map(\.id)
                == ["test_shop.py::test_price_with_tax#1", "test_shop.py::test_price_with_tax#2"])
        let row = MapSample.build(MapSample.input(outcome: .finished(s))).rows.first { $0.id == "test_shop.py::test_price_with_tax" }
        #expect(row?.observed.map(\.text) == ["#1 통과", "#2 실패 (2번째)"])
    }

    @Test func collectionErrorAttachedToFileRow() {
        var s = RunSummary(state: "collection_error", verdict: nil, exitCode: 2, counts: [:], projectRoot: MapSample.root)
        s.collectionErrors = [
            CollectionErrorRecord(nodeid: "test_inventory.py", failure: FailureInfo(path: MapSample.root + "/test_inventory.py",
                                                                                    message: "ImportError: x")),
            CollectionErrorRecord(nodeid: "test_shop.py", failure: FailureInfo(path: nil, message: "NameError: y")),
            CollectionErrorRecord(nodeid: "nowhere.py", failure: FailureInfo(message: "z")),
        ]
        let m = MapMatching.match(scan: MapSample.scan(), summary: s)
        #expect(m.fileCollectionErrors["test_inventory.py"] == ["ImportError: x"])
        #expect(m.fileCollectionErrors["test_shop.py"] == ["NameError: y"])
        #expect(m.looseCollectionErrors == ["nowhere.py · z"])
        let model = MapSample.build(MapSample.input(outcome: .finished(s)))
        let fileRow = model.rows.first { $0.id == "test_inventory.py" }
        #expect(fileRow?.observed.map(\.text) == ["수집 오류"])
        #expect(fileRow?.observed.first?.tone == .failed)
        #expect(fileRow?.fileProblem == nil) // 수집 오류는 관측이라 정적 열에 두지 않는다
        // 수집 오류 파일의 테스트에는 "수집되지 않음" 안내를 겹쳐 붙이지 않는다.
        #expect(model.rows.first { $0.id == "test_inventory.py::test_stock_lookup" }?.observedNote == nil)
        #expect(model.notes.contains { $0.contains("nowhere.py") })
        #expect(!model.replay.enabled)
        #expect(model.replay.help == MapPresentation.replayBlockedNoTests)
    }

    @Test func runOrderFollowsSummaryTestsOrder() {
        var s = MapSample.summary()
        s.tests.reverse()
        let m = MapMatching.match(scan: MapSample.scan(), summary: s)
        #expect(m.runOrder.map(\.nodeid) == s.tests.map(\.nodeid))
        #expect(m.runOrder.map(\.order) == Array(1...8).map(Optional.some))
    }
}

@Suite struct MapPresentationTests {
    func allStrings(_ m: ProjectMapModel) -> [String] {
        var all = [m.title, m.bannerText, m.legendText, m.scanText, m.replay.help, m.scanButtonTitle]
        all += [m.scanBlockedText, m.resultText, m.resultEmptyText, m.partialFailureTitle, m.truncatedText,
                m.excludedText, m.unmatchedTitle].compactMap { $0 }
        all += m.partialFailures + m.unreadFiles + m.unmatched + m.notes
        for row in m.rows {
            all += [row.title, row.lineText, row.fileProblem, row.observedNote].compactMap { $0 } + row.staticTags
            all += row.observed.flatMap { [$0.text, $0.help] }
        }
        return all
    }

    func states() -> [MapInput] {
        let finished = MapSample.input()
        return [
            MapSample.input(scanState: .notScanned, outcome: nil),
            MapSample.input(scanState: .scanning(envName: "pmh-3.13"), outcome: nil),
            MapSample.input(scanState: .failed(message: ProjectScanner.timeoutText, at: t(1)), outcome: nil),
            MapSample.input(outcome: nil),
            finished,
            MapSample.input(outcome: .incomplete(termination: .signal(9), stopped: true, done: 1, total: 8)),
            MapSample.input(outcome: .finished(MapSample.summary()), source: .terminal, liveRunning: true, characterVisible: false),
        ]
    }

    @Test func bannerInEveryState() {
        for input in states() {
            let m = MapSample.build(input)
            #expect(m.bannerText == MapPresentation.bannerText)
            #expect(m.legendText == MapPresentation.legendText)
        }
        #expect(MapPresentation.bannerText.contains("실제 함수 호출 경로가 아닙니다"))
    }

    @Test func noTextClaimsCallPath() {
        var texts = MapPresentation.fixedTexts
        for input in states() { texts += allStrings(MapSample.build(input)) }
        let scan = MapSample.scan()
        let summary = MapSample.summary()
        let match = MapMatching.match(scan: scan, summary: summary)
        let plan = MapReplay.plan(runID: "r", envID: "e", envName: "pmh-3.13", outcome: .finished(summary), source: nil, match: match)!
        for frame in [ReplayFrame.moving(0), .showing(4), .ending] {
            if let state = MapReplay.characterState(plan: plan, frame: frame) { texts += [state.label, state.help] }
            if let line = MapReplay.lineText(plan: plan, frame: frame) { texts.append(line) }
        }
        #expect(texts.count > 50)
        for text in texts {
            var rest = text
            for allowed in ["호출 경로가 아닙니다", "(호출 경로 아님)"] { rest = rest.replacingOccurrences(of: allowed, with: "") }
            #expect(!rest.contains("호출 경로"), "\(text)")
            #expect(!text.contains("경로 재생") && !text.contains("호출 순서") && !text.contains("호출 관계"), "\(text)")
        }
    }

    @Test func staticAndObservedStaySeparate() {
        let bare = MapSample.build(MapSample.input(outcome: nil))
        let observed = MapSample.build(MapSample.input())
        #expect(bare.rows.allSatisfy { $0.observed.isEmpty && $0.observedNote == nil })
        #expect(bare.rows.map(\.id) == observed.rows.map(\.id))
        for (a, b) in zip(bare.rows, observed.rows) {
            #expect(a.title == b.title && a.lineText == b.lineText && a.staticTags == b.staticTags && a.fileProblem == b.fileProblem)
        }
        let verdicts = ["통과", "실패", "skip", "xfail", "xpass", "미실행", "수집 오류", "미완료"]
        for row in observed.rows {
            // "@skip"처럼 데코레이터 이름은 코드라 판정 단어 검사에서 뺀다.
            let statics = [row.title, row.lineText, row.fileProblem].compactMap { $0 } + row.staticTags.filter { !$0.hasPrefix("@") }
            for text in statics { #expect(!verdicts.contains { text.contains($0) }, "\(text)") }
        }
        // 관측은 테스트 정의에만 붙는다. 대상 코드(shop.py)에는 아무 표시가 없다.
        #expect(observed.rows.filter { $0.fileID == "shop.py" }.allSatisfy { $0.observed.isEmpty })
        #expect(observed.rows.first { $0.id == "test_shop.py::test_apply_coupon" }?.observed.map(\.text)
                == ["#3 통과 [HALF-50]", "#4 통과 [NONE-100]", "#5 실패 [BROKEN-0]"])
        #expect(observed.rows.first { $0.id == "test_shop.py::test_apply_coupon" }?.observed[2].help
                == "test_shop.py::test_apply_coupon[BROKEN-0] · setup 통과 → call 실패 → teardown 통과 · 0.01초 · 위치로 맞춤")
    }

    @Test func partialFailureAndUnreadLines() {
        var scan = MapSample.scan()
        scan.files += [ScannedFile(path: "big.py", status: .tooLarge, bytes: 2_000_000),
                       ScannedFile(path: "link.py", status: .symlink),
                       ScannedFile(path: "nul.py", status: .parseFailed, error: ScanFileError(line: nil, column: nil, message: "source code string cannot contain null bytes")),
                       ScannedFile(path: "locked.py", status: .unreadable, error: ScanFileError(line: nil, column: nil, message: "Permission denied"))]
        let m = MapSample.build(MapSample.input(scanState: .scanned(scan, at: t(1000), envName: "e"), outcome: nil))
        #expect(m.partialFailureTitle == "부분 스캔 실패 3: 아래 파일은 정의를 읽지 못해 맵에서 빠졌습니다.")
        #expect(m.partialFailures == ["drafts/broken_syntax.py · 구문 오류 4행 16열: invalid syntax",
                                      "nul.py · 해석하지 못함: source code string cannot contain null bytes",
                                      "locked.py · 읽지 못함: Permission denied"])
        #expect(m.unreadFiles == ["big.py · 1MB가 넘어 읽지 않음", "link.py · 심볼릭 링크라 읽지 않음"])
        #expect(m.scanText == "스캔: 00:16:40 · Python 3.13.1 · 파일 8 · 정의 14 · 제외 폴더 1 · 부분 실패 3")
        #expect(m.scanTone == .attention)
        #expect(m.rows.first { $0.id == "drafts/broken_syntax.py" }?.fileProblem == "구문 오류 4행")
    }

    @Test func excludedTextCapsAtTen() {
        var scan = MapSample.scan()
        #expect(MapPresentation.excludedText(scan) == "제외한 폴더 1: fake_venv(가상환경)")
        scan.excludedDirs = (1...12).map { ExcludedDir(path: "d\($0)", reason: ["hidden", "name", "symlink", "unreadable"][$0 % 4]) }
        scan.excludedDirCount = 250
        let text = MapPresentation.excludedText(scan)!
        #expect(text.hasPrefix("제외한 폴더 250: d1(빌드·캐시·의존성 폴더), d2(심볼릭 링크), d3(읽지 못한 폴더), d4(숨김 폴더)"))
        #expect(text.contains("d10("))
        #expect(!text.contains("d11("))
        #expect(text.hasSuffix(" 외 240개"))
        scan.excludedDirCount = 0; scan.excludedDirs = []
        #expect(MapPresentation.excludedText(scan) == nil)
    }

    @Test func testLikeNotCollectedNoteMentionsArgs() {
        var s = MapSample.summary()
        s.tests = s.tests.filter { $0.nodeid.hasPrefix("test_inventory.py") }
        s.args = ["-k", "stock"]
        let m = MapSample.build(MapSample.input(outcome: .finished(s)))
        #expect(m.rows.first { $0.id == "test_shop.py::test_refund" }?.observedNote
                == "테스트로 보이지만 이 실행에서 수집되지 않음(실행 조건 -k stock)")
        // 테스트처럼 보이지 않는 정의(fixture, 클래스)에는 붙이지 않는다.
        #expect(m.rows.first { $0.id == "test_inventory.py::stock" }?.observedNote == nil)
        #expect(m.rows.first { $0.id == "test_shop.py::TestCart" }?.observedNote == nil)
        s.args = []
        #expect(MapSample.build(MapSample.input(outcome: .finished(s))).rows.first { $0.id == "test_shop.py::test_refund" }?.observedNote
                == MapPresentation.notCollectedText)
    }

    @Test func nonFinishedOutcomeShowsReasonNotObserved() {
        for outcome in [RunOutcome.incomplete(termination: .signal(9), stopped: false, done: 3, total: 8),
                        .launchFailed(message: "x")] {
            let m = MapSample.build(MapSample.input(outcome: outcome))
            #expect(m.resultText == nil)
            #expect(m.match == nil)
            #expect(m.rows.allSatisfy { $0.observed.isEmpty && $0.observedNote == nil })
            #expect(m.unmatchedTitle == nil)
            #expect(!m.replay.enabled)
        }
        #expect(MapSample.build(MapSample.input(outcome: .incomplete(termination: .signal(9), stopped: false, done: 3, total: 8))).resultEmptyText
                == "마지막 결과(미완료)에는 테스트별 결과가 없어 관측 정보를 겹치지 않습니다.")
        #expect(MapSample.build(MapSample.input(outcome: .launchFailed(message: "x"))).resultEmptyText
                == "마지막 결과(실행 오류)에는 테스트별 결과가 없어 관측 정보를 겹치지 않습니다.")
        #expect(MapSample.build(MapSample.input(outcome: nil)).resultEmptyText == MapPresentation.noResultText)
    }

    @Test func resultTextNamesEnvSourceAndOrderCount() {
        #expect(MapSample.build(MapSample.input()).resultText
                == "pmh-3.13 · 00:33:20 끝남 · 앱 · 실패 1 · 실행 순서 8건")
        var s = MapSample.summary()
        s.notRun = ["test_shop.py::test_refund"]
        #expect(MapSample.build(MapSample.input(outcome: .finished(s), source: .terminal)).resultText
                == "pmh-3.13 · 00:33:20 끝남 · 터미널 · 실패 1 · 실행 순서 8건 · 미실행 1")
        let m = MapSample.build(MapSample.input())
        #expect(m.replay == ReplayAvailability(enabled: true, help: MapPresentation.replayHelp))
        #expect(m.unmatchedTitle == "맵에 없는 테스트 0")
        #expect(MapSample.build(MapSample.input(characterVisible: false)).replay.help
                == MapPresentation.replayHelp + MapPresentation.characterHiddenSuffix)
        #expect(MapSample.build(MapSample.input(liveRunning: true)).replay
                == ReplayAvailability(enabled: false, help: MapPresentation.replayBlockedRunning))
        #expect(MapSample.build(MapSample.input(scanState: .notScanned)).replay
                == ReplayAvailability(enabled: false, help: MapPresentation.replayBlockedNotScanned))
        // 스캔 중에는 버튼을 끈다. 끝난 스캔은 다시 스캔할 수 있다.
        #expect(!MapSample.build(MapSample.input(scanState: .scanning(envName: "e"))).canScan)
        #expect(MapSample.build(MapSample.input()).canScan)
        #expect(MapSample.build(MapSample.input()).scanButtonTitle == "다시 스캔")
    }

    @Test func truncatedText() {
        var scan = MapSample.scan()
        scan.truncated = "max_files"
        #expect(MapPresentation.truncatedText(scan) == "파일이 3000개를 넘어 앞의 3000개만 스캔했습니다(경로 이름순).")
        scan.truncated = "max_nodes"
        #expect(MapPresentation.truncatedText(scan) == "정의가 30000개를 넘어 거기서 멈췄습니다.")
        scan.truncated = nil
        #expect(MapPresentation.truncatedText(scan) == nil)
    }

    @Test func defaultExpandedFilesCapped() {
        let m = MapSample.build(MapSample.input())
        #expect(m.defaultExpandedFiles == ["drafts/broken_syntax.py", "test_inventory.py", "test_shop.py"])
        var scan = MapSample.scan()
        scan.files = (0..<80).map { ScannedFile(path: String(format: "test_%02d.py", $0), isTestFile: true) }
        let big = MapSample.build(MapSample.input(scanState: .scanned(scan, at: t(1), envName: "e"), outcome: nil))
        #expect(big.defaultExpandedFiles.count == 50)
        #expect(big.defaultExpandedFiles.contains("test_00.py"))
        #expect(!big.defaultExpandedFiles.contains("test_79.py"))
    }

    @Test func rowsKeepStaticNestingAndTags() {
        let m = MapSample.build(MapSample.input(outcome: nil))
        let row = { (id: String) in m.rows.first { $0.id == id } }
        #expect(row("test_shop.py")?.staticTags == ["테스트 파일", "정의 6"])
        #expect(row("test_shop.py::TestCart")?.depth == 1)
        #expect(row("test_shop.py::TestCart::test_add_item")?.depth == 2)
        #expect(row("test_shop.py::TestCart::test_add_item")?.kind == .method)
        #expect(row("test_shop.py::test_apply_coupon")?.lineText == "12행")
        #expect(row("test_shop.py::test_apply_coupon")?.staticTags == ["@parametrize"])
        #expect(row("test_shop.py::test_refund")?.staticTags == ["@skip"])
        #expect(m.rows.count == 4 + 14)
        #expect(m.title == "프로젝트 맵 · map_demo")
        #expect(m.scanText == "스캔: 00:16:40 · Python 3.13.1 · 파일 4 · 정의 14 · 제외 폴더 1 · 부분 실패 1")
        #expect(MapSample.build(MapSample.input(scanState: .notScanned, outcome: nil)).scanText == MapPresentation.notScannedText)
        #expect(MapSample.build(MapSample.input(scanState: .scanning(envName: "pmh-3.13"))).scanText == "스캔 중… (pmh-3.13)")
    }
}

extension MapPresentation {
    /// 테스트 P-2(noTextClaimsCallPath)가 쓰는 고정 문구 목록. 틀 문구는 예시 값을 넣은 것이다.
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
