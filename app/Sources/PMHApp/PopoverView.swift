// PopoverView.swift
// 메뉴 막대 아이콘을 왼쪽 클릭하면 열리는 팝오버의 SwiftUI 화면. 앱의 모든 동작이 이 화면 안에 있다
// (결과 목록과 실패 상세, 프로젝트·환경 추가와 제거, 다시 검사, 설치 명령 복사, 캐릭터 보이기, 완료 알림).
// 배치(2026-11-23): 왼쪽 단은 프로젝트와 환경 목록, 오른쪽 단은 선택한 환경의 상세와 환경 비교. 종료는 팝오버에 없고
// 메뉴 막대 아이콘 오른쪽 클릭 메뉴에만 있다(AppDelegate.showQuitMenu).
// 8단계: 맨 아래 [완료 알림] 토글과 권한 거부 안내 줄·[설정 열기], 프로젝트 폴더가 없을 때의 오류 줄과 [폴더 다시 지정].
// 9단계: 프로젝트 줄 [모두 실행]/[모두 중지], 환경별 ▶·■(서로 독립, 차례 기다림 행은 회색·진행 바 없음·■는 대기 취소),
// 선택한 환경 상세 아래 "환경 비교" 절(결과가 다른 테스트 먼저, 같은 테스트는 "모두 같음 N건" 한 줄로 접음).
// 2026-12-02: 상세의 실패 목록 아래 "확인이 필요한 테스트 N" 절(AttentionListView). skip·xfail·비엄격 xpass를
// (상태, 이유)별 한 줄로 묶어 접어 두고, 누르면 그 그룹의 테스트 이름을 펼친다. 그룹 값은 ResultPresentation.attentionGroups.
// 10단계: 실패 행의 "파일:줄"을 누르면 VS Code에서 그 위치를 연다(눌러도 행은 펼쳐지지 않는다). 열지 못한 이유와
// "실행 뒤 파일이 바뀜" 주의는 그 행 안에 한 줄로 보인다(모달 알림 없음). 판단은 PMHCore의 EditorOpener, 시스템 호출은 SystemEditor.
// 입력: PopoverViewModel이 들고 있는 PopoverState(PMHCore의 ResultPresentation이 만든 값)와
// 화면 안 상태(환경 추가 폼, 제거 확인, 펼친 실패 항목, 알림 문장).
// 출력: 사용자 동작을 뷰 모델의 콜백으로 넘긴다. 등록 파일 저장·검사·파일 선택 창은 AppDelegate가 한다.
// 이 파일은 그리기만 한다. 문구·건수·링 값·실패 목록·기본 선택·제거 가능 여부·폼 자동 이름 규칙은 모두
// PMHCore(ResultPresentation, ManagementPresentation)에서 정하고 단위 테스트로 고정했다.
// 색은 시스템 색(NSColor.system*)과 .secondary만 써서 다크·라이트 모드 모두 시스템이 대비를 맞추게 한다.
// 주의: SwiftUI의 @State는 이 SDK에서 매크로로 구현되어 있고, Command Line Tools에는 그 매크로 플러그인
// (SwiftUIMacros)이 없어 컴파일되지 않는다. 그래서 화면 안의 상태(폼 입력값, 제거 확인, 펼친 실패 항목)도
// 뷰 모델의 @Published에 둔다. @Published·@ObservedObject는 매크로가 아니라 속성 래퍼라 문제없다.
// 이 방식의 덤: 파일 선택 창 때문에 팝오버가 닫혔다 다시 열려도 화면 상태가 뷰 모델에 남아 그대로 이어진다.

import AppKit
import PMHCore
import SwiftUI

/// 팝오버 화면의 상태와 동작을 잇는 뷰 모델. 메인 스레드에서만 쓴다.
/// AppDelegate가 등록 정보·검사 결과·실행 상태가 바뀔 때마다 update를 부르고,
/// 화면은 @Published 값이 바뀌면 다시 그린다. 그래서 팝오버가 열린 채로도 실행 상태·검사 결과·등록 변경이 바로 보인다.
final class PopoverViewModel: ObservableObject {
    /// 화면이 그릴 값. 같은 값이면 다시 넣지 않아 불필요한 다시 그리기를 막는다.
    @Published private(set) var state = PopoverState.empty
    /// 펼친 실패 항목. "환경 id|항목 id"로 기억해, 환경을 바꿨을 때 다른 환경의 같은 id 항목이 펼쳐지지 않게 한다.
    /// 실행이 다시 끝나도 같은 테스트가 또 실패하면 펼친 채로 남는다(같은 id).
    @Published private(set) var expandedFailures: Set<String> = []
    /// 열려 있는 "환경 추가" 폼. nil이면 "+ 환경 추가" 버튼만 보인다.
    @Published private(set) var form: EnvironmentFormState?
    /// 떠 있는 제거 확인 상자의 내용. 상태가 바뀔 때마다 removalTarget으로 다시 만든다(실행이 시작되면 [제거]가 꺼진다).
    @Published private(set) var removal: RemovalConfirmation?
    /// 팝오버 위쪽에 보여 줄 경고 문장(등록 파일 읽기 경고, 저장 실패).
    @Published private(set) var notices: [String] = []
    /// 방금 복사한 명령. 버튼 글자를 잠깐 "복사됨"으로 바꾸는 데 쓴다.
    @Published private(set) var copiedCommand: String?
    /// 캐릭터 창을 보이는지(7단계). 맨 아래 [캐릭터 보이기] 체크 상자에 쓴다. 저장은 AppDelegate(onToggleCharacter)가 한다.
    @Published private(set) var characterVisible = true
    /// [완료 알림] 토글 값(8단계). 저장은 AppDelegate(onToggleNotifications)가 한다.
    @Published private(set) var notificationsEnabled = true
    /// 토글은 켰는데 권한이 거부됐을 때의 회색 안내(NotificationPresentation.permissionNotice). 없으면 nil.
    @Published private(set) var notificationNotice: String?
    /// 펼친 "확인이 필요한 테스트" 그룹. "환경 id|그룹 id"로 기억한다(expandedFailures와 같은 이유).
    /// 팝오버를 새로 열면 접는다(prepareForFreshOpen). 다시 실행해도 같은 (상태, 이유) 그룹이면 펼친 채로 남는다.
    @Published private(set) var expandedAttention: Set<String> = []
    /// 10단계: 실패 위치를 에디터로 연 결과(실패 항목 키 "환경 id|항목 id" 기준). 행 안에 한 줄로 보여 준다.
    /// 새 결과가 정해질 때 모두 지우고, 팝오버를 새로 열 때는 실패 안내만 지운다(prepareForFreshOpen).
    @Published private(set) var openFeedback: [String: EditorOpenFeedback] = [:]
    /// 키마다 가장 최근 열기 요청의 번호. 늦게 도착한 이전 요청의 실패가 새 안내를 덮어쓰지 않게 하고,
    /// 안내를 지울 때 함께 지워서 지운 뒤에 도착한 실패도 버린다.
    private var openRequestIDs: [String: UUID] = [:]
    /// 9단계: "환경 비교" 절에서 모두 같은 테스트 목록을 펼쳤는지. 새로 열 때 접는다.
    @Published private(set) var comparisonSameExpanded = false
    /// 9단계: "환경 비교" 절로 스크롤하라는 요청 번호. 바뀔 때마다 화면이 그 절로 스크롤한다(묶음 요약 알림 클릭).
    /// 번호로 두는 이유: 같은 요청이 연달아 와도(알림 두 번 클릭) 값이 바뀌어야 onChange가 다시 불린다.
    @Published private(set) var comparisonScrollRequest = 0
    /// 아직 처리하지 않은 스크롤 요청이 있는지. 팝오버가 뜨기 전에 요청이 오면 화면이 나타날 때(onAppear) 처리한다.
    var comparisonScrollPending = false

