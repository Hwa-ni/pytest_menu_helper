// ResultPresentation.swift
// 팝오버 화면(5단계 결과 목록과 실패 상세)이 보여 줄 값을 만드는 순수 코드. AppKit·SwiftUI를 쓰지 않는다.
// 입력: 등록 정보(Registry), 환경 검사 결과(EnvCheck), 실행 상태(RunSnapshot), 사용자가 고른 프로젝트·환경 id.
// 출력: PopoverState. 화면은 이 값을 그대로 그리기만 하고 판정이나 건수 계산을 하지 않는다.
// 판정(성공·실패 등)은 여전히 Python 집계기가 정한 값(RunSummary)을 옮겨 쓴다. 여기서는 표시 문구와
// 링·건수·실패 목록처럼 "보여 주는 방법"만 정한다.
// 환경을 항상 목록(rows)으로 다루고 행마다 상태·진행을 따로 계산한다. 9단계부터 여러 환경이 동시에 돌고,
// 프로젝트 줄의 [모두 실행]/[모두 중지](projectRunAction)와 상세 아래 "환경 비교" 절(EnvComparison)도 여기서 채운다.
// 관리 동작용 값(행의 조치 줄·제거 막기 이유, 상세의 환경 정보, 프로젝트 제거 막기 이유)은
// ManagementPresentation의 함수로 만들어 여기서 함께 채운다. 그래서 팝오버는 PopoverState 하나만 보고 그린다.
// 6단계: 다른 터미널에서 실행한 pytest(외부 실행)도 같은 환경 행에 합쳐 보여 준다(사용자 결정 A, 2026-11-17).
// 행 문구는 "터미널 실행 중 3/5", 끝나면 "실패 1 · 터미널". 앱 실행과 터미널 실행 중 나중에 끝난 것이 마지막 결과다
// (RunSnapshot.merged). 터미널 실행은 앱이 제어하지 않으므로 ■가 없고 ▶는 켜 둔다.
// 등록하지 않은 Python으로 돌린 실행은 결과를 숨기고 팝오버 위 안내 한 줄(terminalNotice)만 보인다.
// 2026-12-02(사용자 요청 "확인 필요라고만 나오고 아래에 아무것도 없다"): 상세의 실패 목록 아래 "확인이 필요한 테스트 N" 절.
// skip·xfail·비엄격 xpass 테스트를 (상태, 이유)별 그룹으로 묶는다(AttentionGroup, attentionGroups). 판정과 관계없이 채운다.
// 10단계: 실패 항목(FailureEntry.target)에 에디터로 열 위치를 함께 담고, 끝난 결과의 시각(runFinishedAt)을 상세에 둔다.
// 열기 규칙과 안내 문구는 EditorOpening.swift.

import Foundation

/// 상태 점과 문구 색을 정하는 분류. 실제 색은 화면 쪽이 시스템 색으로 고른다(다크·라이트 대응).
public enum StatusTone: Equatable {
    /// 아직 실행하지 않음, 또는 건수 0 같은 중립 상태.
    case idle
    /// 환경 검사 중.
    case checking
    /// 실행 중(수집 대기 포함).
    case running
    /// 전체 통과.
    case passed
    /// 실패·오류·수집 오류·집계 오류 등 사용자가 원인을 봐야 하는 상태.
    case failed
    /// skip·xfail·중단·미완료처럼 성공도 실패도 아닌 상태.
    case attention
    /// 환경 문제로 실행할 수 없음.
    case unavailable
}

/// 세부 사항의 건수 한 줄(색 점 + 이름 + 수).
public struct CountItem: Equatable, Identifiable {
    /// 집계기 counts의 키(passed, failed, ...). 화면의 반복 식별자로도 쓴다.
    public var key: String
    public var label: String
    public var value: Int
    public var tone: StatusTone
    public var id: String { key }
    /// 0인 항목은 화면에서 흐리게 보여 준다.
    public var isZero: Bool { value == 0 }
}

/// 링 하나의 값. fraction이 nil이면 채우지 않은 빈 링(값을 모름)으로 그린다.
public struct RingModel: Equatable {
    /// 0~1. 범위를 벗어난 값은 만들 때 잘라 둔다.
    public var fraction: Double?
    /// 링 가운데 큰 글자.
    public var center: String
    /// 링 아래 작은 설명.
    public var caption: String

    public init(fraction: Double?, center: String, caption: String) {
        self.fraction = fraction.map { min(max($0, 0), 1) }
        self.center = center
        self.caption = caption
    }
}

/// 실패 상세의 한 묶음(단계 하나의 실패 또는 안내 문장).
public struct FailureSection: Equatable {
    /// 예: "call 단계", "수집 단계", "기록되지 않은 단계".
    public var title: String
    /// 한 줄 요약(예: "AssertionError: assert 200 == 500").
    public var message: String?
    /// traceback 전체. 고정폭 글꼴로 스크롤해 보여 준다.
    public var detail: String?
}

/// 실패한 테스트 목록의 한 줄과, 눌렀을 때 펼쳐 보여 줄 내용.
public struct FailureEntry: Equatable, Identifiable {
    /// 목록 안에서 유일한 값. 테스트는 "nodeid#반복 번호", 수집 오류는 "collect#순번".
    public var id: String
    /// 보여 줄 테스트 이름(반복 실행이면 "(2번째)"를 덧붙인다).
    public var title: String
    /// "실패", "오류", "미완료", "수집 오류".
    public var statusLabel: String
    public var tone: StatusTone
    /// "파일:줄". 실제 실패 위치를 우선하고, 없으면 테스트 정의 위치. 둘 다 없으면 nil.
    public var locationText: String?
    /// 접힌 상태에서 보여 줄 한 줄 요약.
    public var summary: String?
    public var sections: [FailureSection]
    /// 10단계: 눌러서 에디터로 열 위치(절대 경로·줄). locationText와 같은 우선순위로 고른다. 위치가 없으면 nil.
    public var target: EditorTarget? = nil
}

