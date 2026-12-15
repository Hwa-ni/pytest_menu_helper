import Foundation
import Testing
@testable import PMHCore

/// 상태 라벨·색·순서는 ResultPresentation.countOrder 하나에서 나온다.
@Suite struct StatusTableTests {
    @Test func comparisonCellsUseCountTable() {
        let cells: [(ComparisonCell, String)] = [(.passed, "passed"), (.failed, "failed"), (.error, "error"),
                                                 (.skipped, "skipped"), (.xfailed, "xfailed"), (.xpassed, "xpassed"),
                                                 (.notRun, "not_run"), (.incomplete, "incomplete")]
        #expect(cells.map(\.1).sorted() == ResultPresentation.countOrder.map(\.key).sorted())
        for (cell, key) in cells {
            let meta = ResultPresentation.countMeta[key]
            #expect(cell.label == meta?.label && cell.tone == meta?.tone, "\(key)")
        }
        #expect(ComparisonCell.absent.label == "없음" && ComparisonCell.absent.tone == .idle)
        #expect(ComparisonCell.collectionError.label == "수집 오류" && ComparisonCell.collectionError.tone == .failed)
        #expect(ComparisonCell.other("weird").label == "weird" && ComparisonCell.other("weird").tone == .attention)
    }

    @Test func countsTextFollowsCountItemOrder() {
        let counts = ["passed": 1, "failed": 2, "error": 3, "skipped": 4, "xfailed": 5, "xpassed": 6,
                      "not_run": 7, "incomplete": 8]
        let s = RunSummary(state: "interrupted", verdict: nil, exitCode: 2, counts: counts)
        let fromItems = ResultPresentation.countItems(counts).map { "\($0.label) \($0.value)" }.joined(separator: " · ")
        #expect(s.countsText == fromItems)
        #expect(s.countsText == "통과 1 · 실패 2 · 오류 3 · skip 4 · xfail 5 · xpass 6 · 미실행 7 · 미완료 8")
    }

    @Test func failureListLabelsComeFromTable() {
        let tests = ["failed", "error", "incomplete", "passed", "skipped"].map { TestResult(nodeid: "t.py::\($0)", status: $0) }
        let s = RunSummary(state: "completed", verdict: "failed", exitCode: 1, counts: [:], tests: tests)
        #expect(ResultPresentation.failureEntries(s).map(\.statusLabel) == ["실패", "오류", "미완료"])
    }
}
