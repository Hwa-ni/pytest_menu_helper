// 12단계 프로젝트 스캔: 스캐너(pmh_scan.py) JSON 형식, 실행, 실행 가능 여부. 형식의 원본은 docs/STEP12_DESIGN.md 2.3이다.
// 스캔은 코드를 실행하지 않고 읽은 정적 정보다. 실행 결과(관측)는 여기 섞지 않는다(ProjectMap.swift의 MapMatch만 둘을 잇는다).

import Foundation

public enum ScanNodeKind: String, Decodable, Equatable {
    case classDef = "class", function, method
}

public struct ScanNode: Decodable, Equatable, Identifiable {
    public var id: String
    public var kind: ScanNodeKind
    public var name: String
    public var parent: String?
    public var line: Int
    /// 첫 데코레이터 줄. pytest 위치 줄은 데코레이터가 있으면 이 줄이다.
    public var startLine: Int
    public var endLine: Int?
    public var isAsync: Bool
    public var testLike: Bool
    public var decorators: [String]

    enum CodingKeys: String, CodingKey {
        case id, kind, name, parent, line, decorators
        case startLine = "start_line"
        case endLine = "end_line"
        case isAsync = "is_async"
        case testLike = "test_like"
    }

    public init(id: String, kind: ScanNodeKind, name: String, parent: String? = nil, line: Int,
                startLine: Int? = nil, endLine: Int? = nil, isAsync: Bool = false, testLike: Bool = false,
                decorators: [String] = []) {
        self.id = id; self.kind = kind; self.name = name; self.parent = parent; self.line = line
        self.startLine = startLine ?? line; self.endLine = endLine; self.isAsync = isAsync
        self.testLike = testLike; self.decorators = decorators
    }

    /// 맞추기에 꼭 필요한 것만 필수다. 참고 필드 모양이 틀려 스캔 전체가 "해석하지 못함"이 되지 않게 한다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(ScanNodeKind.self, forKey: .kind)
        name = try c.decode(String.self, forKey: .name)
        parent = (try? c.decodeIfPresent(String.self, forKey: .parent)) ?? nil
        line = try c.decode(Int.self, forKey: .line)
        startLine = ((try? c.decodeIfPresent(Int.self, forKey: .startLine)) ?? nil) ?? line
        endLine = (try? c.decodeIfPresent(Int.self, forKey: .endLine)) ?? nil
        isAsync = ((try? c.decodeIfPresent(Bool.self, forKey: .isAsync)) ?? nil) ?? false
        testLike = ((try? c.decodeIfPresent(Bool.self, forKey: .testLike)) ?? nil) ?? false
        decorators = ((try? c.decodeIfPresent([String].self, forKey: .decorators)) ?? nil) ?? []
    }
}

/// 모르는 문자열은 .other로 받아 부분 실패로 본다(디코드 전체가 깨지지 않게).
public enum ScanFileStatus: Equatable, Decodable {
    case ok, syntaxError, parseFailed, unreadable, tooLarge, symlink, other(String)

    public init(raw: String) {
        switch raw {
        case "ok": self = .ok
        case "syntax_error": self = .syntaxError
        case "parse_failed": self = .parseFailed
        case "unreadable": self = .unreadable
        case "too_large": self = .tooLarge
        case "symlink": self = .symlink
        default: self = .other(raw)
        }
    }

    public init(from decoder: Decoder) throws {
        self.init(raw: try decoder.singleValueContainer().decode(String.self))
    }

    /// 크기 초과·심볼릭 링크는 실패가 아니라 "읽지 않은 파일"이다.
    public var isFailure: Bool {
        switch self {
        case .syntaxError, .parseFailed, .unreadable, .other: return true
        case .ok, .tooLarge, .symlink: return false
        }
    }
}

public struct ScanFileError: Decodable, Equatable {
    public var line: Int?
    public var column: Int?
    public var message: String

    public init(line: Int?, column: Int?, message: String) { self.line = line; self.column = column; self.message = message }

    enum CodingKeys: String, CodingKey { case line, column, message }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        line = (try? c.decodeIfPresent(Int.self, forKey: .line)) ?? nil
        column = (try? c.decodeIfPresent(Int.self, forKey: .column)) ?? nil
        message = ((try? c.decodeIfPresent(String.self, forKey: .message)) ?? nil) ?? ""
    }
}

