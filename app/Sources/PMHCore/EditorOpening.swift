// 실패 위치(파일:줄)를 에디터에서 여는 순수 코드. 에디터마다 다른 부분은 EditorAdapter 뒤에 두어, 다른 에디터는 어댑터만 더하면 된다.
// 파일 확인, 설치 확인, 열기는 EditorOpenEnvironment로 주입해 테스트가 실제 VS Code나 파일을 건드리지 않는다.
// 이유를 모달 알림이 아니라 문구로 돌려준다. 알림 상자를 띄우면 팝오버가 닫히거나 가려진다.

import Foundation

/// path는 절대 경로, line은 1부터 시작한다. 둘 다 pytest가 주지 못하면 없을 수 있다.
public struct EditorTarget: Equatable {
    public var path: String
    public var line: Int?

    public init(path: String, line: Int?) { self.path = path; self.line = line }

    /// 실패 위치 우선, 없으면 테스트 정의 위치. 화면의 "파일:줄"(failureEntries)과 같은 우선순위라야 눌러서 열리는 곳이 어긋나지 않는다.
    public static func choose(failure: SourceLocation?, definition: SourceLocation?) -> EditorTarget? {
        let source = (failure?.path != nil) ? failure : definition
        guard let path = source?.path, !path.isEmpty else { return nil }
        return EditorTarget(path: path, line: source?.line)
    }
}

/// 열기 결과 판단(EditorOpener)은 이 프로토콜만 안다.
public protocol EditorAdapter {
    var displayName: String { get }
    /// 설치 여부 확인과 이 앱으로 열기에 쓴다.
    var bundleIdentifier: String { get }
    /// 만들 수 없으면 nil.
    func openURL(for target: EditorTarget) -> URL?
}

/// 주소 모양은 VS Code 문서(Opening VS Code with URLs)의 `vscode://file/{full path}:line`이다.
/// CLI(`code`)는 PATH에 없을 수 있어 쓰지 않는다.
public struct VSCodeAdapter: EditorAdapter {
    public init() {}

    public var displayName: String { "VS Code" }
    public var bundleIdentifier: String { "com.microsoft.VSCode" }

    // urlPathAllowed에서 ":"를 뺀다. VS Code가 주소를 해석하면 다시 ":"가 되므로 동작은 같다(해가 없을 뿐 보호 효과는 없다).
    // 공백·"#"·"?"·"%"와 한글은 기본 규칙대로 인코딩되어 원래 경로로 복원된다.
    private static let pathAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: ":")
        return set
    }()

    /// 상대 경로는 열 수 없어 nil(EditorOpener가 먼저 걸러 이유를 안내한다). 0 이하 줄은 줄 없이 파일만 연다.
    public func openURL(for target: EditorTarget) -> URL? {
        guard target.path.hasPrefix("/"),
              let encoded = target.path.addingPercentEncoding(withAllowedCharacters: Self.pathAllowed) else { return nil }
        var text = "vscode://file" + encoded
        if let line = target.line, line >= 1 { text += ":\(line)" }
        return URL(string: text)
    }
}

public enum EditorFileState: Equatable {
    /// 폴더면 줄로 열 수 없다.
    case missing
    /// modified를 모르면 nil.
    case file(modified: Date?)
}

public enum EditorOpenFeedback: Equatable {
    /// notice는 함께 보일 주의(파일이 실행 뒤에 바뀜).
    case opened(notice: String?)
    case failed(reason: String)

    /// 조용히 열렸으면 nil.
    public var message: String? {
        switch self {
        case .opened(let notice): return notice
        case .failed(let reason): return reason
        }
    }

    public var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}

public struct EditorOpenEnvironment {
    public var fileState: (String) -> EditorFileState
    public var isInstalled: (EditorAdapter) -> Bool
    /// 요청 자체를 못 하면 false.
    public var launch: (URL, EditorAdapter) -> Bool

    public init(fileState: @escaping (String) -> EditorFileState,
                isInstalled: @escaping (EditorAdapter) -> Bool,
                launch: @escaping (URL, EditorAdapter) -> Bool) {
        self.fileState = fileState; self.isInstalled = isInstalled; self.launch = launch
    }
}

/// 확인 순서: 위치 있음, 절대 경로, 파일 있음, 에디터 설치, 열기 요청.
/// 파일이 없으면 에디터를 설치해도 열 수 없으므로 파일 확인이 설치 확인보다 먼저다.
public enum EditorOpener {
    public static let noLocationReason = "pytest가 파일 위치를 알려 주지 않아 열 수 없습니다."

    public static let relativePathReason = "파일 경로가 절대 경로가 아니라 열 수 없습니다."

    public static let missingFileReason = "파일이 없습니다. 삭제되었거나 옮겨졌을 수 있습니다."

    public static func notInstalledReason(_ adapter: EditorAdapter) -> String {
        "\(adapter.displayName)가 설치되어 있지 않아 열 수 없습니다."
    }

    public static func launchFailedReason(_ adapter: EditorAdapter) -> String {
        "\(adapter.displayName)를 열지 못했습니다."
    }

    /// 줄 번호는 실행 당시 기준이라 어긋났을 수 있다.
    public static let modifiedNotice = "실행이 끝난 뒤 파일이 수정되었습니다. 줄 번호가 달라졌을 수 있습니다."

    /// finishedAt은 앱이 결과를 정한 시각이라 실제 pytest 종료보다 조금 늦다. 그 사이의 수정은 놓친다.
    /// 파일이 수정됐어도 열고 주의만 붙인다. 막는 것은 위치·파일·에디터가 없을 때뿐이다.
    public static func open(target: EditorTarget?, finishedAt: Date?, adapter: EditorAdapter,
                            environment env: EditorOpenEnvironment) -> EditorOpenFeedback {
        guard let target = target else { return .failed(reason: noLocationReason) }
        guard target.path.hasPrefix("/") else { return .failed(reason: relativePathReason) }
        guard case .file(let modified) = env.fileState(target.path) else { return .failed(reason: missingFileReason) }
        guard env.isInstalled(adapter) else { return .failed(reason: notInstalledReason(adapter)) }
        guard let url = adapter.openURL(for: target), env.launch(url, adapter) else {
            return .failed(reason: launchFailedReason(adapter))
        }
        if let finishedAt = finishedAt, let modified = modified, modified > finishedAt {
            return .opened(notice: modifiedNotice)
        }
        return .opened(notice: nil)
    }
}
