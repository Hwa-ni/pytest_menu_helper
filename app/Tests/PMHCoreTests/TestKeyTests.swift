import Foundation
import Testing
@testable import PMHCore

@Suite struct TestKeyTests {
    @Test func keyIsNodeidAndOccurrence() {
        #expect(TestKey.make(nodeid: "t.py::a[x]", occurrence: 2) == "t.py::a[x]#2")
    }

    @Test func notRunContinuesAfterHighestReportedOccurrence() {
        let tests = [TestResult(nodeid: "t.py::a", occurrence: 2, status: "passed"),
                     TestResult(nodeid: "t.py::a", occurrence: 1, status: "failed")]
        let cases = TestKey.cases(tests: tests, notRun: ["t.py::b", "t.py::a", "t.py::a"])
        #expect(cases.map(\.key) == ["t.py::a#2", "t.py::a#1", "t.py::b#1", "t.py::a#3", "t.py::a#4"])
        #expect(cases.map { $0.test == nil } == [false, false, true, true, true])
    }

    @Test func casesKeepDuplicateKeys() {
        let tests = [RecordedTest(nodeid: "t.py::a", status: "passed"), RecordedTest(nodeid: "t.py::a", status: "failed")]
        #expect(TestKey.cases(tests: tests, notRun: []).map(\.key) == ["t.py::a#1", "t.py::a#1"])
    }

    @Test func cellsListEachKeyOnceAndReportedWinsOverNotRun() {
        let tests = [RecordedTest(nodeid: "t.py::a", status: "passed"), RecordedTest(nodeid: "t.py::a", status: "failed"),
                     RecordedTest(nodeid: "t.py::b", occurrence: 1, status: "skipped")]
        // b는 tests에 1번이 있어 not_run의 b는 2번이 된다. 같은 키 덮어쓰기는 tests끼리만 일어난다.
        let out = TestKey.cells(tests: tests, notRun: ["t.py::b", "t.py::c"])
        #expect(out.order.map(\.key) == ["t.py::a#1", "t.py::b#1", "t.py::b#2", "t.py::c#1"])
        #expect(out.cells == ["t.py::a#1": .failed, "t.py::b#1": .skipped, "t.py::b#2": .notRun, "t.py::c#1": .notRun])
    }
}
