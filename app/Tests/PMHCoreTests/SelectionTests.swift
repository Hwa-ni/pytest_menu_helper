// SelectionTests.swift
// 팝오버 선택 규칙(SelectionMemory와 build의 기본 선택)을 검사한다.
// 뷰 모델의 recompute와 같은 순서(build 뒤 pin)를 show 도우미로 그대로 흉내 낸다.

import Foundation
import Testing
@testable import PMHCore

@Suite struct SelectionTests {
    let a1 = PMHEnvironment(id: "a1", name: "a-3.12", pythonPath: "/a12")
    let a2 = PMHEnvironment(id: "a2", name: "a-3.13", pythonPath: "/a13")
    let b1 = PMHEnvironment(id: "b1", name: "b-3.12", pythonPath: "/b12")
    let b2 = PMHEnvironment(id: "b2", name: "b-3.13", pythonPath: "/b13")

    var projA: Project { Project(path: "/w/a", environments: [a1, a2]) }
    var projB: Project { Project(path: "/w/b", environments: [b1, b2]) }

    func running(_ envID: String, path: String) -> RunSnapshot {
        RunSnapshot(actives: [envID: ActiveRun(runID: "r", envID: envID, projectPath: path,
                                               phase: .running(done: 1, total: 3), stopping: false, startedAt: Date())])
    }

    func finished(_ times: [String: Date]) -> RunSnapshot {
        var s = RunSnapshot()
        s.finishedAt = times
        return s
    }

    /// 뷰 모델 recompute와 같다. build로 화면을 만들고 보이는 선택을 고정한다.
    @discardableResult
    func show(_ memory: inout SelectionMemory, _ reg: Registry, _ snap: RunSnapshot) -> PopoverState {
        let state = ResultPresentation.build(registry: reg, checks: [:], snapshot: snap,
                                             preferredProjectID: memory.projectID, preferredEnvID: memory.envID)
        memory.pin(to: state)
        return state
    }

    /// 아이콘으로 새로 열기: beginFreshOpen 뒤 화면을 만든다(뷰 모델 prepareForFreshOpen과 같다).
    @discardableResult
    func open(_ memory: inout SelectionMemory, _ reg: Registry, _ snap: RunSnapshot) -> PopoverState {
        memory.beginFreshOpen(registry: reg, snapshot: snap)
        return show(&memory, reg, snap)
    }

    @Test func freshOpenKeepsWatchedEnvironmentWhileItIsStillRunning() {
        let a = projA
        let reg = Registry(projects: [a, projB])
        let now = Date()
        // [모두 실행] 뒤: a1이 먼저, a2가 나중에 시작했다.
        let both = RunSnapshot(actives: [
            "a1": ActiveRun(runID: "r1", envID: "a1", projectPath: "/w/a", phase: .running(done: 1, total: 3),
                            stopping: false, startedAt: now.addingTimeInterval(-5)),
            "a2": ActiveRun(runID: "r2", envID: "a2", projectPath: "/w/a", phase: .running(done: 1, total: 3),
                            stopping: false, startedAt: now)])
        var memory = SelectionMemory()
        var state = open(&memory, reg, both)
        #expect(state.selectedEnvID == "a2")
        memory.pickEnvironment("a1", shownProjectID: state.selectedProjectID)
        show(&memory, reg, both)
        // 닫았다가 다시 열어도 보던 a1이 아직 돌고 있으니 나중에 시작한 a2로 옮기지 않는다.
        state = open(&memory, reg, both)
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a1")
    }

    // 규칙 1

