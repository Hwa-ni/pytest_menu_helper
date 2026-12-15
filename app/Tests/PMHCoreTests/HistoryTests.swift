// 11단계 실행 이력: 저장, 기록, 비교 기준, 새 실패·회복 전환, 화면 값. 화면(SwiftUI)은 자동으로 확인하지 못해
// 화면이 그대로 그리는 HistorySectionModel 값을 고정한다.

import Foundation
import Testing
@testable import PMHCore

// MARK: 도움 함수

private let pid = UUID()
private let utc = TimeZone(identifier: "UTC")!

private func info(python: String = "3.13.1", pytest: String = "9.2.0", prefix: String = "/v/pmh-3.13",
                  id: String = "env-1") -> RunEnvironmentInfo {
    RunEnvironmentInfo(id: id, prefix: prefix, pythonVersion: python, pytestVersion: pytest, pluginVersion: "0.3.0")
}

private func tests(_ pairs: [(String, String)]) -> [RecordedTest] {
    pairs.map { RecordedTest(nodeid: $0.0, status: $0.1) }
}

/// 기본값은 같은 환경에서 인수 없이 정상 완료한 앱 실행이다.
private func rec(_ runID: String, at seconds: TimeInterval, _ pairs: [(String, String)] = [], notRun: [String] = [],
                 state: String? = "completed", verdict: String? = "failed", kind: RecordKind = .finished,
                 args: [String]? = [], env: RunEnvironmentInfo? = info(), envID: String = "a",
                 project: UUID = pid, status: String = "실패 1", source: RunSource = .app) -> RunRecord {
    RunRecord(runID: runID, projectID: project, envID: envID, finishedAt: t(seconds), source: source, kind: kind,
              statusText: status, state: state, verdict: verdict, exitCode: nil, counts: [:], args: args, env: env,
              tests: tests(pairs), notRun: notRun)
}

private func section(_ runs: [RunRecord], envID: String = "a", project: UUID = pid) -> HistorySectionModel {
    // 시각이 모두 1970-01-01(UTC)이라 now도 같은 날로 둔다. 날짜가 붙으면 문구 비교가 흔들린다.
    HistoryPresentation.section(history: RunHistory(runs: runs), projectID: project, envID: envID,
                                now: t(80_000), timeZone: utc)
}

private func diff(_ a: [(String, String)], _ b: [(String, String)], notRunA: [String] = [], notRunB: [String] = []) -> HistoryDiff {
    HistoryComparison.diff(previous: rec("p", at: 1, a, notRun: notRunA), current: rec("c", at: 2, b, notRun: notRunB))
}

private func summary(tests: [TestResult] = [], notRun: [String] = [], state: String = "completed", verdict: String? = "passed",
                     counts: [String: Int] = ["passed": 1], args: [String]? = [], env: RunEnvironmentInfo? = info()) -> RunSummary {
    RunSummary(state: state, verdict: verdict, exitCode: 0, counts: counts, runID: nil, projectRoot: nil, tests: tests,
               notRun: notRun, collectionErrors: [], args: args, env: env)
}

private func tempFile() -> URL { tempDir().appendingPathComponent("history.json") }

// MARK: 저장

@Suite struct HistoryStoreTests {
    @Test func missingFileGivesEmptyWritableHistory() {
        let out = HistoryStore(fileURL: tempFile()).load()
        #expect(out.history.runs.isEmpty)
        #expect(out.warning == nil)
        #expect(out.writable)
    }

    @Test func saveThenLoadRoundTrips() throws {
        let store = HistoryStore(fileURL: tempDir().appendingPathComponent("sub/history.json"))
        let unknownArgs = rec("r1", at: 1_700_000_000, [("t.py::a", "passed")], args: nil, env: nil)
        let noArgs = rec("r2", at: 1_700_000_100, [("t.py::a", "failed")], notRun: ["t.py::b"], args: [])
        let withArgs = rec("r3", at: 1_700_000_200, args: ["-k", "x"], source: .terminal)
        let history = RunHistory(runs: [unknownArgs, noArgs, withArgs])
        try store.save(history)
        let out = HistoryStore(fileURL: store.fileURL).load()
        #expect(out.warning == nil)
        #expect(out.history == history)
        // nil과 []는 섞이면 안 된다.
        #expect(out.history.runs[0].args == nil)
        #expect(out.history.runs[1].args == [])
        #expect(out.history.runs[1].notRun == ["t.py::b"])
        #expect(out.history.runs[2].source == .terminal)
        let text = try String(contentsOf: store.fileURL)
        for key in ["\"run_id\"", "\"project_id\"", "\"env_id\"", "\"finished_at\"", "\"status_text\"", "\"not_run\""] {
            #expect(text.contains(key))
        }
    }

