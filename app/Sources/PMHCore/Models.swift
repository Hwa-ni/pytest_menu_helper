import Foundation

/// `id`는 실행 때 PMH_ENV_ID로 넘길 값과 같다.
public struct PMHEnvironment: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var pythonPath: String

    public init(id: String = UUID().uuidString.lowercased(), name: String, pythonPath: String) {
        self.id = id
        self.name = name
        self.pythonPath = pythonPath
    }

    enum CodingKeys: String, CodingKey {
        case id, name
        case pythonPath = "python_path"
    }
}

public struct Project: Codable, Equatable, Identifiable {
    public var id: UUID
    public var path: String
    public var environments: [PMHEnvironment]

    public init(id: UUID = UUID(), path: String, environments: [PMHEnvironment] = []) {
        self.id = id
        self.path = path
        self.environments = environments
    }

    public var name: String {
        let last = (path as NSString).lastPathComponent
        return last.isEmpty ? path : last
    }
}

public struct Registry: Codable, Equatable {
    public var version: Int
    public var projects: [Project]

    public static let currentVersion = 1

    public init(version: Int = Registry.currentVersion, projects: [Project] = []) {
        self.version = version
        self.projects = projects
    }
}

/// 환경 id로 그 환경과 든 프로젝트를 찾는 색인.
/// 같은 id가 여러 프로젝트에 있으면 먼저 등록한 것만 남긴다. 캐릭터와 알림이 같은 환경을 가리켜야 한다.
struct EnvironmentIndex {
    typealias Entry = (project: Project, env: PMHEnvironment)

    /// 등록 순서이고 id마다 한 번만 있다. 시각이 같을 때 먼저 등록한 환경을 고르는 데 쓴다.
    let order: [String]
    private let entries: [String: Entry]

    init(_ registry: Registry) {
        var order: [String] = []
        var entries: [String: Entry] = [:]
        for project in registry.projects {
            for env in project.environments where entries[env.id] == nil {
                entries[env.id] = (project, env)
                order.append(env.id)
            }
        }
        self.order = order
        self.entries = entries
    }

    subscript(envID: String) -> Entry? { entries[envID] }

    func contains(_ envID: String) -> Bool { entries[envID] != nil }
}

extension Registry {
    func environmentIndex() -> EnvironmentIndex { EnvironmentIndex(self) }
}

/// 환경 이름 기본값: `<...>/<이름>/bin/python`이면 `<이름>`.
public func defaultEnvironmentName(forPython path: String) -> String {
    let bin = (path as NSString).deletingLastPathComponent
    let envDir = (bin as NSString).deletingLastPathComponent
    let name = (envDir as NSString).lastPathComponent
    return name.isEmpty || name == "/" ? (path as NSString).lastPathComponent : name
}
