// EditorOpeningTests.swift
// 10단계(실패 위치를 에디터에서 열기)의 순수 규칙 단위 테스트.
// 대상: 열 위치 고르기(실패 위치 우선), VS Code 주소 만들기(공백·한글·특수문자 인코딩), 열기 실패 이유 4가지
// (위치 없음, 파일 없음, 에디터 없음, 열기 요청 실패)와 "실행 뒤 수정됨" 주의, 확인 순서.
// 실제 VS Code는 띄우지 않는다. 파일·설치·열기는 가짜를 넣고, 경로 인코딩은 임시 폴더의 실제 파일로도 확인한다.
// 화면(눌러도 행이 펼쳐지지 않음, 실제 VS Code 이동)은 자동으로 확인하지 못해 사용자 확인 목록(docs/APP.md)에 둔다.

import Foundation
import Testing
@testable import PMHCore

private func t(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

/// 가짜 에디터 환경. 호출 기록을 남겨 순서와 횟수를 본다.
private final class FakeEditor {
    var state: EditorFileState = .file(modified: nil)
    var installed = true
    var launchResult = true
    var statePaths: [String] = []
    var launched: [URL] = []

    var environment: EditorOpenEnvironment {
        EditorOpenEnvironment(
            fileState: { [self] path in statePaths.append(path); return state },
            isInstalled: { [self] _ in installed },
            launch: { [self] url, _ in launched.append(url); return launchResult })
    }
}

private let vscode = VSCodeAdapter()

@Suite struct EditorTargetSelectionTests {
    @Test func failureLocationWinsOverDefinition() {
        let target = EditorTarget.choose(failure: SourceLocation(path: "/p/src/app.py", line: 7),
                                         definition: SourceLocation(path: "/p/tests/test_a.py", line: 3))
        #expect(target == EditorTarget(path: "/p/src/app.py", line: 7))
    }

    @Test func definitionIsUsedWhenFailureHasNoPath() {
        let target = EditorTarget.choose(failure: SourceLocation(path: nil, line: 9),
                                         definition: SourceLocation(path: "/p/tests/test_a.py", line: 3))
        #expect(target == EditorTarget(path: "/p/tests/test_a.py", line: 3))
        #expect(EditorTarget.choose(failure: nil, definition: SourceLocation(path: "/p/t.py", line: nil))
                == EditorTarget(path: "/p/t.py", line: nil))
    }

    @Test func noPathMeansNoTarget() {
        #expect(EditorTarget.choose(failure: nil, definition: nil) == nil)
        #expect(EditorTarget.choose(failure: SourceLocation(path: nil, line: 4), definition: nil) == nil)
        #expect(EditorTarget.choose(failure: nil, definition: SourceLocation(path: "", line: 4)) == nil)
    }

    @Test func failureEntriesCarryTheSameLocationAsTheirText() {
        let failing = TestResult(nodeid: "t.py::a", status: "failed", phases: [
            "call": PhaseReport(outcome: "failed", location: SourceLocation(path: "/p/t.py", line: 3),
                                failure: FailureInfo(path: "/p/src/app.py", line: 7, message: "boom"))])
        let defOnly = TestResult(nodeid: "t.py::b", status: "incomplete", phases: [
            "setup": PhaseReport(outcome: "passed", location: SourceLocation(path: "/p/t.py", line: 12))])
        let none = TestResult(nodeid: "t.py::c", status: "error", phases: [
            "setup": PhaseReport(outcome: "failed", failure: FailureInfo(message: "x"))])
        let summary = RunSummary(state: "completed", verdict: "failed", exitCode: 1, counts: [:], projectRoot: "/p",
                                 tests: [failing, defOnly, none],
                                 collectionErrors: [CollectionErrorRecord(nodeid: "bad.py",
                                                                          failure: FailureInfo(path: "/p/bad.py", line: 1))])
        let entries = ResultPresentation.failureEntries(summary)
        #expect(entries.map(\.target) == [EditorTarget(path: "/p/bad.py", line: 1),
                                          EditorTarget(path: "/p/src/app.py", line: 7),
                                          EditorTarget(path: "/p/t.py", line: 12),
                                          nil])
        #expect(entries[1].locationText == "src/app.py:7")
        #expect(entries[3].locationText == nil)
    }

    @Test func detailKeepsFinishedTimeOnlyForFinishedRuns() {
        let s = RunSummary(state: "completed", verdict: "passed", exitCode: 0, counts: ["passed": 1])
        let done = ResultPresentation.detail(envID: "e", active: nil, outcome: .finished(s), elapsed: 1, blockedReason: nil,
                                             finishedAt: t(100))
        #expect(done.runFinishedAt == t(100))
        let none = ResultPresentation.detail(envID: "e", active: nil, outcome: .finished(s), elapsed: 1, blockedReason: nil)
        #expect(none.runFinishedAt == nil)
    }
}

