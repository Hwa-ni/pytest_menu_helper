// 캐릭터와 알림이 함께 쓰는 판단 함수 테스트: 환경 색인, 묶음 초점 환경, 묶음 알림 제목.
// 두 곳이 같은 함수를 쓰므로 여기서 규칙을 고정하면 캐릭터와 알림이 어긋나지 않는다.

import Foundation
import Testing
@testable import PMHCore

private func env(_ id: String, _ name: String) -> PMHEnvironment {
    PMHEnvironment(id: id, name: name, pythonPath: "/v/\(name)/bin/python")
}

@Suite struct EnvironmentIndexTests {
    @Test func keepsRegistrationOrder() {
        let registry = Registry(projects: [
            Project(path: "/w/one", environments: [env("b", "pmh-3.12"), env("a", "pmh-3.13")]),
            Project(path: "/w/two", environments: [env("c", "pmh-3.9")]),
        ])
        let index = registry.environmentIndex()
        #expect(index.order == ["b", "a", "c"])
        #expect(index["c"]?.project.path == "/w/two")
        #expect(index["c"]?.env.name == "pmh-3.9")
    }

    /// 같은 id가 두 프로젝트에 있으면 먼저 등록한 것만 남고 order에도 한 번만 들어간다.
    @Test func duplicateIDKeepsFirstRegistered() {
        let registry = Registry(projects: [
            Project(path: "/w/one", environments: [env("a", "first"), env("b", "pmh-3.12")]),
            Project(path: "/w/two", environments: [env("a", "second")]),
        ])
        let index = registry.environmentIndex()
        #expect(index.order == ["a", "b"])
        #expect(index["a"]?.env.name == "first")
        #expect(index["a"]?.project.path == "/w/one")
    }

    @Test func unknownIDIsMissing() {
        let index = Registry(projects: [Project(path: "/w/one", environments: [env("a", "x")])]).environmentIndex()
        #expect(index["zz"] == nil)
        #expect(!index.contains("zz"))
        #expect(index.contains("a"))
        #expect(Registry().environmentIndex().order.isEmpty)
    }

    /// 캐릭터도 같은 색인을 쓰므로 중복 id의 도움말은 먼저 등록한 환경 이름이다.
    @Test func characterUsesFirstRegisteredNameForDuplicateID() {
        let registry = Registry(projects: [
            Project(path: "/w/one", environments: [env("a", "first")]),
            Project(path: "/w/two", environments: [env("a", "second")]),
        ])
        var snapshot = RunSnapshot()
        snapshot.results["a"] = .finished(RunSummary(state: "completed", verdict: "passed", exitCode: 0, counts: [:]))
        snapshot.finishedAt["a"] = t(100)
        let state = CharacterPresentation.state(registry: registry, snapshot: snapshot)
        #expect(state.envID == "a")
        #expect(state.help.hasPrefix("first · "))
    }
}

@Suite struct BatchFocusTests {
    /// 실패가 통과가 아닌 결과보다 뒤에 있어도 실패가 이긴다.
    @Test func firstFailureWinsOverEarlierNonPass() {
        let focus = CharacterPresentation.batchFocus(envIDs: ["a", "b", "c", "d"],
                                                     poses: [.success, .attention, .failure, .failure])
        #expect(focus == "c")
    }

    @Test func withoutFailureFirstNonPassWins() {
        let focus = CharacterPresentation.batchFocus(envIDs: ["a", "b", "c"], poses: [.success, .attention, .attention])
        #expect(focus == "b")
    }

    /// 결과가 없는 멤버(사용자가 멈춤)는 통과가 아닌 것으로 본다.
    @Test func missingPoseCountsAsNonPass() {
        let focus = CharacterPresentation.batchFocus(envIDs: ["a", "b"], poses: [.success, nil])
        #expect(focus == "b")
    }

    /// 모두 통과면 nil이라 부르는 쪽이 기본값(첫 환경)을 고른다.
    @Test func allPassReturnsNil() {
        #expect(CharacterPresentation.batchFocus(envIDs: ["a", "b"], poses: [.success, .success]) == nil)
        #expect(CharacterPresentation.batchFocus(envIDs: [], poses: []) == nil)
    }
}

@Suite struct BatchHeadlineTests {
    @Test func failureCountWins() {
        #expect(NotificationPresentation.batchHeadline(poses: [.success, .failure, .attention]) == "3개 환경 중 1개 실패")
    }

    @Test func allPassed() {
        #expect(NotificationPresentation.batchHeadline(poses: [.success, .success]) == "2개 환경 통과")
    }

    /// 멈춘 환경(nil)도 전체 수에 들어가 "모두 통과"가 되지 않는다.
    @Test func partialPassCountsStoppedMembers() {
        #expect(NotificationPresentation.batchHeadline(poses: [.success, nil, .attention]) == "3개 환경 중 1개 통과")
    }
}
