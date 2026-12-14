import Foundation
import Testing
@testable import PMHCore

@Suite struct MapReplayTests {
    func demoPlan(_ summary: RunSummary = MapSample.summary(), source: RunSource? = nil) -> ReplayPlan? {
        let match = MapMatching.match(scan: MapSample.scan(), summary: summary)
        return MapReplay.plan(runID: "run-demo", envID: "env-13", envName: "pmh-3.13", outcome: .finished(summary),
                              source: source, match: match)
    }

    /// 건수만 다른 통과 실행.
    func manyPassed(_ n: Int) -> ReplayPlan {
        let tests = (0..<n).map { TestResult(nodeid: "test_x.py::test_\($0)", status: "passed") }
        let summary = RunSummary(state: "finished", verdict: "passed", exitCode: 0, counts: ["passed": n], tests: tests)
        let match = MapMatching.match(scan: ProjectScan(root: "/p", files: []), summary: summary)
        return MapReplay.plan(runID: "r", envID: "e", envName: "e", outcome: .finished(summary), source: nil, match: match)!
    }

    @Test func stepsFollowRunOrderWithVerdictPoses() throws {
        let plan = try #require(demoPlan())
        #expect(plan.steps.map(\.nodeid) == MapSample.summary().tests.map(\.nodeid))
        #expect(plan.steps.map(\.pose) == [.success, .success, .success, .success, .failure, .success, .success, .attention])
        #expect(plan.steps.filter { $0.pose == .success }.count == 6)
        #expect(plan.steps[0].nodeID == "test_inventory.py::test_stock_lookup")
        #expect(plan.steps[4].nodeID == "test_shop.py::test_apply_coupon")
        #expect(plan.steps.map(\.index) == Array(0..<8))
        #expect(MapReplay.pose(for: .error) == .failure)
        #expect(MapReplay.pose(for: .xpassed) == .attention)
        #expect(MapReplay.pose(for: .other("new")) == .attention)
    }

    @Test func frameTimelineBoundaries() throws {
        let plan = try #require(demoPlan())
        #expect(plan.moveDuration == 0.5 && plan.showDuration == 1.2)
        #expect(plan.frame(at: 0) == .moving(0))
        #expect(plan.frame(at: 0.49) == .moving(0))
        #expect(plan.frame(at: 0.5) == .showing(0))
        #expect(plan.frame(at: 1.69) == .showing(0))
        #expect(plan.frame(at: 1.7) == .moving(1))
        #expect(plan.frame(at: 2.2) == .showing(1))
        #expect(plan.frame(at: 7 * 1.7 + 0.6) == .showing(7))
        #expect(abs(plan.endingStart - 8 * 1.7) < 1e-9)
        #expect(plan.frame(at: plan.endingStart) == .ending)
        #expect(plan.frame(at: plan.endingStart + 2.4) == .ending)
        #expect(abs(plan.totalDuration - (8 * 1.7 + 2.5)) < 1e-9)
        #expect(plan.frame(at: plan.totalDuration) == .finished)
        #expect(plan.frame(at: plan.totalDuration + 100) == .finished)
    }

    @Test func longRunScalesToMaxTotalWithFloor() {
        let hundred = manyPassed(100)
        #expect(abs(hundred.endingStart - 60) < 1e-9)
        #expect(abs(hundred.stepDuration - 0.6) < 1e-9)
        #expect(abs(hundred.moveDuration - 0.18) < 1e-9)
        #expect(abs(hundred.totalDuration - 62.5) < 1e-9)
        #expect(hundred.frame(at: 59.99) == .showing(99))
        let many = manyPassed(300)
        #expect(abs(many.stepDuration - 0.4) < 1e-9)
        #expect(abs(many.endingStart - 120) < 1e-9)
        // 35건(59.5초)은 줄이지 않는다.
        #expect(abs(manyPassed(35).stepDuration - 1.7) < 1e-9)
        #expect(manyPassed(36).stepDuration < 1.7)
    }

