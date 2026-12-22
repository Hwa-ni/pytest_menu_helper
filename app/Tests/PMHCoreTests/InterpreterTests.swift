import Foundation
import Testing
@testable import PMHCore

private func report(_ v: [Int] = [3, 13, 1], pytest: String? = "9.0", fastapi: String? = "0.1", plugin: Bool = true) -> CheckReport {
    CheckReport(pythonVersion: v, pytestVersion: pytest, fastapiVersion: fastapi, pluginInstalled: plugin, pluginVersion: plugin ? "0.3.0" : nil)
}
private func codes(_ c: EnvCheck) -> [IssueCode] { c.issues.map(\.code) }

@Suite struct InterpreterTests {
    @Test func healthyIsReady() {
        let c = Interpreter.interpret(report: report(), pythonPath: "/p", repoPath: "/repo")
        #expect(c.status == .ready)
        #expect(c.issues.isEmpty)
    }

    @Test func python39IsAccepted() {
        #expect(Interpreter.interpret(report: report([3, 9, 6]), pythonPath: "/p", repoPath: nil).status == .ready)
    }

    @Test func python38IsError() {
        let c = Interpreter.interpret(report: report([3, 8, 20]), pythonPath: "/p", repoPath: nil)
        #expect(c.status == .error)
        #expect(codes(c) == [.pythonTooOld])
    }

    @Test func python2StyleLowMajorIsError() {
        #expect(Interpreter.interpret(report: report([2, 7, 18]), pythonPath: "/p", repoPath: nil).status == .error)
    }

    @Test func missingPytestIsError() {
        let c = Interpreter.interpret(report: report(pytest: nil), pythonPath: "/p", repoPath: nil)
        #expect(c.status == .error)
        #expect(codes(c) == [.pytestMissing])
    }

    @Test func missingPluginIsActionNeededWithCopyOnlyCommand() {
        let c = Interpreter.interpret(report: report(plugin: false), pythonPath: "/my venv/bin/python", repoPath: "/repo/pmh")
        #expect(c.status == .actionNeeded)
        #expect(c.issues[0].fixCommand == "uv pip install --python '/my venv/bin/python' -e /repo/pmh")
    }

    // CI 빌드 앱은 저장소 경로 대신 git 주소를 받는다. 개인 경로가 배포 앱에 들어가지 않게 하려는 것이다.
    @Test func pluginInstallTargetUsesGitURLWithoutEditableFlag() {
        let url = "git+https://github.com/owner/repo@v1.0.0"
        let c = Interpreter.interpret(report: report(plugin: false), pythonPath: "/p", repoPath: url)
        #expect(c.issues[0].fixCommand == "uv pip install --python /p \(url)")
        #expect(Interpreter.pluginInstallTarget(nil) == "-e <이 저장소 경로>")
        #expect(Interpreter.pluginInstallTarget("") == "-e <이 저장소 경로>")
        #expect(Interpreter.pluginInstallTarget("/a b") == "-e '/a b'")
    }

    private func commands(pip: String?, conda: Bool? = nil, python: [Int] = [3, 13, 1],
                          repo: String = "/my repo") -> [String?] {
        let r = CheckReport(pythonVersion: python, pytestVersion: nil, fastapiVersion: nil,
                            pluginInstalled: false, pipVersion: pip, conda: conda)
        return Interpreter.interpret(report: r, pythonPath: "/my venv/bin/python", repoPath: repo).issues.map(\.fixCommand)
    }

    @Test func installCommandsUsePipWhenPresent() {
        let pip = "'/my venv/bin/python' -m pip install"
        #expect(commands(pip: "25.0") == ["\(pip) \"pytest>=8.4\"", "\(pip) -e '/my repo'", "\(pip) fastapi"])
        let url = "git+https://github.com/owner/repo@v1.0.0"
        #expect(commands(pip: "25.0", repo: url)[1] == "\(pip) \(url)")
    }

