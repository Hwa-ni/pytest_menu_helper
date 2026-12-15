// Python 쪽(집계기, 스캐너)과 맞물리는 약속을 같은 fixture로 확인한다.
// fixture는 tests/fixtures/에 있고 Python 테스트(tests/test_contracts.py)가 실제 출력과 맞춘다.
// 값이 어긋나면 양쪽 테스트 중 한쪽이 먼저 깨지므로, fixture를 고칠 때 Swift 쪽 코드도 함께 본다.

import Foundation
import Testing
@testable import PMHCore

private enum Fixture {
    /// 이 파일 위치(app/Tests/PMHCoreTests)에서 저장소 루트로 올라간다.
    static let dir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("tests/fixtures")

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: dir.appendingPathComponent(name))
    }
}

private struct AggregateVocab: Decodable {
    var statuses: [String]
    var states: [String]
    var verdicts: [String]
}

@Suite struct AggregateVocabContractTests {
    private func vocab() throws -> AggregateVocab {
        try JSONDecoder().decode(AggregateVocab.self, from: Fixture.data("aggregate_vocab.json"))
    }

    @Test func everyStatusIsKnownAndCounted() throws {
        let vocab = try vocab()
        #expect(!vocab.statuses.isEmpty)
        let countKeys = ResultPresentation.countOrder.map(\.key)
        for status in vocab.statuses {
            let cell = ComparisonCell(status: status)
            if case .other = cell { Issue.record("모르는 status로 읽힘: \(status)") }
            #expect(countKeys.contains(status), "건수 표에 없는 status: \(status)")
        }
        // 집계기가 건수에 따로 세는 not_run도 화면 순서에 있어야 한다.
        #expect(countKeys.contains("not_run"))
    }

    @Test func everyStateHasItsOwnTitle() throws {
        for state in try vocab().states {
            // completed는 항상 verdict가 붙어 오므로 제목은 verdict가 정한다.
            if state == "completed" { continue }
            let summary = RunSummary(state: state, verdict: nil, exitCode: nil, counts: [:])
            #expect(summary.title != state, "제목이 없어 원문이 그대로 보이는 state: \(state)")
            #expect(ResultPresentation.outcomeStatus(.finished(summary)).text != state)
        }
        #expect(try vocab().states.contains("completed"))
    }

    @Test func everyVerdictHasATitleAndRowStatus() throws {
        let titles = ["passed": "성공", "failed": "실패", "attention": "확인 필요"]
        let verdicts = try vocab().verdicts
        #expect(Set(verdicts) == Set(titles.keys))
        for verdict in verdicts {
            let summary = RunSummary(state: "completed", verdict: verdict, exitCode: 0, counts: [:])
            #expect(summary.title == titles[verdict])
            let pose = CharacterPresentation.pose(for: .finished(summary))
            #expect(pose == ["passed": .success, "failed": .failure, "attention": .attention][verdict])
        }
    }
}

@Suite struct ScanNodeIDContractTests {
    private func golden() throws -> ProjectScan {
        try JSONDecoder().decode(ProjectScan.self, from: Fixture.data("map_demo_scan.json"))
    }

    private func collectedNodeIDs() throws -> [String] {
        try JSONDecoder().decode([String].self, from: Fixture.data("map_demo_nodeids.json"))
    }

    @Test func goldenDecodesWithTheExistingDecoder() throws {
        let scan = try golden()
        #expect(scan.version == ProjectScan.supportedVersion)
        #expect(scan.nodeCount > 0)
        #expect(scan.files.contains { $0.path == "test_shop.py" && $0.status == .ok })
        // 구문 오류 파일은 부분 실패로 읽혀야 한다.
        #expect(scan.failedFiles.map(\.path) == ["drafts/broken_syntax.py"])
    }

    @Test func nodeIDsSplitIntoFileAndNames() throws {
        for file in try golden().files {
            for node in file.nodes {
                let parts = MapMatching.nodeidParts(node.id)
                #expect(parts.file == file.path, "\(node.id)")
                #expect(!parts.names.isEmpty)
                // 마지막 이름은 "@줄" 꼬리를 떼면 노드 이름과 같다.
                #expect(MapPresentation.stripLineSuffix(parts.names.last ?? "") == node.name, "\(node.id)")
            }
        }
    }

    @Test func lineSuffixForDuplicateDefinitionsIsStripped() {
        // 같은 이름이 두 번 정의되면 스캐너가 뒤쪽에 "@줄"을 붙인다(tests/test_scan.py의 중복 정의 테스트와 같은 모양).
        #expect(MapMatching.nodeidParts("mod.py::C@6::m").names == ["C@6", "m"])
        #expect(MapPresentation.stripLineSuffix("C@6") == "C")
        #expect(MapPresentation.stripLineSuffix("test_d@5") == "test_d")
        #expect(MapPresentation.stripLineSuffix("test_plain") == "test_plain")
    }

    @Test func pytestNodeIDsMatchScanNodesByName() throws {
        let scan = try golden()
        let nodeids = try collectedNodeIDs()
        let tests = nodeids.map { TestResult(nodeid: $0, status: "passed") }
        let summary = RunSummary(state: "completed", verdict: "passed", exitCode: 0, counts: [:],
                                 projectRoot: scan.root, tests: tests)
        let match = MapMatching.match(scan: scan, summary: summary)
        // 위치 정보 없이 이름만으로 모두 맞아야 한다. parametrize id는 떼고 맞춘다.
        #expect(match.unmatched.isEmpty, "\(match.unmatched.map(\.observed.nodeid))")
        #expect(match.caseNode.count == nodeids.count)
        let matchedNodes = Set(match.caseNode.values)
        let expected = Set(nodeids.map { $0.components(separatedBy: "[")[0] })
        #expect(matchedNodes == expected)
    }
}