    @Test func brokenFileMovedAsideAndStartsEmpty() throws {
        let file = tempFile()
        try "{ not json".write(to: file, atomically: true, encoding: .utf8)
        let store = HistoryStore(fileURL: file)
        let out = store.load()
        #expect(out.history.runs.isEmpty)
        #expect(out.warning?.contains("history.json.broken") == true)
        #expect(out.writable)
        #expect(try String(contentsOf: file.appendingPathExtension("broken")) == "{ not json")
        // 다음 저장 뒤에는 정상으로 읽힌다.
        try store.save(RunHistory())
        #expect(store.load().warning == nil)
    }

    @Test func newerVersionIsNotWritable() throws {
        let file = tempFile()
        // 더 새로운 형식은 모양이 달라도 깨짐으로 옮기지 않고 그대로 둔다.
        try "{\"version\":99,\"runs\":\"other shape\"}".write(to: file, atomically: true, encoding: .utf8)
        let out = HistoryStore(fileURL: file).load()
        #expect(out.history.runs.isEmpty)
        #expect(out.warning?.contains("99") == true)
        #expect(!out.writable)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(!FileManager.default.fileExists(atPath: file.appendingPathExtension("broken").path))
    }

    @Test func unreadableFileIsNotWritable() throws {
        let file = tempFile()
        try "{}".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        let out = HistoryStore(fileURL: file).load()
        #expect(out.history.runs.isEmpty)
        #expect(out.warning != nil)
        #expect(!out.writable)
    }

    /// RecordSource를 RunSource로 합친 뒤에도 이미 저장된 파일을 그대로 읽고 같은 원시 값으로 쓴다.
    @Test func existingFileFormatSourceValuesRoundTrip() throws {
        let file = tempFile()
        let json = """
        {"runs":[{"args":[],"counts":{"passed":1},"env_id":"a","finished_at":"2026-01-02T03:04:05Z","kind":"finished",\
        "not_run":[],"project_id":"11111111-2222-3333-4444-555555555555","run_id":"r1","source":"terminal",\
        "state":"completed","status_text":"통과","tests":[{"nodeid":"t.py::a","occurrence":1,"status":"passed"}],\
        "verdict":"passed"},{"counts":{},"env_id":"a","finished_at":"2026-01-02T03:05:05Z","kind":"incomplete",\
        "not_run":[],"project_id":"11111111-2222-3333-4444-555555555555","run_id":"r2","source":"app",\
        "status_text":"미완료","tests":[]}],"version":1}
        """
        try json.write(to: file, atomically: true, encoding: .utf8)
        let store = HistoryStore(fileURL: file)
        let out = store.load()
        #expect(out.warning == nil)
        #expect(out.history.runs.map(\.source) == [.terminal, .app])
        #expect(out.history.runs.map(\.source.label) == ["터미널", "앱"])
        try store.save(out.history)
        let text = try String(contentsOf: file)
        #expect(text.contains("\"source\":\"terminal\""))
        #expect(text.contains("\"source\":\"app\""))
    }

    @Test func brokenFileThatCannotBeMovedIsNotWritable() throws {
        let dir = tempDir()
        let file = dir.appendingPathComponent("history.json")
        try "{ not json".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }
        let out = HistoryStore(fileURL: file).load()
        #expect(out.warning?.contains("원본을 옮기지 못했습니다") == true)
        #expect(!out.writable)
    }
}

// MARK: 기록

@Suite struct HistoryRecordingTests {
    private let envA = PMHEnvironment(id: "a", name: "pmh-3.13", pythonPath: "/v/pmh-3.13/bin/python")
    private let envB = PMHEnvironment(id: "b", name: "pmh-3.12", pythonPath: "/v/pmh-3.12/bin/python")
    private var registry: Registry { Registry(projects: [Project(id: pid, path: "/w/demo", environments: [envA, envB])]) }

    private func snapshot(_ results: [String: (runID: String, outcome: RunOutcome, at: TimeInterval)]) -> RunSnapshot {
        var s = RunSnapshot()
        for (env, r) in results {
            s.results[env] = r.outcome; s.runIDs[env] = r.runID; s.finishedAt[env] = t(r.at)
        }
        return s
    }

    private func passed(_ nodeid: String = "t.py::a") -> RunOutcome {
        .finished(summary(tests: [TestResult(nodeid: nodeid, status: "passed")]))
    }

