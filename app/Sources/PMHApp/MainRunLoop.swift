import Foundation

enum MainRunLoop {
    /// 메인 런루프의 common 모드(추적·모달 모드 포함)로 블록을 보낸다. 팝오버의 "⋯" 메뉴나 Picker가 열려 있으면 런루프가
    /// 이벤트 추적 모드로 돌아, 기본 모드에만 걸린 작업(Timer, performSelector 등)은 메뉴가 닫힐 때까지 미뤄진다.
    /// DispatchQueue.main도 common 모드에서 처리되지만(docs/APP.md 갱신 절), 임의 스레드의 콜백이 모드에 기대지 않게 모드를 코드에 적어 둔다.
    /// PerformBlock은 런루프를 깨우지 않아 다음 이벤트(마우스 이동 등)까지 기다리므로 WakeUp을 부른다.
    static func perform(_ block: @escaping () -> Void) {
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(main)
    }
}