    /// 실행(▶) 요청. 매개변수는 환경 id.
    var onRun: (String) -> Void = { _ in }
    /// 중지(■) 요청. 매개변수는 환경 id. 9단계부터 여러 환경이 동시에 돌아 그 행의 환경만 멈춘다
    /// (차례 기다림이면 대기 취소).
    var onStop: (String) -> Void = { _ in }
    /// "+ 프로젝트"·"프로젝트 추가". 폴더 선택 창을 여는 일은 AppDelegate가 한다.
    var onAddProject: () -> Void = {}
    /// 폼의 "다른 파일 선택...". 고른 경로는 AppDelegate가 setFormCustomPath로 돌려준다.
    var onChoosePythonFile: () -> Void = {}
    /// 환경 등록 요청. 매개변수: 프로젝트 id, Python 경로, 이름. 반환: 새 환경 id(등록하지 못했으면 nil).
    var onAddEnvironment: (UUID, String, String) -> String? = { _, _, _ in nil }
    /// 제거 확인 상자의 [제거]. 실행 중이면 AppDelegate가 한 번 더 막는다.
    var onRemove: (RemovalTarget) -> Void = { _ in }
    /// 프로젝트의 모든 환경 다시 검사. 매개변수는 프로젝트 id.
    var onRecheckProject: (UUID) -> Void = { _ in }
    /// 환경 하나 다시 검사. 매개변수는 환경 id.
    var onRecheckEnvironment: (String) -> Void = { _ in }
    /// 설치 명령을 클립보드에 넣는다. 앱은 명령을 실행하지 않는다.
    var onCopy: (String) -> Void = { _ in }
    /// [캐릭터 보이기] 체크 상자. 매개변수는 새 값. 창을 보이거나 숨기고 설정을 저장하는 일은 AppDelegate가 한다.
    var onToggleCharacter: (Bool) -> Void = { _ in }
    /// [완료 알림] 토글. 매개변수는 새 값.
    var onToggleNotifications: (Bool) -> Void = { _ in }
    /// 안내 줄의 [설정 열기]. 시스템 설정의 알림 화면을 연다.
    var onOpenNotificationSettings: () -> Void = {}
    /// [폴더 다시 지정]. 매개변수는 프로젝트 id. 폴더 선택 창과 저장은 AppDelegate가 한다.
    var onRelocateProject: (UUID) -> Void = { _ in }
    /// 9단계 [모두 실행]. 매개변수는 프로젝트 id. 실행할 환경 고르기와 시작은 AppDelegate가 한다.
    var onRunAll: (UUID) -> Void = { _ in }
    /// 9단계 [모두 중지]. 매개변수는 프로젝트 id. 그 프로젝트의 환경만 멈춘다.
    var onStopAll: (UUID) -> Void = { _ in }
    /// 10단계 에디터 열기 요청이 나간 뒤. AppDelegate가 팝오버를 닫는다.
    var onEditorOpened: () -> Void = {}

    private var registry = Registry()
    private var checks: [String: EnvCheck] = [:]
    private var snapshot = RunSnapshot()
    /// 폴더가 없는 프로젝트 id(8단계). update로 받는다.
    private var missingFolders: Set<UUID> = []
    /// 화면에 고정된 프로젝트·환경. 규칙은 SelectionMemory(PMHCore)에 있다.
    private var selection = SelectionMemory()
    /// 제거 확인 중인 대상. removal은 이 값으로 매번 다시 만든다.
    private var removalTarget: RemovalTarget?

    /// 입력을 바꾸고 화면 값을 다시 만든다.
    /// - Parameters:
    ///   - registry·checks·snapshot: 등록 정보, 환경 id별 검사 결과, 실행 상태.
    ///   - notices: 팝오버 위쪽 경고 문장들.
    ///   - missingFolders: 폴더가 없는 프로젝트 id.
    func update(registry: Registry, checks: [String: EnvCheck], snapshot: RunSnapshot, notices: [String],
                missingFolders: Set<UUID> = []) {
        // 새 실행 결과가 정해지면 지난 결과 기준의 열기 안내를 지운다(그 뒤 파일이 복구됐거나 위치가 바뀌었을 수 있다).
        if snapshot.finishedAt != self.snapshot.finishedAt || snapshot.runIDs != self.snapshot.runIDs {
            if !openFeedback.isEmpty { openFeedback = [:] }
            openRequestIDs = [:]
        }
        self.registry = registry; self.checks = checks; self.snapshot = snapshot
        self.missingFolders = missingFolders
        if notices != self.notices { self.notices = notices }
        recompute()
    }

    /// 사용자가 아이콘을 눌러 새로 열 때 부른다. 폼·제거 확인을 지운다. 선택은 지난번 것을 남기되 지금 실행 중인 환경이 있으면 그쪽으로 옮긴다(SelectionMemory.beginFreshOpen).
    /// 파일 선택 창 뒤에 다시 열 때는 부르지 않는다(이어서 하던 상태를 남기기 위함, AppDelegate.runPanelOutsidePopover).
    func prepareForFreshOpen() {
        selection.beginFreshOpen(registry: registry, snapshot: snapshot)
        form = nil
        removalTarget = nil
        if comparisonSameExpanded { comparisonSameExpanded = false }
        // 실패 안내는 지운다(그 뒤 파일이 복구됐을 수 있다). 주의 문구는 남긴다. 위치를 누르면 VS Code가 앞으로 와서
        // 팝오버가 닫히므로, 남기지 않으면 사용자가 팝오버를 다시 열 때까지 주의를 볼 수 없다.
        let failedKeys = openFeedback.filter { $0.value.isFailure }.keys
        if !failedKeys.isEmpty {
            openFeedback = openFeedback.filter { !$0.value.isFailure }
            for key in failedKeys { openRequestIDs[key] = nil }
        }
        // 비어 있으면 다시 넣지 않는다. 같은 값을 넣어도 @Published는 다시 그리기를 알린다.
        if !expandedAttention.isEmpty { expandedAttention = [] }
        recompute()
    }

    /// "환경 비교" 절로 스크롤해 달라고 요청한다(9단계 묶음 요약 알림 클릭). 절이 없으면(결과 있는 환경이 2개 미만) 아무 일도 없다.
    func requestComparisonScroll() {
        comparisonScrollPending = true
        comparisonScrollRequest += 1
    }

    /// "모두 같음 N건" 줄을 펼치거나 접는다.
    func toggleComparisonSame() { comparisonSameExpanded.toggle() }