@Suite struct VSCodeURLTests {
    private func url(_ path: String, _ line: Int?) -> URL? { vscode.openURL(for: EditorTarget(path: path, line: line)) }

    @Test func plainPathWithLine() {
        #expect(url("/Users/me/proj/test_a.py", 42)?.absoluteString == "vscode://file/Users/me/proj/test_a.py:42")
    }

    @Test func spacesAreEncoded() {
        #expect(url("/Users/me/My Project/test a.py", 5)?.absoluteString == "vscode://file/Users/me/My%20Project/test%20a.py:5")
    }

    @Test func koreanIsPercentEncodedAsUTF8() {
        #expect(url("/Users/홍길동/프로젝트/테스트.py", 12)?.absoluteString
                == "vscode://file/Users/%ED%99%8D%EA%B8%B8%EB%8F%99/%ED%94%84%EB%A1%9C%EC%A0%9D%ED%8A%B8/%ED%85%8C%EC%8A%A4%ED%8A%B8.py:12")
    }

    /// 인코딩한 주소를 다시 해석하면 원래 경로와 줄이 나와야 한다(VS Code가 하는 일과 같다).
    /// "#", "?", "%"가 인코딩되지 않으면 경로가 잘려 query·fragment로 새어 나간다.
    @Test func decodesBackToOriginalPath() throws {
        let paths = ["/a b/한글 폴더/t #1?.py", "/p/100%/t.py", "/p/한글(1)/it's [x].py", "/p/+plus&amp=eq/t.py"]
        for path in paths {
            let text = try #require(url(path, 3)?.absoluteString, "\(path)")
            #expect(text.hasSuffix(".py:3"), "\(path)")
            let u = try #require(URL(string: String(text.dropLast(2))), "\(path)")
            #expect(u.scheme == "vscode" && u.host == "file", "\(path)")
            #expect(u.query == nil && u.fragment == nil, "\(path)")
            #expect(u.path == path, "\(path) -> \(text)")
        }
    }

    /// ":"를 인코딩해도 해석하면 원래 경로로 돌아오므로 해가 없다. 줄 번호와의 혼동을 막는 장치는 아니다.
    @Test func colonInFileNameIsEncodedHarmlessly() {
        let u = url("/p/a:12/t.py", 3)?.absoluteString
        #expect(u == "vscode://file/p/a%3A12/t.py:3")
    }

    @Test func missingOrInvalidLineOpensFileOnly() {
        #expect(url("/p/t.py", nil)?.absoluteString == "vscode://file/p/t.py")
        #expect(url("/p/t.py", 0)?.absoluteString == "vscode://file/p/t.py")
        #expect(url("/p/t.py", -3)?.absoluteString == "vscode://file/p/t.py")
    }

    @Test func relativePathHasNoURL() {
        #expect(url("tests/t.py", 3) == nil)
    }

    @Test func adapterIdentity() {
        #expect(vscode.bundleIdentifier == "com.microsoft.VSCode")
        #expect(vscode.displayName == "VS Code")
    }
}

@Suite struct EditorOpenerTests {
    private let target = EditorTarget(path: "/p/tests/test_a.py", line: 10)

    @Test func opensExistingFileSilently() {
        let fake = FakeEditor()
        let result = EditorOpener.open(target: target, finishedAt: t(100), adapter: vscode, environment: fake.environment)
        #expect(result == .opened(notice: nil))
        #expect(result.message == nil)
        #expect(fake.launched.map(\.absoluteString) == ["vscode://file/p/tests/test_a.py:10"])
    }

    @Test func noLocationShowsReasonAndTouchesNothing() {
        let fake = FakeEditor()
        let result = EditorOpener.open(target: nil, finishedAt: nil, adapter: vscode, environment: fake.environment)
        #expect(result == .failed(reason: EditorOpener.noLocationReason))
        #expect(fake.statePaths.isEmpty && fake.launched.isEmpty)
    }

    @Test func missingFileShowsReasonAndDoesNotLaunch() {
        let fake = FakeEditor()
        fake.state = .missing
        let result = EditorOpener.open(target: target, finishedAt: t(100), adapter: vscode, environment: fake.environment)
        #expect(result == .failed(reason: EditorOpener.missingFileReason))
        #expect(result.isFailure)
        #expect(fake.launched.isEmpty)
    }

