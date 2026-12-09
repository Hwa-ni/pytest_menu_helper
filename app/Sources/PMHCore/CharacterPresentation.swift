// 캐릭터(여우)의 포즈를 정하는 순수 코드, 창 위치 규칙, 캐릭터 HTML 페이지. 창과 애니메이션은 CharacterWindow.swift가 맡는다.
// 판정은 Python 집계기 값을 그대로 옮기고 여기서는 어떤 포즈로 보일지만 정한다. 규칙 전체는 docs/CHARACTER.md.
// 성공 포즈는 verdict "passed"일 때만, 넘어진 포즈는 실패와 수집 오류만. 나머지는 갸웃 포즈와 상태 글씨로 구분한다.
// 상태 글씨는 팝오버 행 문구 함수를 그대로 써서 두 곳이 어긋나지 않게 한다.
// [모두 실행]으로 함께 시작한 환경 2개 이상의 묶음은 묶음 하나로 따른다. 1개뿐이면 환경 이름이 보이는 낱개 문구가 더 낫다.

import Foundation
// minX·intersection 같은 CGRect 계산 함수는 CoreGraphics에 있다. Foundation만으로는 타입 이름만 보인다.
import CoreGraphics

/// rawValue는 HTML 페이지의 템플릿 id(pose-<rawValue>)와 같다.
public enum CharacterPose: String, CaseIterable, Equatable {
    case idle
    /// 반복.
    case running
    /// 반복.
    case success
    /// 한 번 넘어진 뒤 누운 채.
    case failure
    /// 성공도 실패도 아닌 상태. 한 번 기울인 뒤 그대로.
    case attention

    /// 확장자 제외. 빌드 스크립트가 같은 이름으로 앱 번들에 복사한다.
    public var assetName: String {
        switch self {
        case .idle: return "mascot-fox"
        case .running: return "mascot-fox-animated"
        case .success: return "mascot-fox-success"
        case .failure: return "mascot-fox-error"
        case .attention: return "mascot-fox-attention"
        }
    }
}

public struct CharacterState: Equatable {
    public var pose: CharacterPose
    /// 팝오버 행 문구와 같다. 모든 포즈에 있고, 갸웃 포즈는 이 글씨로 어떤 상태인지 구분한다.
    public var label: String
    /// 클릭으로 팝오버를 열 때 이 환경을 선택한다. 대기(idle)면 nil.
    public var envID: String?
    /// 같은 key면 페이지는 그리던 애니메이션을 그대로 둔다. 실행마다, 결과마다(환경 id + 끝난 시각) 달라진다.
    /// 빠뜨리면 알림이 올 때마다 넘어지는 동작이 처음부터 다시 재생되거나, 새 결과에서 다시 재생되지 않는다.
    public var key: String
    /// 마우스를 올리면 보이는 도움말.
    public var help: String

    public init(pose: CharacterPose, label: String, envID: String? = nil, key: String, help: String) {
        self.pose = pose; self.label = label; self.envID = envID; self.key = key; self.help = help
    }

    public static let idle = CharacterState(pose: .idle, label: "실행 전", key: "idle",
                                            help: "pytest Menu Helper · 아직 실행한 테스트가 없습니다")
}

public enum CharacterPresentation {
    /// 글씨는 여기서 정하지 않는다(ResultPresentation.resultStatusText).
    /// 종료 코드 0이라도 skip만 있거나 테스트가 없으면 집계기가 passed를 주지 않아 성공 동작이 나오지 않는다.
    public static func pose(for outcome: RunOutcome) -> CharacterPose {
        switch outcome {
        case .finished(let s):
            switch s.verdict {
            case "passed": return .success
            case "failed": return .failure
            // 그 밖의 verdict는 실패 없이 종료 코드가 0이 아니거나, skip·xfail·비엄격 xpass가 있거나, 통과가 0건인 완료다.
            case .some: return .attention
            case nil:
                // 수집 오류는 사용자가 고쳐야 하는 실패라 넘어진 포즈를 쓴다.
                // 테스트 없음·중단·미완료와 집계기가 모르는 새 상태 값은 성공으로 보지 않는다.
                return s.state == "collection_error" ? .failure : .attention
            }
        // 종료 이벤트 없이 끝난 실행(kill -9 등)은 실패로도 성공으로도 보지 않는다.
        case .incomplete: return .attention
        // 아래는 테스트가 아니라 도구 쪽 문제다. 넘어진 포즈를 쓰면 "테스트가 실패했다"로 읽힌다.
        case .collectionFailed, .aggregationFailed, .eventsMixed, .launchFailed: return .attention
        }
    }