    /// 캐릭터를 눌러 열 때 부른다. 캐릭터가 따르던 환경과 그 프로젝트를 골라 상세에 바로 보여 준다.
    /// 매개변수 envID: 캐릭터가 따르는 환경 id. nil이거나 등록에 없으면 기본 선택(prepareForFreshOpen 결과)을 그대로 둔다.
    func focusEnvironment(_ envID: String?) {
        selection.focus(envID: envID, registry: registry)
        recompute()
    }

    /// 캐릭터 보이기 값을 화면에 반영한다(AppDelegate가 저장한 값을 넣는다). 같은 값이면 다시 그리지 않는다.
    func setCharacterVisible(_ visible: Bool) {
        if characterVisible != visible { characterVisible = visible }
    }

    /// 완료 알림 토글 값과 권한 안내를 화면에 반영한다. 같은 값이면 다시 그리지 않는다.
    func setNotifications(enabled: Bool, notice: String?) {
        if notificationsEnabled != enabled { notificationsEnabled = enabled }
        if notificationNotice != notice { notificationNotice = notice }
    }

    /// 프로젝트를 바꾸면 환경 선택은 새 프로젝트의 기본값으로 돌린다(다른 프로젝트의 환경 id가 남지 않게).
    /// 다른 프로젝트의 폼과 제거 확인도 닫는다. 남겨 두면 화면에 보이지 않는 프로젝트에 환경이 추가될 수 있다.
    func selectProject(_ id: UUID?) {
        selection.pickProject(id)
        if form?.projectID != id { form = nil }
        removalTarget = nil
        recompute()
    }

    /// 실패 항목을 펼치거나 접는다. 매개변수 key: "환경 id|항목 id".
    func toggleFailure(_ key: String) {
        if expandedFailures.contains(key) { expandedFailures.remove(key) } else { expandedFailures.insert(key) }
    }

    /// 실패 위치를 에디터로 연다. 이유나 주의는 openFeedback에 넣어 그 행이 보여 준다.
    /// - Parameters: key("환경 id|항목 id"), entry(실패 항목), finishedAt(그 결과가 정해진 시각).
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
        // 조용히 열렸으면 지난 안내를 지운다.
        openFeedback[key] = feedback.message == nil ? nil : feedback
        // 팝오버를 닫는 이유: 앱이 활성 상태가 아니면 .transient 팝오버가 저절로 닫히지 않는다.
        // 팝오버 창은 메뉴 막대 층이라 VS Code의 "열까요?" 확인 창을 가린다.
        // 주의 문구(실행 뒤 수정)는 openFeedback에 남아 다시 열면 보인다.
        if !feedback.isFailure { onEditorOpened() }
    }

    /// "확인이 필요한 테스트" 그룹을 펼치거나 접는다. 매개변수 key: "환경 id|그룹 id".
    func toggleAttention(_ key: String) {
        if expandedAttention.contains(key) { expandedAttention.remove(key) } else { expandedAttention.insert(key) }
    }

    func selectEnvironment(_ id: String) {
        selection.pickEnvironment(id, shownProjectID: state.selectedProjectID)
        recompute()
    }

    /// ▶를 누르면 그 환경을 선택하고 실행을 요청한다. 선택을 먼저 하는 이유: 실행 중 진행이 바로 상세에 보이게 하려는 것이다.
    func run(_ envID: String) {
        selectEnvironment(envID)
        onRun(envID)
    }

    // MARK: 환경 추가 폼

    /// 폼을 연다. 후보는 이 프로젝트의 .venv와 ~/.venvs에서 찾고(파일 존재만 확인), 이미 등록한 경로는 뺀다.
    /// - Parameter projectID: 대상 프로젝트. nil이면 지금 보이는 프로젝트. 등록에 없는 id면 아무것도 하지 않는다.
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
    /// 파일 선택 창에서 고른 경로를 폼에 넣는다. 그사이 폼이 닫혔으면(프로젝트 제거 등) 버린다.
    func setFormCustomPath(_ path: String) { form?.setCustomPath(path) }
    func cancelForm() { form = nil }

    /// [추가]. 막히면 이유를 폼 아래에 보이고, 등록되면 폼을 닫고 새 환경을 선택한다.
    /// 중복 판정은 폼을 연 시점이 아니라 지금 등록 정보로 한다(그사이 같은 경로가 추가됐을 수 있다).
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

    /// 제거 확인 상자를 띄운다. 실제 제거는 confirmRemoval에서만 한다.
    func requestRemoval(_ target: RemovalTarget) {
        removalTarget = target
        recompute()
    }

    func cancelRemoval() {
        removalTarget = nil
        recompute()
    }

    /// [제거]. 화면에서 꺼져 있어도(실행 중) 눌린 경우를 대비해 canConfirm을 다시 본다.
    func confirmRemoval() {
        guard let confirmation = removal, confirmation.canConfirm else { NSSound.beep(); return }
        removalTarget = nil
        onRemove(confirmation.target)
        recompute()
    }

    // MARK: 복사

    /// 명령을 복사하고 버튼 글자를 1.5초 동안 "복사됨"으로 바꾼다.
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
                                            missingFolders: missingFolders)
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

/// 상태 분류를 시스템 색으로 바꾼다. 다크·라이트 모드에 맞춰 시스템이 밝기를 조정하는 색만 쓴다.
func toneColor(_ tone: StatusTone) -> Color {
    switch tone {
    case .idle: return Color.secondary
    case .checking, .unavailable: return Color(nsColor: .systemGray)
    case .running: return Color(nsColor: .systemBlue)
    case .passed: return Color(nsColor: .systemGreen)
    case .failed: return Color(nsColor: .systemRed)
    case .attention: return Color(nsColor: .systemOrange)
    }
}

/// 팝오버 전체. 좌우 2단 배치(2026-11-23 사용자 요청: 세로로만 쌓여 답답하고, 비교 표가 잘렸다).
/// 위: 경고와 터미널 안내(전체 폭).
/// 가운데 왼쪽: 프로젝트 머리(선택·추가·관리), 환경 목록과 [모두 실행], 환경 추가. "무엇을 볼지 고르는 곳"이다.
/// 가운데 오른쪽: 선택한 환경의 상세와 환경 비교. "고른 것의 결과"다. 두 단은 따로 스크롤한다.
/// 아래: [캐릭터 보이기]·[완료 알림]과 알림 권한 안내.
/// [종료] 버튼은 두지 않는다(사용자 결정). 종료는 메뉴 막대 아이콘 오른쪽 클릭(또는 control+클릭) 메뉴에 있다.
struct PopoverRootView: View {
    @ObservedObject var model: PopoverViewModel

    /// 왼쪽 단 폭(pt). 머리 줄(프로젝트 Picker 최대 200, "+ 프로젝트", "⋯")과 환경 행(이름, 버전, 진행 수, ▶, ⋯)이
    /// 한 줄에 들어가는 폭이다. 더 줄이면 Picker와 행의 버전 글자가 먼저 잘린다.
    static let leftWidth: CGFloat = 320
    /// 오른쪽 단 폭(pt). 링 3개와 건수 4열이 여유 있게 들어가고, 환경 비교 표의 열 2~3개가 가로 스크롤 없이 보이는 폭이다.
    static let rightWidth: CGFloat = 460
    /// 두 단 사이 간격(pt). 가운데 세로 구분선 양옆에 같은 간격이 들어간다.
    static let columnSpacing: CGFloat = 12
    /// 가운데(두 단) 높이 기본값(pt). 앱 전체 동시 실행 상한인 환경 10개가 왼쪽 목록에 스크롤 없이 들어가도록 잡았다
    /// (사용자 요청). 환경 행 하나가 약 56pt라 10개에 약 560pt, 머리·"환경" 줄·"+ 환경 추가"를 더해 720pt다.
    /// 작은 화면에서는 bodyHeight가 화면 높이 기준 상한(ManagementPresentation.maxScrollHeight)으로 더 줄인다.
    static let preferredBodyHeight: CGFloat = 720

