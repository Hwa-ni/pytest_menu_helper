// 에디터 열기에 필요한 시스템 기능을 EditorOpenEnvironment로 묶는다. 확인 순서와 문구는 PMHCore(EditorOpener)가 정한다.

import AppKit
import PMHCore

enum SystemEditor {
    /// NSWorkspace의 열기는 비동기라 요청은 성공으로 돌려준다. 늦게 오는 실패는 이 콜백(메인 스레드)으로 알린다.
    static func environment(onAsyncFailure: @escaping (EditorAdapter) -> Void) -> EditorOpenEnvironment {
        EditorOpenEnvironment(
            fileState: { path in
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue
                else { return .missing }
                let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                return .file(modified: modified)
            },
            isInstalled: { adapter in
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: adapter.bundleIdentifier) != nil
            },
            launch: { url, adapter in
                guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: adapter.bundleIdentifier)
                else { return false }
                // 기본 처리 앱에 맡기면 같은 주소 방식을 쓰는 다른 앱이 열릴 수 있다.
                NSWorkspace.shared.open([url], withApplicationAt: appURL,
                                        configuration: NSWorkspace.OpenConfiguration()) { _, error in
                    if error != nil { DispatchQueue.main.async { onAsyncFailure(adapter) } }
                }
                return true
            })
    }
}