/// "확인이 필요한 테스트" 절의 한 그룹. 같은 상태(skip·xfail·xpass)와 같은 이유를 가진 테스트를 한 줄로 묶는다.
/// 화면은 summary를 한 줄로 그리고, 누르면 shownTitles와 moreText를 펼친다. 값은 attentionGroups가 만든다.
public struct AttentionGroup: Equatable, Identifiable {
    /// 상세 안에서 유일한 값. "상태=이유", 이유가 없으면 "상태#none".
    /// 이유 없음과 빈 이유를 다른 기호로 나누지 않으면 같은 그룹이 두 번 생길 때 id가 겹칠 수 있어 구분 기호를 다르게 둔다
    /// (실제로는 빈 이유를 nil로 바꾸므로 "상태=" 꼴은 생기지 않는다).
    public var id: String
    /// 집계기 status 값(skipped, xfailed, xpassed).
    public var status: String
    /// 세부 건수와 같은 표기(skip, xfail, xpass).
    public var statusLabel: String
    /// 세부 건수의 같은 항목과 같은 색 분류(.attention).
    public var tone: StatusTone
    /// 집계기가 준 이유. 없거나 빈 문자열이면 nil.
    public var reason: String?
    /// 화면에 보일 이유. reason이 nil이면 "이유 기록 없음".
    public var reasonText: String
    /// 그룹에 든 테스트 이름 전체(집계기가 준 순서, 반복 실행이면 "(2번째)"를 붙인다).
    public var titles: [String]
    /// 그룹 줄 문구: "<상태 라벨> <건수> · <이유>".
    public var summary: String

    /// 그룹에 든 테스트 수.
    public var count: Int { titles.count }
    /// 펼쳤을 때 실제로 그릴 이름(최대 ResultPresentation.attentionMaxShown개). 수천 건을 한 번에 그리면 팝오버가 느려진다.
    public var shownTitles: [String] { Array(titles.prefix(ResultPresentation.attentionMaxShown)) }
    /// 그리지 않은 이름이 있으면 "N건 더 있음", 없으면 nil.
    public var moreText: String? {
        let hidden = titles.count - ResultPresentation.attentionMaxShown
        return hidden > 0 ? "\(hidden)건 더 있음" : nil
    }
}

/// 선택한 환경의 상세(링 3개, 세부 건수, 실패 목록).
public struct EnvDetailModel: Equatable {
    public var envID: String
    /// 상세 맨 위 제목(예: "실패", "실행 중 3/5").
    public var headline: String
    public var tone: StatusTone
    /// 왼쪽 링: 진행률(끝난 테스트 / 수집 수).
    public var progressRing: RingModel
    /// 가운데 링: 통과율(통과 / 수집 수).
    public var passRing: RingModel
    /// 오른쪽: 소요 시간 문구. 실행 중이면 liveStartedAt으로 화면이 직접 갱신한다.
    public var elapsedText: String
    /// 실행 중일 때 시작 시각. 화면이 1초마다 경과 시간을 다시 그릴 때 쓴다. 끝난 실행은 nil.
    public var liveStartedAt: Date?
    /// 세부 건수. 집계 결과가 없으면(실행 중, 미완료, 오류) 비어 있다.
    public var counts: [CountItem]
    public var failures: [FailureEntry]
    /// 상세 아래에 보여 줄 안내 문장들(미실행 설명, 오류 내용, 실행 불가 이유 등).
    public var notes: [String]
    /// 상세 맨 위 환경 정보 줄(Python 경로, pytest·FastAPI·플러그인 버전). build가 채운다.
    /// detail()만 부르면 비어 있다(그 함수는 환경 등록 정보를 받지 않기 때문이다).
    public var info: [String] = []
    /// 실패 목록 아래 "확인이 필요한 테스트" 절의 그룹(xpass, xfail, skip 순). 해당 테스트가 없으면 비어 있고 절을 숨긴다.
    /// 끝난 실행(집계 결과가 있는 경우)에서만 채운다. 실행 중·미완료에는 테스트별 결과가 없다.
    public var attentionGroups: [AttentionGroup] = []
    /// 10단계: 이 결과가 정해진 시각. 실패 위치를 열 때 파일이 그 뒤에 수정됐는지 비교하는 기준이다.
    /// 끝난 실행에서만 채우고, 시각을 모르는 결과(테스트에서 만든 값 등)는 nil이라 비교하지 않는다.
    public var runFinishedAt: Date? = nil

    /// 절 제목 "확인이 필요한 테스트 N". N은 그룹에 든 테스트 수의 합(skipped + xfailed + xpassed). 그룹이 없으면 nil.
    public var attentionTitle: String? {
        let total = attentionGroups.reduce(0) { $0 + $1.count }
        return total > 0 ? "확인이 필요한 테스트 \(total)" : nil
    }
}

/// 환경 행 오른쪽 버튼.
public enum RowAction: Equatable {
    /// 실행(▶). enabled가 false면 꺼진 버튼으로 보여 준다.
    case run(enabled: Bool)
    /// 중지(■). 이미 중지하는 중이면 꺼진다.
    case stop(enabled: Bool)
}

/// 환경 목록의 한 줄.
public struct EnvRowModel: Equatable, Identifiable {
    /// 환경 id(PMHEnvironment.id).
    public var id: String
    public var name: String
    /// 예: "Python 3.13.18", 검사 전이면 "검사 중".
    public var versionText: String
    public var tone: StatusTone
    public var statusText: String
    /// 진행 바 값(0~1). nil이면 진행 바를 숨긴다. indeterminate가 true면 값 없이 움직이는 바를 그린다.
    public var progress: Double?
    public var indeterminate: Bool
    /// 진행 바 옆 "done/total". 진행 바가 없으면 nil.
    public var progressText: String?
    public var action: RowAction
    /// 버튼에 마우스를 올렸을 때 보여 줄 설명(꺼진 이유 등).
    public var actionHelp: String?
    public var isSelected: Bool
    /// 행 아래 조치 줄(문제 문장과 설치 명령). 검사 중이거나 준비됨이면 비어 있다.
    public var issues: [IssueLine] = []
    /// 이 환경을 지금 제거할 수 없는 이유(실행 중). nil이면 "⋯ > 환경 제거"를 켠다.
    public var removeBlockedReason: String? = nil
}

/// 9단계: 프로젝트 줄의 [모두 실행]/[모두 중지] 버튼(설계 3.1). 그 프로젝트에 앱 실행(차례 기다림 포함)이
/// 하나라도 있으면 같은 자리가 [모두 중지]가 된다.
public enum ProjectRunAction: Equatable {
    /// [모두 실행]. 검사 통과·플러그인 있는 환경만 시작한다. 실행할 환경이 없으면 꺼진다.
    case runAll(enabled: Bool, help: String)
    /// [모두 중지]. 이 프로젝트의 차례 기다림을 먼저 취소하고 실행 중인 환경을 멈춘다. 모두 중지하는 중이면 꺼진다.
    case stopAll(enabled: Bool, help: String)
}

