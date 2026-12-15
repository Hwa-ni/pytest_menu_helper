import Foundation
import Testing
@testable import PMHCore

/// 상수에서 만든 문구가 리팩터링 전 문장과 글자까지 같은지 고정한다.
@Suite struct FixedTextTests {
    @Test func timeoutAndVersionTextsComeFromConstants() {
        let timedOut = Interpreter.interpret(exitCode: 0, stdout: Data(), stderr: "", timedOut: true,
                                             pythonPath: "/p", repoPath: nil)
        #expect(timedOut.issues.first?.message == "검사가 10초 안에 끝나지 않았습니다.")
        #expect(ProjectScanner.timeoutText == "스캔이 20초 안에 끝나지 않았습니다. 폴더가 너무 크거나 느린 디스크일 수 있습니다.")
        #expect(ProjectScanner.pythonTooOldText("3.8.0") == "Python 3.8.0은 스캔을 지원하지 않습니다. 3.9 이상인 환경을 고르세요.")
        func report(_ v: [Int], plugin: String) -> CheckReport {
            CheckReport(pythonVersion: v, pytestVersion: "9.0", fastapiVersion: "0.1", pluginInstalled: true, pluginVersion: plugin)
        }
        let old = Interpreter.interpret(report: report([3, 8, 1], plugin: "0.1.0"), pythonPath: "/p", repoPath: nil)
        #expect(old.issues.map(\.message) == [
            "Python 3.8.1은 지원하지 않습니다. 3.9 이상이 필요합니다.",
            "플러그인 업데이트가 필요합니다 (설치됨 0.1.0). 앱이 정한 실행 ID(PMH_RUN_ID)는 0.2.0 이상에서 지원합니다.",
        ])
        let noTerminal = Interpreter.interpret(report: report([3, 12, 0], plugin: "0.2.5"), pythonPath: "/p", repoPath: nil)
        #expect(noTerminal.issues.map(\.message) == [
            "다른 터미널에서 실행한 pytest를 정확히 감지하려면 플러그인 0.3.0 이상이 필요합니다(설치됨 0.2.5). 앱에서 실행하는 데는 문제없습니다.",
        ])
        #expect(Interpreter.versionText([3, 9]) == "3.9")
        #expect(Interpreter.versionText([0, 2, 0]) == "0.2.0")
    }

    @Test func moreText() {
        #expect(ResultPresentation.moreText(hidden: 3) == "3건 더 있음")
        #expect(ResultPresentation.moreText(hidden: 0) == nil)
        #expect(ResultPresentation.moreText(hidden: -2) == nil)
    }
}
