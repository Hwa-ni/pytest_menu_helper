// @State는 이 SDK에서 매크로라 Command Line Tools(SwiftUIMacros 없음)로는 컴파일되지 않는다.
// 그래서 화면 안 상태(폼 입력값, 제거 확인, 펼친 항목)도 뷰 모델의 @Published에 둔다.
// 덕분에 파일 선택 창 때문에 팝오버가 닫혔다 열려도 화면 상태가 그대로 이어진다.

import AppKit
import PMHCore
import SwiftUI

/// 메인 스레드에서만 쓴다. AppDelegate가 입력이 바뀔 때마다 update를 불러, 팝오버가 열린 채로도 변화가 바로 보인다.
final class PopoverViewModel: ObservableObject {
    /// 같은 값이면 다시 넣지 않는다. 같은 값을 넣어도 @Published는 다시 그리기를 알린다.
    @Published private(set) var state = PopoverState.empty
    /// "환경 id|항목 id"로 기억한다. 환경을 바꿨을 때 다른 환경의 같은 id 항목이 펼쳐지지 않게 하려는 것이다.
    @Published private(set) var expandedFailures: Set<String> = []
    /// nil이면 "+ 환경 추가" 버튼만 보인다.
    @Published private(set) var form: EnvironmentFormState?
    /// 상태가 바뀔 때마다 removalTarget으로 다시 만든다. 그래야 실행이 시작되면 [제거]가 꺼진다.
    @Published private(set) var removal: RemovalConfirmation?
    /// 등록 파일 읽기 경고, 저장 실패.
    @Published private(set) var notices: [String] = []
    /// 버튼 글자를 잠깐 "복사됨"으로 바꾸는 데 쓴다.
    @Published private(set) var copiedCommand: String?
    /// 저장은 AppDelegate(onToggleCharacter)가 한다.
    @Published private(set) var characterVisible = true
    /// 저장은 AppDelegate(onToggleNotifications)가 한다.
    @Published private(set) var notificationsEnabled = true
    /// 토글은 켰는데 권한이 거부됐을 때의 회색 안내.
    @Published private(set) var notificationNotice: String?
    /// "환경 id|그룹 id"로 기억한다(expandedFailures와 같은 이유). 팝오버를 새로 열면 접는다.
    @Published private(set) var expandedAttention: Set<String> = []
    /// 실패 위치를 연 결과. 새 결과가 정해지면 모두 지우고, 팝오버를 새로 열 때는 실패 안내만 지운다.
    @Published private(set) var openFeedback: [String: EditorOpenFeedback] = [:]
    /// 키마다 가장 최근 열기 요청 번호. 늦게 도착한 이전 요청의 실패가 새 안내를 덮어쓰지 않게 하고,
    /// 안내를 지울 때 함께 지워 지운 뒤에 도착한 실패도 버린다.
    private var openRequestIDs: [String: UUID] = [:]
    /// "환경 비교" 절의 모두 같은 테스트 목록. 새로 열 때 접는다.
    @Published private(set) var comparisonSameExpanded = false
    /// "환경 비교" 절로 스크롤하라는 요청 번호. 같은 요청이 연달아 와도(알림 두 번 클릭) 값이 바뀌어야 onChange가 다시 불린다.
    @Published private(set) var comparisonScrollRequest = 0
    /// 팝오버가 뜨기 전에 요청이 오면 화면이 나타날 때(onAppear) 처리한다.
    var comparisonScrollPending = false

    var onRun: (String) -> Void = { _ in }
    /// 그 행의 환경만 멈춘다(차례 기다림이면 대기 취소).
    var onStop: (String) -> Void = { _ in }
    /// 폴더 선택 창은 AppDelegate가 연다.
    var onAddProject: () -> Void = {}
    /// 고른 경로는 AppDelegate가 setFormCustomPath로 돌려준다.
    var onChoosePythonFile: () -> Void = {}
    /// 프로젝트 id, Python 경로, 이름. 등록하지 못했으면 nil.
    var onAddEnvironment: (UUID, String, String) -> String? = { _, _, _ in nil }
    /// 실행 중이면 AppDelegate가 한 번 더 막는다.
    var onRemove: (RemovalTarget) -> Void = { _ in }
    var onRecheckProject: (UUID) -> Void = { _ in }
    var onRecheckEnvironment: (String) -> Void = { _ in }
    /// 앱은 명령을 실행하지 않고 클립보드에 넣기만 한다.
    var onCopy: (String) -> Void = { _ in }
    var onToggleCharacter: (Bool) -> Void = { _ in }
    var onToggleNotifications: (Bool) -> Void = { _ in }
    var onOpenNotificationSettings: () -> Void = {}
    var onRelocateProject: (UUID) -> Void = { _ in }
    var onRunAll: (UUID) -> Void = { _ in }
    var onStopAll: (UUID) -> Void = { _ in }
    /// AppDelegate가 팝오버를 닫는다.
    var onEditorOpened: () -> Void = {}
    /// 프로젝트 id, 환경 id. AppDelegate가 팝오버를 닫고 맵 창을 연다.
    var onOpenMap: (UUID, String) -> Void = { _, _ in }

