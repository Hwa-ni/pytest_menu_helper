// ProjectStore와 HistoryStore가 함께 쓰는 파일 처리. 버전 확인·날짜·인코딩 모양은 저장소마다 달라 각자 둔다.

import Foundation

enum JSONFile {
    /// 깨진 파일을 지우지 않고 `<이름>.broken`으로 옮긴다. 이전 .broken은 덮어쓴다.
    /// note는 경고 문장 끝에 붙일 안내다. moved가 false면 원본이 그 자리에 남아 있어 저장하면 덮어쓴다.
    static func quarantineBroken(_ fileURL: URL) -> (moved: Bool, note: String) {
        let fm = FileManager.default
        let backup = fileURL.appendingPathExtension("broken")
        try? fm.removeItem(at: backup)
        let moved = (try? fm.moveItem(at: fileURL, to: backup)) != nil
        return (moved, moved ? "원본은 \(backup.lastPathComponent)로 옮겨 두었습니다." : "원본을 옮기지 못했습니다.")
    }

    /// 폴더가 없으면 만든다. 원자적으로 써서 쓰다 끊겨도 반쯤 쓴 파일이 남지 않는다.
    static func write<T: Encodable>(_ value: T, to fileURL: URL, encoder: JSONEncoder) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: fileURL, options: .atomic)
    }
}
