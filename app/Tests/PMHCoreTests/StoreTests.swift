import Foundation
import Testing
@testable import PMHCore

@Suite struct StoreTests {
    @Test func missingFileGivesEmptyRegistryWithoutWarning() {
        let store = ProjectStore(fileURL: tempDir().appendingPathComponent("projects.json"))
        let out = store.load()
        #expect(out.registry.projects.isEmpty)
        #expect(out.warning == nil)
        #expect(out.writable)
    }

    @Test func saveThenLoadRoundTrips() throws {
        let dir = tempDir()
        let store = ProjectStore(fileURL: dir.appendingPathComponent("sub/projects.json"))
        let env = PMHEnvironment(id: "env-1", name: "pmh-3.13", pythonPath: "/x/bin/python")
        let reg = Registry(projects: [Project(path: "/work/api", environments: [env])])
        try store.save(reg)
        let out = store.load()
        #expect(out.registry == reg)
        #expect(out.warning == nil)
        #expect(out.writable)
    }

    @Test func fileUsesDocumentedKeys() throws {
        let store = ProjectStore(fileURL: tempDir().appendingPathComponent("projects.json"))
        try store.save(Registry(projects: [Project(path: "/p", environments: [PMHEnvironment(id: "e", name: "n", pythonPath: "/py")])]))
        let text = try String(contentsOf: store.fileURL)
        #expect(text.contains("\"python_path\""))
        #expect(text.contains("\"environments\""))
    }

    @Test func brokenFileDoesNotCrashAndIsKept() throws {
        let dir = tempDir()
        let file = dir.appendingPathComponent("projects.json")
        try "{ not json".write(to: file, atomically: true, encoding: .utf8)
        let store = ProjectStore(fileURL: file)
        let out = store.load()
        #expect(out.registry.projects.isEmpty)
        #expect(out.warning != nil)
        // 옮겨 두었으니 저장해도 원본을 잃지 않는다.
        #expect(out.writable)
        // 원본은 보존되고, 다음 저장이 깨진 파일을 덮어쓰지 않는다.
        let broken = file.appendingPathExtension("broken")
        #expect(try String(contentsOf: broken) == "{ not json")
        try store.save(Registry())
        #expect(store.load().warning == nil)
    }

    @Test func wrongShapeIsTreatedAsBroken() throws {
        let file = tempDir().appendingPathComponent("projects.json")
        try "{\"version\":1,\"projects\":[{\"path\":1}]}".write(to: file, atomically: true, encoding: .utf8)
        #expect(ProjectStore(fileURL: file).load().warning != nil)
    }

    @Test func unreadableFileGivesWarning() throws {
        let file = tempDir().appendingPathComponent("projects.json")
        try "{}".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        let out = ProjectStore(fileURL: file).load()
        #expect(out.registry.projects.isEmpty)
        #expect(out.warning != nil)
        // 읽지 못한 원본을 빈 목록으로 덮어쓰면 등록을 잃는다.
        #expect(!out.writable)
    }

    @Test func newerVersionIsNotOverwrittenSilently() throws {
        let file = tempDir().appendingPathComponent("projects.json")
        try "{\"version\":99,\"projects\":[]}".write(to: file, atomically: true, encoding: .utf8)
        let out = ProjectStore(fileURL: file).load()
        #expect(out.warning != nil)
        #expect(!out.writable)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func brokenFileThatCannotBeMovedIsNotWritable() throws {
        let dir = tempDir()
        let file = dir.appendingPathComponent("projects.json")
        try "{ not json".write(to: file, atomically: true, encoding: .utf8)
        // 폴더를 읽기 전용으로 두면 파일은 읽히지만 .broken으로 옮길 수 없다.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }
        let out = ProjectStore(fileURL: file).load()
        #expect(out.registry.projects.isEmpty)
        #expect(out.warning?.contains("원본을 옮기지 못했습니다") == true)
        #expect(!out.writable)
        #expect(try String(contentsOf: file) == "{ not json")
    }

