import Foundation

/// 저장 실패 문구를 들고 있다가 다음 저장이 성공하면 지운다. writable이 false면 저장을 시도하지 않는다.
/// 등록 파일(LoadOutcome.writable)과 실행 이력(HistoryLoadOutcome.writable)에 같은 규칙을 쓴다.
public struct SaveStatus: Equatable {
    /// false면 저장하지 않는다. 읽지 못한 원본이나 더 새로운 버전을 덮어쓰지 않으려는 것이다.
    public let writable: Bool
    /// 마지막 저장이 실패했을 때의 문구.
    public private(set) var error: String?

    public init(writable: Bool) { self.writable = writable }

    /// 실패해도 메모리 값은 부르는 쪽에 그대로 남아 다음 저장 때 다시 시도한다.
    /// writable이 false면 error를 바꾸지 않는다(읽기 경고가 이미 이유를 알린다).
    public mutating func attempt(failurePrefix: String, _ save: () throws -> Void) {
        guard writable else { return }
        do {
            try save()
            error = nil
        } catch {
            self.error = "\(failurePrefix): \(error.localizedDescription)"
        }
    }
}
