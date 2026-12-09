// 캐릭터 창. 투명한 작은 창에 여우 SVG를 띄우고 상태에 따라 포즈를 바꾼다.
// 렌더러는 WKWebView다. NSImage는 SVG의 첫 장면만 그려 CSS 애니메이션을 재생하지 못한다(docs/CHARACTER.md "렌더러").
// 창은 테두리 없는 비활성 NSPanel이라 눌러도 앱이 앞으로 나오지 않고 다른 앱의 키보드 입력을 빼앗지 않는다.
// 마우스는 웹뷰 위에 덮은 투명 뷰(CharacterHitView)가 받는다. 웹뷰가 받으면 그림이 선택되거나 끌어 놓기가 시작되어
// 창 끌기와 클릭을 구분할 수 없다.

import AppKit
import os
import PMHCore
import WebKit

/// 캐릭터를 눌러도 지금 쓰는 앱의 입력 포커스를 가져가지 않게 한다.
final class CharacterPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// AppDelegate가 하나 만들어 상태가 바뀔 때마다 apply를 부른다.
final class CharacterWindowController: NSObject, WKNavigationDelegate {
    /// 여우는 폭 112만 쓰고, 남는 폭은 긴 상태 글씨를 위한 것이다. 더 긴 글씨는 말줄임으로 자르고 전체는 도움말에 남는다.
    static let size = NSSize(width: CGFloat(CharacterPage.windowWidth), height: 112 + CGFloat(CharacterPage.labelHeight))
    /// UserDefaults에 둔다. config.json은 플러그인과 같이 읽는 파일이라 화면 설정을 섞지 않는다.
    private static let originXKey = "characterOriginX"
    private static let originYKey = "characterOriginY"
    static let visibleKey = "characterVisible"

    static let log = Logger(subsystem: "dev.yohwan.pytest-menu-helper", category: "character")

    /// 끌기가 아닌 클릭. 첫 값은 팝오버를 옆에 열 기준 뷰다.
    var onClick: (NSView, CharacterState) -> Void = { _, _ in }

    private let panel: CharacterPanel
    private let webView: WKWebView
    private let hitView: CharacterHitView
    /// 로드 전 evaluateJavaScript는 setPose가 아직 없어 실패하므로 끝난 뒤 한 번에 넣는다.
    private var pageLoaded = false
    /// 같은 상태면 페이지에 다시 넣지 않는다.
    private(set) var state: CharacterState = .idle
    private var appliedState: CharacterState?

    /// 알림 클릭으로 팝오버를 캐릭터 옆에 열 때 쓴다. onClick이 넘기는 뷰와 같다.
    var anchorView: NSView { hitView }

    /// 기본값은 보임. 바꾸면 바로 저장한다.
    var isVisible: Bool {
        get { UserDefaults.standard.object(forKey: Self.visibleKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.visibleKey)
            updateVisibility()
        }
    }

    override init() {
        let frame = NSRect(origin: .zero, size: Self.size)
        panel = CharacterPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        let config = WKWebViewConfiguration()
        // 자바스크립트는 setPose에만 쓴다. 외부 페이지를 열지 않는다(loadHTMLString, baseURL 없음).
        webView = WKWebView(frame: NSRect(origin: .zero, size: Self.size), configuration: config)
        hitView = CharacterHitView(frame: NSRect(origin: .zero, size: Self.size))
        super.init()

        // 그림자를 끈다. 투명 영역 모양대로 그림자가 생기면 테두리처럼 보인다.
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // floating: 다른 앱을 써도 가려지지 않는다. 메뉴·팝오버·알림보다는 아래다.
        panel.level = .floating
        // NSPanel은 앱이 비활성일 때 숨는데, Dock 없는 이 앱은 거의 항상 비활성이라 꺼야 보인다.
        panel.hidesOnDeactivate = false
        // 모든 Space와 전체화면 앱의 Space에 보이고, Mission Control에서 흩어지지 않으며, ⌘` 창 순환에서 빠진다.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        // 끌기는 hitView가 직접 처리한다. 배경 끌기를 켜 두면 클릭 판정 전에 창이 먼저 움직인다.
        panel.isMovableByWindowBackground = false
        panel.title = "pytest Menu Helper 캐릭터"

        // 공개 API만으로는 흰 바탕이 남아 KVC를 쓴다. 이 키가 없어지면 흰 사각형 위에 캐릭터가 보이니 이 줄을 먼저 확인한다.
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]
        hitView.autoresizingMask = [.width, .height]

        let container = NSView(frame: NSRect(origin: .zero, size: Self.size))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.addSubview(webView)
        // 나중에 넣은 뷰가 위다. 마우스를 모두 hitView가 받는다.
        container.addSubview(hitView)
        panel.contentView = container

        hitView.onClick = { [weak self] in
            guard let self = self else { return }
            Self.log.notice("[캐릭터] 클릭 → 팝오버 env=\(self.state.envID ?? "-", privacy: .public)")
            self.onClick(self.hitView, self.state)
        }
        hitView.onMoved = { [weak self] origin in self?.saveOrigin(origin) }