    /// 등록에서 빠진 환경의 실행·결과는 따르지 않는다(제거한 환경 결과가 남아 보이지 않게).
    /// 우선순위: 살아 있음을 확인한 실행(가장 나중에 시작한 것), 없으면 끝난 결과와 상태 확인 불가 실행 중 가장 나중 것.
    /// 상태 확인 불가 실행(구버전 플러그인, pid 없음)을 달리기로 보이지 않는 이유: 이미 끝났을 수도 있다.
    public static func state(registry: Registry, snapshot: RunSnapshot) -> CharacterState {
        let index = registry.environmentIndex()
        // 이 묶음에 든 앱 실행과 결과는 낱개 후보에서 빼고 묶음 후보 하나로 센다.
        let groups = snapshot.batches.filter { isGroup($0.value, registered: index) }
        return liveState(index: index, groups: groups, snapshot: snapshot)
            ?? latestFinishedState(index: index, groups: groups, snapshot: snapshot)
            ?? .idle
    }

    // MARK: 살아 있는 실행

    private enum LiveRun {
        /// 나머지 값은 runningBatchState가 정한다.
        case batch(id: String, batch: BatchState)
        case single(envID: String, runID: String, text: String)
    }

    /// 가장 나중에 시작한 살아 있는 실행. 고른 낱개 실행의 환경이 등록에 없으면 nil이라 끝난 결과로 넘어간다.
    private static func liveState(index: EnvironmentIndex, groups: [String: BatchState],
                                  snapshot: RunSnapshot) -> CharacterState? {
        let runs = liveRuns(index: index, groups: groups, snapshot: snapshot)
        // max(by:)는 같은 값이면 먼저 나온 것을 남겨, 시각이 같으면 앞에 넣은 후보가 이긴다.
        guard let latest = runs.max(by: { $0.startedAt < $1.startedAt }) else { return nil }
        switch latest.run {
        case .batch(let id, let batch):
            return runningBatchState(id: id, batch: batch, index: index, snapshot: snapshot)
        case .single(let envID, let runID, let text):
            guard let entry = index[envID] else { return nil }
            // key는 실행 id만 쓴다. 진행 글씨가 바뀌어도 달리기 애니메이션이 끊기지 않는다.
            return CharacterState(pose: .running, label: text, envID: envID, key: "run:\(runID)",
                                  help: "\(entry.env.name) · \(text)")
        }
    }

    /// 넣는 순서가 같은 시각일 때의 승자를 정한다: 실행 중인 묶음, 앱 실행, 상태를 아는 터미널 실행.
    private static func liveRuns(index: EnvironmentIndex, groups: [String: BatchState],
                                 snapshot: RunSnapshot) -> [(startedAt: Date, run: LiveRun)] {
        var runs: [(startedAt: Date, run: LiveRun)] = []
        // 묶음 id 순서로 넣어 같은 시각의 두 묶음 사이에서도 결과가 흔들리지 않게 한다.
        // 프로세스를 띄운 멤버가 있는 묶음만 넣는다. 멤버가 모두 차례 기다림인 묶음이 이기면
        // "N개 환경 실행 중"으로 달리며 실제로 도는 낱개 실행을 가린다.
        for (id, batch) in groups.sorted(by: { $0.key < $1.key }) where !batch.isFinished
            && batch.envIDs.contains(where: { env in
                snapshot.actives[env].map { $0.batchID == id && !$0.isQueued } ?? false
            }) {
            runs.append((batch.startedAt, .batch(id: id, batch: batch)))
        }
        // 앱 실행이 여럿일 수 있어 모두 넣는다. 등록 순서로 넣어 같은 시각이면 먼저 등록한 환경이 이긴다.
        // 차례 기다림은 프로세스가 없어 달리기가 사실이 아니므로 넣지 않는다.
        for envID in index.order {
            guard let active = snapshot.actives[envID], !active.isQueued else { continue }
            // 묶음 실행은 묶음 후보로 이미 들어갔다.
            if let id = active.batchID, groups[id] != nil { continue }
            // 시작 시각이 없으면(테스트에서 만든 값) 가장 늦은 것으로 본다. 앱이 띄운 실행은 지금 돈다는 것이 확실하다.
            runs.append((active.startedAt ?? .distantFuture,
                         .single(envID: active.envID, runID: active.runID,
                                 text: ResultPresentation.activeStatusText(active))))
        }
        for envID in index.order {
            guard let ext = snapshot.external[envID], ext.statusKnown else { continue }
            runs.append((ext.startedAt ?? .distantPast,
                         .single(envID: envID, runID: ext.runID, text: ResultPresentation.externalStatusText(ext))))
        }
        return runs
    }

