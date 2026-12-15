// 실행 이력 기록·저장 규칙. AppDelegate가 들고 있던 판단을 테스트할 수 있게 여기 둔다.

import Foundation

/// 저장 실패 문구를 들고 있다가 다음 저장이 성공하면 지운다. writable이 false면 저장을 시도하지 않는다.
/// 등록 파일(LoadOutcome.writable)과 실행 이력(HistoryLoadOutcome.writable)에 같은 규칙을 쓴다.
public struct SaveStatus: Equatable {
    /// false면 저장하지 않는다. 읽지 못한 원본이나 더 새로운 버전을 덮어쓰지 않으려는 것이다.
    public let writable: Bool
    /// 마지막 저장이 실패했을 때의 문구.
    public private(set) var error: String?

    public init(writable: Bool) { self.writable = writable }

    /// 저장에 성공했으면 true. 실패해도 메모리 값은 부르는 쪽에 그대로 남아 다음 저장 때 다시 시도한다.
    /// writable이 false면 error를 바꾸지 않는다(읽기 경고가 이미 이유를 알린다).
    @discardableResult
    public mutating func attempt(failurePrefix: String, _ save: () throws -> Void) -> Bool {
        guard writable else { return false }
        do {
            try save()
            error = nil
            return true
        } catch {
            self.error = "\(failurePrefix): \(error.localizedDescription)"
            return false
        }
    }
}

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

    public var writable: Bool { saveStatus.writable }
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
