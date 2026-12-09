// AppDelegate.swift
// 메뉴 막대 앱의 본체. 상태 막대 아이콘, 결과 팝오버, 등록 파일 저장, 환경 검사, pytest 실행·중지를 잇는다.
// 입력: 등록 파일(ProjectStore), 환경 검사 결과(EnvironmentChecker), 실행 상태 알림(RunController),
// 팝오버 화면의 사용자 동작(PopoverViewModel의 콜백).
// 출력: 팝오버 화면 상태, 등록 파일 저장, 폴더·파일 선택 창, 클립보드 복사, pytest 실행·중지 요청.
// 아이콘 왼쪽 클릭은 팝오버를 연다. 앱의 동작(프로젝트·환경 추가와 제거, 다시 검사, 설치 명령 복사)은
// 팝오버 안에 있다(PopoverView.swift). 오른쪽 클릭(또는 control+클릭)은 "종료" 하나만 있는 작은 메뉴다.
// 종료는 이 메뉴에만 있다(2026-11-23 팝오버의 [종료] 버튼을 뺐다, 사용자 결정).
// 예전에는 같은 기능을 큰 NSMenu와 팝오버 두 곳에서 관리했는데, 열린 메뉴 갱신 코드가 복잡하고 어긋나기 쉬워
// 팝오버 한 곳으로 모았다.
// 실행 중인 환경과 그 환경이 속한 프로젝트는 제거할 수 없다. 제거하면 팝오버에서 그 행(■ 중지)이 사라지고
// 그 실행이 끝날 때까지 다른 환경의 ▶도 꺼진 채 남기 때문이다. 화면에서 막고, 동작 함수에서도 한 번 더 막는다.
// 6단계: 다른 터미널에서 실행한 pytest를 ExternalRunWatcher가 이벤트 폴더에서 찾아 등록 환경에 연결한다.
// 앱 실행 상태(RunController)와 외부 실행 상태(감시기)를 RunSnapshot.merged로 합쳐 팝오버에 넣는다.
// 이벤트 폴더는 공통 설정 파일(config.json)로 정한다(AppPaths.resolve, 플러그인과 같은 규칙).
// 외부 실행의 감지·연결·결과와 그때의 행 문구는 시스템 로그(subsystem dev.yohwan.pytest-menu-helper,
// category external)에 남긴다. 화면 자동화가 없어 통합 검증을 이 로그로 한다(docs/APP.md "6단계").
// 7단계: 화면 구석의 캐릭터 창(CharacterWindow.swift)이 같은 합친 상태(merged)를 따른다. pushPopoverState에서
// CharacterPresentation.state로 포즈를 정해 넣으므로, 앱 ▶ 실행과 터미널 실행이 같은 규칙으로 캐릭터를 움직인다.
// 캐릭터를 누르면 결과 팝오버를 캐릭터 옆에 열고, 캐릭터가 따르던 환경을 선택해 보여 준다.
// 포즈 전환은 시스템 로그(category character)에 남긴다(docs/CHARACTER.md).
// 8단계: pushPopoverState마다 같은 합친 상태를 Notifier(Notifier.swift)에 넘겨, 새로 끝난 실행마다 완료 알림을
// 한 번 보낸다(중단은 보내지 않음). 알림을 누르면 캐릭터 클릭과 같이 그 환경을 고른 팝오버를 연다.
// 팝오버 맨 아래 [완료 알림] 토글과, 권한이 거부됐을 때의 안내 줄·[설정 열기]도 여기서 잇는다.
// 프로젝트 폴더가 없어졌는지는 시작·검사·팝오버 열기 때 확인해(refreshProjectFolders) 프로젝트 줄에 보이고,
// [폴더 다시 지정]은 환경 등록을 그대로 둔 채 경로만 바꾼다(relocateProject).
// 9단계: 프로젝트 줄 [모두 실행]은 실행할 수 있는 환경(ResultPresentation.runAllTargets)을 RunController.startAll로
// 한 묶음으로 시작하고, [모두 중지]는 그 프로젝트의 차례 기다림을 먼저 취소한 뒤 실행 중인 환경을 멈춘다(runAll·stopAll).
// 묶음 요약 알림을 누르면 실패한 첫 환경을 고르고 "환경 비교" 절까지 스크롤한 팝오버를 연다.