    @Test func recordsAppAndTerminalResultsOnce() {
        // 터미널 쪽이 먼저 끝났다. 환경 id 순서와 끝난 순서를 다르게 둬야 finishedAt 정렬을 확인할 수 있다.
        var app = snapshot(["a": ("run-app", passed(), 300)])
        app.sources["a"] = .app
        let external = ExternalSnapshot(results: ["b": ExternalResult(runID: "run-term", envID: "b", outcome: passed(),
                                                                        elapsed: nil, finishedAt: t(200))])
        let merged = app.merged(external: external)
        let first = RunHistory().recording(registry: registry, snapshot: merged)
        #expect(first.added.count == 2)
        #expect(first.added.map(\.runID) == ["run-term", "run-app"])
        #expect(first.added.map(\.source) == [.terminal, .app])
        #expect(first.added.map(\.envID) == ["b", "a"])
        #expect(first.added.allSatisfy { $0.projectID == pid && $0.kind == .finished })
        #expect(first.history.runs.count == 2)
        // 같은 스냅샷을 다시 넣어도(진행 갱신마다 불린다) 더 쌓이지 않는다.
        let second = first.history.recording(registry: registry, snapshot: merged)
        #expect(second.added.isEmpty)
        #expect(second.history == first.history)
    }

    @Test func skipsUnregisteredEnvAndMissingRunID() {
        var s = snapshot(["ghost": ("run-ghost", passed(), 100), "a": ("run-a", passed(), 100)])
        // b는 결과만 있고 실행 ID가 없다.
        s.results["b"] = passed()
        let out = RunHistory().recording(registry: registry, snapshot: s)
        #expect(out.added.map(\.runID) == ["run-a"])
    }

    @Test func recordsNonFinishedOutcomesAsNotComparable() {
        let stopped = RunOutcome.incomplete(termination: .signal(15), stopped: true, done: 1, total: 3)
        let failedLaunch = RunOutcome.launchFailed(message: "x")
        let s = snapshot(["a": ("r1", stopped, 100), "b": ("r2", failedLaunch, 101)])
        let added = RunHistory().recording(registry: registry, snapshot: s).added
        #expect(added.map(\.kind) == [.incomplete, .launchFailed])
        #expect(added.map(\.statusText) == ["미완료 · 중지함", "실행 오류"])
        #expect(added.allSatisfy { !HistoryComparison.isComparable($0) && $0.tests.isEmpty && $0.counts.isEmpty })
    }

    @Test func keepsNewestTwentyPerEnvironment() {
        // 다른 프로젝트에 같은 환경 id가 있어도 정리 대상이 아니다.
        let otherProject = UUID()
        let foreign = RunHistory.record(runID: "other-0", projectID: otherProject, envID: "a", outcome: passed(),
                                        finishedAt: t(0), source: .app)
        var history = RunHistory(runs: [foreign])
        history = history.recording(registry: registry, snapshot: snapshot(["b": ("b-0", passed(), 1)])).history
        for i in 0..<21 {
            history = history.recording(registry: registry,
                                        snapshot: snapshot(["a": ("a-\(i)", passed(), TimeInterval(10 + i))])).history
        }
        let own = history.records(projectID: pid, envID: "a")
        #expect(own.count == RunHistory.keepPerEnvironment)
        #expect(own.first?.runID == "a-1")
        #expect(own.last?.runID == "a-20")
        // 다른 환경 기록은 그대로다.
        #expect(history.records(projectID: pid, envID: "b").map(\.runID) == ["b-0"])
        #expect(history.records(projectID: otherProject, envID: "a").map(\.runID) == ["other-0"])
    }

    @Test func summaryEnvDecodesAndToleratesBadShape() throws {
        func decode(_ env: String) throws -> RunSummary {
            let json = "{\"state\":\"completed\",\"verdict\":\"passed\",\"counts\":{\"passed\":1}\(env)}"
            return try JSONDecoder().decode(RunSummary.self, from: Data(json.utf8))
        }
        let ok = try decode(",\"env\":{\"id\":\"x\",\"prefix\":\"/v\",\"python_version\":\"3.13.1\",\"pytest_version\":\"9.2.0\",\"plugin_version\":\"0.3.0\"}")
        #expect(ok.env == RunEnvironmentInfo(id: "x", prefix: "/v", pythonVersion: "3.13.1", pytestVersion: "9.2.0", pluginVersion: "0.3.0"))
        #expect(try decode("").env == nil)
        #expect(try decode(",\"env\":null").env == nil)
        let bad = try decode(",\"env\":3")
        #expect(bad.env == nil && bad.verdict == "passed" && bad.counts["passed"] == 1)
        // 필드 하나가 틀려도 나머지는 산다.
        let partial = try decode(",\"env\":{\"prefix\":\"/v\",\"python_version\":3}")
        #expect(partial.env?.prefix == "/v" && partial.env?.pythonVersion == nil)
    }