    @Test func characterStateTextKeyAndHelp() throws {
        let plan = try #require(demoPlan())
        let showing = try #require(MapReplay.characterState(plan: plan, frame: .showing(2)))
        #expect(showing.label == "재생 3/8 · 통과")
        #expect(showing.pose == .success)
        #expect(showing.key == "replay:run-demo:3:show")
        #expect(showing.envID == "env-13")
        #expect(showing.help == "pmh-3.13 · test_shop.py::test_apply_coupon[HALF-50] · 통과 · 실행 순서 재생(호출 경로 아님)")
        let moving = try #require(MapReplay.characterState(plan: plan, frame: .moving(2)))
        #expect(moving.label == "재생 3/8")
        #expect(moving.pose == .running)
        #expect(moving.key == "replay:run-demo:3:move")
        #expect(moving.help.hasPrefix("pmh-3.13 · ") && moving.help.hasSuffix("(호출 경로 아님)"))
        #expect(MapReplay.characterState(plan: plan, frame: .finished) == nil)
        #expect(MapReplay.lineText(plan: plan, frame: .showing(4)) == "재생 중 5/8 · test_shop.py::test_apply_coupon[BROKEN-0] · 실패")
    }

    @Test func keyChangesEveryFrameKind() throws {
        let plan = try #require(demoPlan())
        // 1·2번은 둘 다 통과지만 key가 달라 점프가 다시 재생된다.
        let frames: [ReplayFrame] = [.moving(0), .showing(0), .moving(1), .showing(1), .ending]
        let keys = frames.compactMap { MapReplay.characterState(plan: plan, frame: $0)?.key }
        #expect(keys.count == 5)
        #expect(Set(keys).count == 5)
        #expect(keys.last == "replay:run-demo:end")
    }

    @Test func liveRunWinsAndStopsReplay() {
        let replay = CharacterState(pose: .success, label: "재생 1/8 · 통과", envID: "e", key: "replay:r:1:show", help: "h")
        let running = CharacterState(pose: .running, label: "실행 중 1/8", envID: "e", key: "run:x", help: "h")
        let r1 = MapReplay.resolve(live: running, replay: replay)
        #expect(r1.state == running && r1.stopReplay)
        for pose in [CharacterPose.attention, .success, .failure, .idle] {
            let live = CharacterState(pose: pose, label: "l", envID: "e", key: "k", help: "h")
            let r = MapReplay.resolve(live: live, replay: replay)
            #expect(r.state == replay && !r.stopReplay)
        }
        let r3 = MapReplay.resolve(live: .idle, replay: nil)
        #expect(r3.state == .idle && !r3.stopReplay)
        let r4 = MapReplay.resolve(live: running, replay: nil)
        #expect(r4.state == running && !r4.stopReplay)
    }

    @Test func endingUsesRunPoseAndRowText() throws {
        let summary = MapSample.summary()
        let plan = try #require(demoPlan())
        let end = try #require(MapReplay.characterState(plan: plan, frame: .ending))
        #expect(end.pose == CharacterPresentation.pose(for: .finished(summary)))
        #expect(end.pose == .failure)
        #expect(end.label == "재생 끝 · " + ResultPresentation.resultStatusText(.finished(summary), source: nil))
        #expect(end.label == "재생 끝 · 실패 1")
        let terminal = try #require(demoPlan(source: .terminal))
        #expect(terminal.endLabel == "재생 끝 · 실패 1 · 터미널")
        #expect(manyPassed(3).endPose == .success)
    }

    @Test func noPlanWithoutTestsOrFinished() {
        let empty = RunSummary(state: "no_tests", verdict: nil, exitCode: 5, counts: [:])
        let match = MapMatching.match(scan: MapSample.scan(), summary: empty)
        #expect(MapReplay.plan(runID: "r", envID: "e", envName: "e", outcome: .finished(empty), source: nil, match: match) == nil)
        let full = MapMatching.match(scan: MapSample.scan(), summary: MapSample.summary())
        #expect(MapReplay.plan(runID: "r", envID: "e", envName: "e", outcome: .launchFailed(message: "x"), source: nil, match: full) == nil)
        #expect(MapReplay.plan(runID: "r", envID: "e", envName: "e",
                               outcome: .incomplete(termination: .signal(9), stopped: true, done: 2, total: 8),
                               source: nil, match: full) == nil)
    }

    @Test func unmatchedStepsStillPlayed() throws {
        var s = MapSample.summary()
        s.tests.insert(MapSample.test("test_new.py::test_fresh", "passed", path: "test_new.py", line: 3), at: 1)
        let plan = try #require(demoPlan(s))
        #expect(plan.steps.count == 9)
        #expect(plan.steps[1].nodeid == "test_new.py::test_fresh")
        #expect(plan.steps[1].nodeID == nil)
        #expect(plan.steps[2].nodeID == "test_shop.py::test_price_with_tax")
        #expect(MapReplay.lineText(plan: plan, frame: .moving(1)) == "재생 중 2/9 · test_new.py::test_fresh · 통과 · 맵에 없는 테스트")
    }

    @Test func notRunExcludedButCountedInEndHelp() throws {
        var s = MapSample.summary()
        s.notRun = ["test_shop.py::TestCart::test_total"]
        s.tests.removeAll { $0.nodeid == "test_shop.py::TestCart::test_total" }
        let plan = try #require(demoPlan(s))
        #expect(plan.steps.count == 7)
        #expect(plan.notRunCount == 1)
        #expect(!plan.steps.contains { $0.cell == .notRun })
        let end = try #require(MapReplay.characterState(plan: plan, frame: .ending))
        #expect(end.help.hasSuffix("\n미실행 1건은 재생하지 않았습니다."))
        #expect(end.help.contains("(호출 경로 아님)"))
    }
}