    /// 가운데 높이. 내용 양과 상관없이 고정해, 환경을 바꾸거나 실패를 펼쳐도 팝오버 크기가 출렁이지 않게 한다.
    /// 화면이 작으면 화면 높이 기준 상한을 따른다. 그러지 않으면 팝오버 아래가 화면 밖으로 나가 [완료 알림] 줄이 안 보인다.
    private var bodyHeight: CGFloat {
        let screenCap = CGFloat(ManagementPresentation.maxScrollHeight(
            visibleScreenHeight: NSScreen.main.map { Double($0.visibleFrame.height) }))
        return min(screenCap, Self.preferredBodyHeight)
    }

    var body: some View {
        let state = model.state
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(model.notices.enumerated()), id: \.offset) { _, notice in
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Color(nsColor: .systemOrange))
                    .fixedSize(horizontal: false, vertical: true)
            }
            // 등록하지 않은 Python 환경의 터미널 실행 안내(6단계). 경고가 아니라 안내라 회색으로 보인다.
            if let notice = state.terminalNotice {
                Label(notice, systemImage: "terminal")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state.projects.isEmpty {
                // 프로젝트가 없으면 고를 것도 결과도 없으므로 두 단으로 나누지 않고 추가 버튼만 크게 보인다.
                emptyProjects(state)
            } else {
                HStack(alignment: .top, spacing: Self.columnSpacing) {
                    leftColumn(state)
                        .frame(width: Self.leftWidth, alignment: .topLeading)
                    Divider()
                    rightColumn(state)
                        .frame(width: Self.rightWidth, alignment: .topLeading)
                }
                // 높이를 고정해야 두 단의 ScrollView가 이 높이 안에서 각자 스크롤한다.
                .frame(height: bodyHeight, alignment: .top)
            }
            Divider()
            HStack {
                // 7단계 캐릭터 켜고 끄기(사용자 결정 1=A, 기본은 보임). @State를 쓸 수 없어(SwiftUIMacros 없음)
                // 뷰 모델 값을 읽고 쓰는 Binding을 직접 만든다. 값은 AppDelegate가 저장하고 다시 넣어 준다.
                Toggle("캐릭터 보이기", isOn: Binding(get: { model.characterVisible },
                                                    set: { model.onToggleCharacter($0) }))
                    .toggleStyle(.checkbox)
                    .help("화면 구석의 여우 캐릭터를 보이거나 숨깁니다. 캐릭터를 누르면 이 팝오버가 열립니다.")
                // 8단계 완료 알림 켜고 끄기(기본은 켬). 끄면 권한과 상관없이 보내지 않는다. 바인딩 방식은 위 토글과 같다.
                Toggle("완료 알림", isOn: Binding(get: { model.notificationsEnabled },
                                                 set: { model.onToggleNotifications($0) }))
                    .toggleStyle(.checkbox)
                    .help("pytest 실행이 끝나면 macOS 알림을 보냅니다. 직접 중지한 실행은 보내지 않습니다.")
                Spacer()
            }
            // 토글은 켰는데 시스템 설정에서 알림이 거부된 상태. 경고가 아니라 안내라 회색으로 보인다.
            // 권한이 없어도 팝오버·캐릭터·실행은 그대로 동작하므로 막지 않고 고치는 길만 알려 준다.
            if let notice = model.notificationNotice {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(notice).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("설정 열기") { model.onOpenNotificationSettings() }
                        .controlSize(.small)
                        .help("시스템 설정의 알림 화면을 엽니다.")
                }
            }
        }
        .padding(12)
        // 폭 = 왼쪽 단 + 간격 + 구분선(1pt) + 간격 + 오른쪽 단 + 바깥 여백(양쪽 12pt).
        .frame(width: Self.leftWidth + Self.columnSpacing * 2 + 1 + Self.rightWidth + 24, alignment: .leading)
        // 세로는 내용 크기에 맞춘다. 가운데는 위에서 높이를 고정했으므로, 경고·안내 줄이 있을 때만 그만큼 커진다.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 남아 있는 스크롤 요청이 있으면 "환경 비교" 절로 스크롤한다.
    /// 조금 늦춰 부르는 이유: 요청은 팝오버를 띄우기 직전에 오고, 그 차례에는 선택 환경이 바뀐 새 내용이 아직 그려지지 않아
    /// 절의 위치를 모른다. 바로 부르면 아무 일도 일어나지 않는다(앞 내용 기준으로 스크롤하거나 대상이 없다).
    private func scrollToComparison(_ proxy: ScrollViewProxy) {
        guard model.comparisonScrollPending else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard model.comparisonScrollPending else { return }
            model.comparisonScrollPending = false
            withAnimation { proxy.scrollTo(ComparisonView.anchorID, anchor: .top) }
        }
    }

    /// 프로젝트가 하나도 없을 때: 가운데 큰 "프로젝트 추가" 버튼과 한 줄 안내만.
    @ViewBuilder private func emptyProjects(_ state: PopoverState) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "folder.badge.plus").font(.system(size: 28)).foregroundStyle(.secondary)
            Button(action: { model.onAddProject() }) {
                Text("프로젝트 추가").frame(minWidth: 160)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            if let message = state.emptyMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    /// 왼쪽 단: 프로젝트 머리(고정), 구분선, 스크롤 영역("환경" 줄과 [모두 실행], 환경 목록, 환경 추가 폼이나 버튼).
    /// 머리를 스크롤 밖에 두는 이유: 환경 목록을 내려도 지금 어느 프로젝트를 보는지와 프로젝트 전환이 늘 보이게 하려는 것이다.
    @ViewBuilder private func leftColumn(_ state: PopoverState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(state)
            if let confirmation = model.removal, case .project = confirmation.target {
                RemovalConfirmView(confirmation: confirmation, model: model)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    environmentHeading(state)
                    if let message = state.emptyMessage {
                        Text(message).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        environmentList(state)
                    }
                    if let form = model.form {
                        EnvironmentFormView(form: form, model: model)
                    } else {
                        Button(action: { model.openAddForm() }) {
                            Label("환경 추가", systemImage: "plus")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                // 세로 스크롤 막대가 행 오른쪽 "⋯" 버튼을 덮지 않게 조금 띄운다.
                .padding(.trailing, 4)
            }
        }
    }

    /// 오른쪽 단: 선택한 환경 이름, 상세, 환경 비교. 내용이 길면 이 단만 스크롤한다.
    /// ScrollViewReader는 9단계 묶음 요약 알림을 눌렀을 때 "환경 비교" 절로 스크롤하는 데 쓴다.
    /// 상세도 비교도 없으면(환경이 아직 없음) 스크롤 대신 가운데 안내를 보인다. 빈 칸으로 두면 고장처럼 보인다.
    @ViewBuilder private func rightColumn(_ state: PopoverState) -> some View {
        if state.detail == nil && state.comparison == nil {
            VStack(spacing: 8) {
                Image(systemName: "list.bullet.rectangle").font(.system(size: 28)).foregroundStyle(.secondary)
                Text(state.rows.isEmpty ? "환경을 추가하면 실행 결과가 여기에 보입니다." : "왼쪽에서 환경을 고르세요.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        selectedTitle(state)
                        if let detail = state.detail {
                            DetailView(detail: detail, model: model)
                        }
                        // 9단계: 선택한 환경 상세 아래 "환경 비교" 절. 결과가 있는 환경이 2개 이상일 때만 값이 있다.
                        if let comparison = state.comparison {
                            Divider()
                            ComparisonView(comparison: comparison, model: model).id(ComparisonView.anchorID)
                        }
                    }
                    .padding(.trailing, 4)
                }
                .onChange(of: model.comparisonScrollRequest) { _ in scrollToComparison(proxy) }
                .onAppear { scrollToComparison(proxy) }
            }
        }
    }

    /// 오른쪽 단 맨 위 제목: 선택한 환경 이름과 Python 버전.
    /// 예전 한 단 배치에서는 상세가 선택 행 바로 아래에 있어 필요 없었지만, 좌우로 떨어지면서 무엇의 결과인지 바로 보이게 넣었다.
    @ViewBuilder private func selectedTitle(_ state: PopoverState) -> some View {
        if let row = state.rows.first(where: \.isSelected) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.name).font(.headline).lineLimit(1)
                Text(row.versionText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    /// 왼쪽 단 머리: 프로젝트 이름(여럿이면 Picker), "+ 프로젝트", "⋯"(환경 전체 다시 검사, 프로젝트 제거),
    /// 아래에 폴더 경로와 폴더 없음 오류. [모두 실행]은 환경 목록 바로 위 "환경" 줄로 옮겼다(environmentHeading).
    @ViewBuilder private func header(_ state: PopoverState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if state.projects.count > 1 {
                    Picker("프로젝트", selection: Binding(get: { state.selectedProjectID },
                                                        set: { model.selectProject($0) })) {
                        ForEach(state.projects) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200)
                } else {
                    Text(state.projects.first?.name ?? "pytest Menu Helper").font(.headline).lineLimit(1)
                }
                Button(action: { model.onAddProject() }) {
                    Label("프로젝트", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .help("프로젝트 폴더를 추가합니다")
                Spacer()
                if let projectID = state.selectedProjectID {
                    Menu {
                        Button("환경 전체 다시 검사") { model.onRecheckProject(projectID) }
                        Divider()
                        Button("프로젝트 제거...") { model.requestRemoval(.project(projectID)) }
                            .disabled(state.projectRemoveBlockedReason != nil)
                        // 꺼진 이유를 메뉴 안에 바로 보여 준다(4단계 메뉴의 이유 줄과 같다).
                        if let reason = state.projectRemoveBlockedReason { Text(reason) }
                    } label: {
                        Image(systemName: "ellipsis.circle").imageScale(.large)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("프로젝트 관리")
                }
            }
            if let path = state.selectedProjectPath {
                Text(path).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(path)
            }
            // 8단계: 등록한 폴더가 없어졌으면(이름 변경·이동·삭제) 경로 바로 아래에 오류와 고치는 버튼을 둔다.
            // 환경 행보다 먼저 보이는 자리라, ▶를 누르기 전에 원인을 알 수 있다.
            // 왼쪽 단이 좁아 오류 문장이 길면 잘리지 않고 줄바꿈되게 세로 크기를 내용에 맞춘다.
            if let error = state.projectFolderError, let projectID = state.selectedProjectID {
                HStack(spacing: 6) {
                    Label(error, systemImage: "folder.badge.questionmark")
                        .font(.caption).foregroundStyle(Color(nsColor: .systemRed))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("폴더 다시 지정") { model.onRelocateProject(projectID) }
                        .controlSize(.small)
                        .help("옮기거나 이름을 바꾼 폴더를 고릅니다. 등록한 환경은 그대로 둡니다.")
                }
                .padding(.top, 2)
            }
        }
    }

    /// 환경 목록 위 한 줄: "환경"과 개수, 오른쪽에 [모두 실행]/[모두 중지](9단계).
    /// 프로젝트 머리에 있던 버튼을 여기로 옮긴 이유: 왼쪽 단이 좁아 머리 한 줄에 다 들어가지 않고,
    /// 이 버튼이 실제로 움직이는 대상(아래 환경 행들) 바로 위에 있는 편이 뜻이 분명하다.
    @ViewBuilder private func environmentHeading(_ state: PopoverState) -> some View {
        HStack(spacing: 6) {
            Text("환경").font(.system(size: 12, weight: .semibold))
            if !state.rows.isEmpty {
                Text("\(state.rows.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Spacer()
            // 그 프로젝트에 앱 실행(차례 기다림 포함)이 있으면 같은 자리가 [모두 중지]가 된다.
            // 꺼진 이유와 건너뛸 환경은 도움말(마우스 올림)에 있다. 값과 문구는 ResultPresentation.projectRunAction이 정한다.
            if let projectID = state.selectedProjectID, let action = state.projectRunAction {
                switch action {
                case .runAll(let enabled, let help):
                    Button(action: { model.onRunAll(projectID) }) { Label("모두 실행", systemImage: "play.fill") }
                        .controlSize(.small).disabled(!enabled).help(help)
                case .stopAll(let enabled, let help):
                    Button(action: { model.onStopAll(projectID) }) { Label("모두 중지", systemImage: "stop.fill") }
                        .controlSize(.small).disabled(!enabled).help(help)
                }
            }
        }
    }

    /// 환경 목록. 제거 확인 상자는 그 환경 행 바로 아래에 붙인다(어느 환경을 지우는지 헷갈리지 않게).
    /// 예전에는 환경이 5개 이상이면 목록만 따로 스크롤했지만, 이제 왼쪽 단 전체가 스크롤하므로 겹친 스크롤을 두지 않는다.
    @ViewBuilder private func environmentList(_ state: PopoverState) -> some View {
        VStack(spacing: 2) {
            ForEach(state.rows) { row in
                EnvRowView(row: row, model: model)
                if let confirmation = model.removal,
                   case .environment(let envID, _) = confirmation.target, envID == row.id {
                    RemovalConfirmView(confirmation: confirmation, model: model)
                }
            }
        }
    }
}

/// 환경 한 줄: 상태 점, 이름·Python 버전, 진행 바, 상태 문구, ▶/■ 버튼, "⋯"(다시 검사, 제거).
/// 조치 필요·오류면 아래에 문제 문장과 [명령 복사]가 붙는다. 행을 누르면 선택된다.
struct EnvRowView: View {
    let row: EnvRowModel
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        let color = toneColor(row.tone)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Circle().fill(color).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(row.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text(row.versionText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                        if let text = row.progressText {
                            Text(text).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    if row.indeterminate {
                        // 전체 수를 모를 때(수집 대기·수집 전)는 값 없이 움직이는 바.
                        ProgressView().progressViewStyle(.linear).controlSize(.small)
                    } else if let progress = row.progress {
                        ProgressView(value: progress).progressViewStyle(.linear).controlSize(.small).tint(color)
                    }
                    Text(row.statusText).font(.caption).foregroundStyle(row.tone == .idle ? Color.secondary : color)
                        .lineLimit(1).truncationMode(.tail)
                        .help(row.actionHelp ?? row.statusText) // 긴 이유는 잘리므로 마우스를 올리면 전체를 보여 준다
                }
                actionButton
                moreMenu
            }
            ForEach(row.issues) { line in
                IssueLineView(line: line, copied: model.copiedCommand == line.fixCommand && line.fixCommand != nil) {
                    if let command = line.fixCommand { model.copy(command) }
                }
                .padding(.leading, 16)
            }
        }
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(row.isSelected ? Color.accentColor.opacity(0.15) : Color.clear))
        // 빈 공간을 눌러도 선택되게 한다. 없으면 글자 위를 눌러야만 선택된다.
        .contentShape(Rectangle())
        .onTapGesture { model.selectEnvironment(row.id) }
    }

    /// ▶ 또는 ■. 버튼 안을 누른 것은 행 선택 제스처보다 버튼이 먼저 받는다.
    @ViewBuilder private var actionButton: some View {
        switch row.action {
        case .run(let enabled):
            Button(action: { model.run(row.id) }) { Image(systemName: "play.fill") }
                .buttonStyle(.borderless).disabled(!enabled).help(row.actionHelp ?? "")
        case .stop(let enabled):
            Button(action: { model.onStop(row.id) }) { Image(systemName: "stop.fill") }
                .buttonStyle(.borderless).disabled(!enabled).help(row.actionHelp ?? "")
        }
    }

    /// 환경 관리 메뉴. 실행 중인 환경은 "환경 제거"를 끄고 이유를 메뉴 안에 보여 준다.
    private var moreMenu: some View {
        Menu {
            Button("이 환경 다시 검사") { model.onRecheckEnvironment(row.id) }
            Divider()
            Button("환경 제거...") {
                guard let projectID = model.state.selectedProjectID else { return }
                model.requestRemoval(.environment(envID: row.id, projectID: projectID))
            }
            .disabled(row.removeBlockedReason != nil)
            if let reason = row.removeBlockedReason { Text(reason) }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("환경 관리")
    }
}

/// 조치 줄 하나: 문제 문장, 설치 명령(고정폭, 한 줄), [명령 복사].
struct IssueLineView: View {
    let line: IssueLine
    /// 방금 이 명령을 복사했는지. 버튼 글자를 "복사됨"으로 바꾼다.
    let copied: Bool
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.text).font(.caption)
                .foregroundStyle(Color(nsColor: line.isError ? .systemRed : .systemOrange))
                .fixedSize(horizontal: false, vertical: true)
            if let command = line.fixCommand {
                HStack(spacing: 6) {
                    // 명령은 길어서 가운데를 줄인다. 전체는 마우스를 올리면 보인다.
                    Text(command).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).help(command)
                    Spacer(minLength: 0)
                    Button(copied ? "복사됨" : "명령 복사", action: onCopy)
                        .controlSize(.small)
                        .help("설치 명령을 클립보드에 복사합니다. 앱은 명령을 실행하지 않습니다.")
                }
            }
        }
    }
}