    @Test func runEndingWhileOpenKeepsProjectAndEnvironment() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        // 둘째 프로젝트의 둘째 환경이 돌고 있을 때 새로 열면 그 환경이 보인다(기존 규칙).
        var state = open(&memory, reg, running("b2", path: "/w/b"))
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
        // 실행이 끝나 실행 중인 환경이 없어져도(결과만 남아도) 같은 프로젝트·환경에 머문다.
        state = show(&memory, reg, finished(["b2": Date()]))
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
        // 결과가 전혀 없는 상태로 돌아가도 첫 프로젝트로 튀지 않는다.
        state = show(&memory, reg, RunSnapshot())
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
    }

    @Test func otherRunStartingWhileOpenDoesNotMoveSelection() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        var state = open(&memory, reg, RunSnapshot())
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a1")
        // 열린 뒤 다른 프로젝트에서 실행이 시작돼도 따라가지 않는다.
        state = show(&memory, reg, running("b1", path: "/w/b"))
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a1")
    }

    @Test func pickingProjectKeepsEnvironmentAfterRunEnds() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        open(&memory, reg, RunSnapshot())
        memory.pickProject(b.id)
        var state = show(&memory, reg, running("b2", path: "/w/b"))
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
        state = show(&memory, reg, RunSnapshot())
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
    }

    @Test func userPickWinsOverRunningEnvironment() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        var state = open(&memory, reg, running("b2", path: "/w/b"))
        memory.pickProject(a.id)
        state = show(&memory, reg, running("b2", path: "/w/b"))
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a1")
        memory.pickEnvironment("a2", shownProjectID: state.selectedProjectID)
        state = show(&memory, reg, running("b2", path: "/w/b"))
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a2")
    }

    // 규칙 2

    @Test func freshOpenAfterRunEndedShowsThatRunsProject() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        open(&memory, reg, running("b2", path: "/w/b"))
        // 팝오버를 닫았다가(실행이 끝남) 아이콘으로 새로 연다. 첫 프로젝트로 돌아가지 않는다.
        let state = open(&memory, reg, finished(["b2": Date()]))
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
    }

    /// C1: 실행이 전혀 없어도, 고른 프로젝트는 닫았다 다시 열어도 남는다.
    @Test func freshOpenWithoutRunKeepsPickedProject() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        open(&memory, reg, RunSnapshot())
        memory.pickProject(b.id)
        var state = show(&memory, reg, RunSnapshot())
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b1")
        state = open(&memory, reg, RunSnapshot())
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b1")
        // 환경을 골랐으면 환경도 남는다.
        memory.pickEnvironment("b2", shownProjectID: state.selectedProjectID)
        state = open(&memory, reg, RunSnapshot())
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
    }

    /// 지난 선택이 있어도 지금 다른 프로젝트에서 도는 실행이 새로 열 때 이긴다.
    @Test func liveRunInOtherProjectWinsOnFreshOpen() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        open(&memory, reg, RunSnapshot())
        memory.pickEnvironment("a2", shownProjectID: a.id)
        let state = open(&memory, reg, running("b2", path: "/w/b"))
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
    }

    /// 지난 선택은 실행이 끝난 다른 프로젝트의 최근 결과보다 우선한다.
    @Test func lastShownSelectionBeatsMostRecentlyFinished() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        open(&memory, reg, RunSnapshot())
        memory.pickProject(a.id)
        let state = open(&memory, reg, finished(["b2": Date()]))
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a1")
    }

    /// 지난 선택이 등록에서 사라졌으면 가장 최근 결과, 그것도 없으면 첫 환경으로 간다.
    @Test func removedLastSelectionFallsBackToMostRecentlyFinished() {
        let (a, b) = (projA, projB)
        var memory = SelectionMemory()
        open(&memory, Registry(projects: [a, b]), RunSnapshot())
        memory.pickProject(b.id)
        let c = Project(path: "/w/c", environments: [PMHEnvironment(id: "c1", name: "c", pythonPath: "/c")])
        let reg = Registry(projects: [a, c])
        var state = open(&memory, reg, finished(["c1": Date()]))
        #expect(state.selectedProjectID == c.id && state.selectedEnvID == "c1")
        var memory2 = SelectionMemory()
        open(&memory2, Registry(projects: [a, b]), RunSnapshot())
        memory2.pickProject(b.id)
        state = open(&memory2, Registry(projects: [a, c]), RunSnapshot())
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a1")
    }

    /// 앱을 켠 직후 닫힌 채 계산된 값은 "지난번에 보던 선택"이 아니다. 처음 열 때 최근 결과를 따른다.
    @Test func firstOpenIgnoresStartupDefaultAndUsesMostRecentlyFinished() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        show(&memory, reg, RunSnapshot()) // 시작 때 닫힌 상태의 계산
        let state = open(&memory, reg, finished(["b1": Date()]))
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b1")
    }

    @Test func freshOpenPicksMostRecentlyFinishedWhenNothingShownBefore() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        let now = Date()
        var memory = SelectionMemory()
        let state = open(&memory, reg, finished(["a1": now.addingTimeInterval(-60), "b1": now, "a2": now.addingTimeInterval(-30)]))
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b1")
        // 같은 프로젝트 안에서도 가장 최근 결과의 환경이 기본이다.
        var memory2 = SelectionMemory()
        let state2 = open(&memory2, Registry(projects: [a]), finished(["a1": now.addingTimeInterval(-60), "a2": now]))
        #expect(state2.selectedEnvID == "a2")
    }

    @Test func runningEnvironmentBeatsMostRecentlyFinished() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var snap = running("a2", path: "/w/a")
        snap.finishedAt = ["b1": Date()]
        var memory = SelectionMemory()
        let state = open(&memory, reg, snap)
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a2")
    }

    @Test func freshOpenWithoutAnyRunShowsFirst() {
        let (a, b) = (projA, projB)
        var memory = SelectionMemory()
        let state = open(&memory, Registry(projects: [a, b]), RunSnapshot())
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a1")
    }

    @Test func finishedEnvironmentOutsideRegistryIsIgnored() {
        let (a, b) = (projA, projB)
        var memory = SelectionMemory()
        let state = open(&memory, Registry(projects: [a, b]), finished(["gone": Date()]))
        #expect(state.selectedProjectID == a.id && state.selectedEnvID == "a1")
    }

    // 기존 동작

    @Test func focusSelectsEnvironmentAndItsProject() {
        let (a, b) = (projA, projB)
        let reg = Registry(projects: [a, b])
        var memory = SelectionMemory()
        open(&memory, reg, finished(["a1": Date()]))
        memory.focus(envID: "b2", registry: reg)
        let state = show(&memory, reg, RunSnapshot())
        #expect(state.selectedProjectID == b.id && state.selectedEnvID == "b2")
        // 등록에 없는 환경이나 nil이면 지금 선택을 그대로 둔다.
        memory.focus(envID: "nope", registry: reg)
        memory.focus(envID: nil, registry: reg)
        #expect(show(&memory, reg, RunSnapshot()).selectedEnvID == "b2")
    }

    @Test func removedSelectionFallsBackToDefaultAndRepins() {
        let (a, b) = (projA, projB)
        var memory = SelectionMemory()
        memory.pickProject(b.id)
        show(&memory, Registry(projects: [a, b]), RunSnapshot())
        let state = show(&memory, Registry(projects: [a]), RunSnapshot())
        #expect(state.selectedProjectID == a.id && memory.projectID == a.id && memory.envID == "a1")
    }

    @Test func emptyRegistryPinsNothing() {
        var memory = SelectionMemory()
        show(&memory, Registry(), RunSnapshot())
        #expect(memory.projectID == nil && memory.envID == nil)
    }
}