    @Test func notInstalledShowsReasonWithEditorName() {
        let fake = FakeEditor()
        fake.installed = false
        let result = EditorOpener.open(target: target, finishedAt: nil, adapter: vscode, environment: fake.environment)
        #expect(result == .failed(reason: "VS Code가 설치되어 있지 않아 열 수 없습니다."))
        #expect(fake.launched.isEmpty)
    }

    /// 파일이 없으면 에디터 설치 여부와 상관없이 파일 없음이 먼저 나온다(근본 원인이 먼저).
    @Test func missingFileIsReportedBeforeMissingEditor() {
        let fake = FakeEditor()
        fake.state = .missing
        fake.installed = false
        #expect(EditorOpener.open(target: target, finishedAt: nil, adapter: vscode, environment: fake.environment)
                == .failed(reason: EditorOpener.missingFileReason))
    }

    @Test func relativePathIsRefusedWithoutTouchingFiles() {
        let fake = FakeEditor()
        let result = EditorOpener.open(target: EditorTarget(path: "tests/t.py", line: 1), finishedAt: nil,
                                       adapter: vscode, environment: fake.environment)
        #expect(result == .failed(reason: EditorOpener.relativePathReason))
        #expect(fake.statePaths.isEmpty && fake.launched.isEmpty)
    }

    @Test func launchRefusalShowsReason() {
        let fake = FakeEditor()
        fake.launchResult = false
        let result = EditorOpener.open(target: target, finishedAt: nil, adapter: vscode, environment: fake.environment)
        #expect(result == .failed(reason: "VS Code를 열지 못했습니다."))
    }

    @Test func fileModifiedAfterRunStillOpensWithNotice() {
        let fake = FakeEditor()
        fake.state = .file(modified: t(200))
        let result = EditorOpener.open(target: target, finishedAt: t(100), adapter: vscode, environment: fake.environment)
        #expect(result == .opened(notice: EditorOpener.modifiedNotice))
        #expect(result.message == EditorOpener.modifiedNotice)
        #expect(!result.isFailure)
        #expect(fake.launched.count == 1)
    }

    @Test func noNoticeWhenFileIsOlderEqualOrTimesUnknown() {
        for (modified, finished) in [(t(50), t(100)), (t(100), t(100)), (nil, t(100)), (t(200), nil)] as [(Date?, Date?)] {
            let fake = FakeEditor()
            fake.state = .file(modified: modified)
            #expect(EditorOpener.open(target: target, finishedAt: finished, adapter: vscode, environment: fake.environment)
                    == .opened(notice: nil))
        }
    }

    /// 공백·한글이 든 실제 경로를 FileManager로 확인하고 주소까지 만든다(가짜 환경은 파일 확인만 진짜로 바꾼다).
    @Test func realFileWithSpacesAndKoreanOpensWithEncodedURL() throws {
        let dir = tempDir().appendingPathComponent("내 프로젝트 폴더")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("테스트 파일.py")
        try "def test_a(): pass\n".write(to: file, atomically: true, encoding: .utf8)
        let fake = FakeEditor()
        var env = fake.environment
        env.fileState = { path in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else { return .missing }
            return .file(modified: (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date)
        }
        let result = EditorOpener.open(target: EditorTarget(path: file.path, line: 8), finishedAt: Date().addingTimeInterval(60),
                                       adapter: vscode, environment: env)
        #expect(result == .opened(notice: nil))
        let launched = try #require(fake.launched.first)
        #expect(launched.absoluteString.hasPrefix("vscode://file/"))
        #expect(launched.absoluteString.hasSuffix(".py:8"))
        #expect(!launched.absoluteString.contains(" "))
        // 다시 해석한 경로가 실제 파일과 같다.
        let decodedPath = try #require(URL(string: launched.absoluteString.replacingOccurrences(of: ".py:8", with: ".py"))?.path)
        #expect(decodedPath == file.path)
        #expect(FileManager.default.fileExists(atPath: decodedPath))

        // 같은 경로를 지우면 파일 없음 이유가 나온다.
        try FileManager.default.removeItem(at: file)
        #expect(EditorOpener.open(target: EditorTarget(path: file.path, line: 8), finishedAt: nil, adapter: vscode, environment: env)
                == .failed(reason: EditorOpener.missingFileReason))
    }
}