    // MARK: 끝난 결과

    /// 끝난 결과와 상태 확인 불가 실행 중 가장 나중 것. 하나도 없으면 nil.
    private static func latestFinishedState(index: EnvironmentIndex, groups: [String: BatchState],
                                            snapshot: RunSnapshot) -> CharacterState? {
        // 넣는 순서(끝난 묶음, 결과, 상태 확인 불가 실행)가 같은 시각일 때의 승자를 정한다.
        // 묶음은 묶음 id 순, 나머지는 등록 순이다. 알림마다 두 환경 사이를 오가지 않게 한다.
        var candidates: [(time: Date, state: CharacterState)] = []
        for (id, batch) in groups.sorted(by: { $0.key < $1.key }) where batch.isFinished {
            if let candidate = finishedBatchState(id: id, batch: batch, index: index, snapshot: snapshot) {
                candidates.append(candidate)
            }
        }
        candidates += index.order.compactMap {
            resultCandidate(envID: $0, index: index, groups: groups, snapshot: snapshot)
        }
        candidates += index.order.compactMap { snapshot.external[$0] }.filter { !$0.statusKnown }
            .compactMap { unknownRunCandidate($0, index: index) }
        // max(by:)는 같은 값이면 먼저 나온 것을 남긴다.
        return candidates.max(by: { $0.time < $1.time })?.state
    }

    private static func resultCandidate(envID: String, index: EnvironmentIndex, groups: [String: BatchState],
                                        snapshot: RunSnapshot) -> (time: Date, state: CharacterState)? {
        guard let outcome = snapshot.results[envID], let entry = index[envID] else { return nil }
        // 같은 환경을 낱개로 다시 돌리면 batchIDs가 지워져 여기서 다시 센다.
        if let id = snapshot.batchIDs[envID], groups[id] != nil { return nil }
        // 끝난 시각을 모르는 결과(이전 형식 값)는 가장 이른 것으로 본다.
        let time = snapshot.finishedAt[envID] ?? .distantPast
        let label = ResultPresentation.resultStatusText(outcome, source: snapshot.sources[envID])
        // 다음 결과가 나오면 끝난 시각이 바뀌어 key도 바뀐다(애니메이션을 처음부터 다시 재생).
        let key = "result:\(envID):\(time.timeIntervalSince1970)"
        return (time, CharacterState(pose: pose(for: outcome), label: label, envID: envID, key: key,
                                     help: "\(entry.env.name) · \(label)"))
    }

    private static func unknownRunCandidate(_ ext: ExternalActive,
                                            index: EnvironmentIndex) -> (time: Date, state: CharacterState)? {
        guard let entry = index[ext.envID] else { return nil }
        let text = ResultPresentation.externalStatusText(ext)
        return (ext.startedAt ?? .distantPast,
                CharacterState(pose: .attention, label: text, envID: ext.envID, key: "unknown:\(ext.runID)",
                               help: "\(entry.env.name) · \(text)"))
    }

    // MARK: 묶음

