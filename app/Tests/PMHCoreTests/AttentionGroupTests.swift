// AttentionGroupTests.swift
// 2026-12-02: 상세 아래 "확인이 필요한 테스트 N" 절의 값(ResultPresentation.attentionGroups, EnvDetailModel.attentionTitle)과
// 집계기 tests[]의 reason 디코드를 검사한다. 화면(SwiftUI)은 이 값을 그대로 그리기만 하므로 여기서 묶음·순서·문구를 고정한다.

import Foundation
import Testing
@testable import PMHCore

/// 테스트용 집계 결과를 만든다.
/// - Parameters: verdict(판정), tests(테스트 결과 목록). counts는 tests의 status로 센다(화면 값은 counts를 보지 않지만 실제 모양에 맞춘다).
private func summary(verdict: String = "passed", _ tests: [TestResult]) -> RunSummary {
    var counts: [String: Int] = [:]
    for t in tests { counts[t.status, default: 0] += 1 }
    return RunSummary(state: "completed", verdict: verdict, exitCode: 0, counts: counts, tests: tests)
}

/// 끝난 실행의 상세를 만든다(팝오버와 같은 함수).
private func finishedDetail(_ s: RunSummary) -> EnvDetailModel {
    ResultPresentation.detail(envID: "e", active: nil, outcome: .finished(s), elapsed: 1, blockedReason: nil)
}

@Suite struct AttentionGroupTests {
    /// 같은 이유의 skip 여러 건은 한 그룹, 이유가 다르면 다른 그룹이다.
    @Test func groupsSkipsBySameReason() {
        let s = summary(verdict: "attention", [
            TestResult(nodeid: "a.py::t1", status: "skipped", reason: "no db"),
            TestResult(nodeid: "a.py::t2", status: "skipped", reason: "no db"),
            TestResult(nodeid: "a.py::t3", status: "skipped", reason: "windows only"),
            TestResult(nodeid: "a.py::ok", status: "passed"),
        ])
        let groups = ResultPresentation.attentionGroups(s)
        #expect(groups.count == 2)
        #expect(groups[0].summary == "skip 2 · no db")
        #expect(groups[0].titles == ["a.py::t1", "a.py::t2"])
        #expect(groups[0].tone == .attention)
        #expect(groups[1].summary == "skip 1 · windows only")
        #expect(groups[1].titles == ["a.py::t3"])
        // 그룹 id는 서로 달라야 화면이 펼침 상태를 따로 기억한다.
        #expect(groups[0].id != groups[1].id)
    }

    /// 이유가 nil이거나 공백뿐이면 "이유 기록 없음" 한 그룹으로 모인다.
    @Test func missingReasonIsLabelled() {
        let s = summary([
            TestResult(nodeid: "a.py::t1", status: "skipped"),
            TestResult(nodeid: "a.py::t2", status: "skipped", reason: "  "),
        ])
        let groups = ResultPresentation.attentionGroups(s)
        #expect(groups.count == 1)
        #expect(groups[0].reason == nil)
        #expect(groups[0].reasonText == "이유 기록 없음")
        #expect(groups[0].summary == "skip 2 · 이유 기록 없음")
    }

    /// 순서: xpass, xfail, skip. 같은 상태 안에서는 건수 많은 순, 같으면 이유 문자열 순.
    @Test func ordersByStatusThenCountThenReason() {
        let s = summary([
            TestResult(nodeid: "s1", status: "skipped", reason: "b"),
            TestResult(nodeid: "s2", status: "skipped", reason: "a"),
            TestResult(nodeid: "s3", status: "skipped", reason: "c"),
            TestResult(nodeid: "s4", status: "skipped", reason: "c"),
            TestResult(nodeid: "f1", status: "xfailed", reason: "bug 1"),
            TestResult(nodeid: "p1", status: "xpassed", reason: "flaky"),
        ])
        let lines = ResultPresentation.attentionGroups(s).map(\.summary)
        #expect(lines == ["xpass 1 · flaky", "xfail 1 · bug 1", "skip 2 · c", "skip 1 · a", "skip 1 · b"])
    }

    /// 그룹당 50개까지만 그리고, 넘으면 "N건 더 있음"이다. 50개 정확히면 더 있음 줄이 없다.
    @Test func capsShownTitlesAtFifty() {
        let many = (1...53).map { TestResult(nodeid: "t\($0)", status: "skipped", reason: "slow") }
        let group = ResultPresentation.attentionGroups(summary(many))[0]
        #expect(group.count == 53)
        #expect(group.shownTitles.count == 50)
        #expect(group.shownTitles.first == "t1" && group.shownTitles.last == "t50")
        #expect(group.moreText == "3건 더 있음")

        let exact = (1...50).map { TestResult(nodeid: "t\($0)", status: "xfailed", reason: "x") }
        #expect(ResultPresentation.attentionGroups(summary(exact))[0].moreText == nil)
    }

