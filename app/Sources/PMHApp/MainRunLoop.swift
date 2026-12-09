import Foundation

enum MainRunLoop {
    /// DispatchQueue.main 대신 메인 런루프의 common 모드를 쓴다. 팝오버 안 "⋯" 메뉴나 Picker가 열려 있으면 런루프가
    /// 이벤트 추적 모드로 돌아 기본 모드 작업은 메뉴를 닫을 때까지 미뤄진다. common 모드는 추적·모달 모드도 포함한다.
    /// PerformBlock은 런루프를 깨우지 않는다. 깨우지 않으면 다음 이벤트(마우스 이동 등)까지 기다린다.
    static func perform(_ block: @escaping () -> Void) {
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(main)
    }
}
