import Foundation

public struct PythonCandidate: Equatable {
    public var path: String
    public var label: String
}

/// 파일 존재 확인과 conda 목록 파일 읽기만 하고, 프로젝트 코드나 python·conda 같은 도구는 실행하지 않는다.
/// GUI 앱은 셸 환경변수(PYENV_ROOT 등)를 받지 않아 기본 위치만 본다.
public enum PythonCandidates {
    public static func find(projectPath: String, homeDirectory: String = NSHomeDirectory(),
                            fileManager fm: FileManager = .default) -> [PythonCandidate] {
        var result: [PythonCandidate] = []
        var seen: Set<String> = []

        func add(_ environment: String, _ label: String) {
            let python = (environment as NSString).appendingPathComponent("bin/python")
            guard fm.isExecutableFile(atPath: python) else { return }
            // python의 실제 경로로 비교하면 같은 Python으로 만든 서로 다른 venv가 합쳐진다.
            guard seen.insert(URL(fileURLWithPath: environment).resolvingSymlinksInPath().path).inserted else { return }
            result.append(PythonCandidate(path: python, label: label))
        }
        func home(_ relative: String) -> String { (homeDirectory as NSString).appendingPathComponent(relative) }
        func addChildren(of relative: String, label: String) {
            let folder = home(relative)
            for name in ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).sorted() {
                add((folder as NSString).appendingPathComponent(name), label + name)
            }
        }

        for name in [".venv", "venv", "env"] {
            add((projectPath as NSString).appendingPathComponent(name), "프로젝트 \(name)")
        }
        addChildren(of: ".venvs", label: "~/.venvs/")

        // 지운 환경도 목록에 남으므로 python이 있는지는 add에서 거른다.
        let condaList = (try? String(contentsOfFile: home(".conda/environments.txt"), encoding: .utf8)) ?? ""
        for line in condaList.split(whereSeparator: \.isNewline) {
            let environment = line.trimmingCharacters(in: .whitespaces)
            guard environment.hasPrefix("/") else { continue }
            add(environment, "conda: \((environment as NSString).lastPathComponent)")
        }

        addChildren(of: "Library/Caches/pypoetry/virtualenvs", label: "poetry: ")
        addChildren(of: ".local/share/virtualenvs", label: "pipenv: ")
        addChildren(of: ".virtualenvs", label: "~/.virtualenvs/")
        // shims는 실행할 때마다 다른 Python이 잡힐 수 있어 versions만 본다.
        addChildren(of: ".pyenv/versions", label: "pyenv: ")
        return result
    }
}
