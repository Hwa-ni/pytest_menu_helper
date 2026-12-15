import Foundation
import Testing
@testable import PMHCore

private struct SaveFailed: LocalizedError { var errorDescription: String? { "디스크 꽉 참" } }

private let env = PMHEnvironment(id: "e1", name: "pmh-3.13", pythonPath: "/v/bin/python")

private func registry() -> Registry { Registry(projects: [Project(path: "/p", environments: [env])]) }

private func finished(_ runID: String, at seconds: TimeInterval) -> RunSnapshot {
    var s = RunSnapshot()
    s.results["e1"] = .finished(RunSummary(state: "completed", verdict: "passed", exitCode: 0, counts: ["passed": 1]))
    s.runIDs["e1"] = runID
    s.finishedAt["e1"] = t(seconds)
    return s
}

private func loaded(writable: Bool, warning: String? = nil) -> HistoryLoadOutcome {
    HistoryLoadOutcome(history: RunHistory(), warning: warning, writable: writable)
}

@Suite struct HistoryKeeperTests {
    @Test func savesOnlyWhenSomethingWasAdded() {
        var saved: [RunHistory] = []
        var keeper = HistoryKeeper(loaded: loaded(writable: true)) { saved.append($0) }
        #expect(keeper.record(registry: registry(), snapshot: RunSnapshot()).isEmpty)
        #expect(saved.isEmpty)
        let added = keeper.record(registry: registry(), snapshot: finished("r1", at: 1))
        #expect(added.map(\.runID) == ["r1"])
        #expect(saved.map { $0.runs.map(\.runID) } == [["r1"]])
        // 같은 실행 ID는 다시 기록하지 않아 저장도 하지 않는다.
        #expect(keeper.record(registry: registry(), snapshot: finished("r1", at: 1)).isEmpty)
        #expect(saved.count == 1)
        #expect(keeper.saving)
    }

    /// 읽지 못한 원본이나 더 새로운 버전은 덮어쓰지 않는다. 기록은 메모리에는 남는다.
    @Test func notWritableKeepsInMemoryButNeverSaves() {
        var saveCalls = 0
        var keeper = HistoryKeeper(loaded: loaded(writable: false, warning: "읽지 못함")) { _ in saveCalls += 1 }
        keeper.record(registry: registry(), snapshot: finished("r1", at: 1))
        #expect(saveCalls == 0)
        #expect(keeper.history.runs.map(\.runID) == ["r1"])
        #expect(keeper.loadWarning == "읽지 못함")
        #expect(keeper.saveError == nil)
        #expect(!keeper.saveStatus.writable && !keeper.saving)
    }

    @Test func failureKeepsErrorUntilNextSuccess() {
        var fail = true
        var keeper = HistoryKeeper(loaded: loaded(writable: true)) { _ in if fail { throw SaveFailed() } }
        keeper.record(registry: registry(), snapshot: finished("r1", at: 1))
        #expect(keeper.saveError == "실행 이력을 저장하지 못했습니다: 디스크 꽉 참")
        #expect(!keeper.saving)
        #expect(keeper.history.runs.count == 1)
        // 새 기록이 없으면 다시 저장하지 않아 문구도 그대로다.
        keeper.record(registry: registry(), snapshot: finished("r1", at: 1))
        #expect(keeper.saveError != nil)
        fail = false
        keeper.record(registry: registry(), snapshot: finished("r2", at: 2))
        #expect(keeper.saveError == nil)
        #expect(keeper.saving)
        #expect(keeper.history.runs.map(\.runID) == ["r1", "r2"])
    }

    @Test func storeInitLoadsAndSavesToFile() throws {
        let file = tempDir().appendingPathComponent("history.json")
        var keeper = HistoryKeeper(store: HistoryStore(fileURL: file))
        #expect(keeper.saveStatus.writable && keeper.loadWarning == nil)
        keeper.record(registry: registry(), snapshot: finished("r1", at: 1))
        #expect(HistoryStore(fileURL: file).load().history.runs.map(\.runID) == ["r1"])
    }

