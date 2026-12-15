// 집계 호출. 앱 실행(RunController)과 터미널 실행(ExternalRunWatcher)이 함께 쓴다.

import Foundation

public enum Aggregation {
    public static let timeout: TimeInterval = 30

    /// 실패는 판정이 아니라 오류로 돌려준다. 결과의 run_id가 runID와 다르면 섞인 것으로 본다.
    public static func run(runner: ProcessRunning, pythonPath: String, eventsFile: URL, runID: String) -> RunOutcome {
        let out = runner.run(executable: pythonPath,
                             arguments: ["-I", "-m", "pytest_menu_helper.aggregate", eventsFile.path],
                             workingDirectory: "/", timeout: timeout)
        if out.timedOut { return .aggregationFailed(message: "집계가 \(Int(timeout))초 안에 끝나지 않았습니다.") }
        if out.exitCode != 0 {
            return .aggregationFailed(message: "집계 호출에 실패했습니다(종료 코드 \(out.exitCode)). 플러그인이 오래됐을 수 있습니다. \(Interpreter.lastLine(out.stderr))")
        }
        guard let summary = try? JSONDecoder().decode(RunSummary.self, from: out.stdout) else {
            return .aggregationFailed(message: "집계 결과를 해석하지 못했습니다.")
        }
        if let id = summary.runID, id != runID { return .eventsMixed(foreign: 1) }
        return .finished(summary)
    }
}