/// 인라인 제거 확인 상자. 실행 중이면 [제거]를 끄고 이유를 보여 준다.
struct RemovalConfirmView: View {
    let confirmation: RemovalConfirmation
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(confirmation.title).font(.system(size: 12, weight: .semibold))
            Text(confirmation.message).font(.caption).fixedSize(horizontal: false, vertical: true)
            if let reason = confirmation.blockedReason {
                Text(reason).font(.caption).foregroundStyle(Color(nsColor: .systemRed))
            }
            HStack {
                Spacer()
                Button("취소") { model.cancelRemoval() }
                Button("제거") { model.confirmRemoval() }.disabled(!confirmation.canConfirm)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .systemRed).opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .systemRed).opacity(0.3)))
    }
}

/// 인라인 "환경 추가" 폼: 후보 Python, "다른 파일 선택...", 이름, [취소][추가].
/// 입력값은 뷰 모델의 form에 있어, 파일 선택 창 때문에 팝오버가 닫혔다 열려도 그대로 남는다.
struct EnvironmentFormView: View {
    let form: EnvironmentFormState
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("환경 추가").font(.system(size: 12, weight: .semibold))
            Text("사용할 Python을 고르세요. 앱은 선택한 Python으로 정보를 읽기만 하고 환경을 바꾸지 않습니다.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if form.candidates.isEmpty && form.customPath == nil {
                Text("자동으로 찾은 후보가 없습니다(프로젝트 .venv, ~/.venvs). \"다른 파일 선택...\"으로 고르세요.")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
            } else {
                Picker("Python", selection: Binding(get: { form.choice }, set: { model.chooseFormPython($0) })) {
                    ForEach(Array(form.candidates.enumerated()), id: \.offset) { i, candidate in
                        Text("\(candidate.label)  (\(candidate.path))").tag(Optional(PythonChoice.candidate(i)))
                    }
                    if let path = form.customPath {
                        Text("직접 고른 파일  (\(path))").tag(Optional(PythonChoice.custom))
                    }
                }
                .labelsHidden()
            }
            Button("다른 파일 선택...") { model.onChoosePythonFile() }
                .help("Python 실행 파일을 직접 고릅니다(기본 폴더 ~/.venvs). 창이 닫히면 이 폼이 다시 열립니다.")
            TextField("환경 이름", text: Binding(get: { model.form?.name ?? "" }, set: { model.editFormName($0) }))
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.submitForm() }
            if let error = form.error {
                Text(error).font(.caption).foregroundStyle(Color(nsColor: .systemRed))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("취소") { model.cancelForm() }
                Button("추가") { model.submitForm() }.buttonStyle(.borderedProminent)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }
}