    @Test func defaultFileSitsNextToHistory() {
        let base = AppPaths.defaultBase
        #expect(ProjectStore.defaultFileURL.path == base.appendingPathComponent("projects.json").path)
        #expect(ProjectStore.defaultFileURL.path.hasSuffix("Library/Application Support/pytest-menu-helper/projects.json"))
        #expect(AppPaths(base: base).projectsFile.deletingLastPathComponent().path
                == AppPaths(base: base).historyFile.deletingLastPathComponent().path)
    }

    @Test func projectNameIsLastPathComponent() {
        #expect(Project(path: "/Users/a/work/my-api").name == "my-api")
        #expect(defaultEnvironmentName(forPython: "/Users/a/.venvs/pmh-3.13/bin/python") == "pmh-3.13")
    }

    @Test func candidatesFindProjectVenvAndHomeVenvs() throws {
        let home = tempDir(), project = tempDir()
        func makePython(_ base: URL, _ rel: String) throws {
            let f = base.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "#!/bin/sh\n".write(to: f, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        }
        try makePython(project, ".venv/bin/python")
        try makePython(home, ".venvs/b/bin/python")
        try makePython(home, ".venvs/a/bin/python")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".venvs/empty"), withIntermediateDirectories: true)
        let found = PythonCandidates.find(projectPath: project.path, homeDirectory: home.path)
        #expect(found.map(\.label) == ["프로젝트 .venv", "~/.venvs/a", "~/.venvs/b"])
    }

    private func makePython(_ base: URL, _ environment: String) throws {
        let f = base.appendingPathComponent("\(environment)/bin/python")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
    }

    private func writeCondaList(_ home: URL, _ lines: [String]) throws {
        let dir = home.appendingPathComponent(".conda")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try lines.joined(separator: "\n").write(to: dir.appendingPathComponent("environments.txt"),
                                               atomically: true, encoding: .utf8)
    }

    @Test func candidatesFindEveryToolInOrder() throws {
        let home = tempDir(), project = tempDir()
        for name in ["env", "venv", ".venv"] { try makePython(project, name) }
        for environment in [".pyenv/versions/3.12.1", ".virtualenvs/w", ".local/share/virtualenvs/p-abc",
                            "Library/Caches/pypoetry/virtualenvs/q-py3.12", "conda base/envs/data", "miniconda3",
                            ".venvs/a"] {
            try makePython(home, environment)
        }
        try writeCondaList(home, [home.path + "/conda base/envs/data", "", home.path + "/miniconda3"])
        let found = PythonCandidates.find(projectPath: project.path, homeDirectory: home.path)
        #expect(found.map(\.label) == [
            "프로젝트 .venv", "프로젝트 venv", "프로젝트 env", "~/.venvs/a", "conda: data", "conda: miniconda3",
            "poetry: q-py3.12", "pipenv: p-abc", "~/.virtualenvs/w", "pyenv: 3.12.1"])
        #expect(found[4].path == home.path + "/conda base/envs/data/bin/python")
    }

    @Test func candidatesSkipRemovedCondaEnvironmentsAndPyenvShims() throws {
        let home = tempDir()
        try makePython(home, "conda/envs/live")
        try FileManager.default.createDirectory(at: home.appendingPathComponent("conda/envs/nopython"),
                                                withIntermediateDirectories: true)
        try makePython(home, ".pyenv/shims")
        let shim = home.appendingPathComponent(".pyenv/shims/python")
        try FileManager.default.copyItem(at: home.appendingPathComponent(".pyenv/shims/bin/python"), to: shim)
        try writeCondaList(home, ["", home.path + "/conda/envs/gone", home.path + "/conda/envs/nopython",
                                  home.path + "/conda/envs/live"])
        let found = PythonCandidates.find(projectPath: tempDir().path, homeDirectory: home.path)
        #expect(found.map(\.label) == ["conda: live"])
    }

    @Test func candidatesKeepVenvsSharingOnePython() throws {
        let home = tempDir()
        try makePython(home, "base")
        for name in ["one", "two"] {
            let bin = home.appendingPathComponent(".venvs/\(name)/bin")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(atPath: bin.appendingPathComponent("python").path,
                                                       withDestinationPath: home.path + "/base/bin/python")
        }
        let found = PythonCandidates.find(projectPath: tempDir().path, homeDirectory: home.path)
        #expect(found.map(\.label) == ["~/.venvs/one", "~/.venvs/two"])
    }

    @Test func candidatesDropSymlinkedDuplicateEnvironment() throws {
        let home = tempDir()
        try makePython(home, ".venvs/real")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".virtualenvs"),
                                                withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: home.path + "/.virtualenvs/alias",
                                                   withDestinationPath: home.path + "/.venvs/real")
        try writeCondaList(home, [home.path + "/.venvs/real"])
        let found = PythonCandidates.find(projectPath: tempDir().path, homeDirectory: home.path)
        #expect(found.map(\.label) == ["~/.venvs/real"])
    }
}
