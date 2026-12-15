// 실행 이력 기록·저장 규칙. AppDelegate가 들고 있던 판단을 테스트할 수 있게 여기 둔다.

import Foundation

/// 실행 이력을 메모리에 들고, 새 기록이 생길 때만 저장한다(메인 스레드).
public struct HistoryKeeper {
    public static let saveFailurePrefix = "실행 이력을 저장하지 못했습니다"

    public private(set) var history: RunHistory
    /// 읽기 경고. 정상이면 nil.
    public let loadWarning: String?
    public private(set) var saveStatus: SaveStatus
    private let save: (RunHistory) throws -> Void

    public init(store: HistoryStore) {
        self.init(loaded: store.load(), save: store.save)
    }

    public init(loaded: HistoryLoadOutcome, save: @escaping (RunHistory) throws -> Void) {
        history = loaded.history
        loadWarning = loaded.warning
        saveStatus = SaveStatus(writable: loaded.writable)
        self.save = save
    }

    public var saveError: String? { saveStatus.error }
    /// 화면이 "다시 시작해도 유지된다"고 약속해도 되는지. 쓸 수 없거나 마지막 저장이 실패했으면 false.
    public var saving: Bool { saveStatus.writable && saveStatus.error == nil }

    /// 새로 기록한 것을 돌려준다. 없으면 저장하지 않는다(진행 갱신마다 불러도 된다).
    @discardableResult
    public mutating func record(registry: Registry, snapshot: RunSnapshot, now: Date = Date()) -> [RunRecord] {
        let recorded = history.recording(registry: registry, snapshot: snapshot, now: now)
        guard !recorded.added.isEmpty else { return [] }
        history = recorded.history
        let current = history
        saveStatus.attempt(failurePrefix: Self.saveFailurePrefix) { try save(current) }
        return recorded.added
    }
}
