// 팝오버를 열고 닫고 자리를 잡는 일을 맡는다. 무엇을 보여 줄지(화면 상태)는 AppDelegate와 뷰 모델이 정한다.

import AppKit
import PMHCore
import SwiftUI

final class PopoverPresenter: NSObject, NSPopoverDelegate {
    /// 바깥을 누르면 닫힌다(.transient).
    private let popover = NSPopover()
    private let model: PopoverViewModel
    /// 아이콘을 눌러 닫을 때 바로 다시 열리는 것을 막는 데 쓴다(AppDelegate.togglePopover 참고).
    private var closedAt: Date?
    private var resignKeyObserver: NSObjectProtocol?
    private let dismissWatcher = PopoverDismissWatcher()
    /// 메뉴 막대 아이콘 또는 캐릭터. 선택 창 뒤에 다시 열 때 같은 자리에 연다.
    private(set) weak var anchor: NSView?
    /// 떠 있는 동안 아이콘 클릭으로 팝오버가 겹쳐 열리지 않게 한다.
    private(set) var panelIsOpen = false

    /// 메뉴 막대 아이콘 버튼. 없으면 열지 않는다.
    var statusButton: () -> NSView? = { nil }
    /// 사용자가 새로 열 때마다 불린다. AppDelegate가 자기 쪽 안내 문구(relocateError)를 지운다.
    var onFreshOpen: () -> Void = {}
    /// 보이기 직전에 불린다. 폴더·알림 권한을 다시 보고 화면 상태를 밀어 넣는다.
    var willShow: () -> Void = {}

    init(model: PopoverViewModel) {
        self.model = model
        super.init()
    }

    var isShown: Bool { popover.isShown }

    func install(content: NSViewController) {
        popover.contentViewController = content
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    func performClose() { popover.performClose(nil) }

    /// 사용자가 새로 여는 모든 경로가 부른다. onFreshOpen을 빠뜨리면 지난 "폴더 다시 지정" 거절 문구가 남는다.
    func beginFreshOpen() {
        model.prepareForFreshOpen()
        onFreshOpen()
    }

    /// 이미 열려 있으면 먼저 닫는다. performClose는 애니메이션 동안 isShown이 true라 이어지는 show가 열지 못한다.
    func closeNow() { if popover.isShown { popover.close() } }

    /// 같은 앵커에서 열려 있으면 닫기만 하고, 다른 앵커에서 열려 있으면 바로 닫아 다시 열 수 있게 한다.
    /// false면 호출한 쪽은 열지 않는다(방금 닫혔거나 이번 누름이 닫기였다).
    func closeBeforeShow(anchoredHere: Bool) -> Bool {
        if popover.isShown {
            if anchoredHere { popover.performClose(nil); return false }
            // performClose는 닫히는 애니메이션 동안 isShown이 true라 이어지는 show가 아무것도 하지 않는다.
            popover.close()
        } else if justClosed(anchoredHere: anchoredHere) {
            return false
        }
        return true
    }

    private func justClosed(anchoredHere: Bool) -> Bool {
        guard anchoredHere, let closed = closedAt else { return false }
        return Date().timeIntervalSince(closed) < 0.3
    }

    /// fresh가 false면(파일 선택 창 뒤, 캐릭터가 선택을 정해 둔 뒤) 하던 상태를 그대로 둔다.
    /// 캐릭터를 누르면 캐릭터 옆에 연다. 전체화면 앱에서는 메뉴 막대가 숨어 아이콘 아래가 화면 맨 위가 된다.
    func show(fresh: Bool, anchor: NSView? = nil) {
        guard !popover.isShown, let button = statusButton() else { return }
        // 숨은 창에 붙이면 팝오버가 보이지 않는다.
        let target = anchor.flatMap { $0.window?.isVisible == true ? $0 : nil } ?? button
        self.anchor = target
        if fresh { beginFreshOpen() }
        willShow()
        // LSUIElement 앱은 활성화하지 않으면 팝오버 창이 키 창이 못 되어 입력·복사가 안 되고 바깥 클릭으로 닫히지 않을 때가 있다.
        NSApp.activate(ignoringOtherApps: true)
        // 자리가 모자라면 NSPopover가 반대쪽으로 바꾼다.
        popover.show(relativeTo: target.bounds, of: target, preferredEdge: target === button ? .minY : .maxY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// body는 메인 스레드에서 동기로(runModal) 끝나야 한다.
    /// 닫고 다시 여는 이유: .transient 팝오버는 선택 창이 키 창이 되는 순간 저절로 닫힌다. .applicationDefined로 열어 두면
    /// 상태 막대 팝오버 창이 높은 층에 떠서 선택 창을 가린다. 화면 상태는 뷰 모델에 있어 닫혀도 사라지지 않는다.
    /// 주의: 같은 차례에 runModal을 부르면 닫히는 팝오버와 모달이 겹쳐 다음 차례에 띄운다.
    func runPanelOutsidePopover(_ body: @escaping () -> Void) {
        guard !panelIsOpen else { return }
        panelIsOpen = true
        popover.performClose(nil)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            NSApp.activate(ignoringOtherApps: true)
            body()
            self.panelIsOpen = false
            self.show(fresh: false, anchor: self.anchor)
        }
    }

    // MARK: NSPopoverDelegate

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
        closedAt = Date()
        dismissWatcher.stop()
        if let observer = resignKeyObserver {
            NotificationCenter.default.removeObserver(observer)
            resignKeyObserver = nil
        }
    }
}