    /// 반복 실행이면 실패 목록과 같은 "(2번째)" 표기를 붙인다.
    @Test func repeatedRunsGetOccurrenceSuffix() {
        let s = summary([
            TestResult(nodeid: "a.py::t", occurrence: 1, status: "skipped", reason: "r"),
            TestResult(nodeid: "a.py::t", occurrence: 2, status: "skipped", reason: "r"),
        ])
        #expect(ResultPresentation.attentionGroups(s)[0].titles == ["a.py::t", "a.py::t (2번째)"])
    }

    /// 해당 테스트가 없으면 그룹이 없고 절 제목도 nil이다(화면이 절을 숨긴다).
    @Test func noAttentionTestsMeansNoSection() {
        let d = finishedDetail(summary([TestResult(nodeid: "ok", status: "passed"),
                                        TestResult(nodeid: "bad", status: "failed")]))
        #expect(d.attentionGroups.isEmpty)
        #expect(d.attentionTitle == nil)
    }

    /// 실패가 있는 실행에서도 그룹이 만들어지고, 절 제목의 N은 skip+xfail+xpass 합이다.
    /// 실패(엄격한 xpass 포함, status "failed")는 그룹에 들어가지 않는다.
    @Test func groupsAppearAlongsideFailures() {
        let d = finishedDetail(summary(verdict: "failed", [
            TestResult(nodeid: "bad", status: "failed"),
            TestResult(nodeid: "strict", status: "failed", reason: "strict xpass"),
            TestResult(nodeid: "sk", status: "skipped", reason: "no net"),
            TestResult(nodeid: "xf", status: "xfailed", reason: "known"),
            TestResult(nodeid: "xp", status: "xpassed", reason: nil),
        ]))
        #expect(d.failures.map(\.id) == ["bad#1", "strict#1"])
        #expect(d.attentionGroups.map(\.summary) == ["xpass 1 · 이유 기록 없음", "xfail 1 · known", "skip 1 · no net"])
        #expect(d.attentionTitle == "확인이 필요한 테스트 3")
    }

    /// 실행 중이거나 결과가 없는 상세에는 그룹이 없다(테스트별 결과가 없다).
    @Test func notFilledWithoutFinishedSummary() {
        let d = ResultPresentation.detail(envID: "e", active: nil, outcome: nil, elapsed: nil, blockedReason: nil)
        #expect(d.attentionGroups.isEmpty && d.attentionTitle == nil)
    }
}

@Suite struct ReasonDecodingTests {
    /// 새 형식: reason 문자열과 null을 읽는다.
    @Test func decodesReasonAndNull() throws {
        let json = """
        {"state":"completed","verdict":"attention","counts":{"skipped":1,"passed":1},
         "tests":[{"nodeid":"a","status":"skipped","reason":"no db"},
                  {"nodeid":"b","status":"passed","reason":null}]}
        """
        let s = try JSONDecoder().decode(RunSummary.self, from: Data(json.utf8))
        #expect(s.tests.map(\.reason) == ["no db", nil])
    }

    /// 예전 형식: tests[]에 reason 키가 없어도 깨지지 않고 nil이며, 그룹은 "이유 기록 없음"이 된다.
    @Test func olderJSONWithoutReasonStillDecodes() throws {
        let json = """
        {"state":"completed","verdict":"attention","counts":{"skipped":1,"xfailed":1},
         "tests":[{"nodeid":"a","occurrence":1,"status":"skipped","phases":{}},
                  {"nodeid":"b","occurrence":1,"status":"xfailed","phases":{}}]}
        """
        let s = try JSONDecoder().decode(RunSummary.self, from: Data(json.utf8))
        #expect(s.tests.allSatisfy { $0.reason == nil })
        #expect(ResultPresentation.attentionGroups(s).map(\.summary) == ["xfail 1 · 이유 기록 없음", "skip 1 · 이유 기록 없음"])
    }

    /// reason이 문자열이 아니어도(형식이 틀린 값) 결과 전체를 버리지 않고 nil로 둔다.
    @Test func malformedReasonBecomesNil() throws {
        let json = """
        {"state":"completed","verdict":"attention","counts":{"skipped":1},
         "tests":[{"nodeid":"a","status":"skipped","reason":42}]}
        """
        let s = try JSONDecoder().decode(RunSummary.self, from: Data(json.utf8))
        #expect(s.tests.first?.reason == nil)
    }
}