/// 프로젝트 고르기 목록의 항목.
public struct ProjectOption: Equatable, Identifiable {
    public var id: UUID
    public var name: String
}

/// 팝오버 전체 상태.
public struct PopoverState: Equatable {
    public var projects: [ProjectOption]
    public var selectedProjectID: UUID?
    public var rows: [EnvRowModel]
    public var selectedEnvID: String?
    public var detail: EnvDetailModel?
    /// 프로젝트나 환경이 없을 때 보여 줄 안내. 있으면 목록 대신 이 문장을 보여 준다.
    public var emptyMessage: String?
    /// 선택한 프로젝트 폴더 경로(머리 아래 작은 글씨). 프로젝트가 없으면 nil.
    public var selectedProjectPath: String? = nil
    /// 선택한 프로젝트를 지금 제거할 수 없는 이유(그 프로젝트의 환경이 실행 중). nil이면 제거할 수 있다.
    public var projectRemoveBlockedReason: String? = nil
    /// 선택한 프로젝트에서 등록하지 않은 Python 환경의 pytest를 감지했을 때 팝오버 위에 보일 안내. 없으면 nil.
    public var terminalNotice: String? = nil
    /// 선택한 프로젝트 폴더가 없을 때 프로젝트 줄에 보일 오류 문장(8단계). 있으면 [폴더 다시 지정]도 보인다.
    public var projectFolderError: String? = nil
    /// 9단계: 프로젝트 줄의 [모두 실행]/[모두 중지]. 환경이 없는 프로젝트면 nil(버튼을 숨긴다).
    public var projectRunAction: ProjectRunAction? = nil
    /// 9단계: 선택한 환경 상세 아래 "환경 비교" 절. 프로젝트에 결과가 있는 환경이 2개 미만이면 nil(절을 숨긴다).
    public var comparison: EnvComparisonModel? = nil

    /// 빈 상태(프로젝트 없음). 화면 쪽 뷰 모델의 첫 값으로 쓴다.
    public static let empty = PopoverState(projects: [], selectedProjectID: nil, rows: [], selectedEnvID: nil,
                                           detail: nil, emptyMessage: nil)
}

/// 팝오버 값을 만드는 함수 모음. 모두 입력만 보고 결과를 돌려주는 순수 함수다.
public enum ResultPresentation {
    /// 세부 사항에 보여 줄 건수 키와 이름·색. 순서도 화면 순서다.
    /// 미실행(not_run)은 결과가 아니라 "시작 못 함"이라 중립 색, 미완료는 판정이 없는 상태라 주의 색을 쓴다.
    static let countOrder: [(key: String, label: String, tone: StatusTone)] = [
        ("passed", "통과", .passed), ("failed", "실패", .failed), ("error", "오류", .failed),
        ("skipped", "skip", .attention), ("xfailed", "xfail", .attention), ("xpassed", "xpass", .attention),
        ("not_run", "미실행", .idle), ("incomplete", "미완료", .attention),
    ]

    // MARK: 건수

    /// 세부 사항 건수 목록을 만든다. 집계기가 주지 않은 키는 0으로 본다.
    /// - Parameter counts: 집계기 JSON의 counts.
    /// - Returns: countOrder 순서의 8개 항목(0인 항목도 빠뜨리지 않는다. 화면이 흐리게 보여 준다).
    public static func countItems(_ counts: [String: Int]) -> [CountItem] {
        countOrder.map { CountItem(key: $0.key, label: $0.label, value: counts[$0.key] ?? 0, tone: $0.tone) }
    }

    /// 수집 수. 집계기는 수집 수를 따로 주지 않으므로 상태별 건수를 모두 더한다.
    /// 테스트 결과(tests)와 미실행(not_run)은 겹치지 않으므로(집계기 규칙) 합이 곧 수집 수다.
    /// 같은 nodeid가 반복 수집되면 반복마다 1건으로 센다(pytest 터미널 요약과 같은 방식).
    public static func collectedTotal(_ counts: [String: Int]) -> Int {
        countOrder.reduce(0) { $0 + (counts[$1.key] ?? 0) }
    }

    /// 끝난 테스트 수. 미실행(시작 못 함)과 미완료(일부 단계만 보고됨)를 뺀다.
    public static func finishedCount(_ counts: [String: Int]) -> Int {
        collectedTotal(counts) - (counts["not_run"] ?? 0) - (counts["incomplete"] ?? 0)
    }

    // MARK: 링과 시간

    /// 진행률 링. total이 nil(수집 전)이거나 0이면 값을 채우지 않는다(0으로 나누지 않기 위함).
    public static func progressRing(done: Int, total: Int?) -> RingModel {
        guard let total = total else { return RingModel(fraction: nil, center: "\(done)/?", caption: "진행") }
        return RingModel(fraction: total > 0 ? Double(done) / Double(total) : nil,
                         center: "\(done)/\(total)", caption: "진행")
    }

    /// 통과율 링(통과 / 수집 수). 수집 수가 0이면 "—".
    /// 반올림 때문에 통과가 1건 모자란데 "100%"로 보이지 않도록, 전부 통과가 아니면 99%에서 멈춘다.
    public static func passRing(passed: Int, total: Int) -> RingModel {
        guard total > 0 else { return RingModel(fraction: nil, center: "—", caption: "통과 0/0") }
        let fraction = Double(passed) / Double(total)
        var percent = Int((fraction * 100).rounded())
        if passed < total { percent = min(percent, 99) }
        return RingModel(fraction: fraction, center: "\(percent)%", caption: "통과 \(passed)/\(total)")
    }

    /// 값을 모를 때 쓰는 빈 링.
    public static func emptyRing(caption: String) -> RingModel {
        RingModel(fraction: nil, center: "—", caption: caption)
    }

    /// 소요 시간 문구. 10초 미만은 소수 1자리, 1분 미만은 초, 1시간 미만은 분·초, 그 이상은 시간·분.
    /// - Parameter seconds: 초. 음수(시계 보정 등)는 0으로 본다.
    public static func formatElapsed(_ seconds: TimeInterval) -> String {
        let s = max(seconds, 0)
        if s < 10 { return String(format: "%.1f초", s) }
        let whole = Int(s)
        if whole < 60 { return "\(whole)초" }
        if whole < 3600 { return "\(whole / 60)분 \(whole % 60)초" }
        return "\(whole / 3600)시간 \((whole % 3600) / 60)분"
    }

    // MARK: 행 상태 문구