import AppKit
import os
import PMHCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    /// 오른쪽 클릭 메뉴("종료"만). 열 때만 statusItem에 잠깐 건다(showQuitMenu 참고).
    private let quitMenu = NSMenu()
    /// 왼쪽 클릭으로 여는 팝오버. 바깥을 누르면 닫힌다(.transient).
    private let popover = NSPopover()
    /// 팝오버 화면의 상태. 등록·검사·실행 상태가 바뀔 때마다 pushPopoverState로 넣는다.
    private let popoverModel = PopoverViewModel()
    /// 팝오버가 마지막으로 닫힌 시각. 아이콘을 눌러 닫을 때 바로 다시 열리는 것을 막는 데 쓴다(togglePopover 참고).
    private var popoverClosedAt: Date?
    /// 팝오버를 붙여 연 뷰(메뉴 막대 아이콘 또는 캐릭터). 선택 창 뒤에 다시 열 때 같은 자리에 연다.
    private weak var popoverAnchor: NSView?
    /// 캐릭터 창(7단계). 앱 시작 때(applicationDidFinishLaunching) 만든다. NSApplication이 준비되기 전에 창을 만들지 않기 위함이다.
    private var character: CharacterWindowController?
    /// 폴더·파일 선택 창이 떠 있는지. 떠 있는 동안 아이콘 클릭으로 팝오버가 겹쳐 열리지 않게 한다.
    private var panelIsOpen = false
    private let store = ProjectStore()
    private var registry = Registry()
    /// 등록 파일 읽기 경고(깨진 파일 등). 팝오버 위쪽에 보인다.
    private var loadWarning: String?
    /// 마지막 저장 실패 문장. 다음 저장이 성공하면 지운다.
    private var saveError: String?
    private var checks: [String: EnvCheck] = [:] // 환경 id → 결과(없으면 검사 중)
    /// 컨트롤러 알림을 받는 직렬 큐. 여기서 메인 런루프의 common 모드로 다시 넘긴다(runStateArrived 참고).
    private let notifyQueue = DispatchQueue(label: "pmh.menu-notify")
    /// pytest 실행 담당. 프로세스·파일 읽기·집계는 컨트롤러의 백그라운드 큐에서 한다.
    /// 변경 알림은 notifyQueue로 받은 뒤 메인 스레드에 넘긴다.
    /// 공통 설정 파일까지 반영한 저장 위치와, 설정 파일을 쓸 수 없을 때의 안내(팝오버 위 주황 문장).
    /// 앱 시작 때 한 번만 읽는다. 설정을 바꾸면 앱을 다시 시작해야 한다(플러그인은 실행마다 읽는다).
    private let resolvedPaths = AppPaths.resolve(base: AppPaths.defaultBase)
    private lazy var controller = RunController(paths: resolvedPaths.paths, notifyQueue: notifyQueue) { [weak self] snapshot in
        self?.runStateArrived(snapshot)
    }
    /// 다른 터미널 실행 감시기. 앱이 시작한 실행 ID는 컨트롤러에 물어 제외한다(같은 실행이 두 번 보이지 않게).
    private lazy var watcher = ExternalRunWatcher(
        eventsDir: resolvedPaths.paths.eventsDir,
        isAppRun: { [weak self] runID in self?.controller.isAppRun(runID) ?? false },
        notifyQueue: notifyQueue,
        onChange: { [weak self] snapshot in self?.externalStateArrived(snapshot) },
        onLog: { message in AppDelegate.log.notice("\(message, privacy: .public)") })
    /// 외부 실행 로그. 개인 정보 가림을 끄는(.public) 이유: 경로·실행 ID를 검증에 그대로 봐야 한다(로컬 기기 로그).
    static let log = Logger(subsystem: "dev.yohwan.pytest-menu-helper", category: "external")
    private var runSnapshot = RunSnapshot()
    private var externalSnapshot = ExternalSnapshot()
    /// 감시기에 마지막으로 넘긴 매칭 대상. 같으면 다시 넘기지 않는다.
    private var lastTargets: [ProjectTarget]?
    /// 환경 id → 마지막으로 로그에 남긴 행 문구. 바뀔 때만 남긴다.
    private var loggedRowText: [String: String] = [:]
    /// 완료 알림(8단계). 알림 클릭 응답을 놓치지 않게 앱 객체를 만들 때 함께 만든다(Notifier.init 참고).
    private let notifier = Notifier()
    /// 폴더가 없는 프로젝트 id(8단계). refreshProjectFolders가 채운다.
    private var missingFolders: Set<UUID> = []
    /// [폴더 다시 지정]이 막혔을 때의 이유 문장. 팝오버를 새로 열면 지운다.
    private var relocateError: String?
    private lazy var checker: EnvironmentChecker = {
        let repo = Bundle.main.object(forInfoDictionaryKey: "PMHRepoPath") as? String
        return EnvironmentChecker(repoPath: repo)
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = menuBarImage()
        statusItem.button?.toolTip = "pytest Menu Helper"
        // 왼쪽·오른쪽 클릭을 모두 이 동작으로 받아 statusItemClicked에서 나눈다.
        // sendAction(on:)을 빼면 기본값(왼쪽 버튼만)이라 오른쪽 클릭으로 메뉴를 열 수 없다.
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        setupQuitMenu()
        setupPopover()
        setupCharacter()
        setupNotifier()

        let outcome = store.load()
        registry = outcome.registry
        loadWarning = outcome.warning
        refreshProjectFolders()
        for project in registry.projects { for env in project.environments { recheck(env) } }
        pushPopoverState()
        // 이전 실행이 남긴 이벤트·로그 파일 중 최신 50개만 남긴다(백그라운드).
        controller.cleanup()
        AppDelegate.log.notice("이벤트 폴더 감시 시작: \(self.resolvedPaths.paths.eventsDir.path, privacy: .public)")
        watcher.start()
    }

    /// 앱을 끄면 실행 중인 pytest를 끝내고 나서 돌아온다.
    /// 일반 stop()을 쓰면 안 되는 이유: 신호를 백그라운드 큐에 넘기기만 해서, 이 함수가 돌아온 직후
    /// 앱 프로세스가 끝나면 SIGINT가 나가지 못하고 pytest가 남는다.
    /// stopForTermination은 살아 있는 모든 자식에 SIGINT를 한꺼번에 보내고 하나의 마감(최대 2.5초)까지 함께 기다린 뒤,
    /// 남아 있는 것에 SIGKILL한다. 차례 대기 줄도 비운다.
    /// 메인 스레드를 막는 시간은 실행이 없으면 0, 있어도 자식 수와 상관없이 약 3초 안이다.
    func applicationWillTerminate(_ notification: Notification) {
        controller.stopForTermination()
    }

    // MARK: pytest 실행 상태

    /// 컨트롤러 알림(notifyQueue에서 호출됨)을 메인 스레드로 넘긴다.
    /// DispatchQueue.main 대신 메인 런루프의 common 모드를 쓰는 이유: 팝오버 안의 "⋯" 메뉴나 Picker가 열려 있는 동안
    /// 런루프는 이벤트 추적 모드로 돈다. 기본 모드에만 걸리는 작업은 그 메뉴를 닫을 때까지 미뤄질 수 있다.
    /// common 모드에는 추적 모드와 모달 창 모드가 포함되어, 메뉴나 파일 선택 창이 떠 있어도 처리된다.
    /// notifyQueue가 직렬이라 알림 순서는 그대로 유지된다.
    private func runStateArrived(_ snapshot: RunSnapshot) {
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            self?.runStateChanged(snapshot)
        }
        // PerformBlock은 런루프를 깨우지 않으므로 직접 깨운다. 빠뜨리면 다음 이벤트(마우스 이동 등)까지 기다린다.
        CFRunLoopWakeUp(main)
    }

    /// 실행 상태를 팝오버에 반영한다(메인 스레드). 바뀐 값만 넣으면 SwiftUI가 열린 팝오버를 그 자리에서 다시 그린다.
    private func runStateChanged(_ snapshot: RunSnapshot) {
        runSnapshot = snapshot
        pushPopoverState()
    }

    /// 감시기 알림(notifyQueue에서 호출됨)을 앱 실행 알림과 같은 방식(common 모드 + 깨우기)으로 메인에 넘긴다.
    /// 같은 직렬 큐를 거치므로 두 알림의 순서가 뒤섞이지 않는다.
    private func externalStateArrived(_ snapshot: ExternalSnapshot) {
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            guard let self = self else { return }
            self.externalSnapshot = snapshot
            self.pushPopoverState()
        }
        CFRunLoopWakeUp(main)
    }

    // MARK: 팝오버

    /// 팝오버와 그 안의 SwiftUI 화면을 준비하고, 화면의 동작을 앱 동작에 잇는다.
    private func setupPopover() {
        popoverModel.onRun = { [weak self] envID in self?.runPytest(envID: envID) }
        popoverModel.onStop = { [weak self] envID in self?.controller.stop(envID: envID) }
        popoverModel.onRunAll = { [weak self] projectID in self?.runAll(projectID) }
        popoverModel.onStopAll = { [weak self] projectID in self?.stopAll(projectID) }
        popoverModel.onAddProject = { [weak self] in self?.addProject() }
        popoverModel.onChoosePythonFile = { [weak self] in self?.choosePythonFile() }
        popoverModel.onAddEnvironment = { [weak self] projectID, path, name in
            self?.addEnvironment(to: projectID, pythonPath: path, name: name)
        }
        popoverModel.onRemove = { [weak self] target in
            switch target {
            case .project(let id): self?.removeProject(id)
            case .environment(let envID, let projectID): self?.removeEnvironment(envID, from: projectID)
            }
        }
        popoverModel.onRecheckProject = { [weak self] id in self?.recheckProject(id) }
        popoverModel.onRecheckEnvironment = { [weak self] envID in self?.recheckEnvironment(envID) }
        popoverModel.onCopy = { command in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
        }
        popoverModel.onRelocateProject = { [weak self] id in self?.relocateProject(id) }
        popoverModel.onEditorOpened = { [weak self] in self?.popover.performClose(nil) }
        let hosting = NSHostingController(rootView: PopoverRootView(model: popoverModel))
        // 팝오버 크기를 SwiftUI 내용 크기에 맞춘다. 좌우 두 단의 높이는 화면 쪽에서 고정하므로(PopoverRootView.bodyHeight)
        // 폼을 열거나 실패를 펼쳐도 팝오버는 커지지 않고 그 단 안에서 스크롤한다. 경고·안내 줄이 생길 때만 커진다.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        pushPopoverState()
    }

    /// 팝오버 화면과 캐릭터에 지금 상태를 넣는다(메인 스레드). 등록·검사·실행 상태가 바뀌는 모든 곳에서 부른다.
    private func pushPopoverState() {
        let merged = runSnapshot.merged(external: externalSnapshot)
        popoverModel.update(registry: registry, checks: checks, snapshot: merged,
                            notices: [loadWarning, saveError, resolvedPaths.warning, relocateError].compactMap { $0 },
                            missingFolders: missingFolders)
        // 새로 끝난 실행의 완료 알림. 팝오버·캐릭터와 같은 합친 상태를 넘기므로 앱 ▶ 실행과 터미널 실행이 같은 규칙을 따른다.
        // 이미 처리한 실행 ID는 Notifier가 걸러, 진행 갱신마다 불러도 실행당 한 번만 결정한다.
        notifier.process(registry: registry, snapshot: merged)
        // 캐릭터도 팝오버와 같은 합친 상태를 따른다. 같은 상태면 컨트롤러가 페이지에 다시 넣지 않는다.
        character?.apply(CharacterPresentation.state(registry: registry, snapshot: merged))
        // 등록·검사 결과가 바뀌면 감시기의 매칭 대상도 바꾼다(검사가 끝나야 환경 prefix를 안다).
        let targets = ExternalMatching.targets(registry: registry, checks: checks)
        if targets != lastTargets {
            lastTargets = targets
            watcher.updateTargets(targets)
        }
        logTerminalRows(merged)
    }

    /// 터미널 실행이 걸린 환경의 행 문구를 바뀔 때만 시스템 로그에 남긴다(통합 검증용, 화면과 같은 함수로 만든다).
    private func logTerminalRows(_ snapshot: RunSnapshot) {
        for project in registry.projects {
            for env in project.environments
            where snapshot.external[env.id] != nil || snapshot.sources[env.id] == .terminal {
                let text = ResultPresentation.row(env: env, check: checks[env.id], snapshot: snapshot, selected: false).statusText
                if loggedRowText[env.id] != text {
                    loggedRowText[env.id] = text
                    AppDelegate.log.notice("[화면 행] \(project.name, privacy: .public)/\(env.name, privacy: .public): \(text, privacy: .public)")
                }
            }
        }
    }

    // MARK: 완료 알림

    /// 완료 알림의 토글·권한 안내·클릭 동작을 팝오버와 잇고, 권한 상태를 읽기 시작한다.
    private func setupNotifier() {
        notifier.onAuthorizationChange = { [weak self] _ in self?.pushNotificationSettings() }
        notifier.onOpen = { [weak self] envID, comparison in self?.openPopover(focusing: envID, showComparison: comparison) }
        popoverModel.onToggleNotifications = { [weak self] enabled in
            guard let self = self else { return }
            self.notifier.isEnabled = enabled
            Notifier.log.notice("완료 알림 토글=\(enabled)")
            self.pushNotificationSettings()
            // 켜는 순간 권한을 다시 읽는다. 시스템 설정에서 바꾼 뒤 돌아와 토글을 켠 경우 안내 줄이 바로 맞게 보인다.
            if enabled { self.notifier.refreshAuthorization() }
        }
        popoverModel.onOpenNotificationSettings = { Notifier.openSystemSettings() }
        pushNotificationSettings()
        notifier.start()
    }

    /// 토글 값과 권한 안내 줄을 팝오버에 넣는다(메인 스레드).
    private func pushNotificationSettings() {
        let enabled = notifier.isEnabled
        popoverModel.setNotifications(enabled: enabled, notice: NotificationPresentation.permissionNotice(
            enabled: enabled, authorization: notifier.authorization))
    }

    /// 알림을 눌렀을 때. 캐릭터 클릭과 같이 그 환경을 고른 팝오버를 연다.
    /// 매개변수 showComparison: true면(9단계 묶음 요약 알림) 상세 아래 "환경 비교" 절까지 스크롤한다.
    /// 캐릭터가 보이면 캐릭터 옆에, 숨겼으면 메뉴 막대 아이콘 아래에 연다(전체화면 앱에서는 메뉴 막대가 숨기 때문).
    /// 선택 창이 떠 있으면 열지 않는다. 그 창이 끝나면 runPanelOutsidePopover가 팝오버를 다시 연다.
    private func openPopover(focusing envID: String, showComparison: Bool = false) {
        if panelIsOpen { return }
        // 이미 열려 있으면 바로 닫고 다시 연다. performClose는 애니메이션 동안 isShown이 true라 다시 열지 못한다.
        if popover.isShown { popover.close() }
        popoverModel.prepareForFreshOpen()
        relocateError = nil
        popoverModel.focusEnvironment(envID)
        if showComparison { popoverModel.requestComparisonScroll() }
        let anchor = character?.isVisible == true ? character?.anchorView : nil
        showPopover(fresh: false, anchor: anchor)
    }

    // MARK: 캐릭터

    /// 캐릭터 창을 만들고, 보이기 설정과 클릭 동작을 잇는다.
    private func setupCharacter() {
        let controller = CharacterWindowController()
        controller.onClick = { [weak self] anchor, state in self?.characterClicked(anchor: anchor, state: state) }
        character = controller
        popoverModel.setCharacterVisible(controller.isVisible)
        popoverModel.onToggleCharacter = { [weak self] visible in
            self?.character?.isVisible = visible
            self?.popoverModel.setCharacterVisible(visible)
        }
    }

    /// 캐릭터를 눌렀을 때. 팝오버가 캐릭터에 열려 있으면 닫고, 아니면 캐릭터 옆에 열어 캐릭터가 따르던 환경을 보여 준다.
    /// 아이콘 쪽에 열려 있던 팝오버는 캐릭터를 누르는 순간(.transient) 닫힌다. 그때는 0.3초 다시 열기 막기를 쓰지 않는다.
    /// 막으면 "아이콘 팝오버가 열린 채 캐릭터를 눌렀더니 닫히기만 했다"가 된다.
    private func characterClicked(anchor: NSView, state: CharacterState) {
        if panelIsOpen { return }
        let anchoredHere = popoverAnchor === anchor
        if popover.isShown {
            if anchoredHere { popover.performClose(nil); return }
            // 다른 자리에 열려 있으면 애니메이션 없이 바로 닫는다. performClose는 닫히는 애니메이션 동안 isShown이
            // true로 남아, 바로 이어지는 showPopover가 아무것도 하지 않는다.
            popover.close()
        } else if anchoredHere, let closed = popoverClosedAt, Date().timeIntervalSince(closed) < 0.3 {
            return
        }
        popoverModel.prepareForFreshOpen()
        popoverModel.focusEnvironment(state.envID)
        showPopover(fresh: false, anchor: anchor)
    }

    /// 아이콘 클릭. 오른쪽 클릭이나 control+왼쪽 클릭이면 종료 메뉴, 그 밖의 왼쪽 클릭이면 팝오버.
    @objc private func statusItemClicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showQuitMenu()
        } else {
            togglePopover()
        }
    }

    /// 팝오버를 열거나 닫는다.
    /// 열린 팝오버에서 아이콘을 누르면 .transient 동작이 마우스를 누르는 순간 먼저 닫아 버리고,
    /// 마우스를 뗄 때 이 함수가 불려 다시 열린다. 방금(0.3초 안) 닫혔으면 다시 열지 않아 이 깜빡임을 막는다.
    private func togglePopover() {
        if panelIsOpen { return } // 선택 창이 끝나면 runPanelOutsidePopover가 다시 연다
        let button = statusItem.button
        let anchoredHere = popoverAnchor === button
        if popover.isShown {
            if anchoredHere { popover.performClose(nil); return }
            // 캐릭터 쪽에 열려 있으면 닫고 아이콘 아래에 다시 연다. 바로 닫는 이유는 characterClicked와 같다.
            popover.close()
        } else if anchoredHere, let closed = popoverClosedAt, Date().timeIntervalSince(closed) < 0.3 {
            return
        }
        showPopover(fresh: true)
    }

    /// 팝오버를 연다.
    /// - Parameters:
    ///   - fresh: true면 사용자가 새로 연 것으로 보고 선택·폼·제거 확인을 처음 상태로 돌린다.
    ///     false면(파일 선택 창 뒤에 다시 열 때, 캐릭터가 선택을 정해 둔 뒤) 하던 상태를 그대로 둔다.
    ///   - anchor: 팝오버를 붙일 뷰. nil이면 메뉴 막대 아이콘.
    /// 캐릭터를 눌렀을 때 캐릭터 옆에 여는 이유: 눈이 캐릭터에 있고, 전체화면 앱에서는 메뉴 막대가 숨어 있어
    /// 아이콘 아래에 열면 엉뚱한 곳(화면 맨 위)에 뜬다.
    private func showPopover(fresh: Bool, anchor: NSView? = nil) {
        guard !popover.isShown, let button = statusItem.button else { return }
        // 기준 뷰가 보이지 않으면(캐릭터를 숨긴 직후 등) 아이콘 아래에 연다. 숨은 창에 붙이면 팝오버가 보이지 않는다.
        let target = anchor.flatMap { $0.window?.isVisible == true ? $0 : nil } ?? button
        popoverAnchor = target
        if fresh {
            popoverModel.prepareForFreshOpen()
            relocateError = nil
        }
        // 열 때마다 폴더 존재와 알림 권한을 다시 본다. 앱이 켜진 동안 폴더 이름을 바꾸거나 시스템 설정에서 알림을
        // 바꿀 수 있는데, 둘 다 알려 주는 시스템 신호를 받지 않으므로 사용자가 볼 때 확인한다.
        refreshProjectFolders()
        notifier.refreshAuthorization()
        pushPopoverState()
        // Dock 아이콘이 없는 앱(LSUIElement)은 활성화하지 않으면 팝오버 창이 키 창이 되지 못해
        // 이름 칸 입력, 텍스트 선택·복사가 되지 않고 바깥 클릭으로 닫히지 않을 때가 있다.
        NSApp.activate(ignoringOtherApps: true)
        // 아이콘이면 아래(.minY), 캐릭터면 위(.maxY). 자리가 모자라면 NSPopover가 반대쪽으로 바꾼다.
        popover.show(relativeTo: target.bounds, of: target, preferredEdge: target === button ? .minY : .maxY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = Date()
    }

    /// 선택 창(NSOpenPanel)을 팝오버 밖에서 띄우고, 끝나면(확인·취소 모두) 팝오버를 다시 연다.
    /// - Parameter body: 선택 창을 띄우고 결과를 처리하는 코드. 메인 스레드에서 동기로(runModal) 끝나야 한다.
    /// 이 방식을 고른 이유: 팝오버는 .transient라 선택 창이 키 창이 되는 순간 저절로 닫힌다.
    /// 창이 떠 있는 동안 behavior를 .applicationDefined로 바꿔 열어 두는 방법도 있지만, 상태 막대 팝오버 창은
    /// 일반 창보다 높은 층에 떠서 선택 창을 가리거나 바깥 클릭에 엉뚱하게 반응할 수 있다. 닫고 다시 여는 쪽은
    /// 4단계까지 메뉴에서 쓰던 runModal 흐름 그대로라 동작이 예측 가능하다. 화면 상태(선택한 프로젝트, 폼 입력값)는
    /// 뷰 모델에 있어 닫혀도 사라지지 않고, showPopover(fresh: false)가 그대로 다시 보여 준다.
    /// 주의: 같은 차례에 runModal을 부르면 버튼 동작 안에서 닫히는 팝오버와 모달이 겹친다. 그래서 먼저 닫고
    /// 다음 차례(DispatchQueue.main.async)에 창을 띄운다.
    private func runPanelOutsidePopover(_ body: @escaping () -> Void) {
        guard !panelIsOpen else { return }
        panelIsOpen = true
        popover.performClose(nil)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            NSApp.activate(ignoringOtherApps: true)
            body()
            self.panelIsOpen = false
            // 열려 있던 자리(아이콘 또는 캐릭터)에 다시 연다.
            self.showPopover(fresh: false, anchor: self.popoverAnchor)
        }
    }

    // MARK: 오른쪽 클릭 메뉴

    /// "종료" 하나만 있는 메뉴를 만든다. 다른 동작은 모두 팝오버에 있다.
    /// 팝오버에 [종료]가 없으므로 이 메뉴가 앱을 끄는 유일한 화면 동선이다. 지우거나 바꿀 때 주의한다.
    private func setupQuitMenu() {
        let quit = NSMenuItem(title: "종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        quitMenu.addItem(quit)
        quitMenu.delegate = self
    }

    /// 종료 메뉴를 아이콘 아래에 연다. 메뉴를 잠깐 걸고 버튼을 누른 것처럼 한 뒤 바로 뗀다.
    /// statusItem.menu를 고정으로 걸지 않는 이유: 걸어 두면 왼쪽 클릭도 메뉴를 열어 팝오버를 띄울 수 없다.
    /// performClick은 메뉴가 닫힐 때까지 돌아오지 않는다(메뉴 추적). 돌아온 뒤 떼어야 다음 왼쪽 클릭이 다시 팝오버를 연다.
    private func showQuitMenu() {
        if popover.isShown { popover.performClose(nil) }
        guard let button = statusItem.button else { return }
        statusItem.menu = quitMenu
        button.performClick(nil)
        statusItem.menu = nil
    }

    /// performClick이 메뉴 추적 전에 돌아오는 경우에도 메뉴가 남아 왼쪽 클릭을 가로채지 않게 여기서도 뗀다.
    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    // MARK: 실행

    /// 팝오버의 ▶. 환경 id로 등록 정보를 찾아 실행한다.
    /// 화면에서 버튼을 꺼 두지만, 화면이 갱신되기 전에 눌렸을 때를 대비해 실행 가능 여부를 여기서도 확인한다.
    /// 등록에서 사라진 환경이거나 실행할 수 없는 환경이면 아무것도 하지 않는다.
    /// 같은 순간에 두 번 눌려도 컨트롤러가 1건만 받아들인다(이미 실행 중이면 무시).
    /// 동시 실행 수가 다 찼으면(화면 갱신 전에 눌린 경우) 컨트롤러가 거절하고, 소리로만 알린다.
    private func runPytest(envID: String) {
        for project in registry.projects {
            guard let env = project.environments.first(where: { $0.id == envID }) else { continue }
            guard let check = checks[envID], RunEligibility.reason(for: check) == nil else { NSSound.beep(); return }
            if controller.start(envID: env.id, pythonPath: env.pythonPath, projectPath: project.path) == .limitReached {
                NSSound.beep()
            }
            return
        }
    }

    /// 프로젝트 줄 [모두 실행](9단계). 실행할 수 있는 환경을 한 묶음으로 시작한다. 넘치는 환경은 컨트롤러가 차례 대기 줄에 둔다.
    /// 매개변수 projectID: 대상 프로젝트. 없는 id면 아무것도 하지 않는다.
    /// 대상 고르기는 화면 버튼과 같은 함수(runAllTargets)를 쓴다. 플러그인 누락 등으로 빠진 환경은 그 행에 이유가 그대로 남는다.
    /// 이미 실행 중인 환경은 컨트롤러가 묶음에서 뺀다. 시작한 환경이 하나도 없으면 소리로만 알린다.
    /// 결과를 시스템 로그(category external)에 남겨, 화면 자동화 없이도 어떤 환경이 묶음에 들어갔는지 확인할 수 있게 한다.
    private func runAll(_ projectID: UUID) {
        guard let project = registry.projects.first(where: { $0.id == projectID }) else { return }
        let targets = ResultPresentation.runAllTargets(project: project, checks: checks)
            .map { RunTarget(envID: $0.id, pythonPath: $0.pythonPath) }
        guard !targets.isEmpty else { NSSound.beep(); return }
        let r = controller.startAll(envs: targets, projectPath: project.path)
        AppDelegate.log.notice("[모두 실행] \(project.name, privacy: .public) batch=\(r.batchID ?? "-", privacy: .public) 시작=\(r.started.joined(separator: ","), privacy: .public) 대기=\(r.queued.joined(separator: ","), privacy: .public) 이미실행=\(r.alreadyRunning.joined(separator: ","), privacy: .public)")
        if r.batchID == nil { NSSound.beep() }
    }

    /// 프로젝트 줄 [모두 중지](9단계). 이 프로젝트의 환경만 멈춘다. 다른 프로젝트의 실행은 그대로 둔다.
    /// RunController.stopAll을 쓰지 않는 이유: 그 함수는 앱 전체를 멈춘다. 팝오버는 한 번에 한 프로젝트만 보여 주므로
    /// 보이지 않는 프로젝트의 실행까지 멈추면 사용자가 예상하지 못한다.
    /// 차례 기다림을 먼저 취소하는 이유는 stopAll과 같다: 실행 중인 것을 먼저 멈추면 그 자리에 대기 환경이 시작된다.
    /// 대기 취소(stop(envID:)의 대기 분기)는 잠금 안에서 바로 끝나므로, 이 순서대로 부르면 그 사이에 시작될 틈이 없다.
    private func stopAll(_ projectID: UUID) {
        guard let project = registry.projects.first(where: { $0.id == projectID }) else { return }
        let actives = controller.snapshot.actives
        let mine = project.environments.compactMap { actives[$0.id] }
        for active in mine where active.isQueued { controller.stop(envID: active.envID) }
        for active in mine where !active.isQueued { controller.stop(envID: active.envID) }
        AppDelegate.log.notice("[모두 중지] \(project.name, privacy: .public) 대상=\(mine.map(\.envID).joined(separator: ","), privacy: .public)")
    }

    // MARK: 아이콘

    private func menuBarImage() -> NSImage {
        if let url = Bundle.main.url(forResource: "mascot-fox-menubar", withExtension: "svg"),
           let image = NSImage(contentsOf: url), image.isValid {
            image.size = NSSize(width: 18, height: 18)
            return image
        }
        if let url = Bundle.main.url(forResource: "mascot-fox-menubar@2x", withExtension: "png"),
           let image = NSImage(contentsOf: url), image.isValid {
            image.size = NSSize(width: 18, height: 18)
            return image
        }
        // 두 이미지 파일을 읽지 못하면 시스템 기호로 대신한다.
        let fallback = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "pytest Menu Helper")
            ?? NSImage(size: NSSize(width: 18, height: 18))
        fallback.isTemplate = true
        return fallback
    }

    // MARK: 검사

    /// 환경 하나를 백그라운드에서 검사한다. 시작하면 결과를 지워 "검사 중"으로 보인다.
    /// 완료 처리는 DispatchQueue.main으로 온다(EnvironmentChecker.checkAsync). 메인 큐는 common 모드에서 처리되므로
    /// 팝오버 안 메뉴나 선택 창이 떠 있어도 결과가 바로 팝오버에 반영된다.
    private func recheck(_ env: PMHEnvironment) {
        checks[env.id] = nil
        checker.checkAsync(pythonPath: env.pythonPath) { [weak self] result in
            guard let self = self else { return }
            // 검사 도중 제거된 환경이면 결과를 버린다.
            let alive = self.registry.projects.contains { $0.environments.contains { $0.id == env.id } }
            if alive { self.checks[env.id] = result }
            self.pushPopoverState()
        }
    }

    /// 프로젝트의 모든 환경을 다시 검사한다. 없는 id면 아무것도 하지 않는다.
    private func recheckProject(_ id: UUID) {
        guard let project = registry.projects.first(where: { $0.id == id }) else { return }
        refreshProjectFolders()
        project.environments.forEach(recheck)
        pushPopoverState()
    }

    /// 환경 하나를 다시 검사한다. 없는 id면 아무것도 하지 않는다.
    private func recheckEnvironment(_ envID: String) {
        for project in registry.projects {
            if let env = project.environments.first(where: { $0.id == envID }) {
                refreshProjectFolders()
                recheck(env)
                pushPopoverState()
                return
            }
        }
    }

    // MARK: 등록 변경

    /// "+ 프로젝트". 폴더 선택 창을 띄우고, 고른 폴더를 등록한 뒤 그 프로젝트의 환경 추가 폼을 연다.
    /// 이미 등록한 폴더면 새로 등록하지 않고 그 프로젝트로 옮겨 폼만 연다(4단계 메뉴와 같은 동선).
    /// 취소해도 팝오버는 다시 열린다(runPanelOutsidePopover).
    private func addProject() {
        runPanelOutsidePopover { [weak self] in
            guard let self = self else { return }
            let panel = NSOpenPanel()
            panel.title = "프로젝트 폴더 선택"
            panel.message = "pytest를 사용할 프로젝트 폴더를 고르세요. 폴더는 검사만 하며 테스트를 실행하지 않습니다."
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let path = url.path
            let projectID: UUID
            if let existing = self.registry.projects.first(where: { $0.path == path }) {
                projectID = existing.id
            } else {
                let project = Project(path: path)
                self.registry.projects.append(project)
                self.persist()
                self.pushPopoverState()
                projectID = project.id
            }
            self.popoverModel.selectProject(projectID)
            self.popoverModel.openAddForm(for: projectID)
        }
    }

    /// 폼의 "다른 파일 선택...". 숨김 파일을 보이고 ~/.venvs에서 시작한다. 고른 경로를 폼에 넣는다.
    /// 취소하면 폼은 고르기 전 상태 그대로 다시 보인다.
    private func choosePythonFile() {
        runPanelOutsidePopover { [weak self] in
            let panel = NSOpenPanel()
            panel.title = "Python 실행 파일 선택"
            panel.message = "예: ~/.venvs/<이름>/bin/python"
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            // 가상환경의 bin/python은 숨김 폴더(.venv) 안에 있을 때가 많다.
            panel.showsHiddenFiles = true
            panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".venvs")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            self?.popoverModel.setFormCustomPath(url.path) // 심볼릭 링크를 풀지 않는다(가상환경은 경로가 곧 환경이다)
        }
    }

    /// 환경을 등록하고 검사를 시작한다.
    /// - Parameters: projectID(대상 프로젝트), pythonPath, name(폼이 정리한 이름).
    /// - Returns: 새 환경 id. 프로젝트가 없거나 같은 경로가 이미 있으면 nil(폼이 이유를 보여 준다).
    private func addEnvironment(to projectID: UUID, pythonPath: String, name: String) -> String? {
        guard let pi = registry.projects.firstIndex(where: { $0.id == projectID }) else { return nil }
        // 폼에서 이미 확인하지만, 그사이 등록이 바뀌었을 때를 대비해 한 번 더 본다.
        if registry.projects[pi].environments.contains(where: { $0.pythonPath == pythonPath }) { return nil }
        let env = PMHEnvironment(name: name, pythonPath: pythonPath)
        registry.projects[pi].environments.append(env)
        persist()
        recheck(env)
        pushPopoverState()
        return env.id
    }

    /// 지금 실행 중이거나 차례를 기다리는 환경 id 전체. 동작 함수의 방어 확인에 쓴다.
    /// 화면용 runSnapshot이 아니라 컨트롤러의 현재 상태를 읽는 이유: 알림이 메인에 닿기 전이라도
    /// 방금 시작된 실행을 놓치지 않기 위함이다.
    private var activeEnvIDs: Set<String> { controller.snapshot.runningEnvIDs }

    /// 프로젝트 등록을 지운다. 확인은 팝오버의 인라인 확인 상자에서 이미 받았다.
    /// 매개변수 id: 지울 프로젝트 id. 없는 id거나, 그 프로젝트의 환경이 실행 중이면 아무것도 하지 않는다.
    /// 화면에서 [제거]를 꺼 두지만, 화면이 갱신되기 전에 눌렸을 때(방금 실행 시작)를 대비해 여기서도 막는다.
    private func removeProject(_ id: UUID) {
        guard let project = registry.projects.first(where: { $0.id == id }) else { return }
        if ManagementPresentation.projectRemovalBlockedReason(project, activeEnvIDs: activeEnvIDs) != nil {
            NSSound.beep(); return
        }
        project.environments.forEach { checks[$0.id] = nil }
        registry.projects.removeAll { $0.id == id }
        persist()
        pushPopoverState()
    }

    /// 환경 등록을 지운다. 확인은 팝오버에서 이미 받았다.
    /// 매개변수 envID·projectID: 지울 환경과 그 프로젝트. 없는 id거나 그 환경이 실행 중이면 아무것도 하지 않는다.
    private func removeEnvironment(_ envID: String, from projectID: UUID) {
        // 화면에서 꺼 두지만, 화면이 갱신되기 전에 눌렸을 때를 대비해 여기서도 막는다.
        if ManagementPresentation.environmentRemovalBlockedReason(envID: envID, activeEnvIDs: activeEnvIDs) != nil {
            NSSound.beep(); return
        }
        guard let i = registry.projects.firstIndex(where: { $0.id == projectID }) else { return }
        registry.projects[i].environments.removeAll { $0.id == envID }
        checks[envID] = nil
        persist()
        pushPopoverState()
    }

    // MARK: 프로젝트 폴더 (8단계)

    /// 등록한 프로젝트 폴더가 지금 있는지 확인하고, 없어지거나 다시 생긴 프로젝트를 로그에 남긴다(메인 스레드).
    /// stat 호출 하나라 가볍다. 판단은 ProjectFolderCheck.missing(순수 함수)이 하고 여기서는 파일 시스템만 넘긴다.
    private func refreshProjectFolders() {
        let next = ProjectFolderCheck.missing(registry) { path in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        }
        guard next != missingFolders else { return }
        for project in registry.projects where next.contains(project.id) != missingFolders.contains(project.id) {
            let text = next.contains(project.id) ? ProjectFolderCheck.missingMessage : "프로젝트 폴더 다시 확인됨"
            AppDelegate.log.notice("[프로젝트 폴더] \(project.name, privacy: .public): \(text, privacy: .public) path=\(project.path, privacy: .public)")
        }
        missingFolders = next
    }

    /// [폴더 다시 지정]. 폴더 선택 창을 띄우고, 고른 폴더로 그 프로젝트의 경로만 바꾼다(환경 등록은 그대로).
    /// 매개변수 id: 대상 프로젝트. 없는 id면 아무것도 하지 않는다.
    /// 바꾼 뒤 그 프로젝트의 환경을 다시 검사한다. 감시기 매칭 대상은 pushPopoverState가 새 경로로 바꾼다.
    /// 실행 중에도 막지 않는다. 실행은 시작할 때 받은 경로로 계속 돌고, 폴더가 없어진 상태라면 이미 실패했을 것이다.
    private func relocateProject(_ id: UUID) {
        guard let project = registry.projects.first(where: { $0.id == id }) else { return }
        runPanelOutsidePopover { [weak self] in
            guard let self = self else { return }
            let panel = NSOpenPanel()
            panel.title = "프로젝트 폴더 다시 지정"
            panel.message = "\"\(project.name)\"의 새 폴더를 고르세요. 등록한 환경은 그대로 둡니다."
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            // 옛 폴더가 있던 상위 폴더에서 시작한다(이름만 바꾼 경우 바로 옆에 있다). 상위도 없으면 창 기본 위치.
            let parent = (project.path as NSString).deletingLastPathComponent
            if FileManager.default.fileExists(atPath: parent) { panel.directoryURL = URL(fileURLWithPath: parent) }
            guard panel.runModal() == .OK, let url = panel.url else { return }
            switch ProjectFolderCheck.relocate(self.registry, projectID: id, to: url.path) {
            case .rejected(let reason):
                self.relocateError = reason
                AppDelegate.log.notice("[프로젝트 폴더] 다시 지정 막힘: \(reason, privacy: .public)")
            case .relocated(let next):
                self.relocateError = nil
                self.registry = next
                self.persist()
                AppDelegate.log.notice("[프로젝트 폴더] 다시 지정: \(project.path, privacy: .public) → \(url.path, privacy: .public)")
                self.refreshProjectFolders()
                self.registry.projects.first { $0.id == id }?.environments.forEach(self.recheck)
            }
            self.pushPopoverState()
        }
    }

    /// 등록 파일에 저장한다. 실패하면 경고 창 대신 팝오버 위쪽에 문장을 보인다.
    /// 경고 창(NSAlert)을 쓰지 않는 이유: 창이 뜨면 .transient 팝오버가 닫혀 하던 일이 끊긴다.
    /// 메모리의 등록 정보는 바뀐 채로 두므로(예전과 같음), 다음 변경 때 다시 저장을 시도한다.
    private func persist() {
        do {
            try store.save(registry)
            saveError = nil
        } catch {
            saveError = "등록 정보를 저장하지 못했습니다: \(error.localizedDescription)"
        }
    }
}