@Suite struct MapSessionRulesTests {
    let projectID = UUID()
    func registry(envs: [String] = ["a", "b"]) -> Registry {
        Registry(projects: [Project(id: projectID, path: "/p",
                                    environments: envs.map { PMHEnvironment(id: $0, name: $0, pythonPath: "/\($0)/python") })])
    }

    @Test func replayStopsWhenEnvOrProjectRemovedOrRunChanges() {
        func reason(_ reg: Registry, project: UUID? = nil, selected: String? = "a", run: String? = "r1") -> String? {
            MapSessionRules.replayStopReason(planEnvID: "a", planRunID: "r1", registry: reg, projectID: project ?? projectID,
                                             selectedEnvID: selected, currentRunID: run)
        }
        #expect(reason(registry()) == nil)
        // 고른 환경이 아직 바뀌기 전이어도(창이 최소화돼 갱신 전) 지운 환경이면 멈춘다.
        #expect(reason(registry(envs: ["b"])) == "환경 제거됨")
        #expect(reason(Registry()) == "프로젝트 제거됨")
        #expect(reason(registry(), project: UUID()) == "프로젝트 제거됨")
        #expect(reason(registry(), selected: "b") == "환경 바뀜")
        #expect(reason(registry(), run: "r2") == "관측 결과 바뀜")
        #expect(reason(registry(), run: nil) == "관측 결과 바뀜")
    }

    @Test func selectedEnvFallsBackAndReportsChange() {
        #expect(MapSessionRules.resolveSelectedEnv(current: "b", envIDs: ["a", "b"]) == ("b", false))
        #expect(MapSessionRules.resolveSelectedEnv(current: "x", envIDs: ["a", "b"]) == ("a", true))
        #expect(MapSessionRules.resolveSelectedEnv(current: nil, envIDs: ["a"]) == ("a", true))
        #expect(MapSessionRules.resolveSelectedEnv(current: nil, envIDs: []) == (nil, false))
        #expect(MapSessionRules.resolveSelectedEnv(current: "x", envIDs: []) == (nil, true))
    }

    @Test func scanResultDroppedAfterRelocation() {
        #expect(MapSessionRules.scanResultApplies(requestedPath: "/old/proj", currentPath: "/old/proj"))
        #expect(!MapSessionRules.scanResultApplies(requestedPath: "/old/proj", currentPath: "/new/proj"))
        #expect(!MapSessionRules.scanResultApplies(requestedPath: "/old/proj", currentPath: nil))
    }

    @Test func staleModelIsNotReplayed() {
        // 결과 A로 만든 모델에 결과 B가 오면(최소화 중 갱신 건너뜀) 그 모델로 재생하지 않는다.
        var input = MapSample.input()
        input.runID = "run-A"
        let model = MapSample.build(input)
        #expect(model.runID == "run-A")
        #expect(MapSessionRules.modelIsCurrent(modelRunID: model.runID, liveRunID: "run-A"))
        #expect(!MapSessionRules.modelIsCurrent(modelRunID: model.runID, liveRunID: "run-B"))
        #expect(!MapSessionRules.modelIsCurrent(modelRunID: model.runID, liveRunID: nil))
    }
}