    /// 끝난 실행의 행 문구와 색.
    /// 실패 수는 실패(failed)와 오류(error)를 합친다. 둘 다 사용자가 고쳐야 하는 결과이기 때문이다.
    public static func outcomeStatus(_ outcome: RunOutcome) -> (text: String, tone: StatusTone) {
        switch outcome {
        case .finished(let s):
            switch s.verdict {
            case "passed": return ("통과", .passed)
            case "failed": return ("실패 \((s.counts["failed"] ?? 0) + (s.counts["error"] ?? 0))", .failed)
            case .some: return ("확인 필요", .attention)
            case nil:
                switch s.state {
                case "collection_error": return ("수집 오류", .failed)
                case "no_tests": return ("테스트 없음", .attention)
                case "interrupted": return ("중단됨", .attention)
                case "incomplete": return ("미완료", .attention)
                default: return (s.title, .attention)
                }
            }
        case .incomplete(_, let stopped, _, _): return (stopped ? "미완료 · 중지함" : "미완료", .attention)
        case .collectionFailed: return ("수집 실패", .failed)
        case .aggregationFailed, .eventsMixed: return ("집계 오류", .failed)
        case .launchFailed: return ("실행 오류", .failed)
        }
    }

    /// 끝난 실행의 진행 값(끝난 수, 수집 수). 집계 결과나 미완료 기록이 없으면 nil.
    static func outcomeProgress(_ outcome: RunOutcome) -> (done: Int, total: Int?)? {
        switch outcome {
        case .finished(let s): return (finishedCount(s.counts), collectedTotal(s.counts))
        case .incomplete(_, _, let done, let total): return (done, total)
        default: return nil
        }
    }

    /// 환경 한 줄을 만든다.
    /// - Parameters:
    ///   - env: 환경 등록 정보.
    ///   - check: 검사 결과. nil이면 검사 중.
    ///   - snapshot: 실행 상태. 9단계부터 다른 환경이 실행 중이어도 ▶는 켜 둔다.
    ///     동시 실행 수(snapshot.runLimit)가 다 찼을 때만 실행 중이 아닌 환경의 ▶를 끈다.
    ///   - selected: 이 행이 선택됐는지.
    /// 문구 우선순위: 이 환경 실행 중 > 검사 중 > 실행 불가 > 마지막 결과 > 실행 전.
    /// 실행 불가를 마지막 결과보다 앞에 두는 이유: 지금 누를 수 없는 이유가 지난 결과보다 먼저 필요하다
    /// (지난 결과는 상세에서 그대로 볼 수 있다).
    public static func row(env: PMHEnvironment, check: EnvCheck?, snapshot: RunSnapshot, selected: Bool) -> EnvRowModel {
        let versionText = check.map { c in c.pythonVersionText.map { "Python \($0)" } ?? "Python -" } ?? "검사 중"
        var row = EnvRowModel(id: env.id, name: env.name, versionText: versionText, tone: .idle,
                              statusText: "실행 전", progress: nil, indeterminate: false, progressText: nil,
                              action: .run(enabled: false), actionHelp: nil, isSelected: selected)
        // 조치 줄과 제거 막기는 실행 중 여부와 상관없이 채운다(실행 중 행에서도 "⋯ > 환경 제거"가 꺼져 보여야 한다).
        row.issues = ManagementPresentation.issueLines(check)
        row.removeBlockedReason = ManagementPresentation.environmentRemovalBlockedReason(
            envID: env.id, activeEnvIDs: snapshot.runningEnvIDs)
        // 차례 기다림(9단계 3.1): 프로세스가 없어 진행 바를 그리지 않고(회색 문구, tone idle), ■는 대기 취소다.
        if let active = snapshot.actives[env.id], active.isQueued {
            row.tone = .idle
            row.action = .stop(enabled: true)
            row.actionHelp = "차례 기다림을 취소합니다."
            row.statusText = activeStatusText(active)
            return row
        }
        if let active = snapshot.actives[env.id] {
            row.tone = .running
            row.action = .stop(enabled: !active.stopping)
            row.actionHelp = active.stopping ? "중지하는 중입니다." : "실행을 중지합니다."
            switch active.phase {
            case .waitingForEvents, .queued:
                // .queued는 위에서 이미 돌아갔다. switch를 빠짐없이 쓰려고 같은 줄에 둔다.
                row.indeterminate = true
            case .running(let done, let total):
                if let total = total, total > 0 {
                    row.progress = min(Double(done) / Double(total), 1)
                    row.progressText = "\(done)/\(total)"
                } else {
                    // 수집이 끝나기 전에는 전체 수를 모른다. 값 없이 움직이는 바로 보여 준다.
                    row.indeterminate = true
                }
            }
            row.statusText = activeStatusText(active)
            return row
        }
        let reason = RunEligibility.reason(for: check)
        // 9단계: "다른 환경이 실행 중"은 더 이상 막는 이유가 아니다. 앱 전체 동시 실행 수가 다 찼을 때만 끈다.
        // 실행 불가 이유(reason)를 먼저 보이는 이유: 자리가 나도 이 환경은 여전히 누를 수 없기 때문이다.
        let busy = snapshot.isAtRunLimit
        row.action = .run(enabled: reason == nil && !busy)
        row.actionHelp = reason ?? (busy ? "동시 실행은 \(snapshot.runLimit)개까지입니다." : "pytest를 실행합니다.")
        // 터미널 실행 중: 앱 실행 다음으로 앞선다(지금 실제로 돌고 있는 것이 지난 결과·검사 상태보다 중요하다).
        // ▶는 위에서 정한 그대로 둔다. 앱이 그 프로세스를 띄우지 않았으므로 ■(중지)는 없다.
        if let ext = snapshot.external[env.id] {
            row.tone = ext.statusKnown ? .running : .attention
            if case .running(let done, let total) = ext.phase, let total = total, total > 0 {
                row.progress = min(Double(done) / Double(total), 1)
                row.progressText = "\(done)/\(total)"
            } else {
                row.indeterminate = ext.statusKnown
            }
            row.statusText = externalStatusText(ext)
            if reason == nil && !busy {
                row.actionHelp = "pytest를 앱에서 실행합니다. 터미널에서 실행 중인 pytest는 앱에서 중지할 수 없습니다."
            }
            return row
        }
        if check == nil {
            row.tone = .checking
            row.statusText = "환경 검사 중"
        } else if let reason = reason {
            row.tone = .unavailable
            // 이유가 바로 아래 조치 줄과 같은 문장이면 두 번 보이지 않게 짧게 가리킨다(4단계 메뉴와 같은 규칙).
            // 조치 줄에 없는 이유는 그대로 적는다. 빠뜨리면 왜 ▶가 꺼졌는지 알 수 없다.
            // 전체 이유는 ▶ 버튼 도움말(actionHelp)에 그대로 남는다.
            let listedBelow = !row.issues.isEmpty && (check?.issues.contains { reason.contains($0.message) } ?? false)
            row.statusText = listedBelow ? "실행 불가: 아래 문제를 먼저 해결하세요." : "실행 불가: \(reason)"
        } else if let outcome = snapshot.results[env.id] {
            row.tone = outcomeStatus(outcome).tone
            row.statusText = resultStatusText(outcome, source: snapshot.sources[env.id])
        }
        // 실행 불가여도 지난 결과의 진행 바는 보여 준다(무엇이 얼마나 돌았는지는 여전히 사실이다).
        if let outcome = snapshot.results[env.id], let p = outcomeProgress(outcome), let total = p.total, total > 0 {
            row.progress = min(Double(p.done) / Double(total), 1)
            row.progressText = "\(p.done)/\(total)"
        }
        return row
    }