/// 선택한 환경의 상세: 환경 정보, 제목, 링 3개, 세부 건수, 안내, 실패한 테스트.
struct DetailView: View {
    let detail: EnvDetailModel
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !detail.info.isEmpty {
                // Python 경로와 설치 버전. 경로를 복사할 수 있게 선택 가능으로 둔다.
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(detail.info.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack(spacing: 6) {
                Circle().fill(toneColor(detail.tone)).frame(width: 8, height: 8)
                Text(detail.headline).font(.system(size: 13, weight: .semibold)).lineLimit(2)
            }
            HStack(spacing: 0) {
                RingView(ring: detail.progressRing, color: toneColor(.running)).frame(maxWidth: .infinity)
                RingView(ring: detail.passRing, color: toneColor(.passed)).frame(maxWidth: .infinity)
                ElapsedView(text: detail.elapsedText, startedAt: detail.liveStartedAt).frame(maxWidth: .infinity)
            }
            if !detail.counts.isEmpty { CountsView(items: detail.counts) }
            ForEach(Array(detail.notes.enumerated()), id: \.offset) { _, note in
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !detail.failures.isEmpty {
                Divider()
                FailureListView(envID: detail.envID, entries: detail.failures, finishedAt: detail.runFinishedAt, model: model)
            }
            // 실패 목록 아래에 둔다. 판정과 관계없이 skip·xfail·xpass가 1건 이상이면 보인다(attentionTitle이 nil이 아님).
            if let title = detail.attentionTitle {
                Divider()
                AttentionListView(envID: detail.envID, title: title, groups: detail.attentionGroups, model: model)
            }
        }
    }
}

/// 링 하나. fraction이 nil이면 바탕 링만 그린다(값을 모름).
struct RingView: View {
    let ring: RingModel
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 6)
                if let fraction = ring.fraction {
                    Circle().trim(from: 0, to: fraction)
                        .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        // 12시 방향에서 시작하게 돌린다. 기본은 3시 방향이다.
                        .rotationEffect(.degrees(-90))
                }
                Text(ring.center).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 6)
            }
            .frame(width: 58, height: 58)
            Text(ring.caption).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// 오른쪽 칸: 소요 시간. 실행 중이면 0.1초마다 경과 시간을 다시 그린다.
