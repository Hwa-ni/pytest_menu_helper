// EditorOpening.swift
// 10단계: 실패 위치(파일:줄)를 에디터에서 여는 순수 코드. AppKit을 쓰지 않는다.
// 에디터마다 다른 부분(여는 주소 모양, 설치 확인에 쓰는 번들 ID)은 EditorAdapter 뒤에 둔다. 지금은 VS Code만 구현했고,
// 다른 에디터는 어댑터 하나를 더 만들면 된다(열기 결과와 안내 문구는 어댑터와 무관하다).
// 파일 확인, 설치 확인, 실제 열기는 EditorOpenEnvironment로 주입한다. 앱은 NSWorkspace·FileManager를 넘기고,
// 테스트는 가짜를 넘겨 실제 VS Code나 파일을 건드리지 않는다.
// 이유를 모달 알림이 아니라 EditorOpenFeedback 문구로 돌려주는 까닭: 팝오버는 잠깐 떴다 닫히는 창이라
// 알림 상자를 띄우면 팝오버가 닫히거나 가려진다. 화면은 이 문구를 행 안에 그대로 보여 준다.

import Foundation

/// 열 위치. path는 절대 경로, line은 1부터 시작한다(docs/EVENTS.md). 둘 다 pytest가 주지 못하면 없을 수 있다.
public struct EditorTarget: Equatable {
    public var path: String
    public var line: Int?

    public init(path: String, line: Int?) { self.path = path; self.line = line }

    /// 실패 위치 우선, 없으면 테스트 정의 위치. 실패 목록의 "파일:줄" 문구(failureEntries)와 같은 우선순위라
    /// 눌러서 열리는 곳이 화면에 적힌 위치와 어긋나지 않는다.
    /// - Returns: 경로가 없거나 비어 있으면 nil. 위치 문구가 경로 없이는 만들어지지 않는 것과 같은 조건이다.
    public static func choose(failure: SourceLocation?, definition: SourceLocation?) -> EditorTarget? {
        let source = (failure?.path != nil) ? failure : definition
        guard let path = source?.path, !path.isEmpty else { return nil }
        return EditorTarget(path: path, line: source?.line)
    }
}

/// 에디터 하나의 차이를 담는 경계. 열기 결과 판단(EditorOpener)은 이 프로토콜만 안다.
public protocol EditorAdapter {
    /// 안내 문구에 쓰는 이름(예: "VS Code").
    var displayName: String { get }
    /// 설치 여부를 확인하고 이 앱으로 열 때 쓰는 번들 ID.
    var bundleIdentifier: String { get }
    /// 위치를 여는 주소. 만들 수 없으면 nil.
    func openURL(for target: EditorTarget) -> URL?
}

/// VS Code. 주소 모양은 VS Code 문서(Opening VS Code with URLs)의 `vscode://file/{full path}:line`이다.
/// CLI(`code`)는 PATH에 없을 수 있어 쓰지 않는다. 주소는 앱이 NSWorkspace로 연다.
public struct VSCodeAdapter: EditorAdapter {
    public init() {}

    public var displayName: String { "VS Code" }
    public var bundleIdentifier: String { "com.microsoft.VSCode" }

    // 경로에 쓸 수 있는 문자. urlPathAllowed에서 ":"를 뺀다. ":"를 %3A로 바꿔도 VS Code가 주소를 해석할 때 다시
    // ":"로 돌아오므로 동작은 같다(해를 끼치지 않을 뿐 보호 효과는 없다). 해석한 경로에서 줄·열을 읽는 일은 그 뒤에 일어난다.
    // 공백·"#"·"?"·"%"와 한글은 기본 규칙대로 인코딩되어 원래 경로로 복원된다.
    private static let pathAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: ":")
        return set
    }()

    /// 예: "/a b/한글.py", 12는 "vscode://file/a%20b/%ED%95%9C%EA%B8%80.py:12".
    /// 상대 경로는 열 수 없어 nil(EditorOpener가 먼저 걸러 이유를 안내한다). 0 이하 줄은 줄 없이 파일만 연다.
    public func openURL(for target: EditorTarget) -> URL? {
        guard target.path.hasPrefix("/"),
              let encoded = target.path.addingPercentEncoding(withAllowedCharacters: Self.pathAllowed) else { return nil }
        var text = "vscode://file" + encoded
        if let line = target.line, line >= 1 { text += ":\(line)" }
        return URL(string: text)
    }
}