    /// 앱이 실행 중인 환경의 행 문구. 예: "수집 대기", "실행 중 2/5", "중지하는 중…".
    /// 7단계 캐릭터 아래 글씨도 이 함수를 써서 행과 같은 문구가 된다(CharacterPresentation).
    public static func activeStatusText(_ active: ActiveRun) -> String {
        active.stopping ? "중지하는 중…" : active.phase.text
    }

    /// 끝난 실행의 행 문구. 예: "통과", "실패 1", "중단됨 · 터미널".
    /// - Parameters: outcome(마지막 결과), source(결과 출처, nil이면 앱 실행).
    /// 터미널에서 실행한 결과면 출처를 붙인다. 앱 결과로 오해하면 "앱에서 돌렸더니 실패"로 읽힌다.
    /// 7단계 캐릭터 아래 글씨도 이 함수를 쓴다.
    public static func resultStatusText(_ outcome: RunOutcome, source: RunSource?) -> String {
        let text = outcomeStatus(outcome).text
        return source == .terminal ? "\(text) · 터미널" : text
    }

    /// 진행 중인 터미널 실행의 문구.
    /// pid로 살아 있음을 확인했으면 "터미널 실행 중 3/5", 확인할 수 없으면(구버전 플러그인) "터미널 실행 · 상태 확인 불가".
    /// 확인 불가를 "실행 중"이라고 쓰지 않는 이유: 이미 끝났을 수도 있다. 시간이 지났다고 실패로 바꾸지도 않는다.
    public static func externalStatusText(_ ext: ExternalActive) -> String {
        if ext.statusKnown { return "터미널 " + ext.phase.text }
        if case .running(let done, let total) = ext.phase, let total = total {
            return "터미널 실행 · 상태 확인 불가 (\(done)/\(total))"
        }
        return "터미널 실행 · 상태 확인 불가"
    }

    /// 등록하지 않은 환경의 실행 안내. 선택한 프로젝트의 가장 최근 1건만, 그 환경이 이미 등록됐으면 보이지 않는다.
    /// - Parameters:
    ///   - project: 선택한 프로젝트.
    ///   - unregistered: 감시기가 모은 최근 미등록 환경 실행(최신이 앞).
    ///   - checks: 환경 검사 결과. 검사 결과의 prefix가 안내 경로와 같으면 이미 등록된 것으로 본다.
    ///   - home: 경로 앞의 홈 폴더를 "~"로 줄일 때 쓴다.
    public static func terminalNotice(project: Project, unregistered: [UnregisteredRun], checks: [String: EnvCheck],
                                      home: String = NSHomeDirectory()) -> String? {
        let registered = Set(project.environments.compactMap { checks[$0.id]?.report?.prefix })
        guard let run = unregistered.first(where: { $0.projectID == project.id && !registered.contains($0.environmentPath) })
        else { return nil }
        var path = run.environmentPath
        if !home.isEmpty, PathTools.isInside(path, folder: home) { path = "~" + path.dropFirst(home.count) }
        return "등록하지 않은 Python 환경(\(path))에서 실행한 pytest를 감지했습니다. \"+ 환경 추가\"로 등록하면 결과가 보입니다."
    }

    // MARK: 실패 목록

    /// "파일:줄" 문구. 경로가 root 아래면 root 기준 상대 경로로 줄인다.
    /// - Returns: 경로가 없으면 nil. 줄 번호가 없으면 파일만.
    public static func locationText(path: String?, line: Int?, root: String?) -> String? {
        guard let path = path, !path.isEmpty else { return nil }
        var shown = path
        if let root = root, !root.isEmpty {
            // 끝에 "/"를 붙여 비교한다. 붙이지 않으면 "/a/proj"가 "/a/project/x.py"의 앞부분으로 잘못 맞는다.
            let prefix = root.hasSuffix("/") ? root : root + "/"
            if path.hasPrefix(prefix) { shown = String(path.dropFirst(prefix.count)) }
        }
        return line.map { "\(shown):\($0)" } ?? shown
    }

