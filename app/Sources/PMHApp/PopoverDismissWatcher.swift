import AppKit

/// 팝오버가 열려 있는 동안 "사용자가 다른 일을 시작했다"는 신호를 보고 onDismiss를 부른다.
/// Spotlight는 앱을 활성화하지 않고 키보드만 가져가서 .transient도, 키 창 변화도 이를 알려 주지 않는다.
/// 그래서 창 목록을 짧은 간격으로 본다. 팝오버가 열린 동안에만 돌아 비용은 그때만 든다.
final class PopoverDismissWatcher {
    /// ⌘Space로 뜨는 검색 창의 주인. macOS 버전에 따라 Spotlight 또는 Siri AI(campo)가 띄운다.
    /// 알림 배너는 넣지 않는다. 완료 알림이 팝오버를 닫으면 결과를 보던 화면이 사라진다.
    static let launcherBundleIDs: Set<String> = ["com.apple.Spotlight", "com.apple.campo", "com.apple.Siri"]
    private static let interval: TimeInterval = 0.25

    var onDismiss: (() -> Void)?
    private var timer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var launcherWasVisible = false

    func start() {
        stop()
        // 열 때 이미 떠 있던 검색 창 때문에 바로 닫히지 않게, 새로 뜬 순간만 본다.
        launcherWasVisible = Self.launcherVisible()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.check() }
        // 팝오버 안 메뉴가 열려 있는 동안에도 돌게 common 모드에 넣는다.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier != ProcessInfo.processInfo.processIdentifier { self?.onDismiss?() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let observer = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            activationObserver = nil
        }
    }

    private func check() {
        let visible = Self.launcherVisible()
        if visible && !launcherWasVisible { onDismiss?() }
        launcherWasVisible = visible
    }

    /// 창 이름이 아니라 주인 pid와 층만 읽어 화면 기록 권한이 필요 없다.
    private static func launcherVisible() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        return windows.contains { window in
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = window[kCGWindowLayer as String] as? Int, layer > 0,
                  let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
            return launcherBundleIDs.contains(bundleID)
        }
    }
}