/// 파일 상태. 앱이 FileManager로 확인해 넘긴다.
public enum EditorFileState: Equatable {
    /// 없거나, 폴더라서 줄로 열 수 없다.
    case missing
    /// 열 수 있는 파일. modified는 수정 시각(모르면 nil).
    case file(modified: Date?)
}

/// 열기 요청 결과. 화면이 행 안에 한 줄로 보여 준다.
public enum EditorOpenFeedback: Equatable {
    /// 열기를 요청했다. notice가 있으면 함께 보여 줄 주의 문구(파일이 실행 뒤에 바뀜).
    case opened(notice: String?)
    /// 열지 못했다. reason은 사용자가 이해할 이유 한 문장.
    case failed(reason: String)

    /// 화면에 보일 문구. 조용히 열렸으면 nil.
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

/// 열기에 필요한 시스템 기능. 앱은 실제 구현을, 테스트는 가짜를 넘긴다.
public struct EditorOpenEnvironment {
    /// 경로의 파일 상태.
    public var fileState: (String) -> EditorFileState
    /// 에디터가 설치되어 있는지(번들 ID로 조회).
    public var isInstalled: (EditorAdapter) -> Bool
    /// 주소를 에디터로 열기를 요청한다. 요청 자체를 못 하면 false.
    public var launch: (URL, EditorAdapter) -> Bool

    public init(fileState: @escaping (String) -> EditorFileState,
                isInstalled: @escaping (EditorAdapter) -> Bool,
                launch: @escaping (URL, EditorAdapter) -> Bool) {
        self.fileState = fileState; self.isInstalled = isInstalled; self.launch = launch
    }
}

/// 위치 열기 규칙. 확인 순서: 위치 있음, 절대 경로, 파일 있음, 에디터 설치, 열기 요청.
/// 파일 확인을 설치 확인보다 먼저 두는 이유: 파일이 없으면 에디터를 설치해도 열 수 없으므로, 그쪽이 더 근본적인 원인이다.
public enum EditorOpener {
    /// 위치가 아예 없을 때의 안내. 화면은 위치 줄 대신 이 문구를 보여 준다.
    public static let noLocationReason = "pytest가 파일 위치를 알려 주지 않아 열 수 없습니다."

    public static let relativePathReason = "파일 경로가 절대 경로가 아니라 열 수 없습니다."

    public static let missingFileReason = "파일이 없습니다. 삭제되었거나 옮겨졌을 수 있습니다."

    public static func notInstalledReason(_ adapter: EditorAdapter) -> String {
        "\(adapter.displayName)가 설치되어 있지 않아 열 수 없습니다."
    }

    public static func launchFailedReason(_ adapter: EditorAdapter) -> String {
        "\(adapter.displayName)를 열지 못했습니다."
    }

    /// 실행이 끝난 뒤 파일이 바뀐 경우의 주의. 줄 번호는 실행 당시 기준이라 어긋났을 수 있다.
    public static let modifiedNotice = "실행이 끝난 뒤 파일이 수정되었습니다. 줄 번호가 달라졌을 수 있습니다."

    /// 위치를 연다.
    /// - Parameters:
    ///   - target: 열 위치. nil이면 위치 없음 안내.
    ///   - finishedAt: 그 결과가 정해진 시각. 파일 수정 시각이 이보다 늦으면 주의 문구를 붙인다. nil이면 비교하지 않는다.
    ///     이 값은 pytest 종료 시각이 아니라 앱이 결과를 정한 시각이라 실제 종료보다 조금 늦다(그 사이의 수정은 놓친다).
    /// - Returns: 파일이 수정됐어도 열고 주의 문구만 붙인다. 막는 것은 위치·파일·에디터가 없을 때뿐이다.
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