        webView.loadHTMLString(CharacterPage.html(svgs: Self.loadSVGs()), baseURL: nil)
        placeAtSavedOrDefault()
        // 모니터 연결·해제나 해상도 변경 뒤에 창이 화면 밖에 남지 않게 다시 맞춘다.
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// 읽지 못한 포즈는 빠지고, 그 포즈에서는 글씨만 보인다.
    private static func loadSVGs() -> [CharacterPose: String] {
        var result: [CharacterPose: String] = [:]
        for pose in CharacterPose.allCases {
            guard let url = Bundle.main.url(forResource: pose.assetName, withExtension: "svg"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else {
                log.error("[캐릭터] 에셋 없음: \(pose.assetName, privacy: .public).svg")
                continue
            }
            result[pose] = text
        }
        return result
    }

    // MARK: 상태

    /// 같은 상태면 아무것도 하지 않는다. 페이지가 로드 중이면 기억만 했다가 로드가 끝나면 넣는다.
    func apply(_ newState: CharacterState) {
        state = newState
        hitView.toolTip = newState.help
        guard pageLoaded, appliedState != newState else { return }
        appliedState = newState
        // 통합 검증용 로그. 상태 전환을 화면 없이 확인한다.
        Self.log.notice("[캐릭터] pose=\(newState.pose.rawValue, privacy: .public) label=\(newState.label, privacy: .public) env=\(newState.envID ?? "-", privacy: .public) key=\(newState.key, privacy: .public) help=\(newState.help, privacy: .public)")
        webView.evaluateJavaScript(CharacterPage.script(for: newState)) { _, error in
            if let error = error {
                Self.log.error("[캐릭터] setPose 실패: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
        apply(state)
        updateVisibility()
    }

    /// 웹 콘텐츠 프로세스가 죽으면(메모리 압박 등) 빈 창이 남아 페이지를 다시 읽는다.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Self.log.error("[캐릭터] 웹 콘텐츠 프로세스 종료, 페이지를 다시 읽음")
        pageLoaded = false
        appliedState = nil
        webView.loadHTMLString(CharacterPage.html(svgs: Self.loadSVGs()), baseURL: nil)
    }

    // MARK: 보이기·위치

    /// 페이지 로드 전에는 띄우지 않는다. 흰 사각형이나 빈 창이 잠깐 보이지 않게 하려는 것이다.
    private func updateVisibility() {
        if isVisible && pageLoaded {
            // orderFront는 비활성 앱에서 무시될 수 있다.
            panel.orderFrontRegardless()
            Self.log.notice("[캐릭터] 창 표시 frame=\(NSStringFromRect(self.panel.frame), privacy: .public) windowNumber=\(self.panel.windowNumber)")
        } else {
            panel.orderOut(nil)
        }
    }

    /// 저장한 위치가 지금 화면 안이면 그 위치, 아니면 주 화면 오른쪽 아래.
    private func placeAtSavedOrDefault() {
        let frames = NSScreen.screens.map(\.visibleFrame)
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.originXKey) != nil, defaults.object(forKey: Self.originYKey) != nil {
            let saved = CGPoint(x: defaults.double(forKey: Self.originXKey), y: defaults.double(forKey: Self.originYKey))
            if let origin = CharacterPlacement.clamp(origin: saved, size: Self.size, visibleFrames: frames) {
                panel.setFrameOrigin(origin)
                return
            }
        }
        // NSScreen.main은 키 창이 있는 화면이라 보조 앱에서는 엉뚱할 수 있다. screens[0]이 메뉴 막대가 있는 주 화면이다.
        let visible = NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        panel.setFrameOrigin(CharacterPlacement.defaultOrigin(visibleFrame: visible, size: Self.size))
    }

    @objc private func screensChanged() {
        let frames = NSScreen.screens.map(\.visibleFrame)
        if let origin = CharacterPlacement.clamp(origin: panel.frame.origin, size: Self.size, visibleFrames: frames) {
            panel.setFrameOrigin(origin)
        } else {
            placeAtSavedOrDefault()
        }
    }

    private func saveOrigin(_ origin: CGPoint) {
        let frames = NSScreen.screens.map(\.visibleFrame)
        let fixed = CharacterPlacement.clamp(origin: origin, size: Self.size, visibleFrames: frames) ?? origin
        if fixed != origin { panel.setFrameOrigin(fixed) }
        UserDefaults.standard.set(Double(fixed.x), forKey: Self.originXKey)
        UserDefaults.standard.set(Double(fixed.y), forKey: Self.originYKey)
        Self.log.notice("[캐릭터] 위치 저장 \(NSStringFromPoint(fixed), privacy: .public)")
    }
}

/// 누른 뒤 dragThreshold(3pt) 안에서 떼면 클릭, 더 움직이면 창 끌기(놓으면 위치 저장).
final class CharacterHitView: NSView {
    var onClick: () -> Void = {}
    var onMoved: (CGPoint) -> Void = { _ in }

    /// 끌기 중 이동량 계산에 쓴다.
    private var downScreenPoint: NSPoint?
    private var downWindowOrigin: NSPoint?
    private var dragging = false

    /// false면 비활성 앱의 첫 클릭은 창을 활성화하는 데만 쓰이고 버려진다.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// 투명한 부분까지 이 뷰가 받는다.
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    override func mouseDown(with event: NSEvent) {
        downScreenPoint = NSEvent.mouseLocation
        downWindowOrigin = window?.frame.origin
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downScreenPoint, let origin = downWindowOrigin, let window = window else { return }
        // 창이 마우스를 따라 움직여 창 기준 좌표는 계속 바뀌므로 화면 좌표를 쓴다.
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x, dy = now.y - start.y
        if !dragging && !CharacterPlacement.isDrag(dx: dx, dy: dy) { return }
        dragging = true
        window.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        defer { downScreenPoint = nil; downWindowOrigin = nil; dragging = false }
        guard downScreenPoint != nil else { return }
        if dragging {
            if let origin = window?.frame.origin { onMoved(origin) }
        } else {
            onClick()
        }
    }
}
