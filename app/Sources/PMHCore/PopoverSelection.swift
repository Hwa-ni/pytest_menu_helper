import Foundation

/// 팝오버가 어느 프로젝트·환경을 보여 줄지 정하는 규칙.
/// 열려 있는 동안 선택은 사용자 동작으로만 바뀐다. build가 정한 값을 곧바로 고정(pin)하지 않으면
/// "실행 중인 환경 따라가기"가 실행이 끝나는 순간 풀려 첫 프로젝트로 튄다.
/// 새로 열 때: 실행 중인 환경, 지난번 선택, 결과가 가장 최근에 정해진 환경, 첫 환경 순.
/// 지난 선택을 지우지 않는다. 실행이 없을 때 다시 열면 보던 프로젝트가 그대로 보여야 한다.
public struct SelectionMemory: Equatable {
    public private(set) var projectID: UUID?
    public private(set) var envID: String?
    /// false인 동안의 고정 값은 앱 시작 직후 첫 계산이 만든 것이라 "지난번에 보던 선택"이 아니다.
    private var shown = false

    public init(projectID: UUID? = nil, envID: String? = nil) {
        self.projectID = projectID; self.envID = envID
    }

    /// 알림·캐릭터 클릭도 먼저 부른다. 처음 여는 것이면 시작 때의 임시 고정을 버리고 기본 선택을 다시 정한다.
    public mutating func beginFreshOpen(registry: Registry, snapshot: RunSnapshot) {
        if !shown { projectID = nil; envID = nil; shown = true }
        // 보던 환경이 아직 돌고 있으면 그대로 둔다. 아니면 [모두 실행] 뒤 가장 나중에 시작한 다른 환경으로 옮긴다.
        if let current = envID, DefaultSelection.isLive(current, snapshot),
           registry.projects.contains(where: { p in p.environments.contains { $0.id == current } }) { return }
        if let live = DefaultSelection.liveEnvID(snapshot),
           let project = registry.projects.first(where: { p in p.environments.contains { $0.id == live } }) {
            projectID = project.id; envID = live
        }
    }

    /// 환경은 그 프로젝트의 기본값으로 돌린다. 다른 프로젝트의 환경 id가 남지 않게 하려는 것이다.
    public mutating func pickProject(_ id: UUID?) { projectID = id; envID = nil; shown = true }

    /// 지금 보이는 프로젝트도 함께 고정한다.
    public mutating func pickEnvironment(_ id: String, shownProjectID: UUID?) {
        projectID = shownProjectID; envID = id; shown = true
    }

    /// 환경 추가 직후에 쓴다.
    public mutating func select(projectID: UUID, envID: String) {
        self.projectID = projectID; self.envID = envID; shown = true
    }

    /// 알림·캐릭터 클릭에 쓴다. 등록에 없으면 아무것도 바꾸지 않는다.
    public mutating func focus(envID: String?, registry: Registry) {
        guard let envID = envID,
              let project = registry.projects.first(where: { p in p.environments.contains { $0.id == envID } }) else { return }
        projectID = project.id; self.envID = envID; shown = true
    }

    /// build를 만들 때마다 부른다.
    public mutating func pin(to state: PopoverState) {
        projectID = state.selectedProjectID
        envID = state.selectedEnvID
    }
}

enum DefaultSelection {
    /// 앱 실행 중 가장 나중에 시작한 것(차례 기다림 제외), 없으면 가장 나중에 시작한 터미널 실행.
    static func liveEnvID(_ snapshot: RunSnapshot) -> String? {
        snapshot.latestActive?.envID ?? snapshot.external.values.max {
            ($0.startedAt ?? .distantPast) < ($1.startedAt ?? .distantPast)
        }?.envID
    }

    /// 앱 실행은 차례 기다림 제외, 터미널 실행 포함.
    static func isLive(_ envID: String, _ snapshot: RunSnapshot) -> Bool {
        if let active = snapshot.actives[envID], !active.isQueued { return true }
        return snapshot.external[envID] != nil
    }

    /// 같은 시각이면 등록 순서가 앞선 환경.
    static func lastFinishedEnvID(in envs: [PMHEnvironment], _ snapshot: RunSnapshot) -> String? {
        var best: (id: String, at: Date)?
        for env in envs {
            guard let at = snapshot.finishedAt[env.id] else { continue }
            if best == nil || at > best!.at { best = (env.id, at) }
        }
        return best?.id
    }
}
