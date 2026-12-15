// 폴더 접두어 비교를 한 곳(PathTools)으로 모으기 전에 고정한 경계 사례. 호출하는 곳마다 지금 동작을 그대로 적는다.
// 값이 이상해 보여도(빈 루트를 "/"로 보는 것 등) 지금 동작이다. 바꾸려면 이 테스트를 먼저 고친다.

import Foundation
import Testing
@testable import PMHCore

@Suite struct PathPrefixPinTests {
    @Test func isInside() {
        #expect(PathTools.isInside("/a/proj", folder: "/a/proj"))
        #expect(PathTools.isInside("/a/proj/x", folder: "/a/proj"))
        #expect(PathTools.isInside("/a/proj/x", folder: "/a/proj/"))
        #expect(!PathTools.isInside("/a/project", folder: "/a/proj"))
        #expect(!PathTools.isInside("/a/proj", folder: "/a/proj/"))
        #expect(PathTools.isInside("/", folder: "/"))
        #expect(PathTools.isInside("/x", folder: "/"))
        #expect(PathTools.isInside("", folder: ""))
        #expect(PathTools.isInside("/x", folder: ""))
        #expect(!PathTools.isInside("x", folder: ""))
        #expect(PathTools.isInside(".", folder: "."))
        #expect(PathTools.isInside("./a", folder: "."))
        #expect(!PathTools.isInside("a", folder: "."))
    }

    @Test func mapRelativePath() {
        #expect(MapMatching.relativePath("/a/proj/x.py", root: "/a/proj") == "x.py")
        #expect(MapMatching.relativePath("/a/proj/x.py", root: "/a/proj/") == "x.py")
        #expect(MapMatching.relativePath("/a/project/x.py", root: "/a/proj") == nil)
        #expect(MapMatching.relativePath("/a/proj", root: "/a/proj") == nil)
        #expect(MapMatching.relativePath("/a/proj/", root: "/a/proj") == nil)
        #expect(MapMatching.relativePath("/x.py", root: "/") == "x.py")
        #expect(MapMatching.relativePath("/", root: "/") == nil)
        #expect(MapMatching.relativePath("/x.py", root: "") == "x.py")
        #expect(MapMatching.relativePath("./x.py", root: ".") == "x.py")
        #expect(MapMatching.relativePath("x.py", root: ".") == nil)
    }

    @Test func locationText() {
        func text(_ path: String?, _ line: Int?, _ root: String?) -> String? {
            ResultPresentation.locationText(path: path, line: line, root: root)
        }
        #expect(text("/a/proj/t.py", 3, "/a/proj") == "t.py:3")
        #expect(text("/a/proj/t.py", nil, "/a/proj/") == "t.py")
        #expect(text("/a/project/t.py", 3, "/a/proj") == "/a/project/t.py:3")
        #expect(text("/a/proj", nil, "/a/proj") == "/a/proj")
        #expect(text("/a/proj/", nil, "/a/proj") == "")
        #expect(text("/t.py", 1, "/") == "t.py:1")
        #expect(text("/a/t.py", 1, "") == "/a/t.py:1")
        #expect(text("/a/t.py", 1, nil) == "/a/t.py:1")
        #expect(text("./t.py", 1, ".") == "t.py:1")
        #expect(text("t.py", 1, ".") == "t.py:1")
        #expect(text(nil, 1, "/a") == nil)
        #expect(text("", 1, "/a") == nil)
    }

    @Test func comparisonCovers() {
        #expect(EnvComparison.covers(error: "", nodeid: "t.py::a"))
        #expect(EnvComparison.covers(error: ".", nodeid: "x/t.py::a"))
        #expect(EnvComparison.covers(error: "tests", nodeid: "tests/t.py::a"))
        #expect(EnvComparison.covers(error: "tests/", nodeid: "tests/t.py::a"))
        #expect(!EnvComparison.covers(error: "tests", nodeid: "tests_other/t.py::a"))
        #expect(EnvComparison.covers(error: "t.py", nodeid: "t.py::a"))
        #expect(EnvComparison.covers(error: "t.py::a", nodeid: "t.py::a"))
        #expect(EnvComparison.covers(error: "tests", nodeid: "tests"))
        #expect(!EnvComparison.covers(error: "/", nodeid: "t.py::a"))
        #expect(EnvComparison.covers(error: "/", nodeid: "/abs/t.py::a"))
    }
}

@Suite struct PathToolsRelativeTests {
    @Test func relativeUnderFolder() {
        #expect(PathTools.relative("/a/proj/x.py", under: "/a/proj") == "x.py")
        #expect(PathTools.relative("/a/proj/x.py", under: "/a/proj/") == "x.py")
        #expect(PathTools.relative("/a/proj/sub/x.py", under: "/a/proj") == "sub/x.py")
        #expect(PathTools.relative("/a/project/x.py", under: "/a/proj") == nil)
        #expect(PathTools.relative("/a/proj", under: "/a/proj") == nil)
        #expect(PathTools.relative("/a/proj/", under: "/a/proj") == "")
        #expect(PathTools.relative("/x.py", under: "/") == "x.py")
        #expect(PathTools.relative("/", under: "/") == "")
        #expect(PathTools.relative("/x.py", under: "") == "x.py")
        #expect(PathTools.relative("x.py", under: "") == nil)
        #expect(PathTools.relative("./x.py", under: ".") == "x.py")
        #expect(PathTools.relative("x.py", under: ".") == nil)
    }
}
