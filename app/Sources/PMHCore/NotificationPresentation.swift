// 완료 알림의 판단과 문구를 만드는 순수 코드. 알림 센터에 넣기와 권한 요청은 PMHApp/Notifier.swift가 한다.
// 제목의 결과 문구는 팝오버 행 문구와 같은 함수로 만든다. 다른 말로 부르면 "알림은 실패인데 팝오버는 미완료" 같은 혼란이 생긴다.
// 사용자가 직접 멈춘 실행은 보내지 않는다. 멈춘 사람이 이미 안다.
// [모두 실행] 묶음(환경 2개 이상)은 다 끝난 뒤 요약 1건만 보내고, 묶음의 실행 ID는 모두 처리한 것으로 넣는다.

import Foundation

/// PMHCore는 UserNotifications를 쓰지 않아 UNAuthorizationStatus를 옮긴 값이다.
public enum NotificationAuthorization: String, Equatable {
    /// 이때만 앱이 권한을 요청한다.
    case notDetermined
    /// 시스템 설정에서 꺼짐 포함.
    case denied
    case authorized
    /// 조용히 알림 센터에만 쌓인다. 보내는 데는 문제없다.
    case provisional
    /// 이 앱에서는 나오지 않지만 값 목록을 빠짐없이 옮긴다.
    case ephemeral
    /// 아직 읽지 않았거나 macOS가 새 값을 추가한 경우.
    case unknown

    /// notDetermined·unknown은 넣어도 UNErrorDomain 1(허용 안 됨)로 실패한다.
    public var allowsDelivery: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined, .denied, .unknown: return false
        }
    }
}

public struct CompletionNotice: Equatable {
    /// 실행 ID를 그대로 쓴다. 같은 ID로 다시 넣으면 알림 센터가 덮어써 중복이 생기지 않는다.
    public var identifier: String
    public var envID: String
    public var title: String
    /// 둘째 줄은 실패가 있을 때만.
    public var body: String
    /// 묶음 요약 알림만 true다.
    public var showsComparison: Bool = false
    /// 낱개 알림은 [identifier], 묶음 요약은 묶음 ID와 묶음의 실행 ID 모두. 비어 있으면 [identifier]로 본다.
    public var coveredRunIDs: [String] = []
}

public enum NotificationDecision: Equatable {
    case send(CompletionNotice)
    /// reason은 로그에 그대로 남길 짧은 이유. 묶음 결정이면 runID는 묶음 ID, covered는 묶음의 실행 ID 전체다.
    case skip(runID: String, envID: String, reason: String, covered: [String] = [])

    /// 묶음이면 묶음 ID. 로그에 남기는 값이다.
    public var runID: String {
        switch self {
        case .send(let notice): return notice.identifier
        case .skip(let runID, _, _, _): return runID
        }
    }

    /// 묶음의 실행 ID까지 넣는다. 묶음이 정리된 뒤에도 그 결과가 남아 있으면 낱개 규칙이 새 결과로 보고 한 번 더 보낸다.
    public var handledIDs: [String] {
        switch self {
        case .send(let notice): return [notice.identifier] + notice.coveredRunIDs
        case .skip(let runID, _, _, let covered): return [runID] + covered
        }
    }
}

public enum NotificationPresentation {
    /// 로그 검증에서 이 문구를 찾는다.
    public static let interruptedReason = "중단"
    public static let disabledReason = "완료 알림 꺼짐"
    /// 앱 이름은 시스템 설정 알림 목록의 표시 이름(CFBundleDisplayName)과 맞춘다.
    public static let deniedNotice = "알림이 꺼져 있습니다. 시스템 설정 > 알림 > pytest Menu Helper에서 허용하세요."

    /// 보낼 결과면 nil. 사용자가 직접 멈춘 실행만 보내지 않는다: 집계 상태 interrupted(■ 중지, Ctrl+C),
    /// 미완료 중 stopped(■를 눌렀지만 제때 안 멈춰 앱이 강제로 끝냄).
    /// 외부 kill -9나 터미널 닫힘으로 끝난 미완료는 예상하지 못한 끝남이라 보낸다.
    public static func skipReason(_ outcome: RunOutcome) -> String? {
        switch outcome {
        case .finished(let s) where s.verdict == nil && s.state == "interrupted": return interruptedReason
        case .incomplete(_, let stopped, _, _) where stopped: return interruptedReason
        default: return nil
        }
    }