/// TimelineView를 쓰는 이유: 실행 상태 알림은 진행이 바뀔 때만 오므로, 긴 테스트 하나가 도는 동안에는
/// 알림만으로는 시간이 멈춰 보인다.
/// 0.1초 간격인 이유: 10초 미만은 소수 1자리로 보여 주는데, 1초 간격으로 그리면 그리는 시각이 시작 시각과
/// 거의 정수 초만큼 떨어져 있어 소수 자리가 늘 .0으로 멈춰 보였다(사용자 보고, 2026-11-17).
/// 팝오버가 닫혀 있으면 이 뷰도 그려지지 않으므로 0.1초 간격의 비용은 열려 있는 동안에만 든다.
struct ElapsedView: View {
    let text: String
    let startedAt: Date?

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 6)
                if let start = startedAt {
                    TimelineView(.periodic(from: .now, by: 0.1)) { context in
                        label(ResultPresentation.formatElapsed(context.date.timeIntervalSince(start)))
                    }
                } else {
                    label(text)
                }
            }
            .frame(width: 58, height: 58)
            Text("소요 시간").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 6)
    }
}

/// 세부 건수 8개를 4열로 보여 준다. 0인 항목은 흐리게 한다.
struct CountsView: View {
    let items: [CountItem]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: 4),
                  alignment: .leading, spacing: 6) {
            ForEach(items) { item in
                HStack(spacing: 4) {
                    Circle().fill(toneColor(item.tone)).frame(width: 6, height: 6)
                    Text(item.label).lineLimit(1)
                    Text("\(item.value)").fontWeight(.semibold).monospacedDigit()
                }
                .font(.caption)
                .opacity(item.isZero ? 0.4 : 1)
            }
        }
    }
}

/// 실패한 테스트 목록. 목록 전체는 최대 300pt까지만 커지고 넘으면 스크롤한다(팝오버가 화면을 넘지 않게).
struct FailureListView: View {
    let envID: String
    let entries: [FailureEntry]
    /// 이 결과가 정해진 시각. 위치를 열 때 파일이 그 뒤에 수정됐는지 비교한다.
    let finishedAt: Date?
    /// 펼친 항목은 뷰 모델이 기억한다(@State를 쓸 수 없는 이유는 파일 상단 참고).
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("실패한 테스트 \(entries.count)").font(.system(size: 12, weight: .semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entries) { entry in
                        let key = envID + "|" + entry.id
                        FailureRowView(entry: entry, isExpanded: model.expandedFailures.contains(key),
                                       feedback: model.openFeedback[key], toggle: {
                            model.toggleFailure(key)
                        }, openLocation: {
                            model.openLocation(key: key, entry: entry, finishedAt: finishedAt)
                        })
                    }
                }
            }
            .frame(maxHeight: 300)
        }
    }
}

/// 실패 한 줄. 누르면 펼쳐져 단계별 오류 메시지와 traceback을 보여 주고, "파일:줄"을 누르면 VS Code에서 그 위치를 연다.
/// 펼치기 Button(화살표, 이름, 요약)과 위치 Button을 형제로 둔다. 위치 Button을 펼치기 Button 안에 넣으면 누름이 겹친다.
/// 이렇게 두면 키보드 포커스와 VoiceOver가 진짜 버튼 둘만 읽는다. 상태 줄의 나머지 빈 곳은 마우스로만 펼쳐지게 탭 제스처를 붙인다.
struct FailureRowView: View {
    let entry: FailureEntry
    let isExpanded: Bool
    /// 위치를 연 결과(이유 또는 주의). 없으면 줄을 그리지 않는다.
    let feedback: EditorOpenFeedback?
    let toggle: () -> Void
    let openLocation: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Button(action: toggle) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption).foregroundStyle(.secondary).frame(width: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            // nodeid는 길어서 접힌 상태에서는 가운데를 줄인다(파일명과 테스트 이름이 둘 다 보이게).
                            Text(entry.title).font(.system(size: 11, design: .monospaced))
                                .lineLimit(isExpanded ? nil : 1).truncationMode(.middle)
                            if !isExpanded, let summary = entry.summary {
                                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // 상태·위치 줄은 제목 아래에 화살표 폭만큼 들여 쓴다. 빈 곳과 상태 글자는 마우스로 누르면 펼쳐진다.
                HStack(spacing: 6) {
                    Text(entry.statusLabel).foregroundStyle(toneColor(entry.tone))
                        .contentShape(Rectangle()).onTapGesture(perform: toggle)
                    if let location = entry.locationText, entry.target != nil {
                        Button(action: openLocation) {
                            Text(location).foregroundStyle(Color.accentColor).lineLimit(1).truncationMode(.head)
                        }
                        .buttonStyle(.plain)
                        .help("VS Code에서 열기")
                    } else {
                        // 위치가 없으면 눌러 볼 곳이 없으므로 이유를 처음부터 적어 둔다.
                        Text(EditorOpener.noLocationReason).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                        .contentShape(Rectangle()).onTapGesture(perform: toggle)
                }
                .font(.caption)
                .padding(.leading, 16)
                if let feedback = feedback, let message = feedback.message {
                    Text(message).font(.caption)
                        .foregroundStyle(toneColor(feedback.isFailure ? .failed : .attention))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 16)
                }
            }
            if isExpanded {
                ForEach(Array(entry.sections.enumerated()), id: \.offset) { _, section in
                    SectionView(section: section)
                }
                .padding(.leading, 16)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }
}

/// "확인이 필요한 테스트 N" 절. 그룹마다 "<상태> <건수> · <이유>" 한 줄을 접어 두고, 누르면 테스트 이름을 펼친다.
/// 이 절에는 따로 maxHeight 스크롤을 두지 않는다. 오른쪽 단 전체가 이미 세로 스크롤이라, 안에 스크롤을 또 두면
/// 바퀴 스크롤이 안쪽에 걸려 아래 "환경 비교" 절로 내려가기 어렵다. 대신 그룹당 이름은 최대 50개만 그린다.
struct AttentionListView: View {
    let envID: String
    /// "확인이 필요한 테스트 N"(EnvDetailModel.attentionTitle).
    let title: String
    let groups: [AttentionGroup]
    /// 펼친 그룹은 뷰 모델이 기억한다(@State를 쓸 수 없는 이유는 파일 상단 참고).
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold))
            ForEach(groups) { group in
                let key = envID + "|" + group.id
                AttentionGroupView(group: group, isExpanded: model.expandedAttention.contains(key)) {
                    model.toggleAttention(key)
                }
            }
        }
    }
}