    @Test func saveStatusSkipsWhenNotWritable() {
        var status = SaveStatus(writable: false)
        var called = false
        status.attempt(failurePrefix: "x") { called = true }
        #expect(!called && status.error == nil)
    }
}

@Suite struct RegistryEditorTests {
    @Test func addProjectReusesSamePath() {
        let existing = Project(path: "/work/api")
        let reg = Registry(projects: [existing])
        let same = RegistryEditor.addProject(path: "/work/api", to: reg)
        #expect(!same.added && same.projectID == existing.id && same.registry == reg)
        let id = UUID()
        let new = RegistryEditor.addProject(path: "/work/other", to: reg, id: id)
        #expect(new.added && new.projectID == id)
        #expect(new.registry.projects.map(\.path) == ["/work/api", "/work/other"])
        // 끝의 "/"까지 글자 그대로 비교한다(지금 동작).
        #expect(RegistryEditor.addProject(path: "/work/api/", to: reg).added)
    }

    @Test func addEnvironmentRejectsDuplicatePythonInSameProjectOnly() {
        let a = Project(path: "/a", environments: [env]), b = Project(path: "/b")
        let reg = Registry(projects: [a, b])
        #expect(RegistryEditor.addEnvironment(pythonPath: env.pythonPath, name: "dup", to: a.id, in: reg) == nil)
        #expect(RegistryEditor.addEnvironment(pythonPath: "/x", name: "x", to: UUID(), in: reg) == nil)
        let added = RegistryEditor.addEnvironment(pythonPath: env.pythonPath, name: "same python", to: b.id, in: reg, id: "new")
        #expect(added?.environment == PMHEnvironment(id: "new", name: "same python", pythonPath: env.pythonPath))
        #expect(added?.registry.project(id: b.id)?.environments.map(\.id) == ["new"])
        #expect(added?.registry.project(id: a.id) == a)
    }

    @Test func removeProjectBlockedWhileAnyEnvironmentIsActive() {
        let other = PMHEnvironment(id: "e2", name: "b", pythonPath: "/b/bin/python")
        let p = Project(path: "/p", environments: [env, other]), q = Project(path: "/q")
        let reg = Registry(projects: [p, q])
        #expect(RegistryEditor.removeProject(p.id, from: reg, activeEnvIDs: ["e2"])
                == .blocked(ManagementPresentation.removeBlockedReason))
        #expect(RegistryEditor.removeProject(UUID(), from: reg, activeEnvIDs: ["e2"]) == .notFound)
        #expect(RegistryEditor.removeProject(p.id, from: reg, activeEnvIDs: ["elsewhere"])
                == .changed(Registry(projects: [q]), removedEnvIDs: ["e1", "e2"]))
    }

    @Test func removeEnvironmentChecksActiveBeforeLookingUpProject() {
        let p = Project(path: "/p", environments: [env])
        let reg = Registry(projects: [p])
        #expect(RegistryEditor.removeEnvironment("e1", from: p.id, in: reg, activeEnvIDs: ["e1"])
                == .blocked(ManagementPresentation.removeBlockedReason))
        // 프로젝트가 없어도 실행 중이면 막힘이 먼저다(AppDelegate와 같은 순서).
        #expect(RegistryEditor.removeEnvironment("e1", from: UUID(), in: reg, activeEnvIDs: ["e1"])
                == .blocked(ManagementPresentation.removeBlockedReason))
        #expect(RegistryEditor.removeEnvironment("e1", from: UUID(), in: reg, activeEnvIDs: []) == .notFound)
        var expected = reg
        expected.projects[0].environments = []
        #expect(RegistryEditor.removeEnvironment("e1", from: p.id, in: reg, activeEnvIDs: [])
                == .changed(expected, removedEnvIDs: ["e1"]))
        #expect(RegistryEditor.removeEnvironment("gone", from: p.id, in: reg, activeEnvIDs: [])
                == .changed(reg, removedEnvIDs: ["gone"]))
    }
}