    /// elapsed를 모르면 본문에서 시간을 뺀다. 터미널 결과면 제목 끝에 " · 터미널"을 붙인다.
    public static func notice(runID: String, project: Project, env: PMHEnvironment, outcome: RunOutcome,
                              elapsed: TimeInterval?, source: RunSource?) -> CompletionNotice {
        // 출처 표시는 이름 뒤에 붙인다. "실패 1 · fastapi_demo / pmh-3.13 · 터미널"이 더 읽기 쉽다.
        let head = ResultPresentation.outcomeStatus(outcome).text
        var title = "\(head) · \(project.name) / \(env.name)"
        if source == .terminal { title += " · " + RunSource.terminal.label }

        // 건수가 없는 결과는 결과 제목 전체를 쓴다. 머리말만 남기면 이유가 사라진다.
        var first: String
        switch outcome {
        case .finished(let s): first = s.countsText
        default: first = outcome.title
        }
        if let elapsed = elapsed { first += " · " + ResultPresentation.formatElapsed(elapsed) }

        var lines = [first]
        // 팝오버 실패 목록과 같은 함수라 순서도 같다. 미완료 항목은 실패가 아니라 넣지 않는다.
        if case .finished(let s) = outcome {
            let failed = ResultPresentation.failureEntries(s).filter { $0.tone == .failed }
            if let top = failed.first {
                lines.append(failed.count > 1 ? "\(top.title) 외 \(failed.count - 1)건" : top.title)
            }
        }
        return CompletionNotice(identifier: runID, envID: env.id, title: title, body: lines.joined(separator: "\n"))
    }

    /// 등록에 없는 환경의 결과는 무시한다. 실행 ID를 모르는 결과(이전 형식 값)는 한 번만 보낸다는 약속을 지킬 수 없어 보내지 않는다.
    /// 토글이 꺼져 있어도 "보내지 않음"으로 결정해 처리한 것으로 남긴다. 그래야 나중에 켰을 때 지난 결과가 한꺼번에 오지 않는다.
    /// 묶음에 든 실행 ID는 낱개로 결정하지 않고 묶음이 끝날 때 요약 결정 하나로 처리한다.
    /// 반환 순서는 낱개 결정(등록 순서) 다음에 묶음 결정(시작 시각 순).
    public static func decisions(registry: Registry, snapshot: RunSnapshot, handled: Set<String>,
                                 enabled: Bool) -> [NotificationDecision] {
        var result: [NotificationDecision] = []
        var seen = handled
        // 끝나지 않은 묶음의 실행도 넣는다. 먼저 끝난 환경에 낱개 알림이 나가면 "묶음은 요약 1건"이 깨진다.
        let groups = snapshot.batches.filter { isGroup($0.value) }
        let covered = Set(groups.values.flatMap { $0.runIDs.values })
        for project in registry.projects {
            for env in project.environments {
                guard let outcome = snapshot.results[env.id], let runID = snapshot.runIDs[env.id],
                      !seen.contains(runID), !covered.contains(runID) else { continue }
                seen.insert(runID)
                if !enabled {
                    result.append(.skip(runID: runID, envID: env.id, reason: disabledReason))
                } else if let reason = skipReason(outcome) {
                    result.append(.skip(runID: runID, envID: env.id, reason: reason))
                } else {
                    result.append(.send(notice(runID: runID, project: project, env: env, outcome: outcome,
                                               elapsed: snapshot.elapsed[env.id], source: snapshot.sources[env.id])))
                }
            }
        }
        result += batchDecisions(registry: registry, snapshot: snapshot, groups: groups, handled: seen, enabled: enabled)
        return result
    }

    // MARK: 묶음 요약

    /// 환경이 1개뿐인 묶음은 낱개 규칙을 따른다. 환경 이름과 건수가 보이는 낱개 알림이 더 많은 것을 알려 준다.
    /// 환경 2개 이상 기준은 캐릭터(CharacterPresentation.isGroup)와 같다. 캐릭터는 등록에 남은 환경이 있는지도 본다.
    static func isGroup(_ batch: BatchState) -> Bool { batch.envIDs.count >= 2 }

    /// 요약 본문 한 칸. outcome은 사용자가 멈춘 환경이면 nil일 수 있다.
    struct BatchMember {
        var envID: String
        var name: String
        var text: String
        var stopped: Bool
        var outcome: RunOutcome?
    }

