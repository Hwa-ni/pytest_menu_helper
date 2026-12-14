// 앱과 pytest 플러그인이 함께 쓰는 저장 위치를 정하고 오래된 실행 파일을 정리한다.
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

/// 이름이 `<uuid>.<확장자>`인 일반 파일만 지운다. 다른 파일·링크·폴더는 건드리지 않는다.
public enum FileCleaner {
    public static let defaultKeep = 50

    static func isRunFile(_ name: String, ext: String) -> Bool {
        guard name.hasSuffix("." + ext) else { return false }
        let stem = String(name.dropLast(ext.count + 1))
        guard stem.count == 36, stem == stem.lowercased(), let uuid = UUID(uuidString: stem) else { return false }
        return uuid.uuidString.lowercased() == stem
    }

    /// `protecting`은 항상 남긴다.
    @discardableResult
    public static func prune(directory: URL, fileExtension ext: String, keep: Int = defaultKeep,
                             protecting: Set<String> = []) -> [String] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        guard let urls = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return [] }
        var files: [(url: URL, date: Date)] = []
        for url in urls where isRunFile(url.lastPathComponent, ext: ext) {
            guard let v = try? url.resourceValues(forKeys: Set(keys)),
                  v.isRegularFile == true, v.isSymbolicLink != true else { continue }
            files.append((url, v.contentModificationDate ?? .distantPast))
        }
        files.sort { $0.date != $1.date ? $0.date > $1.date : $0.url.lastPathComponent > $1.url.lastPathComponent }
        var removed: [String] = []
        for (index, file) in files.enumerated() where index >= keep {
            let name = file.url.lastPathComponent
            if protecting.contains(name) { continue }
            if (try? fm.removeItem(at: file.url)) != nil { removed.append(name) }
        }
        return removed
    }

    /// runIDs에는 실행 중·차례 기다림인 실행 ID 전부와 방금 끝난 실행 ID를 넘긴다. 오래 걸리는 실행의 파일은
    /// 수정 시각이 오래돼 최신 keep개에서 밀려 지워질 수 있고, 그러면 그 실행은 진행률과 판정을 잃는다.
    public static func pruneAll(_ paths: AppPaths, keep: Int = defaultKeep, protecting runIDs: Set<String> = []) {
        prune(directory: paths.eventsDir, fileExtension: "jsonl", keep: keep,
              protecting: Set(runIDs.map { "\($0).jsonl" }))
        prune(directory: paths.logsDir, fileExtension: "log", keep: keep,
              protecting: Set(runIDs.map { "\($0).log" }))
    }
}
