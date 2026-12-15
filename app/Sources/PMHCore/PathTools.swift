import Darwin
import Foundation

public enum PathTools {
    /// POSIX realpath. 풀 수 없으면 표준화한 경로를 돌려준다.
    /// resolvingSymlinksInPath는 "/private/tmp"를 "/tmp"로 바꾸는 등 Python os.path.realpath와 달라 플러그인 경로와 비교가 어긋난다.
    public static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return (path as NSString).standardizingPath }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// 폴더와 같은 경로도 안으로 본다.
    public static func isInside(_ dir: String, folder: String) -> Bool {
        dir == folder || relative(dir, under: folder) != nil
    }

    /// folder 아래면 folder 뒤의 나머지, 아니면 nil. folder와 같은 경로는 nil이고 "folder/"는 빈 문자열이다.
    /// 끝에 "/"를 붙여 비교해 "/a/proj"가 "/a/project"에 맞지 않게 한다. 빈 folder는 "/"로 본다.
    public static func relative(_ path: String, under folder: String) -> String? {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil
    }
}
