// SystemEditor.swift
// 10단계: 에디터 열기에 필요한 시스템 기능(파일 확인, 앱 설치 조회, NSWorkspace 열기)을 PMHCore의
// EditorOpenEnvironment로 묶는다. 어떤 순서로 확인하고 어떤 문구를 보일지는 PMHCore(EditorOpener)가 정한다.

import AppKit
import PMHCore

enum SystemEditor {
    /// - Parameter onAsyncFailure: 열기를 요청한 뒤 시스템이 실패를 알려 올 때 메인 스레드에서 부른다.
    ///   요청 자체는 성공으로 돌려주므로(NSWorkspace의 열기는 비동기), 늦게 오는 실패는 이 콜백으로 화면에 알린다.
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
                // 앱을 지정해 연다. 기본 처리 앱에 맡기면 같은 주소 방식을 쓰는 다른 앱이 열릴 수 있다.
                NSWorkspace.shared.open([url], withApplicationAt: appURL,
                                        configuration: NSWorkspace.OpenConfiguration()) { _, error in
                    if error != nil { DispatchQueue.main.async { onAsyncFailure(adapter) } }
                }
                return true
            })
    }
}
