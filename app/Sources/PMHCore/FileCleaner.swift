import Foundation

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
