import Foundation
import Testing
@testable import PMHCore

@Suite struct RegistryLookupTests {
    private let shared = PMHEnvironment(id: "same", name: "s", pythonPath: "/s/bin/python")
    private let only = PMHEnvironment(id: "b-only", name: "b", pythonPath: "/b/bin/python")

    @Test func projectByID() {
        let a = Project(path: "/a"), b = Project(path: "/b")
        let registry = Registry(projects: [a, b])
        #expect(registry.project(id: b.id) == b)
        #expect(registry.project(id: UUID()) == nil)
        #expect(registry.project(id: nil) == nil)
    }

    /// EnvironmentIndex와 같은 규칙이어야 캐릭터·알림·팝오버가 같은 프로젝트를 가리킨다.
    @Test func sharedEnvironmentIDBelongsToFirstRegisteredProject() {
        let a = Project(path: "/a", environments: [shared])
        let b = Project(path: "/b", environments: [only, shared])
        let registry = Registry(projects: [a, b])
        #expect(registry.project(containing: "same")?.id == a.id)
        #expect(registry.environmentIndex()["same"]?.project.id == a.id)
        #expect(registry.project(containing: "b-only")?.id == b.id)
        #expect(registry.project(containing: "none") == nil)
        #expect(registry.project(containing: nil) == nil)
    }

    @Test func environmentByID() {
        let p = Project(path: "/p", environments: [only, shared])
        #expect(p.environment(id: "same") == shared)
        #expect(p.environment(id: "x") == nil)
        #expect(p.environment(id: nil) == nil)
    }
}