    /// 등록에서 빠진 환경만 남은 묶음을 따르면 제거한 환경의 결과가 캐릭터에 남아 보인다.
    static func isGroup(_ batch: BatchState, registered: EnvironmentIndex) -> Bool {
        batch.envIDs.count >= 2 && batch.envIDs.contains { registered.contains($0) }
    }

    /// 묶음을 누르면 보일 환경: 실패한 첫 환경, 없으면 통과가 아닌 첫 환경. 모두 통과면 nil이라 부르는 쪽이 기본값을 고른다.
    /// 캐릭터와 알림이 같이 쓴다. 따로 두면 같은 묶음인데 캐릭터와 알림이 다른 환경을 연다.
    /// 결과가 없는 멤버(pose nil)는 통과가 아닌 것으로 본다.
    static func batchFocus(envIDs: [String], poses: [CharacterPose?]) -> String? {
        let members = zip(envIDs, poses)
        return members.first { $0.1 == .failure }?.0 ?? members.first { $0.1 != .success }?.0
    }

    /// 예: "pmh-3.9 · 실패 1". 결과는 이 묶음이 낸 것만 쓴다. 다른 실행 결과를 붙이면 "함께 돌린 결과"로 잘못 읽힌다.
    static func batchMemberLine(envID: String, batchID: String, batch: BatchState, name: String,
                                snapshot: RunSnapshot) -> String {
        let text: String
        if batch.cancelledEnvIDs.contains(envID) {
            text = "차례 기다림 취소"
        } else if let active = snapshot.actives[envID], active.batchID == batchID {
            text = ResultPresentation.activeStatusText(active)
        } else if snapshot.batchIDs[envID] == batchID, let outcome = snapshot.results[envID] {
            text = ResultPresentation.resultStatusText(outcome, source: snapshot.sources[envID])
        } else {
            // 이 묶음에서 끝났지만 그 뒤 다른 실행(낱개·터미널)이 결과를 바꾼 환경.
            text = "다른 실행 결과로 바뀜"
        }
        return "\(name) · \(text)"
    }

    /// 차례 기다림을 취소한 환경은 세지 않는다.
    /// key는 묶음 id만 써서 환경 하나가 끝나 글씨가 바뀌어도 달리기 애니메이션이 다시 시작하지 않는다.
    static func runningBatchState(id: String, batch: BatchState,
                                  index: EnvironmentIndex, snapshot: RunSnapshot) -> CharacterState {
        let members = batch.envIDs.filter { index.contains($0) }
        let counted = members.filter { !batch.cancelledEnvIDs.contains($0) }
        let done = counted.filter { batch.completedEnvIDs.contains($0) }.count
        let label = done == 0 ? "\(counted.count)개 환경 실행 중" : "\(counted.count)개 환경 중 \(done)개 끝남"
        let focus = members.first { snapshot.actives[$0].map { !$0.isQueued && $0.batchID == id } ?? false }
            ?? members.first
        let project = members.first.flatMap { index[$0]?.project.name } ?? ""
        let lines = members.map { batchMemberLine(envID: $0, batchID: id, batch: batch, name: index[$0]!.env.name,
                                                  snapshot: snapshot) }
        return CharacterState(pose: .running, label: label, envID: focus, key: "batch:\(id)",
                              help: ([project.isEmpty ? label : "\(project) · \(label)"] + lines).joined(separator: "\n"))
    }

