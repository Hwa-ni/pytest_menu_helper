// 12단계 캐릭터 재생: 한 실행의 테스트를 실행된 순서대로 캐릭터가 하나씩 보여 주는 계획과 프레임 계산(순수 코드).
// 재생은 "실행 순서와 판정"이지 테스트가 어느 함수를 불렀는지가 아니다. 도움말에 "(호출 경로 아님)"을 늘 넣는다.
// 새 에셋 없이 기존 5개 포즈만 쓴다. 단계마다 key가 바뀌어 넘어짐·점프가 테스트마다 처음부터 다시 재생된다.

import Foundation

public struct ReplayStep: Equatable {
    /// steps 배열 위치(0부터). 글씨에는 +1로 보인다.
    public var index: Int
    public var caseID: String
    public var nodeid: String
    /// 맵에서 강조할 노드. 맞추지 못한 테스트면 nil.
    public var nodeID: String?
    public var cell: ComparisonCell
    public var pose: CharacterPose
}

/// Int는 steps 배열 위치.
public enum ReplayFrame: Equatable { case moving(Int), showing(Int), ending, finished }

public struct ReplayPlan: Equatable {
    public var runID: String
    public var envID: String
    public var envName: String
    public var steps: [ReplayStep]
    public var notRunCount: Int
    public var endPose: CharacterPose
    public var endLabel: String
    public var moveDuration: TimeInterval
    public var showDuration: TimeInterval
    public var endHold: TimeInterval
    public var endingStart: TimeInterval
    public var totalDuration: TimeInterval

    public var stepDuration: TimeInterval { moveDuration + showDuration }

    /// 시계는 앱 타이머가 넘기는 경과 초뿐이라 테스트에서 경계를 그대로 확인할 수 있다.
    public func frame(at elapsed: TimeInterval) -> ReplayFrame {
        if elapsed >= totalDuration { return .finished }
        if elapsed >= endingStart || steps.isEmpty { return .ending }
        let t = max(elapsed, 0)
        let i = min(Int(t / stepDuration), steps.count - 1)
        // 부동소수 나눗셈이 경계에서 한 칸 앞으로 떨어질 수 있어 남은 시간으로 다시 본다.
        let within = t - Double(i) * stepDuration
        if within >= stepDuration - 1e-9, i + 1 < steps.count { return .moving(i + 1) }
        return within + 1e-9 < moveDuration ? .moving(i) : .showing(i)
    }
}

public enum MapReplay {
    public static let moveDuration: TimeInterval = 0.5, showDuration: TimeInterval = 1.2, endHold: TimeInterval = 2.5
    public static let maxTotal: TimeInterval = 60, minStep: TimeInterval = 0.4
    public static let stoppedByRunText = "실행이 시작되어 재생을 멈췄습니다."
    static let helpSuffix = "실행 순서 재생(호출 경로 아님)"

    public static func notRunEndText(_ n: Int) -> String { "미실행 \(n)건은 재생하지 않았습니다." }

    /// outcome이 .finished가 아니거나 실행한 테스트가 0건이면 nil.
    public static func plan(runID: String, envID: String, envName: String, outcome: RunOutcome,
                            source: RunSource?, match: MapMatch) -> ReplayPlan? {
        guard case .finished(let summary) = outcome, !match.runOrder.isEmpty else { return nil }
        let steps = match.runOrder.enumerated().map { i, c in
            ReplayStep(index: i, caseID: c.id, nodeid: c.nodeid, nodeID: match.caseNode[c.id], cell: c.cell,
                       pose: pose(for: c.cell))
        }
        let n = Double(steps.count)
        var move = moveDuration, show = showDuration
        // 길면 총 60초에 맞추되 0.4초 아래로는 줄이지 않는다. [건너뛰기]가 있어 상한을 더 낮추지 않는다.
        if n * (moveDuration + showDuration) > maxTotal {
            let per = max(minStep, maxTotal / n)
            move = per * 0.3
            show = per * 0.7
        }
        let endingStart = n * (move + show)
        return ReplayPlan(runID: runID, envID: envID, envName: envName, steps: steps, notRunCount: summary.notRun.count,
                          endPose: CharacterPresentation.pose(for: outcome),
                          endLabel: "재생 끝 · " + ResultPresentation.resultStatusText(outcome, source: source),
                          moveDuration: move, showDuration: show, endHold: endHold,
                          endingStart: endingStart, totalDuration: endingStart + endHold)
    }

    /// 성공 포즈는 통과에서만 나온다(docs/CHARACTER.md 원칙과 같다).
    public static func pose(for cell: ComparisonCell) -> CharacterPose {
        switch cell {
        case .passed: return .success
        case .failed, .error, .collectionError: return .failure
        case .skipped, .xfailed, .xpassed, .incomplete, .notRun, .absent, .other: return .attention
        }
    }