    @Test func recordCopiesSummaryFields() {
        let s = RunSummary(state: "completed", verdict: "failed", exitCode: 1, counts: ["failed": 1], tests: [
            TestResult(nodeid: "t.py::a", occurrence: 2, status: "failed", phases: [:], reason: nil)],
                           notRun: ["t.py::b"], args: ["-k", "a"], env: info())
        let r = RunHistory.record(runID: "r", projectID: pid, envID: "a", outcome: .finished(s), finishedAt: t(5), source: .terminal)
        #expect(r.kind == .finished && r.state == "completed" && r.verdict == "failed" && r.exitCode == 1)
        #expect(r.statusText == "실패 1")
        #expect(r.tests == [RecordedTest(nodeid: "t.py::a", occurrence: 2, status: "failed")])
        #expect(r.notRun == ["t.py::b"] && r.args == ["-k", "a"] && r.env == info())
    }
}

// MARK: 비교 기준

@Suite struct HistoryBaselineTests {
    @Test func firstRunHasNoBaseline() {
        #expect(HistoryComparison.baseline(for: rec("c", at: 2), earlier: []) == .firstRun)
        #expect(section([rec("c", at: 2)]).scopeText == HistoryPresentation.firstRunText)
    }

    @Test func skipsInterruptedAndIncompleteToFindLastCompleted() {
        let first = rec("1", at: 1)
        let interrupted = rec("2", at: 2, state: "interrupted", verdict: nil, status: "중단됨")
        let incomplete = rec("3", at: 3, state: nil, verdict: nil, kind: .incomplete, status: "미완료")
        let current = rec("4", at: 4)
        guard case .found(let previous, let skipped, let other) =
                HistoryComparison.baseline(for: current, earlier: [first, interrupted]) else { Issue.record("not found"); return }
        #expect(previous.runID == "1" && skipped == 1 && other == 0)
        guard case .found(_, let skipped2, _) =
                HistoryComparison.baseline(for: current, earlier: [first, interrupted, incomplete]) else { Issue.record("not found"); return }
        #expect(skipped2 == 2)
    }

    @Test func interruptedLatestRunIsNotCompared() {
        let failed = rec("1", at: 1, [("t.py::a", "failed")])
        let fixed = rec("2", at: 2, [("t.py::a", "passed")], verdict: "passed", status: "통과")
        // 중단된 실행은 a를 실행하지 못했다. 낡은 "회복"이 남으면 안 된다.
        let interrupted = rec("3", at: 3, [], notRun: ["t.py::a"], state: "interrupted", verdict: nil, status: "중단됨")
        let model = section([failed, fixed, interrupted])
        #expect(HistoryComparison.baseline(for: interrupted, earlier: [failed, fixed]) == .currentNotCompleted(statusText: "중단됨"))
        #expect(model.scopeText == HistoryPresentation.notCompletedText("중단됨"))
        #expect(model.recovered.isEmpty && model.newFailures.isEmpty && model.recoveredCount == 0)
        #expect(model.summaryText == nil)
    }

    @Test func partialRunBetweenFullRunsIsSkipped() {
        let full = rec("1", at: 1)
        let partial = rec("2", at: 2, args: ["-k", "x"])
        let current = rec("3", at: 3)
        guard case .found(let previous, let notCompleted, let other) =
                HistoryComparison.baseline(for: current, earlier: [full, partial]) else { Issue.record("not found"); return }
        #expect(previous.runID == "1" && notCompleted == 0 && other == 1)
    }

    @Test func partialRunWithoutSamePartialBaselineIsNotCompared() {
        let full = rec("1", at: 1)
        let partial = rec("2", at: 2, args: ["-k", "x"])
        #expect(HistoryComparison.baseline(for: partial, earlier: [full]) == .noSameArgs(args: ["-k", "x"]))
        #expect(section([full, partial]).scopeText?.contains("실행 조건이 같은 지난 실행이 없습니다(이번 조건: -k x)") == true)
    }

    @Test func unknownArgsAreNotCompared() {
        #expect(HistoryComparison.baseline(for: rec("2", at: 2, args: nil), earlier: [rec("1", at: 1)]) == .argsUnknown)
        // 지난 기록의 args가 nil이면 [](인수 없음)과 같다고 보지 않고 조건 다름으로 건너뛴다.
        #expect(HistoryComparison.baseline(for: rec("2", at: 2), earlier: [rec("1", at: 1, args: nil)]) == .noSameArgs(args: []))
    }