    private var registry = Registry()
    private var checks: [String: EnvCheck] = [:]
    private var snapshot = RunSnapshot()
    private var missingFolders: Set<UUID> = []
    private var history = RunHistory()
    private var historySaving = true
    private let historyCache = HistorySectionCache()
    /// 규칙은 SelectionMemory(PMHCore)에 있다.
    private var selection = SelectionMemory()
    /// removal은 이 값으로 매번 다시 만든다.
    private var removalTarget: RemovalTarget?

    func update(registry: Registry, checks: [String: EnvCheck], snapshot: RunSnapshot, notices: [String],
                missingFolders: Set<UUID> = [], history: RunHistory = RunHistory(), historySaving: Bool = true) {
        // 새 결과가 정해지면 지난 결과 기준의 열기 안내를 지운다. 그 뒤 파일이 복구됐거나 위치가 바뀌었을 수 있다.
        if snapshot.finishedAt != self.snapshot.finishedAt || snapshot.runIDs != self.snapshot.runIDs {
            if !openFeedback.isEmpty { openFeedback = [:] }
            openRequestIDs = [:]
        }
        self.registry = registry; self.checks = checks; self.snapshot = snapshot
        self.missingFolders = missingFolders
        self.history = history
        self.historySaving = historySaving
        if notices != self.notices { self.notices = notices }
        recompute()
    }

    /// 사용자가 아이콘을 눌러 새로 열 때 부른다. 파일 선택 창 뒤에 다시 열 때는 부르지 않는다(하던 상태를 남기기 위함).
    func prepareForFreshOpen() {
        selection.beginFreshOpen(registry: registry, snapshot: snapshot)
        form = nil
        removalTarget = nil
        if comparisonSameExpanded { comparisonSameExpanded = false }
        // 실패 안내는 지우고 주의 문구는 남긴다. 위치를 누르면 팝오버가 닫히므로, 남기지 않으면 주의를 볼 수 없다.
        let failedKeys = openFeedback.filter { $0.value.isFailure }.keys
        if !failedKeys.isEmpty {
            openFeedback = openFeedback.filter { !$0.value.isFailure }
            for key in failedKeys { openRequestIDs[key] = nil }
        }
        if !expandedAttention.isEmpty { expandedAttention = [] }
        recompute()
    }

    /// 묶음 요약 알림을 누르면 부른다. 절이 없으면(결과 있는 환경이 2개 미만) 아무 일도 없다.
    func requestComparisonScroll() {
        comparisonScrollPending = true
        comparisonScrollRequest += 1
    }

    func toggleComparisonSame() { comparisonSameExpanded.toggle() }

    /// 캐릭터를 눌러 열 때 캐릭터가 따르던 환경을 고른다. nil이거나 등록에 없으면 기본 선택을 그대로 둔다.
    func focusEnvironment(_ envID: String?) {
        selection.focus(envID: envID, registry: registry)
        recompute()
    }

    func setCharacterVisible(_ visible: Bool) {
        if characterVisible != visible { characterVisible = visible }
    }

    func setNotifications(enabled: Bool, notice: String?) {
        if notificationsEnabled != enabled { notificationsEnabled = enabled }
        if notificationNotice != notice { notificationNotice = notice }
    }

    /// 다른 프로젝트의 폼과 제거 확인을 닫는다. 남겨 두면 화면에 보이지 않는 프로젝트에 환경이 추가될 수 있다.
    func selectProject(_ id: UUID?) {
        selection.pickProject(id)
        if form?.projectID != id { form = nil }
        removalTarget = nil
        recompute()
    }

    func toggleFailure(_ key: String) {
        if expandedFailures.contains(key) { expandedFailures.remove(key) } else { expandedFailures.insert(key) }
    }

    /// 이유나 주의는 openFeedback에 넣어 그 행이 보여 준다.
    func openLocation(key: String, entry: FailureEntry, finishedAt: Date?) {
        let adapter = VSCodeAdapter()
        let requestID = UUID()
        openRequestIDs[key] = requestID
        let environment = SystemEditor.environment { [weak self] failed in
            // 이 키의 가장 최근 요청이고 그 뒤 안내를 지우지 않았을 때만 쓴다.
            guard let self = self, self.openRequestIDs[key] == requestID else { return }
            self.openFeedback[key] = .failed(reason: EditorOpener.launchFailedReason(failed))
        }
        let feedback = EditorOpener.open(target: entry.target, finishedAt: finishedAt, adapter: adapter, environment: environment)
        openFeedback[key] = feedback.message == nil ? nil : feedback
        // 팝오버를 닫는다. 앱이 활성 상태가 아니면 .transient 팝오버가 저절로 닫히지 않고,
        // 메뉴 막대 층 창이라 VS Code의 "열까요?" 확인 창을 가린다.
        if !feedback.isFailure { onEditorOpened() }
    }

