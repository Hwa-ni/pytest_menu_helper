// 앱과 pytest 플러그인이 함께 쓰는 저장 위치를 정한다. 오래된 실행 파일 정리는 FileCleaner.swift가 맡는다.
// 이미 열린 다른 터미널은 앱이 정한 환경변수를 받지 못해, 앱과 플러그인이 같은 config.json을 같은 규칙으로 읽는다.

import Foundation

/// 사용자 전용(0700)으로 만든다.
public struct AppPaths: Equatable {
    public var base: URL
    /// nil이면 기본 폴더(base/events)다.
    public var eventsDirOverride: URL?
    public var eventsDir: URL { eventsDirOverride ?? base.appendingPathComponent("events", isDirectory: true) }
    public var logsDir: URL { base.appendingPathComponent("logs", isDirectory: true) }
    /// config.json의 events_dir와 상관없이 base 아래에 둔다. projects.json과 같은 방식이다.
    public var historyFile: URL { base.appendingPathComponent("history.json") }
    /// 등록 파일. ProjectStore.defaultFileURL이 이 값을 쓴다.
    public var projectsFile: URL { base.appendingPathComponent("projects.json") }

    public init(base: URL, eventsDirOverride: URL? = nil) {
        self.base = base
        self.eventsDirOverride = eventsDirOverride
    }

    public static var defaultBase: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/pytest-menu-helper", isDirectory: true)
    }

    /// 설정 파일 안내 문장이 필요하면 resolve를 직접 부른다.
    public static var `default`: AppPaths { resolve(base: defaultBase).paths }

    /// warning은 설정 파일이 있는데 쓸 수 없을 때의 안내다. 예외를 던지지 않는다.
    /// 파일이 없거나, JSON이 아니거나, events_dir가 빈 문자열·문자열 아님·상대 경로면 기본 폴더를 쓴다.
    /// 주의: 규칙을 바꾸면 plugin.py도 함께 고친다. 두 쪽이 다른 폴더를 고르면 다른 터미널의 실행이 보이지 않는다.
    public static func resolve(base: URL, home: String = NSHomeDirectory()) -> (paths: AppPaths, warning: String?) {
        let fallback = AppPaths(base: base)
        let file = base.appendingPathComponent("config.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return (fallback, nil) }
        let note = "공통 설정 파일(\(file.path))의 events_dir를 쓸 수 없어 기본 이벤트 폴더를 씁니다."
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (fallback, note + " JSON 형식을 확인하세요.")
        }
        // events_dir 키가 아예 없으면 다른 설정만 담은 정상 파일로 본다.
        guard let raw = object["events_dir"] else { return (fallback, nil) }
        guard let text = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return (fallback, note + " 값은 절대 경로 문자열이어야 합니다.")
        }
        let expanded = expandHome(text, home: home)
        guard expanded.hasPrefix("/") else {
            return (fallback, note + " 상대 경로는 쓸 수 없습니다: \(text)")
        }
        return (AppPaths(base: base, eventsDirOverride: URL(fileURLWithPath: expanded, isDirectory: true)), nil)
    }

    /// Python os.path.expanduser처럼 "~" 단독과 "~/..."만 푼다. "~user"는 플러그인은 풀지만 앱은 상대 경로로 보고 거절한다.
    static func expandHome(_ path: String, home: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + String(path.dropFirst(1)) }
        return path
    }

    public func eventsFile(runID: String) -> URL { eventsDir.appendingPathComponent("\(runID).jsonl") }
    public func logFile(runID: String) -> URL { logsDir.appendingPathComponent("\(runID).log") }

    public func ensureDirectories() throws {
        for dir in [base, eventsDir, logsDir] {
            try FileManager.default.createDirectory(
                at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }
}