    /// 이 묶음이 낸 결과가 하나도 남지 않았으면(모두 취소, 또는 다른 실행으로 바뀜) nil.
    /// 취소한 환경이 있으면 모두 성공이어도 점프하지 않는다. 실행하지 않은 환경이 있는데 점프하면 "모두 통과"로 읽힌다.
    static func finishedBatchState(id: String, batch: BatchState, index: EnvironmentIndex,
                                   snapshot: RunSnapshot) -> (time: Date, state: CharacterState)? {
        let members = batch.envIDs.filter { index.contains($0) }
        let mine = members.filter { snapshot.batchIDs[$0] == id && snapshot.results[$0] != nil }
        guard !mine.isEmpty else { return nil }
        let cancelled = members.filter { batch.cancelledEnvIDs.contains($0) }
        // 아래 지역 상수 pose가 이 함수를 가려 Swift 6.3에서 컴파일 실패하므로 Self로 지정한다.
        let poses = mine.map { Self.pose(for: snapshot.results[$0]!) }
        let total = mine.count + cancelled.count
        let failed = poses.filter { $0 == .failure }.count
        let passed = poses.filter { $0 == .success }.count
        let pose: CharacterPose
        let label: String
        if failed > 0 {
            pose = .failure; label = "\(failed)/\(total) 환경 실패"
        } else if passed == total {
            pose = .success; label = "\(total)개 환경 통과"
        } else {
            pose = .attention; label = "\(total)개 환경 중 \(passed)개 통과"
        }
        let focus = batchFocus(envIDs: mine, poses: poses) ?? mine.first
        let time = batch.finishedAt ?? mine.compactMap { snapshot.finishedAt[$0] }.max() ?? .distantPast
        let project = index[mine[0]]?.project.name ?? ""
        let lines = members.map { batchMemberLine(envID: $0, batchID: id, batch: batch, name: index[$0]!.env.name,
                                                  snapshot: snapshot) }
        // key에 끝난 시각을 넣는다. 같은 묶음 값이 다시 와도 넘어지는 동작을 다시 재생하지 않는다.
        let state = CharacterState(pose: pose, label: label, envID: focus,
                                   key: "batch-result:\(id):\(time.timeIntervalSince1970)",
                                   help: (["\(project) · \(label)"] + lines).joined(separator: "\n"))
        return (time, state)
    }
}

// MARK: 창 위치

/// 좌표는 AppKit 화면 좌표(왼쪽 아래가 원점, 위로 갈수록 y가 크다)다.
public enum CharacterPlacement {
    public static let margin: CGFloat = 20
    /// 0으로 두면 손 떨림만으로도 끌기가 되어 클릭(팝오버 열기)이 잘 안 먹힌다.
    public static let dragThreshold: CGFloat = 3

    /// 메뉴 막대·Dock을 뺀 영역의 오른쪽 아래. 화면이 창보다 좁으면 왼쪽·아래 끝에 붙인다.
    public static func defaultOrigin(visibleFrame: CGRect, size: CGSize) -> CGPoint {
        let x = max(visibleFrame.minX, visibleFrame.maxX - size.width - margin)
        let y = min(visibleFrame.minY + margin, max(visibleFrame.minY, visibleFrame.maxY - size.height))
        return CGPoint(x: x, y: y)
    }

    /// 저장한 위치가 어느 화면과도 겹치지 않으면(모니터를 뺐을 때 등) nil이고, 부르는 쪽이 주 화면 기본 위치를 쓴다.
    /// 겹치는 넓이가 가장 큰 화면 안으로 넣는다. 두 화면 경계에 걸친 창을 사용자가 더 많이 보던 쪽에 남긴다.
    public static func clamp(origin: CGPoint, size: CGSize, visibleFrames: [CGRect]) -> CGPoint? {
        let rect = CGRect(origin: origin, size: size)
        var bestFrame: CGRect?
        var bestArea: CGFloat = 0
        for frame in visibleFrames {
            let overlap = rect.intersection(frame)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > bestArea { bestArea = area; bestFrame = frame }
        }
        guard let frame = bestFrame else { return nil }
        // 창이 화면보다 크면 왼쪽·아래 끝에 맞춘다(max를 나중에 적용).
        let x = max(frame.minX, min(origin.x, frame.maxX - size.width))
        let y = max(frame.minY, min(origin.y, frame.maxY - size.height))
        return CGPoint(x: x, y: y)
    }

    public static func isDrag(dx: CGFloat, dy: CGFloat) -> Bool {
        (dx * dx + dy * dy) > dragThreshold * dragThreshold
    }
}

// MARK: 캐릭터 페이지(WKWebView에 넣을 HTML)

