import Foundation

/// 프로세스·파일에 접근하지 않는 순수 함수.
public enum Interpreter {
    public static let minPython = [3, 9]
    /// 이보다 낮으면 앱이 실행 ID(PMH_RUN_ID)를 정할 수 없다.
    public static let minPluginVersion = [0, 2, 0]
    /// 다른 터미널 실행을 알아보는 필드를 남기는 첫 버전. 이보다 낮아도 앱 실행은 되므로 안내만 한다.
    public static let terminalPluginVersion = [0, 3, 0]
    /// pyproject.toml만 있는 폴더를 -e로 설치할 수 있는 첫 pip.
    static let minPipForEditable = [21, 3]

    public static func pathFailure(_ code: IssueCode, path: String) -> EnvCheck {
        let message: String
        switch code {
        case .pathMissing: message = "Python 경로가 없습니다: \(path)"
        case .notExecutable: message = "실행할 수 없는 파일입니다: \(path)"
        default: message = "검사하지 못했습니다: \(path)"
        }
        return EnvCheck(status: .error, report: nil,
                        issues: [Issue(code: code, severity: .error, message: message, fixCommand: nil)])
    }

    public static func interpret(exitCode: Int32, stdout: Data, stderr: String, timedOut: Bool,
                                 pythonPath: String, repoPath: String?) -> EnvCheck {
        if timedOut {
            return failure(.timedOut, "검사가 \(Int(EnvironmentChecker.timeout))초 안에 끝나지 않았습니다.")
        }
        if exitCode != 0 {
            return failure(.runFailed, "Python 실행에 실패했습니다(종료 코드 \(exitCode)). \(lastLine(stderr))")
        }
        guard let report = try? JSONDecoder().decode(CheckReport.self, from: stdout) else {
            return failure(.invalidOutput, "검사 결과를 해석하지 못했습니다.")
        }
        return interpret(report: report, pythonPath: pythonPath, repoPath: repoPath)
    }

    public static func interpret(report: CheckReport, pythonPath: String, repoPath: String?) -> EnvCheck {
        var issues: [Issue] = []
        let q = shellQuote(pythonPath)
        // uv로 만든 환경에는 pip이 없을 수 있어 pip이 확인된 환경에만 pip 명령을 낸다.
        let install = report.pipVersion == nil ? "uv pip install --python \(q)" : "\(q) -m pip install"
        let target = pluginInstallTarget(repoPath)
        // macOS 기본 Python 3.9의 venv에 든 pip 21.2는 setup.py 없는 저장소를 -e로 설치하지 못한다.
        let pipTooOld = report.pipVersion.map { !isAtLeast(versionNumbers($0), minPipForEditable) } ?? false
        let installPlugin = (pipTooOld && target.hasPrefix("-e ") ? "\(install) --upgrade pip && " : "")
            + "\(install) \(target)"

        if !isAtLeast(report.pythonVersion, Interpreter.minPython) {
            issues.append(Issue(
                code: .pythonTooOld, severity: .error,
                message: "Python \(report.pythonVersionText)은 지원하지 않습니다. \(versionText(minPython)) 이상이 필요합니다.",
                fixCommand: report.conda == true
                    ? "conda create -n <이름> python=3.12 pip" : "uv venv ~/.venvs/<이름> --python 3.12"))
        }
        if report.pytestVersion == nil {
            issues.append(Issue(
                code: .pytestMissing, severity: .error,
                message: "pytest가 설치되어 있지 않습니다.",
                fixCommand: "\(install) \"pytest>=8.4\""))
        }
        if !report.pluginInstalled {
            issues.append(Issue(
                code: .pluginMissing, severity: .actionNeeded,
                message: "pytest-menu-helper 플러그인이 설치되어 있지 않습니다.",
                fixCommand: installPlugin))
        }
        if report.pluginInstalled, !pluginSupportsRunID(report.pluginVersion) {
            let have = report.pluginVersion.map { "(설치됨 \($0))" } ?? "(버전 확인 불가)"
            issues.append(Issue(
                code: .pluginOutdated, severity: .actionNeeded,
                message: "플러그인 업데이트가 필요합니다\(have). 앱에서 실행하려면 \(versionText(minPluginVersion)) 이상이어야 합니다.",
                fixCommand: installPlugin))
        }
        // 0.2.x는 터미널 실행의 pid가 없어 끝났는지 확인할 수 없다. 구버전 안내가 이미 있으면 같은 명령을 두 번 넣지 않는다.
        if report.pluginInstalled, pluginSupportsRunID(report.pluginVersion),
           !isAtLeast(versionNumbers(report.pluginVersion), terminalPluginVersion) {
            issues.append(Issue(
                code: .pluginNoTerminalSupport, severity: .actionNeeded,
                message: "다른 터미널의 pytest를 정확히 감지하려면 플러그인 \(versionText(terminalPluginVersion)) 이상이 필요합니다(설치됨 \(report.pluginVersion ?? "?")). 앱 실행은 문제없습니다.",
                fixCommand: installPlugin))
        }
        if report.fastapiVersion == nil {
            issues.append(Issue(
                code: .fastapiMissing, severity: .actionNeeded,
                message: "FastAPI가 설치되어 있지 않습니다(경고).",
                fixCommand: "\(install) fastapi"))
        }
        let status = issues.map(\.severity).max() ?? .ready
        return EnvCheck(status: status, report: report, issues: issues)
    }

    /// [3, 9]는 "3.9". 문구의 버전을 상수에서 만들어 상수만 바꿔도 문구가 따라간다.
    static func versionText(_ version: [Int]) -> String { version.map(String.init).joined(separator: ".") }

    static func lastLine(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
    }

    private static func failure(_ code: IssueCode, _ message: String) -> EnvCheck {
        EnvCheck(status: .error, report: nil,
                 issues: [Issue(code: code, severity: .error, message: message, fixCommand: nil)])
    }

    /// 읽을 수 없으면 미지원으로 본다.
    public static func pluginSupportsRunID(_ version: String?) -> Bool {
        let numbers = versionNumbers(version)
        return !numbers.isEmpty && isAtLeast(numbers, minPluginVersion)
    }

    /// "0.3.0.dev1"은 [0, 3, 0]. 읽을 수 없으면 빈 목록.
    static func versionNumbers(_ version: String?) -> [Int] {
        guard let version = version else { return [] }
        var numbers: [Int] = []
        for part in version.split(separator: ".") {
            guard let n = Int(part.prefix(while: \.isNumber)), part.first?.isNumber == true else { break }
            numbers.append(n)
        }
        return numbers
    }

    static func isAtLeast(_ v: [Int], _ min: [Int]) -> Bool {
        for (a, b) in zip(v + [0, 0], min) where a != b { return a > b }
        return true
    }

    /// 로컬 빌드는 저장소 경로(편집 가능 설치), CI 빌드는 git 주소를 받는다.
    /// uv는 git 주소의 -e를 "Git sources cannot be editable"로 거부하므로 git 주소에는 붙이지 않는다.
    public static func pluginInstallTarget(_ repoPath: String?) -> String {
        guard let source = repoPath, !source.isEmpty else { return "-e <이 저장소 경로>" }
        if source.hasPrefix("git+") { return shellQuote(source) }
        return "-e " + shellQuote(source)
    }

    /// 공백·특수문자가 든 경로도 셸에 붙여 넣을 수 있게 한다.
    public static func shellQuote(_ s: String) -> String {
        let safe = s.allSatisfy { $0.isLetter || $0.isNumber || "/._-+=:@".contains($0) }
        if safe && !s.isEmpty { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