    /// 실패 목록을 만든다: 수집 오류 먼저, 그다음 failed·error·incomplete 테스트를 집계기가 준 순서대로.
    /// incomplete를 넣는 이유: 일부 단계만 기록된 테스트는 결과가 확정되지 않아 사용자가 확인해야 한다.
    /// skip·xfail은 넣지 않는다(의도한 결과라 원인 확인 대상이 아니다).
    public static func failureEntries(_ summary: RunSummary) -> [FailureEntry] {
        let root = summary.projectRoot
        var entries: [FailureEntry] = []
        for (i, record) in summary.collectionErrors.enumerated() {
            let f = record.failure
            entries.append(FailureEntry(
                id: "collect#\(i)", title: record.nodeid ?? "(수집 대상 불명)", statusLabel: "수집 오류", tone: .failed,
                locationText: locationText(path: f?.path, line: f?.line, root: root),
                summary: f?.message,
                sections: [FailureSection(title: "수집 단계", message: f?.message, detail: f?.detail)],
                target: EditorTarget.choose(failure: SourceLocation(path: f?.path, line: f?.line), definition: nil)))
        }
        let labels: [String: String] = ["failed": "실패", "error": "오류", "incomplete": "미완료"]
        for test in summary.tests {
            guard let label = labels[test.status] else { continue }
            let failures = test.failures
            var sections = failures.map { FailureSection(title: "\($0.phase) 단계", message: $0.failure.message, detail: $0.failure.detail) }
            var summaryLine = failures.first?.failure.message
            if test.status == "incomplete" {
                let missing = test.missingPhases
                let text = missing.isEmpty
                    ? "판정을 확정하지 못했습니다."
                    : "기록되지 않은 단계: \(missing.joined(separator: ", ")). 강제 종료 등으로 끊겼을 수 있습니다."
                sections.append(FailureSection(title: "미완료 이유", message: text, detail: nil))
                if summaryLine == nil { summaryLine = text }
            }
            // 실제 실패 위치를 우선한다. 테스트 정의 위치와 다를 수 있고, 원인은 실패 위치에 있다.
            let first = failures.first?.failure
            let location = first?.path != nil
                ? locationText(path: first?.path, line: first?.line, root: root)
                : locationText(path: test.location?.path, line: test.location?.line, root: root)
            let title = test.occurrence > 1 ? "\(test.nodeid) (\(test.occurrence)번째)" : test.nodeid
            entries.append(FailureEntry(id: "\(test.nodeid)#\(test.occurrence)", title: title, statusLabel: label,
                                        tone: test.status == "incomplete" ? .attention : .failed,
                                        locationText: location, summary: summaryLine, sections: sections,
                                        target: EditorTarget.choose(
                                            failure: first.map { SourceLocation(path: $0.path, line: $0.line) },
                                            definition: test.location)))
        }
        return entries
    }

    // MARK: 확인이 필요한 테스트

    /// 그룹 하나를 펼쳤을 때 그리는 최대 테스트 이름 수. 넘으면 "N건 더 있음" 한 줄로 줄인다(환경 비교의 maxRows와 같은 값).
    public static let attentionMaxShown = 50

    /// 이유가 없을 때 그룹 줄에 쓰는 문구.
    public static let attentionNoReasonText = "이유 기록 없음"

    /// 그룹으로 묶을 상태의 화면 순서. xpass를 맨 앞에 두는 이유: 실패할 줄 알았는데 통과한 것이라 표시를 지워야 할
    /// 가능성이 가장 크다. 그다음 xfail(알려진 문제), skip 순.
    static let attentionStatusOrder = ["xpassed", "xfailed", "skipped"]

    /// skip·xfail·비엄격 xpass 테스트를 (상태, 이유)별 그룹으로 묶는다.
    /// - Parameter summary: 집계기 결과. tests[]의 status와 reason만 본다(판정은 다시 하지 않는다).
    ///   엄격한 xpass는 집계기가 status "failed"로 주므로 실패 목록에 있고 여기에는 들어오지 않는다.
    /// - Returns: xpass, xfail, skip 순. 같은 상태 안에서는 건수가 많은 그룹 먼저, 같으면 이유 문구 순.
    ///   해당 테스트가 없으면 빈 배열(화면이 절을 숨긴다).
    /// 이유가 nil이거나 공백뿐이면 "이유 기록 없음" 그룹에 넣는다. 빈 문자열을 따로 두면 "skip 3 · " 같은 빈 줄이 생긴다.
    /// 이유 비교는 문자열 그대로 한다(앞뒤 공백만 뗀다). 대소문자나 숫자가 다른 이유를 합치면 다른 원인이 한 줄로 섞인다.
    public static func attentionGroups(_ summary: RunSummary) -> [AttentionGroup] {
        // 그룹 키 → (이유, 이름 목록). 첫 등장 순서는 정렬로 다시 정하므로 따로 기억하지 않는다.
        var buckets: [String: (status: String, reason: String?, titles: [String])] = [:]
        for test in summary.tests where attentionStatusOrder.contains(test.status) {
            let trimmed = test.reason?.trimmingCharacters(in: .whitespacesAndNewlines)
            let reason = (trimmed?.isEmpty ?? true) ? nil : trimmed
            let key = reason.map { "\(test.status)=\($0)" } ?? "\(test.status)#none"
            // 실패 목록과 같은 이름 규칙. 반복 실행에서 같은 nodeid가 여러 번 나와도 어느 회차인지 알 수 있게 한다.
            let title = test.occurrence > 1 ? "\(test.nodeid) (\(test.occurrence)번째)" : test.nodeid
            buckets[key, default: (test.status, reason, [])].titles.append(title)
        }
        let groups = buckets.map { key, value -> AttentionGroup in
            // 라벨과 색은 세부 건수(countOrder)에서 가져온다. 따로 적으면 두 곳의 표기가 어긋날 수 있다.
            let meta = countOrder.first { $0.key == value.status }
            let label = meta?.label ?? value.status
            let reasonText = value.reason ?? attentionNoReasonText
            return AttentionGroup(id: key, status: value.status, statusLabel: label, tone: meta?.tone ?? .attention,
                                  reason: value.reason, reasonText: reasonText, titles: value.titles,
                                  summary: "\(label) \(value.titles.count) · \(reasonText)")
        }
        return groups.sorted { a, b in
            let ra = attentionStatusOrder.firstIndex(of: a.status) ?? attentionStatusOrder.count
            let rb = attentionStatusOrder.firstIndex(of: b.status) ?? attentionStatusOrder.count
            if ra != rb { return ra < rb }
            if a.count != b.count { return a.count > b.count }
            // 마지막으로 id까지 비교해 순서를 완전히 고정한다(딕셔너리 순회 순서는 실행마다 달라질 수 있다).
            return (a.reasonText, a.id) < (b.reasonText, b.id)
        }
    }

    // MARK: 상세

