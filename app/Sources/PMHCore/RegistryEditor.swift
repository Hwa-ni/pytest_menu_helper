// 등록 변경(프로젝트·환경 추가와 제거)의 규칙. AppDelegate가 들고 있던 판단을 테스트할 수 있게 여기 둔다.
// 저장과 검사 다시 시작은 부르는 쪽이 한다.

import Foundation

public enum RegistryEdit: Equatable {
    /// removedEnvIDs는 부르는 쪽이 검사 결과를 지울 환경이다.
    case changed(Registry, removedEnvIDs: [String])
    /// 실행 중(차례 기다림 포함)이라 막았다. 화면 갱신 전에 눌렸을 때 생긴다.
    case blocked(String)
    /// 대상이 등록에 없다. 아무것도 하지 않는다.
    case notFound
}

public enum RegistryEditor {
    /// 같은 경로가 이미 있으면 등록을 바꾸지 않고 그 프로젝트 id를 돌려준다(added가 false). 경로는 글자 그대로 비교한다.
    public static func addProject(path: String, to registry: Registry,
                                  id: UUID = UUID()) -> (registry: Registry, projectID: UUID, added: Bool) {
        if let existing = registry.projects.first(where: { $0.path == path }) {
            return (registry, existing.id, false)
        }
        var next = registry
        next.projects.append(Project(id: id, path: path))
        return (next, id, true)
    }

    /// 프로젝트가 없거나 그 프로젝트에 같은 Python 경로가 이미 있으면 nil.
    /// 폼에서도 확인하지만 그사이 등록이 바뀌었을 수 있어 여기서 한 번 더 본다.
    public static func addEnvironment(pythonPath: String, name: String, to projectID: UUID, in registry: Registry,
                                      id: String? = nil)
        -> (registry: Registry, environment: PMHEnvironment)? {
        guard let index = registry.projects.firstIndex(where: { $0.id == projectID }),
              !registry.projects[index].environments.contains(where: { $0.pythonPath == pythonPath }) else { return nil }
        // id가 없으면 PMHEnvironment의 기본 id 규칙을 쓴다.
        let env = id.map { PMHEnvironment(id: $0, name: name, pythonPath: pythonPath) }
            ?? PMHEnvironment(name: name, pythonPath: pythonPath)
        var next = registry
        next.projects[index].environments.append(env)
        return (next, env)
    }

    /// 프로젝트를 먼저 찾고, 그 환경 중 하나라도 실행 중이면 막는다.
    /// activeEnvIDs는 화면 값이 아니라 컨트롤러의 지금 상태(차례 기다림 포함)를 넘긴다.
    public static func removeProject(_ id: UUID, from registry: Registry, activeEnvIDs: Set<String>) -> RegistryEdit {
        guard let project = registry.project(id: id) else { return .notFound }
        if let reason = ManagementPresentation.projectRemovalBlockedReason(project, activeEnvIDs: activeEnvIDs) {
            return .blocked(reason)
        }
        var next = registry
        next.projects.removeAll { $0.id == id }
        return .changed(next, removedEnvIDs: project.environments.map(\.id))
    }

    /// 실행 중인지 먼저 본다(프로젝트를 찾기 전). 프로젝트가 있으면 환경이 이미 없어도 .changed다.
    public static func removeEnvironment(_ envID: String, from projectID: UUID, in registry: Registry,
                                         activeEnvIDs: Set<String>) -> RegistryEdit {
        if let reason = ManagementPresentation.environmentRemovalBlockedReason(envID: envID, activeEnvIDs: activeEnvIDs) {
            return .blocked(reason)
        }
        guard let index = registry.projects.firstIndex(where: { $0.id == projectID }) else { return .notFound }
        var next = registry
        next.projects[index].environments.removeAll { $0.id == envID }
        return .changed(next, removedEnvIDs: [envID])
    }
}
