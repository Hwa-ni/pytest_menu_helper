import Foundation

public struct LoadOutcome: Equatable {
    public var registry: Registry
    /// 정상이면 nil.
    public var warning: String?
    /// false면 저장하지 않는다. 읽지 못한 원본이나 더 새로운 버전을 빈 목록으로 덮어쓰지 않으려는 것이다.
    public var writable: Bool
}

/// projects.json을 읽고 쓴다. 실행 이력(history.json)은 HistoryStore가 맡는다.
public struct ProjectStore {
    public let fileURL: URL

    public static var defaultFileURL: URL { AppPaths(base: AppPaths.defaultBase).projectsFile }

    public init(fileURL: URL = ProjectStore.defaultFileURL) {
        self.fileURL = fileURL
    }

    /// 던지지 않는다. 깨진 파일은 지우지 않고 `projects.json.broken`으로 옮겨 다음 저장이 덮어쓰지 않게 한다.
    public func load() -> LoadOutcome {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return LoadOutcome(registry: Registry(), warning: nil, writable: true)
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            return LoadOutcome(
                registry: Registry(),
                warning: "등록 파일을 읽지 못했습니다: \(error.localizedDescription)",
                writable: false)
        }
        do {
            let registry = try JSONDecoder().decode(Registry.self, from: data)
            if registry.version > Registry.currentVersion {
                return LoadOutcome(
                    registry: Registry(),
                    warning: "등록 파일이 더 새로운 버전(\(registry.version))입니다. 덮어쓰지 않도록 저장을 건너뜁니다.",
                    writable: false)
            }
            return LoadOutcome(registry: registry, warning: nil, writable: true)
        } catch {
            let quarantine = JSONFile.quarantineBroken(fileURL)
            // 옮기지 못했으면 저장하지 않는다. 저장하면 깨진 원본을 빈 목록으로 덮어쓴다.
            return LoadOutcome(
                registry: Registry(),
                warning: "등록 파일이 깨져 있어 빈 목록으로 시작합니다. \(quarantine.note)",
                writable: quarantine.moved)
        }
    }

    public func save(_ registry: Registry) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try JSONFile.write(registry, to: fileURL, encoder: encoder)
    }
}