    @Test func pythonOrPytestVersionChangeBreaksBaseline() {
        let old = rec("1", at: 1, env: info(python: "3.12.9", pytest: "8.4.2"))
        let now = rec("2", at: 2, env: info(python: "3.13.1", pytest: "9.2.0"))
        guard case .environmentChanged(let text) = HistoryComparison.baseline(for: now, earlier: [old]) else {
            Issue.record("not changed"); return
        }
        #expect(text == "Python 3.12.9 → 3.13.1, pytest 8.4.2 → 9.2.0")
        let model = section([old, now])
        #expect(model.scopeTone == .attention)
        #expect(model.scopeText?.contains("3.12.9 → 3.13.1") == true && model.scopeText?.contains("8.4.2 → 9.2.0") == true)
        // 경로만 바뀌어도(같은 위치에 가상환경을 다시 만든 것이 아니라 다른 가상환경) 끊는다.
        let moved = rec("3", at: 3, env: info(prefix: "/v/other"))
        #expect(HistoryComparison.baseline(for: moved, earlier: [rec("1", at: 1)]) == .environmentChanged("가상환경 경로 바뀜"))
    }

    @Test func environmentUnknownStopsAndPluginVersionIsIgnored() {
        #expect(HistoryComparison.baseline(for: rec("2", at: 2), earlier: [rec("1", at: 1, env: nil)]) == .environmentUnknown)
        #expect(HistoryComparison.baseline(for: rec("2", at: 2, env: RunEnvironmentInfo(prefix: "/v")), earlier: [rec("1", at: 1)]) == .environmentUnknown)
        var newPlugin = info(); newPlugin.pluginVersion = "0.4.0"
        guard case .found = HistoryComparison.baseline(for: rec("2", at: 2, env: newPlugin), earlier: [rec("1", at: 1)]) else {
            Issue.record("plugin version must not break the baseline"); return
        }
    }

    @Test func environmentChangeStopsSearch() {
        let old312 = rec("1", at: 1, env: info(python: "3.12.9"))
        let partial313 = rec("2", at: 2, args: ["-k", "x"])
        let current = rec("3", at: 3)
        // 3.13의 인수 없는 기록이 없다고 3.12 기록으로 건너뛰지 않는다.
        guard case .environmentChanged(let text) = HistoryComparison.baseline(for: current, earlier: [old312, partial313]) else {
            Issue.record("must stop at the environment change"); return
        }
        #expect(text.contains("3.12.9") && text.contains("3.13.1"))
    }

    @Test func otherEnvironmentAndProjectRecordsAreNeverBaselines() {
        let failedA = rec("a1", at: 1, [("t.py::x", "failed")])
        let passedB = rec("b1", at: 2, [("t.py::x", "passed")], verdict: "passed", envID: "b")
        let passedOtherProject = rec("p1", at: 3, [("t.py::x", "passed")], verdict: "passed", project: UUID())
        let model = section([failedA, passedB, passedOtherProject], envID: "a")
        #expect(model.latestText?.contains("실패 1") == true)
        #expect(model.scopeText == HistoryPresentation.firstRunText)
        #expect(model.recovered.isEmpty)
        // B의 화면에도 A의 기록은 보이지 않는다.
        #expect(section([failedA, passedB, passedOtherProject], envID: "b").scopeText == HistoryPresentation.firstRunText)
    }

    @Test func appAndTerminalRunsOfSameEnvAreComparable() {
        // 집계기 env.id는 앱 실행이 UUID, 터미널 실행이 prefix 해시라 다르다. 비교 키는 등록 환경 id와 prefix·버전이다.
        let app = rec("1", at: 1, [("t.py::a", "passed")], env: info(id: "uuid-from-app"), source: .app)
        let terminal = rec("2", at: 2, [("t.py::a", "failed")], env: info(id: "hash-from-terminal"), source: .terminal)
        guard case .found(let previous, _, _) = HistoryComparison.baseline(for: terminal, earlier: [app]) else {
            Issue.record("not found"); return
        }
        #expect(previous.runID == "1")
        #expect(section([app, terminal]).newFailures == ["t.py::a"])
    }

    @Test func collectionErrorAndNoTestsRunsAreNotComparable() {
        let collection = rec("1", at: 1, state: "collection_error", verdict: nil, status: "수집 오류")
        let noTests = rec("2", at: 2, state: "no_tests", verdict: nil, status: "테스트 없음")
        #expect(!HistoryComparison.isComparable(collection) && !HistoryComparison.isComparable(noTests))
        #expect(HistoryComparison.baseline(for: rec("3", at: 3), earlier: [collection, noTests]) == .noCompletedPrevious(skipped: 2))
    }
}

// MARK: 전환

@Suite struct HistoryDiffTests {
    @Test func passToFailIsNewFailureAndFailToPassIsRecovery() {
        let d = diff([("t.py::always", "passed"), ("t.py::breaks", "passed"), ("t.py::fixed", "failed"),
                      ("t.py::linux", "skipped"), ("t.py::slow", "passed")],
                     [("t.py::always", "passed"), ("t.py::breaks", "failed"), ("t.py::fixed", "passed"),
                      ("t.py::linux", "skipped"), ("t.py::slow", "passed")])
        #expect(d.entries(.newFailure).map(\.title) == ["t.py::breaks"])
        #expect(d.entries(.recovered).map(\.title) == ["t.py::fixed"])
        #expect(d.count(.stillPassing) == 2 && d.count(.stillFailing) == 0 && d.count(.excluded) == 1)
        #expect(d.comparedCount == 4)
    }