    /// .finished면 nil(실제 상태로 돌아간다).
    public static func characterState(plan: ReplayPlan, frame: ReplayFrame) -> CharacterState? {
        let total = plan.steps.count
        func stepHelp(_ step: ReplayStep) -> String {
            "\(plan.envName) · \(step.nodeid) · \(step.cell.label) · \(helpSuffix)"
        }
        switch frame {
        case .moving(let i):
            let step = plan.steps[i]
            return CharacterState(pose: .running, label: "재생 \(i + 1)/\(total)", envID: plan.envID,
                                  key: "replay:\(plan.runID):\(i + 1):move", help: stepHelp(step))
        case .showing(let i):
            let step = plan.steps[i]
            return CharacterState(pose: step.pose, label: "재생 \(i + 1)/\(total) · \(step.cell.label)",
                                  envID: plan.envID, key: "replay:\(plan.runID):\(i + 1):show", help: stepHelp(step))
        case .ending:
            var help = "\(plan.envName) · \(plan.endLabel) · \(helpSuffix)"
            if plan.notRunCount > 0 { help += "\n" + notRunEndText(plan.notRunCount) }
            return CharacterState(pose: plan.endPose, label: plan.endLabel, envID: plan.envID,
                                  key: "replay:\(plan.runID):end", help: help)
        case .finished:
            return nil
        }
    }

    /// 맵 창 재생 줄. 끝났으면 nil.
    public static func lineText(plan: ReplayPlan, frame: ReplayFrame) -> String? {
        switch frame {
        case .moving(let i), .showing(let i):
            let step = plan.steps[i]
            let text = "재생 중 \(i + 1)/\(plan.steps.count) · \(step.nodeid) · \(step.cell.label)"
            return step.nodeID == nil ? text + MapPresentation.unmatchedSuffix : text
        case .ending:
            return plan.notRunCount > 0 ? "\(plan.endLabel) · \(notRunEndText(plan.notRunCount))" : plan.endLabel
        case .finished:
            return nil
        }
    }

    /// 지금 도는 실행(앱 ▶, 터미널)이 지난 실행의 재생에 가려지면 안 된다.
    public static func resolve(live: CharacterState, replay: CharacterState?) -> (state: CharacterState, stopReplay: Bool) {
        if live.pose == .running { return (live, replay != nil) }
        if let replay = replay { return (replay, false) }
        return (live, false)
    }
}

/// 맵 창이 "지금 재생을 계속해도 되나, 이 스캔 결과를 써도 되나"를 정하는 규칙. 창 코드는 테스트가 없어 판단만 여기 둔다.
public enum MapSessionRules {
    /// 재생을 멈출 이유(로그용). nil이면 계속한다. 설계 4.4: 환경을 바꾸거나 결과의 run_id가 바뀌면 멈춘다.
    /// 등록에서 빠진 환경은 고른 환경이 아직 바뀌기 전이어도 멈춘다. 남기면 캐릭터가 지운 환경의 재생을 계속 보인다.
    public static func replayStopReason(planEnvID: String, planRunID: String?, registry: Registry, projectID: UUID?,
                                        selectedEnvID: String?, currentRunID: String?) -> String? {
        guard let project = registry.projects.first(where: { $0.id == projectID }) else { return "프로젝트 제거됨" }
        if !project.environments.contains(where: { $0.id == planEnvID }) { return "환경 제거됨" }
        if selectedEnvID != planEnvID { return "환경 바뀜" }
        if currentRunID != planRunID { return "관측 결과 바뀜" }
        return nil
    }

    /// 고른 환경이 등록에 없으면 첫 환경으로 바꾼다. changed가 참이면 부르는 쪽이 재생을 멈춘다.
    public static func resolveSelectedEnv(current: String?, envIDs: [String]) -> (envID: String?, changed: Bool) {
        if let current = current, envIDs.contains(current) { return (current, false) }
        let next = envIDs.first
        return (next, next != current)
    }

    /// 스캔을 시작한 경로와 지금 등록 경로가 같을 때만 결과를 쓴다. 그사이 폴더를 다시 지정했으면 옛 폴더의 맵이다.
    /// scan.root(realpath)가 아니라 요청한 경로로 비교한다. /tmp 같은 링크 경로는 realpath와 달라 늘 버려진다.
    public static func scanResultApplies(requestedPath: String, currentPath: String?) -> Bool {
        currentPath == requestedPath
    }

    /// 창이 최소화된 동안 갱신을 건너뛰면 모델이 지난 결과로 남는다. 그 모델로 재생하면 계획은 옛 결과,
    /// 끝 글씨는 새 결과가 되어 어긋난다.
    public static func modelIsCurrent(modelRunID: String?, liveRunID: String?) -> Bool {
        modelRunID == liveRunID
    }
}