/// SVG를 <img>가 아니라 <template>에 넣는다. 한 번만 움직이는 포즈는 새 결과마다 처음부터 다시 재생해야 하는데,
/// <img>는 같은 주소를 다시 넣으면 캐시 때문에 다시 재생되지 않을 수 있다. 템플릿을 복제하면 매번 새 요소다.
/// 한 번에 한 포즈만 문서에 있어 SVG마다 같은 클래스 이름과 id를 써도 섞이지 않는다.
public enum CharacterPage {
    /// 창 높이 계산에도 쓴다.
    public static let labelHeight = 22
    /// 상태 글씨를 모든 포즈에 보이려고 넓혔다. 긴 행 문구도 대부분 한 줄에 들어간다.
    public static let windowWidth = 168

    /// 빠진 포즈는 빈 템플릿이 되어 상태 글씨만 보인다. 에셋이 번들에 없어도 앱이 멈추지 않게 하려는 것이다.
    public static func html(svgs: [CharacterPose: String]) -> String {
        let templates = CharacterPose.allCases.map { pose in
            "<template id=\"pose-\(pose.rawValue)\">\(svgs[pose] ?? "")</template>"
        }.joined(separator: "\n")
        return """
        <!doctype html>
        <html><head><meta charset="utf-8">
        <style>
          html, body { margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden; background: transparent; }
          /* 사용자가 글씨나 그림을 드래그해 선택하지 못하게 한다(창 끌기는 앱 쪽 투명 뷰가 처리한다). */
          body { -webkit-user-select: none; user-select: none; cursor: default; }
          #stage { position: absolute; left: 0; right: 0; top: 0; bottom: \(labelHeight)px;
                   display: flex; align-items: flex-end; justify-content: center; }
          #stage svg { width: 100%; height: 100%; display: block; }
          #label { position: absolute; left: 50%; bottom: 2px; transform: translateX(-50%);
                   max-width: 96%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
                   font: 600 11px -apple-system, "Apple SD Gothic Neo", sans-serif; color: #563C39;
                   background: rgba(255, 240, 215, .96); border: 1.5px solid #563C39; border-radius: 9px;
                   padding: 1px 8px; box-sizing: border-box; }
          #label[hidden] { display: none; }
        </style></head>
        <body>
        <div id="stage"></div><div id="label" hidden></div>
        \(templates)
        <script>
          var currentKey = null;
          // 포즈를 바꾼다. key가 같으면 그림을 그대로 두고 글씨만 고친다(재생 중인 애니메이션을 끊지 않기 위함).
          function setPose(pose, label, key) {
            if (key !== currentKey) {
              currentKey = key;
              var stage = document.getElementById('stage');
              var t = document.getElementById('pose-' + pose);
              stage.replaceChildren();
              if (t) {
                stage.appendChild(t.content.cloneNode(true));
                var svg = stage.querySelector('svg');
                // 아래쪽에 맞춘다. 실패 포즈(320x190)는 가로로 길어 가운데 맞춤이면 공중에 뜬 것처럼 보인다.
                if (svg) { svg.setAttribute('preserveAspectRatio', 'xMidYMax meet'); }
              }
              stage.dataset.pose = pose;
            }
            var el = document.getElementById('label');
            if (label) { el.textContent = label; el.hidden = false; } else { el.textContent = ''; el.hidden = true; }
            return pose;
          }
        </script>
        </body></html>
        """
    }

    /// 문자열을 JSON으로 바꿔 넣는다. 환경 이름이나 글씨에 따옴표·역슬래시가 있어도 스크립트가 깨지지 않는다.
    public static func script(for state: CharacterState) -> String {
        func literal(_ value: String?) -> String {
            guard let value = value else { return "null" }
            // 배열로 감싸 직렬화한 뒤 대괄호를 뗀다. 최상위 문자열을 받지 않는 옛 Foundation에서도 같은 결과가 나온다.
            guard let data = try? JSONSerialization.data(withJSONObject: [value]),
                  let text = String(data: data, encoding: .utf8) else { return "null" }
            return String(text.dropFirst().dropLast())
        }
        return "setPose(\(literal(state.pose.rawValue)),\(literal(state.label)),\(literal(state.key)))"
    }
}