    @Test func errorIsFailureSide() {
        let d = diff([("t.py::a", "passed"), ("t.py::b", "error"), ("t.py::c", "failed")],
                     [("t.py::a", "error"), ("t.py::b", "passed"), ("t.py::c", "error")])
        #expect(d.entries(.newFailure).map(\.title) == ["t.py::a"])
        #expect(d.entries(.recovered).map(\.title) == ["t.py::b"])
        #expect(d.entries(.stillFailing).map(\.title) == ["t.py::c"])
        let model = section([rec("1", at: 1, [("t.py::a", "passed"), ("t.py::b", "error")]),
                             rec("2", at: 2, [("t.py::a", "error"), ("t.py::b", "passed")])])
        #expect(model.newFailures == ["t.py::a · 오류"])
        #expect(model.recovered == ["t.py::b · 오류"])
    }

    @Test func missingTestIsDisappearedNotRecovery() {
        let d = diff([("t.py::a", "failed"), ("t.py::b", "passed")], [("t.py::b", "passed")])
        #expect(d.entries(.disappeared).map(\.title) == ["t.py::a"])
        #expect(d.count(.recovered) == 0)
        #expect(d.comparedCount == 1)
    }

    @Test func renamedTestIsDisappearedPlusNewTest() {
        let d = diff([("t.py::old", "failed")], [("t.py::new", "passed")])
        #expect(d.entries(.disappeared).map(\.title) == ["t.py::old"])
        #expect(d.entries(.newTest).map(\.title) == ["t.py::new"])
        #expect(d.count(.recovered) == 0 && d.count(.newFailure) == 0)
    }

    @Test func notRunIsExcludedNotRecovery() {
        // -x로 멈춘 실행: a는 이번에 실패하고 b, c는 시작하지 못했다.
        let d = diff([("t.py::a", "passed"), ("t.py::b", "failed"), ("t.py::c", "passed")],
                     [("t.py::a", "failed")], notRunB: ["t.py::b", "t.py::c"])
        #expect(d.entries(.newFailure).map(\.title) == ["t.py::a"])
        #expect(d.entries(.excluded).map(\.title) == ["t.py::b", "t.py::c"])
        #expect(d.count(.recovered) == 0)
        // 지난 실행의 미실행이 이번에 통과해도 회복이 아니다.
        let e = diff([], [("t.py::a", "passed")], notRunA: ["t.py::a"])
        #expect(e.entries(.excluded).map(\.title) == ["t.py::a"])
    }

    @Test func skipXfailXpassTransitionsAreExcluded() {
        let d = diff([("t.py::a", "failed"), ("t.py::b", "skipped"), ("t.py::c", "xfailed"), ("t.py::d", "passed")],
                     [("t.py::a", "skipped"), ("t.py::b", "passed"), ("t.py::c", "passed"), ("t.py::d", "xpassed")])
        #expect(d.entries(.excluded).count == 4)
        #expect(d.count(.recovered) == 0 && d.count(.newFailure) == 0)
        let model = section([rec("1", at: 1, [("t.py::a", "failed")]), rec("2", at: 2, [("t.py::a", "skipped")])])
        #expect(model.notes.contains { $0.contains("t.py::a(실패 → skip)") })
    }

    @Test func occurrencesAreMatchedSeparately() {
        let prev = rec("p", at: 1, [])
        var a = prev, b = prev
        a.tests = [RecordedTest(nodeid: "t.py::a", occurrence: 1, status: "passed"), RecordedTest(nodeid: "t.py::a", occurrence: 2, status: "passed")]
        b.tests = [RecordedTest(nodeid: "t.py::a", occurrence: 1, status: "passed"), RecordedTest(nodeid: "t.py::a", occurrence: 2, status: "failed")]
        let d = HistoryComparison.diff(previous: a, current: b)
        #expect(d.entries(.newFailure).map(\.title) == ["t.py::a (2번째)"])
        #expect(d.count(.stillPassing) == 1)
    }

    @Test func newFailingTestIsNewTestNotNewFailure() {
        let prev = rec("1", at: 1, [("t.py::a", "passed")])
        let cur = rec("2", at: 2, [("t.py::a", "passed"), ("t.py::new", "failed")])
        let model = section([prev, cur])
        #expect(model.newFailures.isEmpty)
        #expect(model.summaryText == "계속 실패 0 · 계속 통과 1 · 새 테스트 1")
        #expect(model.notes.contains { $0.hasPrefix("새 테스트 중 실패 1건") && $0.contains("t.py::new") })
        #expect(model.notes.contains(HistoryPresentation.noChangeText))
    }
}