    /// 사용자가 멈춘 환경은 "중단됨", 그 밖은 팝오버 행 문구와 같은 말. 이 묶음이 낸 결과가 아니면 nil.
    static func batchMember(envID: String, name: String, batchID: String, batch: BatchState,
                            snapshot: RunSnapshot) -> BatchMember? {
        if batch.cancelledEnvIDs.contains(envID) {
            return BatchMember(envID: envID, name: name, text: "중단됨", stopped: true, outcome: nil)
        }
        guard snapshot.batchIDs[envID] == batchID, snapshot.runIDs[envID] == batch.runIDs[envID],
              let outcome = snapshot.results[envID] else { return nil }
        if skipReason(outcome) != nil {
            return BatchMember(envID: envID, name: name, text: "중단됨", stopped: true, outcome: outcome)
        }
        return BatchMember(envID: envID, name: name, text: ResultPresentation.outcomeStatus(outcome).text,
                           stopped: false, outcome: outcome)
    }

    /// 아직 끝나지 않은 묶음은 건너뛴다(다음 상태에서 다시 본다). 시작 시각 순, 같으면 묶음 id 순.
    static func batchDecisions(registry: Registry, snapshot: RunSnapshot, groups: [String: BatchState],
                               handled: Set<String>, enabled: Bool) -> [NotificationDecision] {
        let index = registry.environmentIndex()
        return groups.sorted { ($0.value.startedAt, $0.key) < ($1.value.startedAt, $1.key) }
            .filter { $0.value.isFinished && !handled.contains($0.key) }
            .compactMap { batchDecision(batchID: $0.key, batch: $0.value, registry: registry, index: index,
                                        snapshot: snapshot, enabled: enabled) }
    }

    /// 끝난 묶음 하나의 결정. 등록에서 빠진 환경은 알릴 대상이 없어 빼고, 모두 빠졌으면 결정하지 않는다(nil).
    /// 토글이 꺼져 있으면 처리만 한다.
    static func batchDecision(batchID: String, batch: BatchState, registry: Registry, index: EnvironmentIndex,
                              snapshot: RunSnapshot, enabled: Bool) -> NotificationDecision? {
        let memberIDs = batch.envIDs.filter { index.contains($0) }
        guard let firstEnv = memberIDs.first, let firstEntry = index[firstEnv] else { return nil }
        let covered = batch.envIDs.compactMap { batch.runIDs[$0] }
        if !enabled {
            return .skip(runID: batchID, envID: firstEnv, reason: disabledReason, covered: covered)
        }
        let members = memberIDs.compactMap {
            batchMember(envID: $0, name: index[$0]!.env.name, batchID: batchID, batch: batch, snapshot: snapshot)
        }
        // 모두 사용자가 멈췄거나 이 묶음 결과가 하나도 남지 않았으면 요약할 것이 없어 보내지 않는다.
        if members.allSatisfy(\.stopped) {
            return .skip(runID: batchID, envID: firstEnv, reason: interruptedReason, covered: covered)
        }
        let poses = members.map { $0.outcome.map(CharacterPresentation.pose(for:)) }
        // 누르면 이 환경과 환경 비교 절을 보인다.
        let focus = CharacterPresentation.batchFocus(envIDs: members.map(\.envID), poses: poses) ?? firstEnv
        let project = registry.projects.first { $0.path == batch.projectPath } ?? firstEntry.project
        let body = members.map { "\($0.name) \($0.text)" }.joined(separator: " · ")
        return .send(CompletionNotice(identifier: batchID, envID: focus,
                                      title: "\(batchHeadline(poses: poses)) · \(project.name)",
                                      body: body, showsComparison: true, coveredRunIDs: covered))
    }

    /// 실패를 캐릭터와 같은 기준(pose == .failure)으로 센다. 알림은 "실패"인데 캐릭터는 갸웃이면 같은 결과를 다르게 부른다.
    static func batchHeadline(poses: [CharacterPose?]) -> String {
        let total = poses.count
        let failed = poses.filter { $0 == .failure }.count
        let passed = poses.filter { $0 == .success }.count
        if failed > 0 { return "\(total)개 환경 중 \(failed)개 실패" }
        if passed == total { return "\(total)개 환경 통과" }
        return "\(total)개 환경 중 \(passed)개 통과"
    }

    /// 거부(denied)일 때만 보인다. notDetermined는 앱이 곧 요청하고 unknown은 아직 읽기 전이라,
    /// 안내를 띄우면 잠깐 깜빡이는 잘못된 경고가 된다.
    public static func permissionNotice(enabled: Bool, authorization: NotificationAuthorization) -> String? {
        enabled && authorization == .denied ? deniedNotice : nil
    }
}
