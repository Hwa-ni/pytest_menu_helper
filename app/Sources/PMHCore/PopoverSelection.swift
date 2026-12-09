import Foundation

/// 팝오버가 어느 프로젝트·환경을 보여 줄지 정하는 규칙(순수 값).
/// 화면(PopoverViewModel)은 이 값을 들고 있다가 ResultPresentation.build에 넘기기만 한다.
///
/// 규칙
/// 1. 팝오버가 열려 있는 동안 선택은 사용자의 동작(프로젝트·환경 고르기, 환경 추가)으로만 바뀐다.
///    실행이 끝나거나 다른 상태가 바뀌어도 바뀌지 않는다. 그래서 build가 정한 값을 곧바로 고정(pin)한다.
///    고정하지 않으면 "실행 중인 환경 따라가기"가 실행이 끝나는 순간 풀려 첫 프로젝트로 튄다.
/// 2. 아이콘으로 새로 열 때(beginFreshOpen)의 우선순위:
///    지금 실행 중인 환경 > 지난번에 보던 선택(등록에 아직 있을 때) > 결과가 가장 최근에 정해진 환경(앱·터미널 모두) > 첫 프로젝트의 첫 환경.
///    지난 선택을 지우지 않는 이유: 실행이 없을 때 다시 열어도 사용자가 보던 프로젝트가 첫 프로젝트로 돌아가면 안 된다.
public struct SelectionMemory: Equatable {
    public private(set) var projectID: UUID?
    public private(set) var envID: String?
    /// 팝오버가 한 번이라도 열려 보였거나 사용자가 직접 고른 적이 있는지.
    /// false인 동안의 고정 값은 앱 시작 직후 첫 계산이 만든 것이라 "지난번에 보던 선택"이 아니다.
    private var shown = false

    public init(projectID: UUID? = nil, envID: String? = nil) {
        self.projectID = projectID; self.envID = envID
    }

    /// 아이콘을 눌러 새로 열 때(알림·캐릭터 클릭도 먼저 부른다). 지난 선택은 남기고, 지금 돌고 있는 환경이 있으면 그 환경으로 덮어쓴다.
    /// - Parameters: registry(등록 정보), snapshot(합친 실행 상태).
    /// 처음 여는 것이면 시작 때의 임시 고정을 버려 기본 선택(최근 결과, 첫 환경)을 다시 정하게 한다.
    public mutating func beginFreshOpen(registry: Registry, snapshot: RunSnapshot) {
        if !shown { projectID = nil; envID = nil; shown = true }
        // 보던 환경이 아직 돌고 있으면 그대로 둔다. 없으면 [모두 실행] 뒤 다시 열 때 가장 나중에 시작한 다른 환경으로 옮겨 간다.
        if let current = envID, DefaultSelection.isLive(current, snapshot),
           registry.projects.contains(where: { p in p.environments.contains { $0.id == current } }) { return }
        if let live = DefaultSelection.liveEnvID(snapshot),
           let project = registry.projects.first(where: { p in p.environments.contains { $0.id == live } }) {
            projectID = project.id; envID = live
        }
    }

    /// 프로젝트를 고른다. 환경은 그 프로젝트의 기본값으로 돌린다(다른 프로젝트의 환경 id가 남지 않게).
    public mutating func pickProject(_ id: UUID?) { projectID = id; envID = nil; shown = true }

    /// 환경을 고른다. 지금 보이는 프로젝트를 함께 고정한다.
    public mutating func pickEnvironment(_ id: String, shownProjectID: UUID?) {
        projectID = shownProjectID; envID = id; shown = true
    }

    /// 프로젝트와 환경을 함께 정한다(환경 추가 직후).
    public mutating func select(projectID: UUID, envID: String) {
        self.projectID = projectID; self.envID = envID; shown = true
    }

    /// 환경 id가 속한 프로젝트와 함께 고른다(알림·캐릭터 클릭). 등록에 없으면 아무것도 바꾸지 않는다.
    public mutating func focus(envID: String?, registry: Registry) {
        guard let envID = envID,
              let project = registry.projects.first(where: { p in p.environments.contains { $0.id == envID } }) else { return }
        projectID = project.id; self.envID = envID; shown = true
    }

    /// 화면에 실제로 보이는 선택을 고정한다. build를 만들 때마다 부른다.
    public mutating func pin(to state: PopoverState) {
        projectID = state.selectedProjectID
        envID = state.selectedEnvID
    }
}

/// build가 쓰는 기본 선택 후보. 앱이 따로 쓰지 않는다.
enum DefaultSelection {
    /// 지금 돌고 있는 환경: 앱 실행 중 가장 나중에 시작한 것(차례 기다림 제외), 없으면 가장 나중에 시작한 터미널 실행.
    static func liveEnvID(_ snapshot: RunSnapshot) -> String? {
        snapshot.latestActive?.envID ?? snapshot.external.values.max {
            ($0.startedAt ?? .distantPast) < ($1.startedAt ?? .distantPast)
        }?.envID
    }

    /// 이 환경이 지금 돌고 있는지(앱 실행은 차례 기다림 제외, 터미널 실행 포함).
    static func isLive(_ envID: String, _ snapshot: RunSnapshot) -> Bool {
        if let active = snapshot.actives[envID], !active.isQueued { return true }
        return snapshot.external[envID] != nil
    }

    /// 주어진 환경들 중 결과가 가장 최근에 정해진 환경. 같은 시각이면 앞선 환경(등록 순서).
    static func lastFinishedEnvID(in envs: [PMHEnvironment], _ snapshot: RunSnapshot) -> String? {
        var best: (id: String, at: Date)?
        for env in envs {
            guard let at = snapshot.finishedAt[env.id] else { continue }
            if best == nil || at > best!.at { best = (env.id, at) }
        }
        return best?.id
    }
}