/// 그룹 한 줄과 펼친 테스트 이름 목록.
struct AttentionGroupView: View {
    let group: AttentionGroup
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: toggle) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption).foregroundStyle(.secondary).frame(width: 10)
                    // 상태 라벨만 세부 건수와 같은 색으로 칠하고, 건수·이유는 기본 글자색으로 둔다(이유가 길어도 읽기 쉽게).
                    Text(group.statusLabel).foregroundStyle(toneColor(group.tone))
                    // 이유는 여러 줄일 수 있어 접힌 상태에서는 2줄까지만 보이고, 펼치면 전부 보인다. 전체는 마우스를 올려도 보인다.
                    Text("\(group.count) · \(group.reasonText)")
                        .lineLimit(isExpanded ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .font(.caption)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(group.summary)
            if isExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(group.shownTitles.enumerated()), id: \.offset) { _, name in
                        // nodeid는 길어서 가운데를 줄인다(파일명과 테스트 이름이 둘 다 보이게). 전체 이름은 마우스를 올리면 보인다.
                        Text(name).font(.system(size: 11, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle)
                            .help(name)
                            .textSelection(.enabled)
                    }
                    if let more = group.moreText {
                        Text(more).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 16)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }
}

/// 단계 하나의 실패: 제목, 오류 메시지, traceback(고정폭, 세로 스크롤, 텍스트 선택 가능).
struct SectionView: View {
    let section: FailureSection

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section.title).font(.caption).fontWeight(.semibold)
            if let message = section.message {
                Text(message).font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if let detail = section.detail, !detail.isEmpty {
                // 긴 traceback은 이 상자 안에서만 스크롤한다(최대 220pt). 팝오버 높이를 넘지 않게 하기 위함이다.
                ScrollView {
                    Text(detail)
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
                .frame(maxHeight: 220)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.25)))
            }
        }
    }
}

/// 9단계 "환경 비교" 절. 열 = 환경(이름·Python 버전·출처·끝난 시각), 행 = 테스트, 칸 = 그 환경에서의 결과.
/// 결과가 다른 테스트를 먼저 보이고, 모두 같은 테스트는 "모두 같음 N건" 한 줄로 접는다(누르면 펼친다).
/// 값(정렬, 칸 글자, 경고, 함께/따로 실행 문구)은 모두 PMHCore의 EnvComparison이 정한다. 이 뷰는 그리기만 한다.
/// 표는 늘 가로 스크롤 안에 둔다. 열 폭이 환경 이름·Python 버전 길이에 따라 달라 몇 열까지 오른쪽 단(460pt)에 들어갈지
/// 미리 알 수 없기 때문이다. 다 들어가면 스크롤할 것이 없어 그냥 표로 보인다. 최대 10개 환경까지 이 방식으로 본다.
struct ComparisonView: View {
    /// ScrollViewReader가 이 절로 스크롤할 때 쓰는 id.
    static let anchorID = "pmh.comparison"
    /// 테스트 이름 칸 폭(pt). nodeid는 길어서 가운데를 줄이고, 전체 이름은 마우스를 올리면 보인다.
    private static let nameWidth: CGFloat = 140
    /// 환경 칸 최소 폭(pt). "수집 오류"가 한 줄에 들어가는 폭이다.
    private static let cellWidth: CGFloat = 72
    /// 결과가 다른 테스트를 한 번에 그리는 최대 수. 수백 건이 다르면 팝오버가 느려지므로 나머지는 수만 적는다.
    private static let maxRows = 50

    let comparison: EnvComparisonModel
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("환경 비교").font(.system(size: 12, weight: .semibold))
                if let relation = comparison.relationText {
                    Text(relation).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if let warning = comparison.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Color(nsColor: .systemOrange))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(comparison.notes.enumerated()), id: \.offset) { _, note in
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if comparison.columns.count >= 2 { table }
        }
    }

    /// 비교 표. 예전에는 열이 3개를 넘을 때만 가로 스크롤에 넣었는데, 열 폭이 글자 길이에 따라 달라
    /// 3개여도 셋째 열이 잘리는 일이 있었다(README 캡처의 pmh-3.9 열). 그래서 늘 가로 스크롤 안에 둔다.
    private var table: some View {
        ScrollView(.horizontal, showsIndicators: true) { grid.padding(.bottom, 6) }
    }

    private var grid: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
            GridRow {
                Text("테스트").font(.caption2).foregroundStyle(.secondary)
                    .frame(width: Self.nameWidth, alignment: .leading)
                ForEach(comparison.columns) { column in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(column.name).font(.caption.weight(.semibold)).lineLimit(1)
                            .foregroundStyle(column.isSelected ? Color.accentColor : Color.primary)
                        Text(column.pythonText).lineLimit(1)
                        Text(column.sourceText).lineLimit(1)
                        Text(column.finishedText).lineLimit(1)
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(minWidth: Self.cellWidth, alignment: .leading)
                    .help("\(column.name) · \(column.pythonText) · \(column.sourceText) · \(column.finishedText)")
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            if comparison.differingRows.isEmpty {
                GridRow {
                    Text("결과가 다른 테스트가 없습니다.").font(.caption).foregroundStyle(.secondary)
                        .gridCellColumns(comparison.columns.count + 1)
                }
            } else {
                ForEach(comparison.differingRows.prefix(Self.maxRows)) { row in rowView(row) }
                if comparison.differingRows.count > Self.maxRows {
                    GridRow {
                        Text("결과가 다른 테스트 \(comparison.differingRows.count - Self.maxRows)건 더 있음")
                            .font(.caption).foregroundStyle(.secondary)
                            .gridCellColumns(comparison.columns.count + 1)
                    }
                }
            }
            if let same = comparison.sameSummary {
                GridRow {
                    Button(action: { model.toggleComparisonSame() }) {
                        HStack(spacing: 4) {
                            Image(systemName: model.comparisonSameExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption2)
                            Text(same).font(.caption)
                        }
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("모든 환경에서 결과가 같은 테스트입니다. 누르면 펼칩니다.")
                    .gridCellColumns(comparison.columns.count + 1)
                }
                if model.comparisonSameExpanded {
                    ForEach(comparison.sameRows.prefix(Self.maxRows)) { row in rowView(row) }
                }
            }
        }
    }

    /// 표의 한 줄: 테스트 이름과 환경별 칸.
    private func rowView(_ row: ComparisonRow) -> some View {
        GridRow {
            Text(row.title).font(.system(size: 11, design: .monospaced))
                .lineLimit(1).truncationMode(.middle)
                .frame(width: Self.nameWidth, alignment: .leading)
                .help(row.title)
                .textSelection(.enabled)
            ForEach(Array(row.cells.enumerated()), id: \.offset) { _, cell in
                Text(cell.label).font(.caption).lineLimit(1)
                    .foregroundStyle(cell.tone == .idle ? Color.secondary : toneColor(cell.tone))
                    .frame(minWidth: Self.cellWidth, alignment: .leading)
            }
        }
    }
}