    /// 선택한 환경의 상세를 만든다.
    /// - Parameters:
    ///   - envID: 환경 id.
    ///   - active: 이 환경이 실행 중이면 그 실행. 다른 환경의 실행이면 nil을 넘긴다.
    ///   - outcome: 이 환경의 마지막 결과(없으면 nil).
    ///   - elapsed: 마지막 실행의 소요 시간(초).
    ///   - blockedReason: 실행할 수 없는 이유(RunEligibility). 있으면 안내에 덧붙인다.
    /// 실행 중에는 진행률만 보여 준다. 건수와 판정은 Swift가 세지 않고 끝난 뒤 집계기 결과로 보여 준다
    /// (판정 규칙을 Swift에 옮기지 않는다는 4단계 결정을 따른다).
    ///   - external: 이 환경에서 진행 중인 터미널 실행(없으면 nil). 앱 실행 중이면 앱 실행을 먼저 보여 준다.
    ///   - source: 마지막 결과의 출처. 터미널이면 안내 첫 줄에 적는다.
    ///   - terminalNote: 터미널 실행 감지 조건 안내(ManagementPresentation.terminalDetectionNote). 맨 끝에 붙인다.
    ///   - finishedAt: 마지막 결과가 정해진 시각(RunSnapshot.finishedAt). 끝난 실행의 runFinishedAt이 된다.
    public static func detail(envID: String, active: ActiveRun?, outcome: RunOutcome?,
                              elapsed: TimeInterval?, blockedReason: String?,
                              external: ExternalActive? = nil, source: RunSource? = nil,
                              terminalNote: String? = nil, finishedAt: Date? = nil) -> EnvDetailModel {
        var model = EnvDetailModel(envID: envID, headline: "아직 실행하지 않았습니다", tone: .idle,
                                   progressRing: emptyRing(caption: "진행"), passRing: emptyRing(caption: "통과율"),
                                   elapsedText: "—", liveStartedAt: nil, counts: [], failures: [], notes: [])
        if let active = active {
            model.headline = active.stopping ? "중지하는 중… (\(active.phase.text))" : active.phase.text
            model.tone = .running
            switch active.phase {
            case .queued:
                // 아직 띄우지 않았다. 진행 링은 빈 채로 두고 왜 기다리는지 적는다.
                model.tone = .idle
                model.notes = ["동시 실행 수가 다 차서 차례를 기다립니다. 앞 실행이 끝나면 자동으로 시작합니다."]
                return model
            case .waitingForEvents: model.progressRing = progressRing(done: 0, total: nil)
            case .running(let done, let total): model.progressRing = progressRing(done: done, total: total)
            }
            model.liveStartedAt = active.startedAt
            model.notes = ["건수와 실패 목록은 실행이 끝난 뒤 집계 결과로 보여 줍니다."]
            if external != nil { model.notes.append("같은 환경에서 터미널 실행도 진행 중입니다. 끝나면 나중에 끝난 쪽이 결과로 보입니다.") }
            return model
        }
        if let ext = external {
            model.headline = externalStatusText(ext)
            model.tone = ext.statusKnown ? .running : .attention
            if case .running(let done, let total) = ext.phase { model.progressRing = progressRing(done: done, total: total) }
            model.liveStartedAt = ext.startedAt
            let pid = ext.pid.map { "(pid \($0))" } ?? ""
            model.notes = ["다른 터미널에서 시작한 실행입니다\(pid). 앱에서 중지할 수 없습니다.",
                           "건수와 실패 목록은 실행이 끝난 뒤 집계 결과로 보여 줍니다."]
            if !ext.statusKnown {
                model.notes.append("플러그인이 0.3.0보다 오래되어 끝났는지 확인할 수 없습니다. 종료 기록이 오면 결과로 바뀌고, 오지 않으면 이 상태로 남습니다.")
            }
            if let reason = blockedReason { model.notes.append("앱 실행 불가: \(reason)") }
            return model
        }
        if let elapsed = elapsed { model.elapsedText = formatElapsed(elapsed) }
        if let outcome = outcome {
            let status = outcomeStatus(outcome)
            model.tone = status.tone
            if source == .terminal { model.notes.append("다른 터미널에서 실행한 결과입니다.") }
            switch outcome {
            case .finished(let s):
                model.headline = s.title
                let total = collectedTotal(s.counts)
                model.progressRing = progressRing(done: finishedCount(s.counts), total: total)
                model.passRing = passRing(passed: s.counts["passed"] ?? 0, total: total)
                model.counts = countItems(s.counts)
                model.failures = failureEntries(s)
                model.runFinishedAt = finishedAt
                // 판정과 관계없이 채운다. 실패가 있는 실행에서도 skip·xfail이 함께 있으면 실패 목록 아래에 보인다.
                model.attentionGroups = attentionGroups(s)
                if let n = s.counts["not_run"], n > 0 {
                    model.notes.append("미실행 \(n)건: 중지나 -x 등으로 시작하지 못한 테스트입니다.")
                }
            case .incomplete(let termination, _, let done, let total):
                model.headline = outcome.title
                model.progressRing = progressRing(done: done, total: total)
                if termination == .unknown {
                    model.notes.append("종료 기록 없이 pytest 프로세스가 끝났습니다(강제 종료, 터미널 닫기 등). 판정하지 않았고 건수는 집계하지 않았습니다.")
                } else {
                    model.notes.append("종료 기록이 없어 판정하지 않았습니다(중지·강제 종료 등). 건수는 집계하지 않았습니다.")
                }
            default:
                model.headline = outcome.title
                if let d = outcome.detail { model.notes.append(d) }
            }
        } else {
            model.notes.append("▶를 눌러 실행하세요. 결과는 앱을 다시 시작하면 사라집니다.")
        }
        if let reason = blockedReason { model.notes.append("실행 불가: \(reason)") }
        if let note = terminalNote { model.notes.append(note) }
        return model
    }

    // MARK: [모두 실행]·[모두 중지] (9단계)

    /// [모두 실행]이 시작할 환경. 검사가 끝났고 실행 불가 이유(RunEligibility)가 없는 환경만, 등록 순서대로.
    /// 화면의 버튼 상태와 AppDelegate의 실제 시작이 같은 함수를 써서, 화면이 켜 둔 환경과 시작하는 환경이 어긋나지 않는다.
    /// 플러그인 누락 등으로 빠진 환경은 그 행에 이유가 그대로 보인다(독립 처리, 설계 3.1).
    public static func runAllTargets(project: Project, checks: [String: EnvCheck]) -> [PMHEnvironment] {
        project.environments.filter { env in checks[env.id].map { RunEligibility.reason(for: $0) == nil } ?? false }
    }