// MARK: 화면 값

@Suite struct HistoryPresentationTests {
    private let demoBefore: [(String, String)] = [
        ("test_history.py::test_always_passes", "passed"), ("test_history.py::test_breaks_in_state_2", "passed"),
        ("test_history.py::test_fixed_in_state_2", "failed"), ("test_history.py::test_linux_only", "skipped"),
        ("test_history.py::test_waits_four_seconds", "passed")]
    private let demoAfter: [(String, String)] = [
        ("test_history.py::test_always_passes", "passed"), ("test_history.py::test_breaks_in_state_2", "failed"),
        ("test_history.py::test_fixed_in_state_2", "passed"), ("test_history.py::test_linux_only", "skipped"),
        ("test_history.py::test_waits_four_seconds", "passed")]

    @Test func sectionShowsScopeListsAndSummary() {
        let model = section([rec("1", at: 3_600, demoBefore), rec("2", at: 7_200, demoAfter)])
        #expect(model.emptyText == nil)
        #expect(model.latestText == "마지막 기록: 02:00:00 끝남 · 앱 · 실패 1")
        #expect(model.scopeText == "비교 기준: 01:00:00 끝남 실행(앱) · 조건 인수 없음 · 비교한 테스트 4건")
        #expect(model.scopeTone == .idle)
        #expect(model.newFailures == ["test_history.py::test_breaks_in_state_2"] && model.newFailureCount == 1)
        #expect(model.recovered == ["test_history.py::test_fixed_in_state_2"] && model.recoveredCount == 1)
        #expect(model.summaryText == "계속 실패 0 · 계속 통과 2 · 비교 제외 1")
        #expect(model.notes == [HistoryPresentation.excludedNote])
        #expect(model.recent.map(\.text) == [
            "02:00:00 끝남 · 앱 · 실패 1 · 새 실패 1 · 회복 1",
            "01:00:00 끝남 · 앱 · 실패 1 · 첫 기록",
        ])
    }

    @Test func skippedRunsAndNoChangeAreExplained() {
        let full = rec("1", at: 3_600, demoAfter)
        let interrupted = rec("2", at: 4_000, state: "interrupted", verdict: nil, status: "중단됨")
        let partial = rec("3", at: 4_500, verdict: "passed", args: ["-k", "fixed"], status: "통과")
        let again = rec("4", at: 5_000, demoAfter)
        let model = section([full, interrupted, partial, again])
        #expect(model.notes.first == "건너뛴 지난 실행: 정상 완료 아님 1건 · 조건 다름 1건")
        #expect(model.notes.contains(HistoryPresentation.noChangeText))
        #expect(model.recent.map { $0.text }.last == "01:00:00 끝남 · 앱 · 실패 1 · 첫 기록")
    }

    @Test func disappearedAndLongListAreLimited() {
        let before = (0..<60).map { ("t.py::f\($0)", "passed") } + [("t.py::gone", "failed")]
        let after = (0..<60).map { ("t.py::f\($0)", "failed") }
        let model = section([rec("1", at: 1, before), rec("2", at: 2, after)])
        #expect(model.newFailures.count == ResultPresentation.attentionMaxShown)
        #expect(model.newFailureCount == 60)
        #expect(model.newFailuresMoreText == "10건 더 있음")
        #expect(model.notes.contains { $0.hasPrefix("사라진 테스트 1건은 이번 실행에 없어 회복으로 세지 않습니다") })
        #expect(model.summaryText == "계속 실패 0 · 계속 통과 0 · 사라진 테스트 1")
    }

    @Test func emptyStateText() {
        let model = section([])
        #expect(model.emptyText == HistoryPresentation.emptyText)
        #expect(model.latestText == nil && model.scopeText == nil && model.recent.isEmpty)
        #expect(HistoryPresentation.emptyText == "아직 기록한 실행이 없습니다. 실행이 끝나면 여기에 남고 앱을 다시 시작해도 유지됩니다.")
    }

    @Test func notSavingSessionDoesNotPromisePersistence() {
        let empty = HistoryPresentation.section(history: RunHistory(), projectID: pid, envID: "a", saving: false,
                                                now: t(80_000), timeZone: utc)
        #expect(empty.emptyText == HistoryPresentation.notSavingEmptyText)
        #expect(!empty.emptyText!.contains("유지됩니다"))
        let history = RunHistory(runs: [rec("1", at: 3_600, demoBefore)])
        let filled = HistoryPresentation.section(history: history, projectID: pid, envID: "a", saving: false,
                                                 now: t(80_000), timeZone: utc)
        #expect(filled.notes.last == HistoryPresentation.notSavingNote)
        // 저장 중이면 안내가 붙지 않는다.
        #expect(!section([rec("1", at: 3_600, demoBefore)]).notes.contains(HistoryPresentation.notSavingNote))
    }

    @Test func cacheRecomputesOnlyWhenInputsChange() {
        let cache = HistorySectionCache()
        var history = RunHistory(runs: [rec("1", at: 3_600, demoBefore)])
        func get(_ envID: String = "a", saving: Bool = true, now: TimeInterval = 80_000) -> HistorySectionModel {
            cache.section(history: history, projectID: pid, envID: envID, saving: saving, now: t(now), timeZone: utc)
        }
        let first = get()
        _ = get(); _ = get(now: 80_500)
        #expect(cache.computeCount == 1)
        // 다른 환경의 기록이 늘어도 이 환경 절은 그대로다.
        history.runs.append(rec("b1", at: 3_700, demoBefore, envID: "b"))
        _ = get()
        #expect(cache.computeCount == 1)
        history.runs.append(rec("2", at: 7_200, demoAfter))
        let second = get()
        #expect(cache.computeCount == 2)
        #expect(second != first && !second.newFailures.isEmpty)
        // 보존 정리로 가장 오래된 기록만 빠져도 다시 계산한다.
        history.runs.removeAll { $0.runID == "1" }
        _ = get()
        #expect(cache.computeCount == 3)
        _ = get(saving: false); _ = get("b")
        #expect(cache.computeCount == 5)
        // 날이 바뀌면 시각 문구에 날짜가 붙어야 해서 다시 계산한다.
        _ = get("b", now: 80_000 + 86_400)
        #expect(cache.computeCount == 6)
        #expect(get("b", now: 80_000 + 86_400) == HistoryPresentation.section(
            history: history, projectID: pid, envID: "b", now: t(80_000 + 86_400), timeZone: utc))
    }

    @Test func survivesRestart() throws {
        let history = RunHistory(runs: [rec("1", at: 3_600, demoBefore), rec("2", at: 7_200, demoAfter)])
        let before = HistoryPresentation.section(history: history, projectID: pid, envID: "a", now: t(80_000), timeZone: utc)
        let file = tempFile()
        try HistoryStore(fileURL: file).save(history)
        // 새 저장소 객체로 읽는 것이 앱 재시작을 흉내 낸다.
        let loaded = HistoryStore(fileURL: file).load()
        #expect(loaded.warning == nil)
        let after = HistoryPresentation.section(history: loaded.history, projectID: pid, envID: "a", now: t(80_000), timeZone: utc)
        #expect(after == before)
        #expect(!after.newFailures.isEmpty)
    }

    @Test func buildShowsHistoryOfSelectedEnvironmentOnly() {
        let envA = PMHEnvironment(id: "a", name: "A", pythonPath: "/v/a/bin/python")
        let envB = PMHEnvironment(id: "b", name: "B", pythonPath: "/v/b/bin/python")
        let registry = Registry(projects: [Project(id: pid, path: "/w/demo", environments: [envA, envB])])
        let history = RunHistory(runs: [rec("b1", at: 1, [("t.py::x", "passed")], envID: "b", status: "통과"),
                                        rec("b2", at: 2, [("t.py::x", "failed")], envID: "b")])
        func build(_ env: String?, _ h: RunHistory?) -> PopoverState {
            if let h = h {
                return ResultPresentation.build(registry: registry, checks: [:], snapshot: RunSnapshot(),
                                                preferredProjectID: pid, preferredEnvID: env, history: h)
            }
            // 기본 인자(history 생략)도 그대로 컴파일되고 동작한다.
            return ResultPresentation.build(registry: registry, checks: [:], snapshot: RunSnapshot(),
                                            preferredProjectID: pid, preferredEnvID: env)
        }
        #expect(build("a", history).history?.emptyText == HistoryPresentation.emptyText)
        #expect(build("b", history).history?.newFailures == ["t.py::x"])
        #expect(build("a", nil).history?.emptyText == HistoryPresentation.emptyText)
    }

    @Test func recentListShowsFiveNewestWithChangeText() {
        var runs: [RunRecord] = []
        for i in 0..<7 { runs.append(rec("r\(i)", at: TimeInterval(3_600 + i * 60), [("t.py::a", "passed")], verdict: "passed", status: "통과")) }
        runs.append(rec("r7", at: 4_800, state: "interrupted", verdict: nil, status: "중단됨"))
        let model = section(runs)
        #expect(model.recent.count == 5)
        #expect(model.recent.first?.id == "r7" && model.recent.first?.text.hasSuffix("비교 안 함") == true)
        #expect(model.recent[1].text.hasSuffix("변화 없음"))
        #expect(model.recent.last?.id == "r3")
    }
}