public struct ScannedFile: Decodable, Equatable, Identifiable {
    public var id: String { path }
    public var path: String
    public var status: ScanFileStatus
    public var isTestFile: Bool
    public var bytes: Int?
    public var lines: Int?
    public var error: ScanFileError?
    public var nodes: [ScanNode]

    enum CodingKeys: String, CodingKey {
        case path, status, bytes, lines, error, nodes
        case isTestFile = "is_test_file"
    }

    public init(path: String, status: ScanFileStatus = .ok, isTestFile: Bool = false, bytes: Int? = nil,
                lines: Int? = nil, error: ScanFileError? = nil, nodes: [ScanNode] = []) {
        self.path = path; self.status = status; self.isTestFile = isTestFile; self.bytes = bytes
        self.lines = lines; self.error = error; self.nodes = nodes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        status = try c.decode(ScanFileStatus.self, forKey: .status)
        isTestFile = ((try? c.decodeIfPresent(Bool.self, forKey: .isTestFile)) ?? nil) ?? false
        bytes = (try? c.decodeIfPresent(Int.self, forKey: .bytes)) ?? nil
        lines = (try? c.decodeIfPresent(Int.self, forKey: .lines)) ?? nil
        error = (try? c.decodeIfPresent(ScanFileError.self, forKey: .error)) ?? nil
        // 모르는 kind(새 스캐너가 더한 종류)의 노드만 빼고 나머지는 살린다.
        let lossy = try c.decodeIfPresent([LossyNode].self, forKey: .nodes) ?? []
        nodes = lossy.compactMap(\.node)
    }

    private struct LossyNode: Decodable {
        var node: ScanNode?
        private enum KindKey: String, CodingKey { case kind }
        init(from decoder: Decoder) throws {
            let kind = try decoder.container(keyedBy: KindKey.self).decode(String.self, forKey: .kind)
            node = ScanNodeKind(rawValue: kind) == nil ? nil : try ScanNode(from: decoder)
        }
    }
}

public struct ExcludedDir: Decodable, Equatable {
    public var path: String
    public var reason: String

    public init(path: String, reason: String) { self.path = path; self.reason = reason }
}

public struct ScanLimits: Decodable, Equatable {
    public var maxFiles, maxFileBytes, maxNodes, maxExcludedListed: Int

    enum CodingKeys: String, CodingKey {
        case maxFiles = "max_files"
        case maxFileBytes = "max_file_bytes"
        case maxNodes = "max_nodes"
        case maxExcludedListed = "max_excluded_listed"
    }

    public init(maxFiles: Int = 3000, maxFileBytes: Int = 1_000_000, maxNodes: Int = 30000, maxExcludedListed: Int = 200) {
        self.maxFiles = maxFiles; self.maxFileBytes = maxFileBytes; self.maxNodes = maxNodes
        self.maxExcludedListed = maxExcludedListed
    }
}

public struct ProjectScan: Decodable, Equatable {
    public static let supportedVersion = 1

    public var version: Int
    /// 스캐너의 os.path.realpath 값. 플러그인 위치도 실제 경로라 같은 기준으로 비교한다.
    public var root: String
    public var pythonVersion: String
    public var limits: ScanLimits
    public var truncated: String?
    public var excludedDirCount: Int
    public var excludedDirs: [ExcludedDir]
    public var files: [ScannedFile]

    enum CodingKeys: String, CodingKey {
        case version, root, limits, truncated, files
        case pythonVersion = "python_version"
        case excludedDirCount = "excluded_dir_count"
        case excludedDirs = "excluded_dirs"
    }

    public init(version: Int = ProjectScan.supportedVersion, root: String, pythonVersion: String = "3.13.1",
                limits: ScanLimits = ScanLimits(), truncated: String? = nil, excludedDirCount: Int? = nil,
                excludedDirs: [ExcludedDir] = [], files: [ScannedFile]) {
        self.version = version; self.root = root; self.pythonVersion = pythonVersion; self.limits = limits
        self.truncated = truncated; self.excludedDirCount = excludedDirCount ?? excludedDirs.count
        self.excludedDirs = excludedDirs; self.files = files
    }

    public var nodeCount: Int { files.reduce(0) { $0 + $1.nodes.count } }
    public var failedFiles: [ScannedFile] { files.filter { $0.status.isFailure } }
}

public enum ScanOutcome: Equatable {
    case scanned(ProjectScan)
    /// 화면에 그대로 보일 문장.
    case failed(String)
}