    @Test func oldPipIsUpgradedBeforeEditableInstall() {
        let pip = "'/my venv/bin/python' -m pip install"
        let upgraded = "\(pip) --upgrade pip && \(pip) -e '/my repo'"
        #expect(commands(pip: "21.2.4")[1] == upgraded)
        #expect(commands(pip: "9.0.3")[1] == upgraded)
        #expect(commands(pip: "21.3")[1] == "\(pip) -e '/my repo'")
        // git 주소는 -e가 아니라 옛 pip도 설치할 수 있다.
        let url = "git+https://github.com/owner/repo@v1.0.0"
        #expect(commands(pip: "21.2.4", repo: url)[1] == "\(pip) \(url)")
    }

    /// 스크립트에서 키가 빠지면 오류 없이 모든 환경에 uv를 안내하게 된다.
    @Test func checkScriptReportsPipAndConda() {
        #expect(EnvironmentChecker.script.contains("\"pip_version\": ver(\"pip\")"))
        #expect(EnvironmentChecker.script.contains("\"conda\": "))
    }

    @Test func installCommandsUseUvWithoutPip() {
        let uv = "uv pip install --python '/my venv/bin/python'"
        #expect(commands(pip: nil, conda: true) == ["\(uv) \"pytest>=8.4\"", "\(uv) -e '/my repo'", "\(uv) fastapi"])
    }

    @Test func oldCondaPythonGuidesCondaCreate() {
        #expect(commands(pip: "25.0", conda: true, python: [3, 8, 1])[0] == "conda create -n <이름> python=3.12 pip")
        #expect(commands(pip: "25.0", conda: false, python: [3, 8, 1])[0] == "uv venv ~/.venvs/<이름> --python 3.12")
        #expect(commands(pip: nil, python: [3, 8, 1])[0] == "uv venv ~/.venvs/<이름> --python 3.12")
    }

    @Test func pipAndCondaKeysAreDecodedAndOptional() throws {
        let base = "\"python_version\":[3,12,1],\"plugin_installed\":false"
        func decode(_ json: String) throws -> CheckReport {
            try JSONDecoder().decode(CheckReport.self, from: Data(json.utf8))
        }
        let new = try decode("{\(base),\"pip_version\":\"25.0\",\"conda\":true}")
        #expect(new.pipVersion == "25.0" && new.conda == true)
        let old = try decode("{\(base)}")
        #expect(old.pipVersion == nil && old.conda == nil)
    }

    @Test func missingFastapiIsWarningOnly() {
        let c = Interpreter.interpret(report: report(fastapi: nil), pythonPath: "/p", repoPath: nil)
        #expect(c.status == .actionNeeded)
        #expect(codes(c) == [.fastapiMissing])
    }

    @Test func worstSeverityWins() {
        let c = Interpreter.interpret(report: report(pytest: nil, fastapi: nil, plugin: false), pythonPath: "/p", repoPath: nil)
        #expect(c.status == .error)
        #expect(Set(codes(c)) == [.pytestMissing, .pluginMissing, .fastapiMissing])
    }

    @Test func processFailuresAreErrors() {
        func run(exit: Int32 = 0, out: String = "", timedOut: Bool = false) -> EnvCheck {
            Interpreter.interpret(exitCode: exit, stdout: Data(out.utf8), stderr: "boom", timedOut: timedOut, pythonPath: "/p", repoPath: nil)
        }
        #expect(codes(run(exit: 1)) == [.runFailed])
        #expect(codes(run(out: "not json")) == [.invalidOutput])
        #expect(codes(run(timedOut: true)) == [.timedOut])
        #expect(run(exit: 1).status == .error)
    }

    @Test func validJsonFromScriptIsParsed() {
        let json = "{\"python_version\":[3,12,1],\"pytest_version\":\"8.4.2\",\"fastapi_version\":null,\"plugin_installed\":true,\"plugin_version\":\"0.3.0\"}"
        let c = Interpreter.interpret(exitCode: 0, stdout: Data(json.utf8), stderr: "", timedOut: false, pythonPath: "/p", repoPath: nil)
        #expect(c.report?.pythonVersionText == "3.12.1")
        #expect(codes(c) == [.fastapiMissing])
    }

    @Test func shellQuoting() {
        #expect(Interpreter.shellQuote("/a/b-c_d.e") == "/a/b-c_d.e")
        #expect(Interpreter.shellQuote("/a b") == "'/a b'")
        #expect(Interpreter.shellQuote("/it's") == "'/it'\\''s'")
    }
}
