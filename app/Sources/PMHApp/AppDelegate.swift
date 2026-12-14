// 메뉴 막대 앱의 본체. 아이콘, 팝오버, 캐릭터, 알림, 등록 파일, 환경 검사, pytest 실행을 잇는다.
// 아이콘 왼쪽 클릭은 팝오버, 오른쪽 클릭(또는 control+클릭)은 "종료" 하나만 있는 메뉴다. 다른 동작은 모두 팝오버에 있다.
// 실행 중인 환경과 그 프로젝트는 제거할 수 없다. 제거하면 그 행(■)이 사라지고 실행이 끝날 때까지 다른 ▶도 꺼진 채 남는다.
// 화면에서 막고 동작 함수에서도 한 번 더 막는다.
// 앱 실행 상태와 터미널 실행 상태를 RunSnapshot.merged로 합쳐 팝오버·캐릭터·알림에 같이 넘긴다.
// 그래야 앱 ▶ 실행과 터미널 실행이 같은 규칙을 따른다.
// 화면 자동화가 없어서 터미널 실행 감지와 캐릭터 포즈는 시스템 로그(category external, character)로 검증한다.

import AppKit
import os
import PMHCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    /// 열 때만 statusItem에 잠깐 건다(showQuitMenu 참고).
    private let quitMenu = NSMenu()
    /// 바깥을 누르면 닫힌다(.transient).
    private let popover = NSPopover()
    private let popoverModel = PopoverViewModel()
    /// 아이콘을 눌러 닫을 때 바로 다시 열리는 것을 막는 데 쓴다(togglePopover 참고).
    private var popoverClosedAt: Date?
    private var resignKeyObserver: NSObjectProtocol?
    private let dismissWatcher = PopoverDismissWatcher()
    /// 메뉴 막대 아이콘 또는 캐릭터. 선택 창 뒤에 다시 열 때 같은 자리에 연다.
    private weak var popoverAnchor: NSView?
    /// NSApplication이 준비되기 전에 창을 만들지 않도록 applicationDidFinishLaunching에서 만든다.
    private var character: CharacterWindowController?
    /// 12단계 프로젝트 맵 창. 재생 중이면 캐릭터 상태를 이 창이 정한다(updateCharacter 참고).
    private var mapWindow: MapWindowController?
    /// 떠 있는 동안 아이콘 클릭으로 팝오버가 겹쳐 열리지 않게 한다.
    private var panelIsOpen = false
    private let store = ProjectStore()
    private var registry = Registry()
    private var loadWarning: String?
    /// 다음 저장이 성공하면 지운다.
    private var saveError: String?
    private var checks: [String: EnvCheck] = [:] // 없으면 검사 중
    /// 여기서 메인 런루프의 common 모드로 다시 넘긴다(runStateArrived 참고).
    private let notifyQueue = DispatchQueue(label: "pmh.menu-notify")
    /// 설정 파일을 쓸 수 없을 때의 안내도 함께 든다. 앱 시작 때 한 번만 읽어서 설정을 바꾸면 앱을 다시 시작해야 한다.
    private let resolvedPaths = AppPaths.resolve(base: AppPaths.defaultBase)
    private lazy var controller = RunController(paths: resolvedPaths.paths, notifyQueue: notifyQueue) { [weak self] snapshot in
        self?.runStateArrived(snapshot)
    }
    /// 앱이 시작한 실행 ID는 컨트롤러에 물어 제외한다. 같은 실행이 두 번 보이지 않게 하려는 것이다.
    private lazy var watcher = ExternalRunWatcher(
        eventsDir: resolvedPaths.paths.eventsDir,
        isAppRun: { [weak self] runID in self?.controller.isAppRun(runID) ?? false },
        notifyQueue: notifyQueue,
        onChange: { [weak self] snapshot in self?.externalStateArrived(snapshot) },
        onLog: { message in AppDelegate.log.notice("\(message, privacy: .public)") })
    /// 개인 정보 가림을 끈다(.public). 경로·실행 ID를 검증에 그대로 봐야 한다(로컬 기기 로그).
    static let log = Logger(subsystem: "dev.yohwan.pytest-menu-helper", category: "external")
    private var runSnapshot = RunSnapshot()
    private var externalSnapshot = ExternalSnapshot()
    /// 같으면 다시 넘기지 않는다.
    private var lastTargets: [ProjectTarget]?
    /// 행 문구가 바뀔 때만 로그에 남긴다.
    private var loggedRowText: [String: String] = [:]
    /// 알림 클릭 응답을 놓치지 않게 앱 객체를 만들 때 함께 만든다(Notifier.init 참고).
    private let notifier = Notifier()
    /// resolvedPaths를 쓰므로 lazy다. 파일 위치는 config.json의 events_dir와 상관없다.
    private lazy var historyStore = HistoryStore(fileURL: resolvedPaths.paths.historyFile)
    private var history = RunHistory()
    private var historyWarning: String?
    /// false면 저장하지 않는다(읽지 못했거나 더 새로운 버전이라 원본을 덮어쓰면 안 될 때).
    private var historyWritable = true
    /// 다음 저장이 성공하면 지운다.
    private var historySaveError: String?
    private static let historyLog = Logger(subsystem: "dev.yohwan.pytest-menu-helper", category: "history")
    private var missingFolders: Set<UUID> = []
    /// 팝오버를 새로 열면 지운다.
    private var relocateError: String?
    private lazy var checker: EnvironmentChecker = {
        let repo = Bundle.main.object(forInfoDictionaryKey: "PMHRepoPath") as? String
        return EnvironmentChecker(repoPath: repo)
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = menuBarImage()
        statusItem.button?.toolTip = "pytest Menu Helper"
        // 두 클릭을 이 동작으로 받아 statusItemClicked에서 나눈다. sendAction(on:)을 빼면 왼쪽 버튼만 받아 종료 메뉴를 열 수 없다.
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        setupQuitMenu()
        setupPopover()
        setupCharacter()
        setupMapWindow()
        setupNotifier()

        let outcome = store.load()
        registry = outcome.registry
        loadWarning = outcome.warning
        let historyOutcome = historyStore.load()
        history = historyOutcome.history
        historyWarning = historyOutcome.warning
        historyWritable = historyOutcome.writable
        refreshProjectFolders()
        for project in registry.projects { for env in project.environments { recheck(env) } }
        pushPopoverState()
        controller.cleanup()
        AppDelegate.log.notice("이벤트 폴더 감시 시작: \(self.resolvedPaths.paths.eventsDir.path, privacy: .public)")
        watcher.start()
    }

    /// 일반 stop()을 쓰면 안 된다. 신호를 백그라운드 큐에 넘기기만 해서, 여기서 돌아온 직후 앱이 끝나면 pytest가 남는다.
    /// stopForTermination은 메인 스레드를 자식 수와 상관없이 약 3초 안에 돌려준다.
    func applicationWillTerminate(_ notification: Notification) {
        controller.stopForTermination()
    }

    // MARK: pytest 실행 상태

    private func runStateArrived(_ snapshot: RunSnapshot) {
        MainRunLoop.perform { [weak self] in self?.runStateChanged(snapshot) }
    }

    private func runStateChanged(_ snapshot: RunSnapshot) {
        runSnapshot = snapshot
        pushPopoverState()
    }

    /// 앱 실행 알림과 같은 직렬 큐와 같은 방식을 써서 두 알림의 순서가 뒤섞이지 않는다.
    private func externalStateArrived(_ snapshot: ExternalSnapshot) {
        MainRunLoop.perform { [weak self] in
            guard let self = self else { return }
            self.externalSnapshot = snapshot
            self.pushPopoverState()
        }
    }

    // MARK: 팝오버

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
        // 맵 창이 키 창이 되면 팝오버는 어차피 닫히지만, 먼저 닫아 맵 창이 팝오버 뒤에 깔리지 않게 한다.
        popoverModel.onOpenMap = { [weak self] projectID, envID in
            self?.popover.performClose(nil)
            self?.mapWindow?.show(projectID: projectID, envID: envID)
        }
        let hosting = NSHostingController(rootView: PopoverRootView(model: popoverModel))
        // 두 단의 높이는 화면 쪽에서 고정하므로 폼을 열거나 실패를 펼쳐도 커지지 않는다. 경고·안내 줄이 생길 때만 커진다.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        pushPopoverState()
    }

    /// 등록·검사·실행 상태가 바뀌는 모든 곳에서 부른다(메인 스레드).
    private func pushPopoverState() {
        let merged = runSnapshot.merged(external: externalSnapshot)
        // 화면·알림보다 먼저 기록해야 방금 끝난 실행의 비교가 같은 갱신에 보인다.
        // 기록하는 곳은 여기 하나다. 중복은 이력 안의 run_id로 막아 재시작 뒤에도 유지된다.
        let recorded = history.recording(registry: registry, snapshot: merged)
        if !recorded.added.isEmpty {
            history = recorded.history
            saveHistory()
            logHistory(recorded.added)
        }
        popoverModel.update(registry: registry, checks: checks, snapshot: merged,
                            notices: [loadWarning, historyWarning, saveError, historySaveError, resolvedPaths.warning,
                                      relocateError].compactMap { $0 },
                            missingFolders: missingFolders, history: history,
                            historySaving: historyWritable && historySaveError == nil)
        // 이미 처리한 실행 ID는 Notifier가 걸러, 진행 갱신마다 불러도 실행당 한 번만 결정한다.
        notifier.process(registry: registry, snapshot: merged)
        let live = CharacterPresentation.state(registry: registry, snapshot: merged)
        updateCharacter(live: live)
        mapWindow?.update(registry: registry, checks: checks, snapshot: merged, missingFolders: missingFolders,
                          liveRunning: live.pose == .running, characterVisible: character?.isVisible ?? false)
        // 검사가 끝나야 환경 prefix를 알아 감시기 매칭 대상을 바꿀 수 있다.
        let targets = ExternalMatching.targets(registry: registry, checks: checks)
        if targets != lastTargets {
            lastTargets = targets
            watcher.updateTargets(targets)
        }
        logTerminalRows(merged)
    }

    /// 바뀔 때만 남긴다. 화면과 같은 함수로 만들어야 로그가 화면 검증이 된다.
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

    private func setupNotifier() {
        notifier.onAuthorizationChange = { [weak self] _ in self?.pushNotificationSettings() }
        notifier.onOpen = { [weak self] envID, comparison in self?.openPopover(focusing: envID, showComparison: comparison) }
        popoverModel.onToggleNotifications = { [weak self] enabled in
            guard let self = self else { return }
            self.notifier.isEnabled = enabled
            Notifier.log.notice("완료 알림 토글=\(enabled)")
            self.pushNotificationSettings()
            // 켜는 순간 권한을 다시 읽는다. 시스템 설정에서 바꾸고 돌아와 켜면 안내 줄이 바로 맞게 보인다.
            if enabled { self.notifier.refreshAuthorization() }
        }
        popoverModel.onOpenNotificationSettings = { Notifier.openSystemSettings() }
        pushNotificationSettings()
        notifier.start()
    }

    private func pushNotificationSettings() {
        let enabled = notifier.isEnabled
        popoverModel.setNotifications(enabled: enabled, notice: NotificationPresentation.permissionNotice(
            enabled: enabled, authorization: notifier.authorization))
    }

    /// 캐릭터가 보이면 캐릭터 옆에, 숨겼으면 아이콘 아래에 연다(전체화면 앱에서는 메뉴 막대가 숨는다).
    /// 선택 창이 떠 있으면 열지 않는다. 창이 끝나면 runPanelOutsidePopover가 다시 연다.
    private func openPopover(focusing envID: String, showComparison: Bool = false) {
        if panelIsOpen { return }
        // performClose는 애니메이션 동안 isShown이 true라 다시 열지 못해, 바로 닫고 다시 연다.
        if popover.isShown { popover.close() }
        popoverModel.prepareForFreshOpen()
        relocateError = nil
        popoverModel.focusEnvironment(envID)
        if showComparison { popoverModel.requestComparisonScroll() }
        let anchor = character?.isVisible == true ? character?.anchorView : nil
        showPopover(fresh: false, anchor: anchor)
    }

    // MARK: 캐릭터

    /// 같은 상태면 캐릭터 컨트롤러가 페이지에 다시 넣지 않는다.
    private func updateCharacter(live: CharacterState) {
        let r = MapReplay.resolve(live: live, replay: mapWindow?.replayCharacterState)
        // 실제 실행이 시작되면 재생을 멈춘다. 지금 도는 실행을 지난 실행의 재생이 가리면 안 된다.
        if r.stopReplay { mapWindow?.stopReplay(note: MapReplay.stoppedByRunText) }
        character?.apply(r.state)
    }

    private func setupMapWindow() {
        let script = Bundle.main.url(forResource: ProjectScanner.scriptName, withExtension: "py")
        let map = MapWindowController(scriptURL: script)
        map.onReplayFrame = { [weak self] in
            guard let self = self else { return }
            let merged = self.runSnapshot.merged(external: self.externalSnapshot)
            self.updateCharacter(live: CharacterPresentation.state(registry: self.registry, snapshot: merged))
        }
        mapWindow = map
    }

    private func setupCharacter() {
        let controller = CharacterWindowController()
        controller.onClick = { [weak self] anchor, state in self?.characterClicked(anchor: anchor, state: state) }
        character = controller
        popoverModel.setCharacterVisible(controller.isVisible)
        popoverModel.onToggleCharacter = { [weak self] visible in
            self?.character?.isVisible = visible
            self?.popoverModel.setCharacterVisible(visible)
            // 맵 창의 재생 도움말("캐릭터가 숨겨져 있어…")이 바로 바뀌게 상태를 다시 넘긴다.
            self?.pushPopoverState()
        }
    }

    /// 아이콘 쪽에 열려 있던 팝오버는 캐릭터를 누르는 순간(.transient) 닫힌다. 이때 0.3초 다시 열기 막기를 쓰면
    /// "열린 채 캐릭터를 눌렀더니 닫히기만 했다"가 된다.
    private func characterClicked(anchor: NSView, state: CharacterState) {
        if panelIsOpen { return }
        let anchoredHere = popoverAnchor === anchor
        if popover.isShown {
            if anchoredHere { popover.performClose(nil); return }
            // performClose는 닫히는 애니메이션 동안 isShown이 true라 이어지는 showPopover가 아무것도 하지 않는다.
            popover.close()
        } else if justClosed(anchoredHere: anchoredHere) {
            return
        }
        popoverModel.prepareForFreshOpen()
        popoverModel.focusEnvironment(state.envID)
        showPopover(fresh: false, anchor: anchor)
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showQuitMenu()
        } else {
            togglePopover()
        }
    }

    /// 열린 팝오버에서 아이콘을 누르면 .transient가 누르는 순간 먼저 닫고, 뗄 때 이 함수가 불려 다시 열린다.
    /// 방금 닫혔으면 다시 열지 않아 이 깜빡임을 막는다.
    private func togglePopover() {
        if panelIsOpen { return } // 선택 창이 끝나면 runPanelOutsidePopover가 다시 연다
        let button = statusItem.button
        let anchoredHere = popoverAnchor === button
        if popover.isShown {
            if anchoredHere { popover.performClose(nil); return }
            // 바로 닫는 이유는 characterClicked와 같다.
            popover.close()
        } else if justClosed(anchoredHere: anchoredHere) {
            return
        }
        showPopover(fresh: true)
    }

    private func justClosed(anchoredHere: Bool) -> Bool {
        guard anchoredHere, let closed = popoverClosedAt else { return false }
        return Date().timeIntervalSince(closed) < 0.3
    }

    /// fresh가 false면(파일 선택 창 뒤, 캐릭터가 선택을 정해 둔 뒤) 하던 상태를 그대로 둔다.
    /// 캐릭터를 누르면 캐릭터 옆에 연다. 전체화면 앱에서는 메뉴 막대가 숨어 아이콘 아래가 화면 맨 위가 된다.
    private func showPopover(fresh: Bool, anchor: NSView? = nil) {
        guard !popover.isShown, let button = statusItem.button else { return }
        // 숨은 창에 붙이면 팝오버가 보이지 않는다.
        let target = anchor.flatMap { $0.window?.isVisible == true ? $0 : nil } ?? button
        popoverAnchor = target
        if fresh {
            popoverModel.prepareForFreshOpen()
            relocateError = nil
        }
        // 폴더 이름 변경과 알림 권한 변경은 알려 주는 시스템 신호를 받지 않으므로, 열 때마다 다시 본다.
        refreshProjectFolders()
        notifier.refreshAuthorization()
        pushPopoverState()
        // LSUIElement 앱은 활성화하지 않으면 팝오버 창이 키 창이 못 되어 입력·복사가 안 되고 바깥 클릭으로 닫히지 않을 때가 있다.
        NSApp.activate(ignoringOtherApps: true)
        // 자리가 모자라면 NSPopover가 반대쪽으로 바꾼다.
        popover.show(relativeTo: target.bounds, of: target, preferredEdge: target === button ? .minY : .maxY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// .transient는 바깥 클릭만 본다. 다른 앱 전환, Spotlight, 앱 안 다른 창이 키를 가져가는 경우도 닫는다.
    /// 팝오버 안의 메뉴·Picker는 키 창을 바꾸지 않아 닫히지 않는다.
    func popoverDidShow(_ notification: Notification) {
        dismissWatcher.onDismiss = { [weak self] in
            guard let self = self, self.popover.isShown, !self.panelIsOpen else { return }
            self.popover.performClose(nil)
        }
        dismissWatcher.start()
        guard let window = popover.contentViewController?.view.window else { return }
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            // 선택 창은 runPanelOutsidePopover가 닫고 다시 연다.
            guard let self = self, self.popover.isShown, !self.panelIsOpen else { return }
            self.popover.performClose(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = Date()
        dismissWatcher.stop()
        if let observer = resignKeyObserver {
            NotificationCenter.default.removeObserver(observer)
            resignKeyObserver = nil
        }
    }

    /// body는 메인 스레드에서 동기로(runModal) 끝나야 한다.
    /// 닫고 다시 여는 이유: .transient 팝오버는 선택 창이 키 창이 되는 순간 저절로 닫힌다. .applicationDefined로 열어 두면
    /// 상태 막대 팝오버 창이 높은 층에 떠서 선택 창을 가린다. 화면 상태는 뷰 모델에 있어 닫혀도 사라지지 않는다.
    /// 주의: 같은 차례에 runModal을 부르면 닫히는 팝오버와 모달이 겹쳐 다음 차례에 띄운다.
    private func runPanelOutsidePopover(_ body: @escaping () -> Void) {
        guard !panelIsOpen else { return }
        panelIsOpen = true
        popover.performClose(nil)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            NSApp.activate(ignoringOtherApps: true)
            body()
            self.panelIsOpen = false
            self.showPopover(fresh: false, anchor: self.popoverAnchor)
        }
    }

    // MARK: 오른쪽 클릭 메뉴

    /// 팝오버에 [종료]가 없어 이 메뉴가 앱을 끄는 유일한 화면 동선이다. 지우거나 바꿀 때 주의한다.
    private func setupQuitMenu() {
        let quit = NSMenuItem(title: "종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        quitMenu.addItem(quit)
        quitMenu.delegate = self
    }

    /// statusItem.menu를 고정으로 걸면 왼쪽 클릭도 메뉴를 열어 팝오버를 띄울 수 없어, 잠깐 걸고 바로 뗀다.
    /// performClick은 메뉴가 닫힐 때까지 돌아오지 않는다. 돌아온 뒤 떼야 다음 왼쪽 클릭이 팝오버를 연다.
    private func showQuitMenu() {
        if popover.isShown { popover.performClose(nil) }
        guard let button = statusItem.button else { return }
        statusItem.menu = quitMenu
        button.performClick(nil)
        statusItem.menu = nil
    }

    /// performClick이 메뉴 추적 전에 돌아와도 메뉴가 남아 왼쪽 클릭을 가로채지 않게 여기서도 뗀다.
    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    // MARK: 실행

    /// 화면에서 버튼을 꺼 두지만, 화면 갱신 전에 눌렸을 때를 대비해 실행 가능 여부를 여기서도 확인한다.
    /// 두 번 눌리거나 상한이 찼으면 컨트롤러가 거절하고 소리로만 알린다.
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

    /// 대상 고르기는 화면 버튼과 같은 함수(runAllTargets)를 써야 켜 둔 환경과 시작하는 환경이 어긋나지 않는다.
    /// 시작한 환경이 하나도 없으면 소리로만 알린다. 어떤 환경이 묶음에 들어갔는지는 로그로 확인한다.
    private func runAll(_ projectID: UUID) {
        guard let project = registry.projects.first(where: { $0.id == projectID }) else { return }
        let targets = ResultPresentation.runAllTargets(project: project, checks: checks)
            .map { RunTarget(envID: $0.id, pythonPath: $0.pythonPath) }
        guard !targets.isEmpty else { NSSound.beep(); return }
        let r = controller.startAll(envs: targets, projectPath: project.path)
        AppDelegate.log.notice("[모두 실행] \(project.name, privacy: .public) batch=\(r.batchID ?? "-", privacy: .public) 시작=\(r.started.joined(separator: ","), privacy: .public) 대기=\(r.queued.joined(separator: ","), privacy: .public) 이미실행=\(r.alreadyRunning.joined(separator: ","), privacy: .public)")
        if r.batchID == nil { NSSound.beep() }
    }

    /// RunController.stopAll을 쓰지 않는다. 그 함수는 앱 전체를 멈추는데, 팝오버는 한 프로젝트만 보여 주므로
    /// 보이지 않는 프로젝트의 실행까지 멈추면 사용자가 예상하지 못한다.
    /// 차례 기다림을 먼저 취소한다. 실행 중인 것을 먼저 멈추면 그 자리에 대기 환경이 시작된다.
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
        let fallback = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "pytest Menu Helper")
            ?? NSImage(size: NSSize(width: 18, height: 18))
        fallback.isTemplate = true
        return fallback
    }

    // MARK: 검사

    /// 시작하면 결과를 지워 "검사 중"으로 보인다. 완료는 DispatchQueue.main으로 오는데, 메인 큐는 common 모드에서
    /// 처리되어 팝오버 안 메뉴나 선택 창이 떠 있어도 바로 반영된다.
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

    private func recheckProject(_ id: UUID) {
        guard let project = registry.projects.first(where: { $0.id == id }) else { return }
        refreshProjectFolders()
        project.environments.forEach(recheck)
        pushPopoverState()
    }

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

    /// 이미 등록한 폴더면 새로 등록하지 않고 그 프로젝트로 옮겨 폼만 연다.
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

    /// 숨김 파일을 보이고 ~/.venvs에서 시작한다. 취소하면 폼은 고르기 전 상태 그대로 보인다.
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

    /// 프로젝트가 없거나 같은 경로가 이미 있으면 nil(폼이 이유를 보여 준다).
    private func addEnvironment(to projectID: UUID, pythonPath: String, name: String) -> String? {
        guard let pi = registry.projects.firstIndex(where: { $0.id == projectID }) else { return nil }
        // 폼에서 이미 확인하지만 그사이 등록이 바뀌었을 수 있다.
        if registry.projects[pi].environments.contains(where: { $0.pythonPath == pythonPath }) { return nil }
        let env = PMHEnvironment(name: name, pythonPath: pythonPath)
        registry.projects[pi].environments.append(env)
        persist()
        recheck(env)
        pushPopoverState()
        return env.id
    }

    /// 화면용 runSnapshot이 아니라 컨트롤러의 현재 상태를 읽는다. 알림이 메인에 닿기 전에 시작된 실행도 놓치지 않기 위함이다.
    private var activeEnvIDs: Set<String> { controller.snapshot.runningEnvIDs }

    /// 실행 중이면 아무것도 하지 않는다. 화면에서 꺼 두지만 갱신 전에 눌렸을 때(방금 실행 시작)를 대비한다.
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

    /// 실행 중이면 아무것도 하지 않는다.
    private func removeEnvironment(_ envID: String, from projectID: UUID) {
        // 화면이 갱신되기 전에 눌렸을 때를 대비한다.
        if ManagementPresentation.environmentRemovalBlockedReason(envID: envID, activeEnvIDs: activeEnvIDs) != nil {
            NSSound.beep(); return
        }
        guard let i = registry.projects.firstIndex(where: { $0.id == projectID }) else { return }
        registry.projects[i].environments.removeAll { $0.id == envID }
        checks[envID] = nil
        persist()
        pushPopoverState()
    }

    // MARK: 프로젝트 폴더

    /// 판단은 ProjectFolderCheck.missing(순수 함수)이 하고 여기서는 파일 시스템만 넘긴다.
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

    /// 환경 등록은 그대로 두고 경로만 바꾼 뒤 다시 검사한다.
    /// 실행 중에도 막지 않는다. 실행은 시작할 때 받은 경로로 계속 돈다.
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
            // 이름만 바꾼 경우 옛 폴더 바로 옆에 있으므로 상위 폴더에서 시작한다.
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

    /// 읽지 못한 원본이나 더 새로운 버전은 덮어쓰지 않는다. 실패하면 메모리 값을 두고 다음 기록 때 다시 시도한다.
    private func saveHistory() {
        guard historyWritable else { return }
        do {
            try historyStore.save(history)
            historySaveError = nil
        } catch {
            historySaveError = "실행 이력을 저장하지 못했습니다: \(error.localizedDescription)"
        }
    }

    /// 화면 자동화가 없어 이력은 로그(category history)로 확인한다.
    private func logHistory(_ added: [RunRecord]) {
        for record in added {
            let section = HistoryPresentation.section(history: history, projectID: record.projectID, envID: record.envID)
            AppDelegate.historyLog.notice("[이력] run=\(record.runID, privacy: .public) env=\(record.envID, privacy: .public) 결과=\(record.statusText, privacy: .public) 비교=\(section.scopeText ?? "-", privacy: .public) 새 실패=\(section.newFailureCount) 회복=\(section.recoveredCount)")
        }
    }

    /// 실패하면 경고 창 대신 팝오버 위쪽에 문장을 보인다. NSAlert가 뜨면 .transient 팝오버가 닫혀 하던 일이 끊긴다.
    /// 메모리의 등록 정보는 바뀐 채로 두어 다음 변경 때 다시 저장을 시도한다.
    private func persist() {
        do {
            try store.save(registry)
            saveError = nil
        } catch {
            saveError = "등록 정보를 저장하지 못했습니다: \(error.localizedDescription)"
        }
    }
}