    func toggleAttention(_ key: String) {
        if expandedAttention.contains(key) { expandedAttention.remove(key) } else { expandedAttention.insert(key) }
    }

    func selectEnvironment(_ id: String) {
        selection.pickEnvironment(id, shownProjectID: state.selectedProjectID)
        recompute()
    }

    /// 선택을 먼저 해서 실행 진행이 바로 상세에 보이게 한다.
    func run(_ envID: String) {
        selectEnvironment(envID)
        onRun(envID)
    }

    // MARK: 환경 추가 폼

    /// 후보는 이 프로젝트의 .venv와 ~/.venvs에서 찾고(파일 존재만 확인), 이미 등록한 경로는 뺀다.
    func openAddForm(for projectID: UUID? = nil) {
        guard let id = projectID ?? state.selectedProjectID,
              let project = registry.projects.first(where: { $0.id == id }) else { return }
        let registered = Set(project.environments.map(\.pythonPath))
        let candidates = PythonCandidates.find(projectPath: project.path).filter { !registered.contains($0.path) }
        form = EnvironmentFormState(projectID: id, candidates: candidates)
        removalTarget = nil
        recompute()
    }

    func chooseFormPython(_ choice: PythonChoice?) { form?.choose(choice) }
    func editFormName(_ text: String) { form?.editName(text) }
    /// 그사이 폼이 닫혔으면(프로젝트 제거 등) 버린다.
    func setFormCustomPath(_ path: String) { form?.setCustomPath(path) }
    func cancelForm() { form = nil }

    /// 중복 판정은 폼을 연 시점이 아니라 지금 등록 정보로 한다. 그사이 같은 경로가 추가됐을 수 있다.
    func submitForm() {
        guard var current = form else { return }
        guard let project = registry.projects.first(where: { $0.id == current.projectID }) else { form = nil; return }
        switch current.submission(registeredPaths: Set(project.environments.map(\.pythonPath))) {
        case .invalid(let message):
            current.error = message
            form = current
        case .ready(let path, let name):
            guard let newID = onAddEnvironment(project.id, path, name) else {
                current.error = "등록하지 못했습니다. 이미 등록한 경로인지 확인하세요."
                form = current
                return
            }
            form = nil
            selection.select(projectID: project.id, envID: newID)
            recompute()
        }
    }

    // MARK: 제거 확인

    /// 실제 제거는 confirmRemoval에서만 한다.
    func requestRemoval(_ target: RemovalTarget) {
        removalTarget = target
        recompute()
    }

    func cancelRemoval() {
        removalTarget = nil
        recompute()
    }

    /// 화면에서 꺼져 있어도 눌린 경우를 대비해 canConfirm을 다시 본다.
    func confirmRemoval() {
        guard let confirmation = removal, confirmation.canConfirm else { NSSound.beep(); return }
        removalTarget = nil
        onRemove(confirmation.target)
        recompute()
    }

    // MARK: 복사

    func copy(_ command: String) {
        onCopy(command)
        copiedCommand = command
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            // 그사이 다른 명령을 복사했으면 그 표시는 지우지 않는다.
            if self?.copiedCommand == command { self?.copiedCommand = nil }
        }
    }

    private func recompute() {
        let next = ResultPresentation.build(registry: registry, checks: checks, snapshot: snapshot,
                                            preferredProjectID: selection.projectID, preferredEnvID: selection.envID,
                                            missingFolders: missingFolders, history: history,
                                            historySaving: historySaving, historyCache: historyCache)
        // 보이는 선택을 바로 고정한다. 기본값이 실행 상태를 따라가므로, 고정하지 않으면 실행이 끝날 때 선택이 튄다.
        selection.pin(to: next)
        if next != state { state = next }
        // 폼의 프로젝트가 등록에서 사라졌으면 폼을 닫는다. 남기면 [추가]가 없는 프로젝트를 가리킨다.
        if let f = form, !registry.projects.contains(where: { $0.id == f.projectID }) { form = nil }
        // 확인 상자는 실행 상태가 바뀔 때마다 다시 만든다. 대상이 사라졌으면 닫는다.
        let nextRemoval = removalTarget.flatMap {
            ManagementPresentation.confirmation(for: $0, registry: registry, activeEnvIDs: snapshot.runningEnvIDs)
        }
        if nextRemoval == nil { removalTarget = nil }
        if nextRemoval != removal { removal = nextRemoval }
    }
}