    /// 프로젝트 줄 버튼 값.
    /// - Parameters: project(선택한 프로젝트), checks(검사 결과), snapshot(실행 상태).
    /// - Returns: 환경이 없으면 nil. 이 프로젝트에 앱 실행이나 차례 기다림이 있으면 [모두 중지], 아니면 [모두 실행].
    /// [모두 실행]은 동시 실행 수가 다 차도 켜 둔다. 넘치는 환경은 차례를 기다렸다가 시작하기 때문이다(7절 결정 2).
    /// 터미널 실행은 앱이 멈출 수 없어 [모두 중지] 판단에 넣지 않는다.
    public static func projectRunAction(project: Project, checks: [String: EnvCheck],
                                        snapshot: RunSnapshot) -> ProjectRunAction? {
        guard !project.environments.isEmpty else { return nil }
        let mine = project.environments.compactMap { snapshot.actives[$0.id] }
        if !mine.isEmpty {
            // 대기 취소는 언제든 할 수 있고, 실행 중인 것은 이미 중지하는 중이면 다시 누를 이유가 없다.
            let canStop = mine.contains { $0.isQueued || !$0.stopping }
            return .stopAll(enabled: canStop, help: canStop
                            ? "이 프로젝트의 실행을 모두 중지합니다. 차례를 기다리는 환경은 취소합니다."
                            : "중지하는 중입니다.")
        }
        let targets = runAllTargets(project: project, checks: checks)
        guard !targets.isEmpty else {
            return .runAll(enabled: false, help: "실행할 수 있는 환경이 없습니다. 각 환경 행의 문제를 먼저 해결하세요.")
        }
        var help = "실행할 수 있는 \(targets.count)개 환경을 함께 실행합니다. 동시 실행은 \(snapshot.runLimit)개까지이고 넘치면 차례를 기다립니다."
        let skipped = project.environments.filter { env in !targets.contains { $0.id == env.id } }.map(\.name)
        if !skipped.isEmpty { help += " 건너뜀: \(skipped.joined(separator: ", "))(행의 이유 참고)" }
        return .runAll(enabled: true, help: help)
    }

    // MARK: 팝오버 전체

    /// 팝오버 전체 상태를 만든다.
    /// - Parameters:
    ///   - registry: 등록한 프로젝트·환경.
    ///   - checks: 환경 id → 검사 결과(없으면 검사 중).
    ///   - snapshot: 실행 상태.
    ///   - preferredProjectID·preferredEnvID: 사용자가 고른 값. 없거나 지금 목록에 없으면 기본값을 쓴다.
    ///   - missingFolders: 폴더가 없는 프로젝트 id(ProjectFolderCheck.missing). 기본값은 빈 집합(모두 있음).
    /// 기본 선택: 프로젝트는 실행 중인 환경이 있는 프로젝트, 없으면 결과가 가장 최근에 정해진 환경의 프로젝트, 없으면 첫 프로젝트.
    /// 환경은 그 프로젝트에서 실행 중인 환경, 없으면 결과가 가장 최근에 정해진 환경, 없으면 첫 환경.
    /// 이 기본값은 고른 값이 없거나 등록에서 사라졌을 때만 쓴다. 지난 선택을 남길지와 실행 중인 환경이 이기는지는 SelectionMemory가 정한다.
    public static func build(registry: Registry, checks: [String: EnvCheck], snapshot: RunSnapshot,
                             preferredProjectID: UUID?, preferredEnvID: String?,
                             missingFolders: Set<UUID> = []) -> PopoverState {
        let options = registry.projects.map { ProjectOption(id: $0.id, name: $0.name) }
        var state = PopoverState(projects: options, selectedProjectID: nil, rows: [], selectedEnvID: nil,
                                 detail: nil, emptyMessage: nil)
        guard !registry.projects.isEmpty else {
            state.emptyMessage = "등록한 프로젝트가 없습니다. \"프로젝트 추가\"를 눌러 pytest를 쓸 폴더를 고르세요."
            return state
        }
        // 동시 실행 중이면 가장 나중에 시작한 앱 실행을 기본 선택 기준으로 쓴다(차례 기다림은 뺀다).
        let activeEnv = snapshot.latestActive?.envID
        // 기본 선택에 쓸 "지금 돌고 있는" 환경: 앱 실행이 먼저, 없으면 가장 나중에 시작한 터미널 실행.
        let liveEnv = DefaultSelection.liveEnvID(snapshot)
        let allEnvs = registry.projects.flatMap(\.environments)
        let lastFinished = DefaultSelection.lastFinishedEnvID(in: allEnvs, snapshot)
        let project = registry.projects.first { $0.id == preferredProjectID }
            ?? registry.projects.first { p in p.environments.contains { $0.id == liveEnv } }
            ?? registry.projects.first { p in p.environments.contains { $0.id == lastFinished } }
            ?? registry.projects[0]
        state.selectedProjectID = project.id
        state.selectedProjectPath = project.path
        // 폴더 없음은 환경 목록보다 먼저 정한다. 환경이 없는 프로젝트(아래 조기 반환)에서도 보여야 한다.
        state.projectFolderError = missingFolders.contains(project.id) ? ProjectFolderCheck.missingMessage : nil
        state.projectRemoveBlockedReason = ManagementPresentation.projectRemovalBlockedReason(project, activeEnvIDs: snapshot.runningEnvIDs)
        state.projectRunAction = projectRunAction(project: project, checks: checks, snapshot: snapshot)
        state.terminalNotice = terminalNotice(project: project, unregistered: snapshot.unregistered, checks: checks)
        guard !project.environments.isEmpty else {
            state.emptyMessage = "이 프로젝트에 환경이 없습니다. \"+ 환경 추가\"를 눌러 Python을 고르세요."
            return state
        }
        let env = project.environments.first { $0.id == preferredEnvID }
            ?? project.environments.first { $0.id == activeEnv }
            ?? project.environments.first { $0.id == liveEnv }
            ?? DefaultSelection.lastFinishedEnvID(in: project.environments, snapshot)
                .flatMap { id in project.environments.first { $0.id == id } }
            ?? project.environments[0]
        state.selectedEnvID = env.id
        state.rows = project.environments.map {
            row(env: $0, check: checks[$0.id], snapshot: snapshot, selected: $0.id == env.id)
        }
        let active = snapshot.actives[env.id]
        // 검사 중(check == nil)은 상세에 따로 적지 않는다. 행 문구가 이미 "환경 검사 중"이다.
        let blocked = checks[env.id].flatMap { RunEligibility.reason(for: $0) }
        state.detail = detail(envID: env.id, active: active, outcome: snapshot.results[env.id],
                              elapsed: snapshot.elapsed[env.id], blockedReason: blocked,
                              external: snapshot.external[env.id], source: snapshot.sources[env.id],
                              terminalNote: ManagementPresentation.terminalDetectionNote(checks[env.id]),
                              finishedAt: snapshot.finishedAt[env.id])
        state.detail?.info = ManagementPresentation.environmentInfo(env: env, check: checks[env.id])
        state.comparison = EnvComparison.build(project: project, checks: checks, snapshot: snapshot, selectedEnvID: env.id)
        return state
    }
}