public enum MapScanState: Equatable {
    case notScanned
    case scanning(envName: String)
    case scanned(ProjectScan, at: Date, envName: String)
    case failed(message: String, at: Date)
}

/// 스캐너는 프로젝트 코드를 import하거나 실행하지 않는다. 앱은 pytest를 부르지 않고 이 스크립트만 돌린다.
public enum ProjectScanner {
    public static let timeout: TimeInterval = 20
    /// 확장자 py. build.sh가 이 이름으로 앱 번들에 복사한다.
    public static let scriptName = "pmh_scan"
    public static let minPython = [3, 9]

    public static let timeoutText = "스캔이 \(Int(timeout))초 안에 끝나지 않았습니다. 폴더가 너무 크거나 느린 디스크일 수 있습니다."
    public static let invalidOutputText = "스캔 결과를 해석하지 못했습니다."
    public static let checkingText = "환경 검사 중입니다. 검사가 끝나면 스캔할 수 있습니다."
    public static let scriptMissingText = "스캐너 파일(pmh_scan.py)이 앱에 없습니다. app/build.sh로 만든 앱에서 쓰세요."

    public static func exitFailureText(code: Int32, stderr: String) -> String {
        "스캔하지 못했습니다(종료 코드 \(code)): \(Interpreter.lastLine(stderr))"
    }

    public static func newerFormatText(_ version: Int) -> String {
        "스캔 결과 형식(버전 \(version))을 이 앱이 읽지 못합니다. 앱을 다시 빌드하세요."
    }

    public static func failedText(_ reason: String) -> String { "스캔하지 못했습니다: \(reason)" }

    public static func pythonUnusableText(_ firstError: String) -> String {
        "이 환경의 Python을 실행할 수 없어 스캔하지 못합니다: \(firstError)"
    }

    public static func pythonTooOldText(_ version: String) -> String {
        "Python \(version)은 스캔을 지원하지 않습니다. \(Interpreter.versionText(minPython)) 이상인 환경을 고르세요."
    }

    /// -I: PYTHONPATH·사용자 site·스크립트 폴더를 빼 프로젝트 코드가 끼어들지 않게 한다. -B: .pyc를 쓰지 않는다.
    public static func arguments(scriptPath: String, root: String) -> [String] {
        ["-I", "-B", scriptPath, root]
    }

    /// 작업 폴더 "/". 메인 스레드에서 부르지 않는다.
    public static func run(runner: ProcessRunning, pythonPath: String, scriptPath: String, root: String) -> ScanOutcome {
        let out = runner.run(executable: pythonPath, arguments: arguments(scriptPath: scriptPath, root: root),
                             workingDirectory: "/", timeout: timeout)
        return interpret(exitCode: out.exitCode, stdout: out.stdout, stderr: out.stderr, timedOut: out.timedOut)
    }

    /// version만 먼저 읽는다. 더 새로운 형식을 전체 디코드하면 바뀐 필드 때문에 엉뚱한 "해석 실패"가 난다.
    public static func interpret(exitCode: Int32, stdout: Data, stderr: String, timedOut: Bool) -> ScanOutcome {
        if timedOut { return .failed(timeoutText) }
        if exitCode != 0 { return .failed(exitFailureText(code: exitCode, stderr: stderr)) }
        struct VersionOnly: Decodable { var version: Int }
        guard let head = try? JSONDecoder().decode(VersionOnly.self, from: stdout) else {
            return .failed(invalidOutputText)
        }
        if head.version > ProjectScan.supportedVersion { return .failed(newerFormatText(head.version)) }
        guard let scan = try? JSONDecoder().decode(ProjectScan.self, from: stdout) else {
            return .failed(invalidOutputText)
        }
        return .scanned(scan)
    }

    /// nil이면 스캔할 수 있다. 스캔에는 pytest·플러그인이 필요 없어 그 둘이 없다고 막지 않는다.
    public static func unavailableReason(check: EnvCheck?) -> String? {
        guard let check = check else { return checkingText }
        guard let report = check.report else {
            let first = check.issues.first(where: { $0.severity == .error })?.message
                ?? check.issues.first?.message ?? "검사 결과 없음"
            return pythonUnusableText(first)
        }
        if !Interpreter.isAtLeast(report.pythonVersion, minPython) {
            return pythonTooOldText(report.pythonVersionText)
        }
        return nil
    }
}
