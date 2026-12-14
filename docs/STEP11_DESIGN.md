# 11단계 설계: 실행 이력과 새 실패·회복 표시

상태: **설계 확정(2026-12-14), 8.2의 추천 기본값으로 구현.** 범위의 원본은 `IMPLEMENTATION_PLAN.md`의 "11. 실행 이력과 새 실패·회복 표시하기"다. 앞 단계의 선례는 9단계 환경 비교(`docs/STEP9_DESIGN.md`, `EnvComparison.swift`)다.

완료 기준: 두 실행 사이에 새 실패와 회복을 각각 재현한다. 부분 실행이나 중단이 있어도 잘못된 회복 표시가 생기지 않는다. 앱을 재시작해도 이력을 확인한다.

## 1. 목표와 범위

### 1.1 MVP(발표 2026-12-17까지)

1. **저장:** 끝난 실행 하나를 레코드 하나(테스트별 최종 판정 포함)로 만들어 `history.json`에 남긴다. 앱이 띄운 실행과 터미널 실행을 모두 남긴다. 재시작 뒤에도 남는다.
2. **비교:** 선택한 환경의 마지막 기록을, 같은 환경에서 "비교할 수 있는" 지난 실행과 맞대어 본다. 결과는 새 실패, 회복, 계속 실패, 계속 통과, 새 테스트, 사라진 테스트, 비교 제외 중 하나다. 비교하지 않으면 그 이유를 보인다.
3. **화면:** 팝오버 오른쪽 단의 상세 아래, 환경 비교 위에 "실행 이력" 절을 둔다. 마지막 기록 한 줄, 비교 기준과 범위 한 줄, 새 실패·회복 목록, 요약 줄, 안내 줄로 이루어진다.
4. **최근 5건 목록(MVP 권장, 시간이 모자라면 가장 먼저 뺀다):** 기록마다 한 줄씩 "시각 · 앱/터미널 · 결과 · 새 실패 n · 회복 m"을 보인다. 재시작 뒤 "이력이 남아 있다"가 한눈에 보인다.
5. `pmh-run --data-dir`에 `[이력 …]` 출력 줄을 더한다(통합 검증용).
6. 샘플 `examples/history_demo/`를 만든다. 상태 파일 하나로 결과를 바꾼다.

### 1.2 선택(MVP 밖)

| 항목 | 권장 | 이유 |
|---|---|---|
| 완료 알림 본문에 "새 실패 1 · 회복 1" 줄 | 발표 뒤 | 사용자가 확인을 마친 8단계 알림 규칙과 테스트를 건드린다 |
| 캐릭터 말풍선에 새 실패·회복 | 하지 않음 | 캐릭터 규칙(7·9단계)이 복잡해지고, 같은 정보가 팝오버에 있다 |
| 환경·프로젝트를 제거할 때 그 이력 지우기 | 발표 뒤 | 제거 확인 문구가 바뀐다. 남은 이력은 환경당 20건으로 묶여 커지지 않는다 |
| 부분 실행끼리 겹치는 테스트만 비교 | 하지 않음 | 3.3의 정확히 같은 조건 규칙이 더 안전하다 |
| 수집 오류 실행에서 영향 없는 테스트만 비교 | 발표 뒤 | MVP는 수집 오류 실행을 비교하지 않는다 |

### 1.3 바꾸지 않는 것

- Python 플러그인(0.3.0)과 이벤트 스키마(2), 집계기를 바꾸지 않는다. `aggregate.py`는 이미 `"env": first.get("env")`와 `args`, `tests[].nodeid/occurrence/status`, `not_run`, `state`, `verdict`를 준다(`aggregate.py` 191~196행).
- 9단계 환경 비교(`EnvComparison`)를 바꾸지 않는다. 같은 칸 값 enum(`ComparisonCell`)만 다시 쓴다.

## 2. 저장 형식

### 2.1 위치와 쓰기

- 파일 위치는 `~/Library/Application Support/pytest-menu-helper/history.json`이다. `AppPaths.historyFile`(`base.appendingPathComponent("history.json")`)로 둔다. `config.json`의 `events_dir`는 이 위치에 영향을 주지 않는다. `projects.json`과 같은 방식이다.
- 쓰기는 `ProjectStore.save`처럼 한다. 폴더를 만들고 `JSONEncoder`(`.sortedKeys`, 날짜는 `.iso8601`)로 인코딩한 뒤 `write(to:options: .atomic)`으로 쓴다. 크기를 줄이려고 `.prettyPrinted`는 쓰지 않는다.
- 주의: 디코더도 날짜 전략을 `.iso8601`로 맞춘다. 빠뜨리면 다시 읽을 때 모든 파일이 "깨짐"으로 처리된다.

### 2.2 JSON 모양(version 1)

```json
{
  "version": 1,
  "runs": [
    {
      "run_id": "1b9e2c3d-…",
      "project_id": "6F2C…",
      "env_id": "c0a8…",
      "finished_at": "2026-12-17T05:02:10Z",
      "source": "app",
      "kind": "finished",
      "status_text": "실패 1",
      "state": "completed",
      "verdict": "failed",
      "exit_code": 1,
      "counts": {"passed": 3, "failed": 1, "skipped": 1, "not_run": 0},
      "args": [],
      "env": {"id": "…", "prefix": "/Users/<사용자>/.venvs/pmh-3.13",
              "python_version": "3.13.1", "pytest_version": "9.2.0", "plugin_version": "0.3.0"},
      "tests": [{"nodeid": "test_history.py::test_always_passes", "occurrence": 1, "status": "passed"}],
      "not_run": []
    }
  ]
}
```

| 필드 | 타입 | 필수 | 뜻 |
|---|---|---|---|
| `version` | Int | 예 | 1. 더 큰 값이면 읽기만 하고 저장하지 않는다 |
| `runs` | 배열 | 예 | 기록한 순서이며 오래된 것이 앞이다. "직전"은 이 순서로 정한다 |
| `run_id` | String | 예 | 중복 기록을 막는 기준 |
| `project_id` | UUID | 예 | 등록 프로젝트 id(`Project.id`) |
| `env_id` | String | 예 | **등록 환경 id**(`PMHEnvironment.id` = `RunSnapshot` 키). 집계기의 `env.id`가 아니다(3.1 참고) |
| `finished_at` | 날짜 | 예 | `RunSnapshot.finishedAt[env]`. 앱 실행은 결과가 정해진 시각, 터미널 실행은 감지한 시각 |
| `source` | `"app"`/`"terminal"` | 예 | `RunSnapshot.sources[env]`가 없으면 app |
| `kind` | 문자열 enum | 예 | `finished`, `incomplete`, `collection_failed`, `aggregation_failed`, `events_mixed`, `launch_failed` |
| `status_text` | String | 예 | 기록 시점의 `ResultPresentation.outcomeStatus(outcome).text`. 재시작 뒤 목록에 그대로 보인다 |
| `state`, `verdict`, `exit_code` | String?/String?/Int? | 아니오 | `finished`일 때만 집계기 값을 그대로 담는다 |
| `counts` | `[String: Int]` | 예 | `finished`가 아니면 `{}` |
| `args` | `[String]?` | 아니오 | 키가 없으면 "모름", `[]`이면 "인수 없음". 두 값을 섞으면 안 된다(`RunSummary.args`와 같은 규칙) |
| `env` | 객체? | 아니오 | 집계기의 `env`. 필드마다 null일 수 있다 |
| `tests` | 배열 | 예 | `nodeid`, `occurrence`, `status`만 담는다. 실패 메시지와 traceback은 담지 않아 크기를 줄인다 |
| `not_run` | `[String]` | 예 | 집계기의 `not_run` |

### 2.3 보존 개수

- 프로젝트·환경마다 **최신 20건**만 남긴다(`RunHistory.keepPerEnvironment = 20`). 새 기록을 더할 때 그 환경 것만 정리한다.
- 20인 이유: 비교 기준을 찾을 때 부분 실행·중단 기록을 건너뛴다. 사이에 끼는 부분 실행이 19번까지는 정상 기준을 잃지 않는다. 크기도 묶인다. 테스트 300개면 기록 1건이 약 30KB이고, 환경 3개 × 20건이면 약 2MB다.
- 등록에서 사라진 환경의 기록은 지우지 않는다. 등록 파일이 깨져 빈 목록으로 시작한 경우 이력까지 지워지면 안 된다(결정 8.2-7).

### 2.4 깨진 파일과 버전

`HistoryStore.load()`는 던지지 않는다. `ProjectStore.load()`(ProjectStore.swift 23~53행)와 같은 흐름이다.

| 상황 | 이력 | 저장 | 팝오버 맨 위 경고 |
|---|---|---|---|
| 파일 없음 | 빈 이력 | 함 | 없음 |
| JSON 깨짐·모양 틀림 | 빈 이력, 원본은 `history.json.broken`으로 옮긴다(이미 있으면 바꿔 쓴다) | 함 | "실행 이력 파일이 깨져 있어 빈 이력으로 시작합니다. 원본은 history.json.broken으로 옮겨 두었습니다." |
| 읽기 실패(권한 등) | 빈 이력 | **안 함** | "실행 이력 파일을 읽지 못해 이번에는 이력을 저장하지 않습니다: …" |
| `version` > 1 | 빈 이력 | **안 함** | "실행 이력 파일이 더 새로운 버전(N)입니다. 덮어쓰지 않도록 이력을 저장하지 않습니다." |
| 저장 실패 | 메모리 값 유지 | 다음 기록 때 다시 시도 | "실행 이력을 저장하지 못했습니다: …"(성공하면 지운다) |

읽기 실패 때 저장하지 않는 이유가 있다. `projects.json`과 달리 이력은 사용자가 다시 만들 수 없으므로 읽지 못한 원본을 덮어쓰지 않는다.

## 3. 비교 규칙

### 3.1 환경과 프로젝트의 정체성

- 이력은 **(project_id, env_id) 안에서만** 비교한다. `env_id`는 `RunSnapshot` 키, 곧 등록 환경 id다. 앱 실행은 `PMH_ENV_ID`로 이 값을 받는다(`RunController.childEnvironment`). 터미널 실행은 `ExternalMatching.match`가 prefix로 이 값에 연결한다(ExternalRuns.swift 141~156행).
- 집계기의 `env.id`를 키로 쓰지 않는다. 같은 가상환경이라도 앱 실행은 UUID, 터미널 실행은 prefix 해시라 이력이 둘로 갈린다(plugin.py 102행 확인).
- **환경 지문** = `env.prefix` + `env.python_version` + `env.pytest_version`. 같은 env_id에서 지문이 바뀌면 같은 경로에 가상환경을 다시 만든 것으로 보고 기준을 끊는다.
- `plugin_version`은 지문에 넣지 않는다(결정 8.2-4).
- 다른 환경의 기록은 후보에도 오르지 않는다. 환경 간 비교는 9단계 "환경 비교" 절의 몫이다.

### 3.2 "비교할 수 있는 실행"

`HistoryComparison.isComparable(r)` = `r.kind == .finished && r.state == "completed"`이다. verdict는 passed, failed, attention 모두 된다.

| 기록 | 비교 대상인가 | 이유 |
|---|---|---|
| 완료(통과·실패·확인 필요, `-x`로 멈춘 실패 포함) | 예 | 모든 테스트가 판정을 받았거나 미실행으로 남았다 |
| `interrupted`(■, Ctrl+C) | 아니오 | 뒤쪽 테스트가 미실행이라 회복처럼 보일 수 있다 |
| `incomplete`(집계 state, `.incomplete` outcome) | 아니오 | 기록이 끊겼을 수 있다 |
| `collection_error` | 아니오(MVP) | 수집 오류로 빠진 테스트를 사라짐과 구분하지 못한다 |
| `no_tests` | 아니오 | 비교할 테스트가 없다 |
| 수집 실패, 집계 오류, 이벤트 섞임, 실행 오류 | 아니오 | 테스트별 결과가 없다 |

비교 대상이 아닌 기록도 저장한다. 마지막 기록이 중단이면 화면이 이전 비교(낡은 "회복")를 계속 보이지 않고 "비교하지 않음"을 보여야 하기 때문이다.

### 3.3 비교 기준(baseline) 고르기

입력은 `current`(그 환경의 마지막 기록)와 `earlier`(같은 프로젝트·환경에서 current보다 앞의 기록, 오래된 순)다.

1. `current`가 비교 대상이 아니면 `.currentNotCompleted(statusText)`.
2. `current.args == nil`이면 `.argsUnknown`.
3. `earlier`를 **최신부터** 하나씩 본다.
   - a. 비교 대상이 아니면 `skippedNotCompleted += 1`, 다음.
   - b. 환경 지문을 본다. 어느 쪽이든 prefix·python·pytest 중 하나라도 모르면 `.environmentUnknown`으로 **멈춘다**. 다르면 `.environmentChanged("Python 3.12.9 → 3.13.1, pytest 8.4.2 → 9.2.0, 가상환경 경로 바뀜" 중 해당 부분)`으로 **멈춘다**. 바뀌기 전 환경의 더 오래된 기록으로 건너뛰지 않는다.
   - c. `candidate.args == current.args`(정확히 같은 배열)이면 `.found(previous:, skippedNotCompleted:, skippedOtherArgs:)`.
   - d. 아니면(`nil` 포함) `skippedOtherArgs += 1`, 다음.
4. 다 봤는데 못 찾았을 때:
   - `earlier`가 비었으면 `.firstRun`.
   - `skippedOtherArgs > 0`이면 `.noSameArgs(args: current.args)`.
   - 그 밖에는 `.noCompletedPrevious(skipped: skippedNotCompleted)`.

부분 선택은 이렇게 다룬다. `-k`, 경로 지정, `-m`, `--lf` 등은 인수가 정확히 같은 실행끼리만 비교한다.

- 앱 실행은 늘 `["-m","pytest"]`만 넘기므로 `args == []`다.
- 프로젝트 폴더에서 인수 없이 돌린 터미널 실행도 `[]`라 서로 비교된다(가정 10-2).
- 저장소 루트에서 `pytest examples/x`로 돌린 실행은 선택이 같아도 인수가 달라 비교하지 않는다(보수적).

### 3.4 테스트 짝짓기와 전환표

- 키는 `"nodeid#occurrence"`이고 `EnvComparison.rows`와 같다. `not_run`에는 반복 번호가 없어 같은 nodeid가 몇 번째인지 세어 붙인다. 이것도 `EnvComparison.rows` 188~203행과 같은 규칙이다.
- 칸 값은 `ComparisonCell(status:)`이고, `not_run`은 `.notRun`, 없으면 `.absent`다.
- 이름 변경은 추정하지 않는다(`docs/FEASIBILITY.md` 37행).
- 분류: P = `.passed`. F = `.failed`, `.error`. O = skipped, xfailed, xpassed, incomplete, other. N = notRun. A = absent.

| 지난 \ 이번 | P | F | O | N | A |
|---|---|---|---|---|---|
| **P** | 계속 통과 | **새 실패** | 비교 제외 | 비교 제외 | 사라진 테스트 |
| **F** | **회복** | 계속 실패 | 비교 제외 | 비교 제외 | 사라진 테스트 |
| **O** | 비교 제외 | 비교 제외 | 비교 제외 | 비교 제외 | 사라진 테스트 |
| **N** | 비교 제외 | 비교 제외 | 비교 제외 | 비교 제외 | 사라진 테스트 |
| **A** | 새 테스트 | 새 테스트 | 새 테스트 | 새 테스트 | (없음) |

각 칸의 이유:

- **새 실패·회복**은 양쪽 모두 실제로 돌아 통과·실패로 끝난 테스트에만 쓴다.
- **오류(error)는 실패 쪽(F)으로 센다.** 팝오버의 "실패 N"과 집계기 verdict가 failed + error를 실패로 보기 때문이다. 목록에는 "· 오류"를 붙여 구분한다(결정 8.2-1).
- **skip, xfail, xpass**는 "예상된 상태"라 통과·실패 전환으로 세지 않는다. 실패 → skip은 회복이 아니고, xfailed → passed도 회복이 아니다.
- **미실행(N)과 사라짐(A)은 절대 회복이 아니다.** `-x`로 멈춘 실행(F → N), 삭제·이름 변경(F → A)이 여기에 든다.
- **새 테스트**가 실패해도 새 실패가 아니다(같은 테스트의 전환이 아니다). 대신 "새 테스트 중 실패 n건" 안내를 따로 보인다.
- 비교한 테스트 수 = 새 실패 + 회복 + 계속 실패 + 계속 통과. 이 숫자를 "비교 범위"로 보인다.

### 3.5 비교 결과를 저장하지 않는다

비교는 화면을 만들 때마다 기록에서 다시 계산한다(`HistoryPresentation.section`). 낡은 비교가 남지 않고, 규칙을 바꿔도 파일을 옮길 필요가 없다. 비용은 기록 최대 6건(마지막 + 최근 5)의 비교다. 테스트 수백 개면 무시할 만하다.

## 4. 연결 지점

### 4.1 끝난 실행이 보이는 곳(코드 확인)

- **앱 실행:** `RunController.complete(_:outcome:elapsed:)`(RunController.swift 388행)가 `state.results/runIDs/finishedAt`을 쓰고 `publish()`한다. 그다음 `AppDelegate.runStateArrived` → `runStateChanged` → `pushPopoverState()`로 이어진다.
- **터미널 실행:** `ExternalRunWatcher.finish(_:envID:outcome:elapsed:)`(ExternalRuns.swift 502행)가 `state.results`를 쓰고 `publishIfChanged()`한다. 그다음 `AppDelegate.externalStateArrived` → `pushPopoverState()`로 이어지고, 그 안에서 `RunSnapshot.merged(external:)`가 `results/runIDs/sources/finishedAt`에 넣는다.
- **기록하는 곳은 하나다.** `AppDelegate.pushPopoverState()`에서 `let merged = runSnapshot.merged(external: externalSnapshot)` 바로 다음, `popoverModel.update` 앞이다. `Notifier.process(registry:snapshot:)`이 같은 merged 스냅샷을 실행 ID로 걸러 한 번만 처리하는 것과 같은 방식이다. 중복을 막는 기준은 이력 안의 `run_id`라서 재시작 뒤에도 유지된다.

### 4.2 새 파일

**`app/Sources/PMHCore/RunHistory.swift`**(저장 모델, 기록, 보존, 저장소):

```swift
public enum RecordSource: String, Codable { case app, terminal }
public enum RecordKind: String, Codable {
    case finished, incomplete
    case collectionFailed = "collection_failed", aggregationFailed = "aggregation_failed"
    case eventsMixed = "events_mixed", launchFailed = "launch_failed"
}
public struct RecordedTest: Codable, Equatable { public var nodeid: String; public var occurrence: Int; public var status: String }
public struct RunRecord: Codable, Equatable {
    public var runID: String; public var projectID: UUID; public var envID: String
    public var finishedAt: Date; public var source: RecordSource; public var kind: RecordKind
    public var statusText: String
    public var state: String?; public var verdict: String?; public var exitCode: Int?
    public var counts: [String: Int]; public var args: [String]?
    public var env: RunEnvironmentInfo?
    public var tests: [RecordedTest]; public var notRun: [String]
    // CodingKeys는 2.2의 snake_case
}
public struct RunHistory: Codable, Equatable {
    public static let currentVersion = 1
    public static let keepPerEnvironment = 20
    public var version: Int
    public var runs: [RunRecord]
    public init(version: Int = RunHistory.currentVersion, runs: [RunRecord] = [])
    /// 오래된 순.
    public func records(projectID: UUID, envID: String) -> [RunRecord]
    /// 등록에 있는 환경, runIDs가 있는 결과, 아직 없는 run_id만 더한다. 더한 것이 없으면 added가 비어 있다.
    public func recording(registry: Registry, snapshot: RunSnapshot, now: Date = Date(),
                          keep: Int = RunHistory.keepPerEnvironment) -> (history: RunHistory, added: [RunRecord])
    public static func record(runID: String, projectID: UUID, envID: String, outcome: RunOutcome,
                              finishedAt: Date, source: RecordSource) -> RunRecord
}
public struct HistoryLoadOutcome: Equatable {
    public var history: RunHistory; public var warning: String?; public var writable: Bool
}
public struct HistoryStore {
    public let fileURL: URL
    public init(fileURL: URL)
    public func load() -> HistoryLoadOutcome
    public func save(_ history: RunHistory) throws
}
```

`recording`의 세부:

- 프로젝트는 `registry.environmentIndex()`로 찾는다. 같은 id가 여러 프로젝트에 있으면 먼저 등록한 것이다. 알림·캐릭터와 같은 규칙이다.
- `finishedAt`은 `snapshot.finishedAt[env] ?? now`다.
- 한 번에 여럿이 더해지면 `finishedAt` 순으로 붙인다.

**`app/Sources/PMHCore/HistoryComparison.swift`**(비교와 표시 값, 순수 코드):

```swift
public enum HistoryChange: String, Equatable { case newFailure, recovered, stillFailing, stillPassing, newTest, disappeared, excluded }
public struct HistoryEntry: Equatable, Identifiable {
    public var id: String            // "nodeid#반복 번호"
    public var title: String         // ResultPresentation.testTitle
    public var previous: ComparisonCell
    public var current: ComparisonCell
    public var change: HistoryChange
}
public struct HistoryDiff: Equatable {
    /// 이번 실행 순서, 그 뒤 사라진 테스트(지난 실행 순서).
    public var entries: [HistoryEntry]
    public func entries(_ change: HistoryChange) -> [HistoryEntry]
    public func count(_ change: HistoryChange) -> Int
}
public enum HistoryBaseline: Equatable {
    case found(previous: RunRecord, skippedNotCompleted: Int, skippedOtherArgs: Int)
    case currentNotCompleted(statusText: String)
    case firstRun
    case noCompletedPrevious(skipped: Int)
    case noSameArgs(args: [String])
    case argsUnknown
    case environmentChanged(String)
    case environmentUnknown
}
public enum HistoryComparison {
    public static func isComparable(_ record: RunRecord) -> Bool
    public static func baseline(for current: RunRecord, earlier: [RunRecord]) -> HistoryBaseline
    public static func diff(previous: RunRecord, current: RunRecord) -> HistoryDiff
    static func change(from: ComparisonCell, to: ComparisonCell) -> HistoryChange
    /// nil이면 같다. 어느 쪽이든 세 값 중 하나라도 모르면 .unknown.
    static func environmentDifference(_ a: RunEnvironmentInfo?, _ b: RunEnvironmentInfo?) -> EnvironmentDifference
}
public struct HistoryRowModel: Equatable, Identifiable {
    public var id: String; public var text: String   // "14:05:10 끝남 · 앱 · 실패 1 · 새 실패 1 · 회복 1"
}
public struct HistorySectionModel: Equatable {
    public var emptyText: String?
    public var latestText: String?
    public var scopeText: String?
    public var scopeTone: StatusTone        // 환경 바뀜만 .attention, 나머지 .idle
    public var newFailures: [String]
    public var recovered: [String]
    public var summaryText: String?
    public var notes: [String]
    public var recent: [HistoryRowModel]
}
public enum HistoryPresentation {
    public static func section(history: RunHistory, projectID: UUID, envID: String,
                               now: Date = Date(), timeZone: TimeZone = .current) -> HistorySectionModel
}
```

`not_run`의 반복 번호 세기는 `EnvComparison.rows`의 규칙을 그대로 옮긴 작은 함수로 둔다. `EnvComparison`은 고치지 않는다. 발표 직전에 9단계 코드를 건드리지 않기 위해서다. 주석으로 같은 규칙임을 적는다.

**`app/Sources/PMHApp/HistoryView.swift`:** `HistorySectionModel`을 그리기만 한다. 글꼴과 색은 `ComparisonView`와 같다.

### 4.3 고치는 파일

| 파일 | 바꿀 것 |
|---|---|
| `PMHCore/RunModels.swift` | `public struct RunEnvironmentInfo: Codable, Equatable { id, prefix, pythonVersion, pytestVersion, pluginVersion }`를 더한다. 키는 snake_case이고 필드마다 `(try? decodeIfPresent) ?? nil`이다. `RunSummary`에 `public var env: RunEnvironmentInfo?`를 더하고 `env = (try? c.decodeIfPresent(RunEnvironmentInfo.self, forKey: .env)) ?? nil`로 읽는다. init 맨 끝에 `env: RunEnvironmentInfo? = nil`. 참고 정보라 모양이 틀려도 결과 전체를 깨지 않는다(`args`와 같은 이유) |
| `PMHCore/AppPaths.swift` | `public var historyFile: URL { base.appendingPathComponent("history.json") }` |
| `PMHCore/ResultPresentation.swift` | `PopoverState.history: HistorySectionModel? = nil`. `build(…, missingFolders:, history: RunHistory = RunHistory())`가 고른 환경에 대해 `HistoryPresentation.section(history:projectID:envID:)`을 채운다. 575행 안내를 "▶를 눌러 실행하세요. 상세 결과는 앱을 다시 시작하면 사라지고, 실행 이력은 아래에 남습니다."로 바꾼다(이 문구를 찾는 테스트는 없다, grep으로 확인) |
| `PMHApp/PopoverViewModel.swift` | `update(…, missingFolders:, history: RunHistory = RunHistory())`가 값을 저장해 `recompute()`의 `build`에 넘긴다 |
| `PMHApp/PopoverRootView.swift` | `rightColumn`에서 `DetailView` 다음, 환경 비교 앞에 `if let h = state.history { Divider(); HistoryView(section: h) }` |
| `PMHApp/AppDelegate.swift` | `historyStore = HistoryStore(fileURL: resolvedPaths.paths.historyFile)`, `history`, `historyWarning`, `historyWritable`, `historySaveError`. `applicationDidFinishLaunching`에서 `store.load()` 다음에 불러온다. `pushPopoverState`에서 기록하고, 더한 것이 있으면 저장(`historyWritable`일 때)하고 로그 `[이력] run=… env=… 결과=… 비교=…`(category `history`)를 남긴다. notices 배열에 `historyWarning`, `historySaveError`를 더한다 |
| `pmh-run/main.swift` | `--data-dir`이 있을 때만 이력을 불러오고, 기록하고, 저장하고, `[이력 …]`을 출력한다. 프로젝트 id는 고정 UUID 상수다(한 data-dir에는 한 프로젝트만 쓴다고 사용법에 적는다). 단일 모드 env id `"pmh-run"`은 그대로 둔다. 기본 폴더를 쓸 때 기록하지 않는 이유는 앱이 메모리 값으로 같은 파일을 덮어쓰기 때문이다 |
| `.gitignore` | `examples/history_demo/.demo_state` |
| 문서 | `docs/APP.md`에 "11단계" 절을 새로 쓰고 "알려진 제한" 511·528·529·530행을 고친다. `README.md` 125행("결과는 메모리에만…")을 고친다. `IMPLEMENTATION_PLAN.md` 11절 체크와 현재 상태를 적고, 이 문서를 `docs/STEP11_DESIGN.md`로 둔다 |

### 4.4 pushPopoverState 안의 순서

```swift
let merged = runSnapshot.merged(external: externalSnapshot)
// 화면·알림보다 먼저 기록해야 방금 끝난 실행의 비교가 같은 갱신에 보인다.
let recorded = history.recording(registry: registry, snapshot: merged)
if !recorded.added.isEmpty { history = recorded.history; saveHistory(); logHistory(recorded.added) }
popoverModel.update(..., history: history)
notifier.process(...)   // 그대로
```

`pushPopoverState`는 진행 갱신마다 불린다. `recording`은 새 run_id가 없으면 바로 돌아와야 한다(run_id 집합만 본다).

## 5. 화면

자리는 오른쪽 단 `DetailView` 바로 아래, "환경 비교" 절 위다. 선택한 환경의 시간 변화이므로 그 환경 상세 옆에 둔다. 환경 간 비교와 섞이지 않게 제목과 부제를 따로 둔다.

```
실행 이력  같은 환경의 지난 실행과 비교
마지막 기록: 14:05:10 끝남 · 앱 · 실패 1
비교 기준: 14:02:31 끝남 실행(앱) · 조건 인수 없음 · 비교한 테스트 4건
새 실패 1                      (빨강)
  test_history.py::test_breaks_in_state_2
회복 1                         (초록)
  test_history.py::test_fixed_in_state_2
계속 실패 0 · 계속 통과 2 · 비교 제외 1
skip·xfail·xpass·미실행은 통과·실패 전환으로 세지 않습니다.
최근 기록
  14:05:10 끝남 · 앱 · 실패 1 · 새 실패 1 · 회복 1
  14:02:31 끝남 · 앱 · 실패 1 · 첫 기록
```

문구는 `HistoryPresentation`의 상수로 두고 테스트가 그 상수를 찾는다. 변수 뒤에 조사가 붙지 않게 썼다.

| 경우 | 문구 |
|---|---|
| 기록 없음 | "아직 기록한 실행이 없습니다. 실행이 끝나면 여기에 남고 앱을 다시 시작해도 유지됩니다." |
| 마지막 기록 | "마지막 기록: {끝난 시각} · {앱/터미널} · {status_text}"(시각은 `EnvComparison.finishedText`를 다시 쓴다. 오늘이 아니면 날짜가 붙는다) |
| 기준 찾음 | "비교 기준: {끝난 시각} 실행({앱/터미널}) · 조건 {인수 또는 '인수 없음'} · 비교한 테스트 {n}건" |
| 건너뜀이 있으면 안내 | "건너뛴 지난 실행: 정상 완료 아님 {a}건 · 조건 다름 {b}건"(0인 쪽은 뺀다) |
| 이번 실행이 비교 대상 아님 | "비교하지 않음: 이번 실행이 정상 완료되지 않았습니다({status_text}). 정상 완료된 실행만 비교합니다." |
| 첫 기록 | "비교하지 않음: 이 환경의 첫 기록입니다." |
| 완료된 지난 실행 없음 | "비교하지 않음: 정상 완료된 지난 실행이 없습니다(건너뛴 실행 {n}건)." |
| 조건이 같은 지난 실행 없음 | "비교하지 않음: 실행 조건이 같은 지난 실행이 없습니다(이번 조건: {args}). 부분 실행은 같은 조건끼리만 비교합니다." |
| 인수 모름 | "비교하지 않음: 이번 실행의 실행 조건 기록이 없습니다(이전 형식 이벤트)." |
| 환경 바뀜(주황) | "비교하지 않음: 환경이 바뀌었습니다({Python 3.12.9 → 3.13.1 등}). 지난 결과와의 차이를 새 실패·회복으로 보지 않습니다." |
| 환경 모름 | "비교하지 않음: 환경 정보(경로·Python·pytest 버전)를 알 수 없습니다." |
| 바뀐 것 없음 | "새 실패와 회복이 없습니다." |
| 요약 | "계속 실패 {a} · 계속 통과 {b}"(늘 보임) + " · 새 테스트 {c}" + " · 사라진 테스트 {d}" + " · 비교 제외 {e}"(0이 아닐 때만) |
| 사라짐 안내 | "사라진 테스트 {n}건은 이번 실행에 없어 회복으로 세지 않습니다(이름 변경·삭제 등): {이름 최대 5개}{ 외 k건}" |
| 제외 안내 | "skip·xfail·xpass·미실행은 통과·실패 전환으로 세지 않습니다." + 상태가 바뀐 것만 "{이름}(실패 → skip)" 최대 5개 |
| 새 테스트 실패 | "새 테스트 중 실패 {n}건(지난 실행에 없던 테스트라 새 실패로 세지 않습니다): {이름}" |
| 오류 표시 | 새 실패·회복 목록에서 이번(또는 지난) 상태가 오류면 이름 뒤에 " · 오류" |
| 최근 기록 줄 끝 | "새 실패 n · 회복 m" / "변화 없음" / "첫 기록" / "비교 안 함" |

목록은 `ResultPresentation.attentionMaxShown`(50)까지만 그리고 나머지는 "N건 더 있음"으로 적는다. 이름은 가운데를 줄이고 마우스를 올리면 전체가 보인다(`ComparisonView.rowView`와 같다).

## 6. 테스트 목록

파일은 `app/Tests/PMHCoreTests/HistoryTests.swift`(swift-testing, `@Suite`/`@Test`, `tempDir()`, `t(_:)` 재사용)다. P1은 반드시, P2는 시간이 되면 쓴다.

**HistoryStoreTests**

1. P1 `missingFileGivesEmptyWritableHistory`: 빈 이력, 경고 nil, writable true.
2. P1 `saveThenLoadRoundTrips`: 날짜(초 단위), `args` nil과 `[]`가 그대로 구분되고, `env`·`tests`·`not_run`이 같다.
3. P1 `brokenFileMovedAsideAndStartsEmpty`: `history.json.broken` 내용이 원본과 같다. 다음 save 뒤 load에 경고가 없다.
4. P1 `newerVersionIsNotWritable`: version 99면 writable false, 경고 있음.
5. P2 `unreadableFileIsNotWritable`: 권한 000이면 writable false.

**HistoryRecordingTests**

6. P1 `recordsAppAndTerminalResultsOnce`: 앱 결과와 `merged(external:)`로 들어온 터미널 결과가 각각 1건씩 기록된다. source는 app/terminal이다. 같은 스냅샷으로 다시 부르면 `added`가 비어 있다.
7. P1 `skipsUnregisteredEnvAndMissingRunID`
8. P1 `recordsNonFinishedOutcomesAsNotComparable`: `.incomplete(stopped: true)`, `.launchFailed`가 기록되고 `isComparable == false`, status_text가 "미완료 · 중지함" / "실행 오류"다.
9. P1 `keepsNewestTwentyPerEnvironment`: 21건째에 그 환경의 가장 오래된 것이 빠지고 다른 환경 기록은 그대로다.
10. P1 `summaryEnvDecodesAndToleratesBadShape`: `env` 있음, 없음, 모양 틀림(`"env": 3`)에서 결과 전체가 깨지지 않고 env만 nil이다. `SummaryArgsDecodeTests`와 같은 형식이다.

**HistoryBaselineTests**

11. P1 `firstRunHasNoBaseline`
12. P1 `skipsInterruptedAndIncompleteToFindLastCompleted`: 완료 → 중단 → 완료에서 기준은 첫 완료, `skippedNotCompleted == 1`.
13. P1 `interruptedLatestRunIsNotCompared`: 완료(실패) → 완료(통과) → 중단이면 `.currentNotCompleted`이고 화면에 회복 목록이 없다. 낡은 비교가 남지 않는다.
14. P1 `partialRunBetweenFullRunsIsSkipped`: `[]` → `["-k","x"]` → `[]`이면 셋째의 기준은 첫째, `skippedOtherArgs == 1`.
15. P1 `partialRunWithoutSamePartialBaselineIsNotCompared`: `[]` → `["-k","x"]`이면 `.noSameArgs`.
16. P1 `unknownArgsAreNotCompared`: 이번 nil이면 `.argsUnknown`, 지난 nil은 조건 다름으로 건너뛴다.
17. P1 `pythonOrPytestVersionChangeBreaksBaseline`: 같은 env_id에서 3.12.9 → 3.13.1, pytest 8.4.2 → 9.2.0이면 `.environmentChanged`이고 문구에 두 버전이 다 있다.
18. P1 `environmentChangeStopsSearch`: (3.12 완료, 3.13 완료(-k), 3.13 완료(인수 없음))에서 셋째는 3.12 기록을 기준으로 쓰지 않고 `.environmentChanged`다.
19. P1 `otherEnvironmentAndProjectRecordsAreNeverBaselines`: 환경 B·다른 프로젝트의 통과 기록이 환경 A의 회복이 되지 않는다(9단계 `NoCrossEnvironmentRecoveryTests`의 11단계판).
20. P1 `appAndTerminalRunsOfSameEnvAreComparable`: `env.id`가 UUID와 prefix 해시로 달라도 prefix·버전이 같으면 비교한다.

**HistoryDiffTests**

21. P1 `passToFailIsNewFailureAndFailToPassIsRecovery`: 데모와 같은 두 테스트 맞바꿈에서 새 실패 1, 회복 1, 계속 통과, 비교 제외(skip) 개수.
22. P1 `errorIsFailureSide`: passed → error는 새 실패(이름에 "· 오류"), error → passed는 회복, failed → error는 계속 실패.
23. P1 `missingTestIsDisappearedNotRecovery`: failed → 없음.
24. P1 `renamedTestIsDisappearedPlusNewTest`
25. P1 `notRunIsExcludedNotRecovery`: `-x`로 failed → not_run, passed → not_run.
26. P1 `skipXfailXpassTransitionsAreExcluded`: failed → skipped, skipped → passed, xfailed → passed, passed → xpassed.
27. P2 `occurrencesAreMatchedSeparately`
28. P2 `newFailingTestIsNewTestNotNewFailure`

**HistoryPresentationTests**

29. P1 `sectionShowsScopeListsAndSummary`: 5절 문구 상수 그대로.
30. P1 `emptyStateText`
31. P1 `survivesRestart`: `HistoryStore.save` 뒤 새 `HistoryStore`로 load하면 `section` 값이 저장 전과 같다(재시작 흉내).
32. P1 `buildShowsHistoryOfSelectedEnvironmentOnly`: `ResultPresentation.build(…, history:)`에 다른 환경 기록이 섞이지 않는다. 기존 build 호출(기본 인자)은 그대로 컴파일된다.
33. P2 `recentListShowsFiveNewestWithChangeText`

**통합(pmh-run, 실제 가상환경, 자동 아님)**

`D`는 저장소 밖 임시 폴더다(예: `~/.pmh-build/it/history`). 사용법은 `$BIN <python> examples/history_demo --data-dir $D`다.

1. `.demo_state` 없음(상태 1)으로 3.13 실행 → `[이력 기준] 비교하지 않음: 이 환경의 첫 기록입니다.`
2. `echo 2 > examples/history_demo/.demo_state` 후 다시 실행 → `[이력 새 실패] …test_breaks_in_state_2`, `[이력 회복] …test_fixed_in_state_2`
3. `--stop-after 1`로 실행(4초짜리 테스트 도중 중지) → `[이력 기준] 비교하지 않음: 이번 실행이 정상 완료되지 않았습니다(중단됨)…`, `[이력 회복]` 줄 없음
4. 다시 실행 → 기준이 2번 실행이고 `건너뛴 지난 실행: 정상 완료 아님 1건`, `새 실패와 회복이 없습니다.`
5. 같은 `--data-dir`로 3.12 실행 → `비교하지 않음: 환경이 바뀌었습니다(Python 3.13.x → 3.12.x)`. 단일 모드 env id가 `"pmh-run"`으로 같아 환경 바뀜 규칙을 실제로 확인하는 셈이다.
6. pmh-run을 새로 띄워 같은 data-dir을 읽는다. 1~5 자체가 재시작 확인이다.

부분 실행은 pmh-run이 인수를 넘기지 못해 단위 테스트 14·15와 앱 데모(터미널 `-k`)로 확인한다.

### 6.1 체크리스트·완료 기준과 규칙·테스트 대응

| 항목 | 규칙 | 테스트 |
|---|---|---|
| 완료된 실행과 테스트별 최종 판정을 프로젝트별로 저장 | 2절 레코드(project_id, env_id, tests[status]), 4.1 단일 기록 지점, 앱·터미널 모두 | 2, 6, 8, 9, 31 |
| 같은 환경 안에서 비교, 환경 간 비교와 구분, 재생성·버전 반영 | 3.1 (project_id, env_id) 한정과 지문, 3.3-3b 멈춤. 화면에서 "실행 이력"과 "환경 비교"를 다른 절로 둔다 | 17, 18, 19, 20 |
| 성공 → 실패 새 실패, 실패 → 성공 회복 | 3.4 전환표 P → F, F → P | 21, 22 |
| 부분 선택, 이름 변경, skip, 오류, 미완료 구분 | 부분 선택은 3.3-3c/3d, 이름 변경은 3.4 A 행·열, skip·xfail은 O, 오류는 F 쪽에 "· 오류" 표시와 실행 단위 오류(수집·집계·실행 오류)는 비교하지 않음(3.2), 미완료는 3.2 | 14, 15, 16, 24, 26, 22, 8, 12, 13 |
| 삭제·미실행을 회복으로 오판하지 않게 비교 범위 표시 | 3.4 N/A 열, 5절 "비교한 테스트 n건"과 사라짐·제외 안내 | 23, 25, 29 |
| 완료 기준: 두 실행 사이 새 실패와 회복 재현 | 데모 상태 맞바꿈 | 21, 통합 2, 데모 7.3-2 |
| 완료 기준: 부분 실행과 중단 시 잘못된 회복 없음 | 3.2, 3.3 | 12, 13, 14, 15, 25, 통합 3·4, 데모 7.3-3·4·5 |
| 완료 기준: 재시작 뒤 이력 확인 | 2절 저장과 2.4 깨짐 처리 | 1~4, 31, 통합 6, 데모 7.3-6 |

## 7. 데모 샘플

### 7.1 `examples/history_demo/`

- `pytest.ini`: `[pytest]` 한 줄짜리라도 둔다. 이 폴더를 rootdir로 고정해 앱 실행과 이 폴더의 터미널 실행이 같은 nodeid, 같은 `args == []`가 되게 한다. 없으면 저장소 `pyproject.toml`의 `testpaths = ["tests"]`가 끼어든다(`multi_env_demo/pytest.ini`와 같은 이유).
- `test_history.py`:

```python
"""11단계 데모: 상태 파일 하나로 두 테스트의 결과를 맞바꿔 새 실패와 회복을 한 번에 보인다."""
import sys
import time
from pathlib import Path

import pytest

STATE_FILE = Path(__file__).with_name(".demo_state")


def _state() -> str:
    # 발표 중 테스트 코드를 고치지 않고 결과를 바꾸려고 파일을 읽는다. 파일이 없으면 상태 1.
    try:
        return STATE_FILE.read_text(encoding="utf-8").strip() or "1"
    except FileNotFoundError:
        return "1"


def test_always_passes():
    assert 1 + 1 == 2


def test_breaks_in_state_2():
    assert _state() != "2", "상태 2에서 실패하도록 만든 테스트"


def test_fixed_in_state_2():
    assert _state() == "2", "상태 1에서 실패하도록 만든 테스트"


@pytest.mark.skipif(sys.platform != "linux", reason="리눅스에서만 확인하는 동작이라 이 운영체제에서는 건너뜁니다.")
def test_linux_only():
    assert Path("/proc/self").is_dir()


def test_waits_four_seconds():
    # ■로 중지해 볼 시간을 준다.
    time.sleep(4)
```

- `README.md`: 상태별 결과표, 7.3 순서, 상태 파일은 git에 넣지 않는다는 점.
- 상태 1의 결과는 통과 2(always, breaks), 실패 1(fixed), skip 1, 4초 테스트 통과다. 상태 2는 실패 1(breaks)이고 나머지는 같다. 두 상태 모두 "실패 1"이라 건수만으로는 차이가 안 보인다. 이력이 무엇이 바뀌었는지 보여 준다는 것이 발표 요점이다.

### 7.2 미리 할 것

1. `app/build.sh` 후 `open ~/.pmh-build/PytestMenuHelper.app`.
2. `examples/history_demo`를 프로젝트로 등록하고 `pmh-3.13` 환경을 추가한다.
3. `rm -f examples/history_demo/.demo_state`.

### 7.3 발표 순서

1. ▶ → "실패 1". 실행 이력: "비교하지 않음: 이 환경의 첫 기록입니다."
2. 터미널에서 `echo 2 > examples/history_demo/.demo_state` → ▶ → 다시 "실패 1". 실행 이력: **새 실패 1** `test_breaks_in_state_2`, **회복 1** `test_fixed_in_state_2`, 비교 기준 줄, "비교한 테스트 4건 · 비교 제외 1".
3. ▶ 후 4초 안에 ■ → "중단됨". 실행 이력: "비교하지 않음: 이번 실행이 정상 완료되지 않았습니다(중단됨)…". 회복 목록이 없다.
4. 터미널에서 `cd examples/history_demo && ~/.venvs/pmh-3.13/bin/python -m pytest -k fixed` → 앱에 터미널 결과 "통과". 실행 이력: "비교하지 않음: 실행 조건이 같은 지난 실행이 없습니다(이번 조건: -k fixed)…". 통과했지만 회복으로 보이지 않는다.
5. ▶(전체) → 기준은 2번 실행. "건너뛴 지난 실행: 정상 완료 아님 1건 · 조건 다름 1건", "새 실패와 회복이 없습니다."
6. 아이콘 오른쪽 클릭 "종료" → 다시 `open` → pmh-3.13 선택. 상세는 "아직 실행하지 않았습니다"이고, 실행 이력에는 마지막 기록, 비교, 최근 기록 목록이 그대로 있다.
7. (선택) `echo 1 > …` → ▶ → 방향이 반대인 새 실패·회복.
8. 끝나면 `rm examples/history_demo/.demo_state`.

## 8. 위험, 결정 기록, 정할 것

### 8.1 결정 기록(ADR)

| # | 선택지 | 고른 것과 이유 | 다시 볼 조건 |
|---|---|---|---|
| A1 저장 | 단일 `history.json` / 프로젝트별 파일 / JSONL 덧붙이기 / SQLite | **단일 JSON.** `projects.json`과 같은 원자적 쓰기와 깨짐 처리를 그대로 쓴다. 의존성이 없고 하루 안에 된다 | 파일이 수 MB를 넘거나 저장 때 팝오버가 멈칫하면 프로젝트별 파일이나 저장 전용 큐로 옮긴다 |
| A2 기록 지점 | `AppDelegate.pushPopoverState` / `RunController.complete` + `ExternalRunWatcher.finish` | **pushPopoverState 하나.** 앱·터미널 결과가 이미 merged로 합쳐지고, 프로젝트 찾기에 필요한 등록 정보가 메인 스레드에 있다. Notifier와 같은 방식이다. 두 백그라운드 큐에 잠금을 둔 공유 저장소를 만들 필요가 없다 | 기록 누락이 실제로 관찰되면(8.3 위험 1) |
| A3 기준 규칙 | 같은 조건·같은 지문의 최근 완료 실행 / 바로 앞 기록만 / 조건이 달라도 겹치는 테스트만 비교 | **첫째.** 바로 앞 기록만 쓰면 부분·중단 실행 하나로 비교가 끊긴다. 겹치는 테스트 비교는 `--runxfail`, `-p` 같은 인수가 결과를 바꿔 거짓 회복을 낼 수 있다 | 사용자가 부분 실행끼리 비교를 원하면 |
| A4 비교 저장 | 표시 때 계산 / 기록 때 diff 저장 | **표시 때 계산.** 낡은 diff가 남지 않고, 규칙을 바꿔도 이전 없이 된다 | 테스트 수천 개에서 화면 갱신이 느리면 |
| A5 환경 키 | 등록 env id + 지문 / 집계기 `env.id` | **등록 env id + 지문.** `env.id`는 앱(UUID)과 터미널(prefix 해시)이 달라 한 환경이 둘로 갈린다 | 없음 |

### 8.2 정할 것(추천 기본값)

1. **오류(error)를 실패 쪽으로 세나.** 추천: 센다, 목록에 "· 오류" 표시. 대안: 오류 전환을 비교 제외로 둔다.
2. **보존 개수.** 추천: 환경마다 20건.
3. **부분 선택 규칙.** 추천: 인수가 정확히 같을 때만 비교. 대안: 겹치는 테스트만 비교하되 회복은 빼고 새 실패만 보인다.
4. **플러그인 버전 변경.** 추천: 지문에 넣지 않음(집계 규칙은 집계기 버전이 아니라 앱이 고르는 환경의 플러그인이 정한다. 0.3.0 하나뿐). 대안: 지문에 넣어 기준을 끊는다.
5. **수집 오류 실행.** 추천: 비교하지 않음. 대안: 영향 없는 테스트만 비교.
6. **선택 항목.** 추천: 최근 5건 목록은 MVP에 넣고, 알림 줄과 캐릭터 문구는 넣지 않는다.
7. **환경·프로젝트 제거 시 이력.** 추천: 남긴다(MVP). 대안: 제거 때 지우고 확인 상자 문구에 "실행 이력도 지웁니다"를 넣는다.

### 8.3 위험

| # | 위험 | 근거 | 대응 |
|---|---|---|---|
| 1 | 같은 환경 터미널 실행 둘이 0.5초 감시 주기 안에 함께 끝나면 앞의 것은 기록되지 않는다 | 코드에서 확인: `ExternalSnapshot.results`는 환경마다 나중 것만 남긴다 | 드물다. 문서 "알려진 제한"에 적는다 |
| 2 | 앱이 꺼져 있을 때 끝난 터미널 실행은 기록되지 않는다. 다음 비교는 그보다 앞선 기록과 맞대어진다 | 코드에서 확인: 감시기가 앱 시작 전 파일을 무시한다(ExternalRuns.swift 410~416행) | 비교 기준 줄에 시각을 보여 어느 실행과 비교했는지 보이게 한다 |
| 3 | 설정 파일(addopts, testpaths)이나 코드가 바뀐 것은 모른다 | 코드에서 확인: `args`에 addopts가 없다(EVENTS.md 112행) | 결과는 새 테스트·사라짐으로 보이고 회복으로는 보이지 않는다. "새 실패"는 원인이 아니라 결과 변화라고 문서에 적는다 |
| 4 | 메인 스레드에서 JSON을 쓴다 | 가정 | 데모 크기는 작다. 느려지면 A1에 따라 옮긴다 |
| 5 | pmh-run이 기본 폴더를 쓰면 앱 이력과 경쟁한다 | 코드에서 확인: `AppPaths.default`를 함께 쓴다 | `--data-dir`일 때만 기록한다 |
| 6 | 발표 전 9단계·8단계 회귀 | 코드에서 확인: `EnvComparison`, `NotificationPresentation`은 고치지 않는다 | 기존 266개 Swift 테스트가 그대로 통과해야 한다 |
| 7 | `history.json`에 nodeid(프로젝트 정보)가 들어간다 | 코드에서 확인 | 로컬 폴더에만 둔다. 이벤트·로그와 같은 수준이다 |

## 9. 작업 순서(개발자 1명, 약 하루)

| 순서 | 작업 | 맡는 파일 | 앞선 결과가 필요한가 | 시간 |
|---|---|---|---|---|
| W1 | `RunEnvironmentInfo`, `RunSummary.env`, `AppPaths.historyFile`, `RunHistory`·`RunRecord`·`HistoryStore`·`recording`, 테스트 1~10 | RunModels.swift, AppPaths.swift, RunHistory.swift | 없음 | 2시간 |
| W2 | `HistoryComparison`, `HistoryPresentation`, 테스트 11~33 | HistoryComparison.swift | W1 타입 | 2.5시간 |
| W3 | 화면 연결: `PopoverState.history`, `build`/`update` 인자, `HistoryView`, AppDelegate 불러오기·기록·저장·경고·로그, 안내 문구 | ResultPresentation.swift, PopoverViewModel.swift, PopoverRootView.swift, HistoryView.swift, AppDelegate.swift | W2 | 1.5시간 |
| W4 | `examples/history_demo/`, `.gitignore`, pmh-run `[이력 …]`, 통합 1~6 | examples/, .gitignore, pmh-run/main.swift | 샘플은 없음(먼저 해도 된다). pmh-run은 W2 | 1시간 |
| W5 | 문서: APP.md 11단계 절과 알려진 제한, README 125행, IMPLEMENTATION_PLAN 11절, 이 문서 | docs/, README.md, IMPLEMENTATION_PLAN.md | W3·W4 결과 | 0.5시간 |

W4의 샘플 부분만 다른 작업과 동시에 해도 안전하다. 나머지는 W1 → W2 → W3 순서다. 화면은 자동 테스트가 없으므로 7.3 순서를 사용자가 확인한다.

## 10. 확인하지 않은 가정

1. **(가정)** 앱 실행의 `args`는 `[]`다. 근거: 앱은 `-m pytest`만 넘기고(RunController.swift 293행), 플러그인은 `invocation_params.args`를 쓴다(plugin.py 233행). 확인 방법: pmh-run 실행 뒤 이벤트 파일 session_start의 `"args": []`.
2. **(가정)** 프로젝트 폴더에서 인수 없이 돌린 터미널 `python -m pytest`도 `[]`라 앱 실행과 비교된다. `PYTEST_ADDOPTS` 환경변수 값은 `invocation_params.args`에 들어가지 않는다고 봤다.
3. **(코드에서 확인)** 플러그인 0.3.0의 집계 결과에는 `env.prefix/python_version/pytest_version`이 늘 있다(plugin.py 98~110행, aggregate.py 192행).
4. **(코드에서 확인)** 터미널 결과는 `merged(external:)`를 거쳐 등록 env id 키로 들어온다(RunModels.swift 348~366행).
5. **(가정)** 데모 크기(테스트 5개, 기록 수십 건)에서는 메인 스레드 저장 시간이 체감되지 않는다.
6. **(가정)** ■ 중지 때 pytest가 5초 안에 끝나 집계 state가 `interrupted`가 된다. 늦어서 SIGKILL되면 `.incomplete(stopped: true)`다. 어느 쪽이든 비교하지 않으므로 결과는 같다.
7. **(코드에서 확인)** `.pytest_cache`의 `--lf` 공유(9단계)는 이력 판정에 쓰이지 않는다.
8. **(확인하지 않음)** 실제 화면 배치(오른쪽 단 460pt 폭 안에서 긴 nodeid 줄임). 사용자가 화면에서 확인해야 한다.

## 11. 구현 중 바뀐 점(2026-12-14)

설계의 규칙은 그대로이고, 코드에 맞추느라 달라진 곳과 덧붙인 것만 적는다.

1. **`HistorySectionModel`에 필드 4개를 더했다.** `newFailureCount`, `recoveredCount`, `newFailuresMoreText`, `recoveredMoreText`. 5절의 "50건까지만 그리고 나머지는 'N건 더 있음'"을 모델에서 처리하려면 자르기 전 건수가 필요하다(화면 제목 "새 실패 N"). 기존 필드의 뜻은 같다. `newFailures`·`recovered`는 최대 50개다.
2. **`environmentDifference`는 `EnvironmentDifference?`를 돌려준다.** nil이 "같다"이고 `.unknown`·`.changed(문구)`가 값이다(4.2의 "nil이면 같다"를 타입으로 옮김). 문구는 지난 기록 → 이번 기록 방향이다.
3. **`HistoryStore.load()`는 버전을 먼저 본다.** `version`만 읽어 1보다 크면 전체 디코드 없이 "더 새로운 버전"으로 처리한다. 설계대로 전체 디코드를 먼저 하면, 더 새로운 형식의 모양이 달라 실패했을 때 깨진 파일로 오해해 `.broken`으로 옮겨 버린다. 2.4 표의 결과(빈 이력, 저장 안 함, 경고)는 같다.
4. **`PopoverState.history`는 환경을 고르면 늘 값이 있다.** 기록이 없으면 `emptyText`만 채운 모델이다(5절 "기록 없음" 문구를 보이려는 것).
5. **안내 줄(`notes`) 순서:** 건너뜀, "새 실패와 회복이 없습니다.", 사라짐, 제외, 새 테스트 실패. 제외 안내는 비교 제외가 1건 이상일 때만 보이고, 상태가 바뀐 것만 " 상태가 바뀐 것: 이름(실패 → skip), …"을 덧붙인다(같은 상태끼리인 skip → skip은 뺀다).
6. **`pmh-run`은 단일 모드와 `--env` 여러 환경 모드 모두 `--data-dir`이 있을 때 기록한다.** 여러 환경 모드에서는 줄 이름 뒤에 환경 이름이 붙는다(`[이력 기준 pmh-3.9]`). 이력 줄은 `[결과]` 앞에 나온다. 단일 모드 환경 id는 설계대로 `pmh-run`이다.
7. **테스트 수:** 설계 8.3-6의 "기존 266개"는 실제로 277개였다. 이력 테스트 38개를 더해 315개가 통과한다(P1 전부와 P2 4개 포함).


## 12. 독립 리뷰 뒤 처리(2026-12-14)

막는 지적은 없었다. 작은 지적 4건을 모두 고쳤다.

- 고침: 깨진 `history.json`을 `.broken`으로 옮기지 못하면 저장하지 않는다(`writable: moved`). 그대로 두면 다음 기록이 원본을 덮어쓴다.
- 고침: `recordsAppAndTerminalResultsOnce`가 `finishedAt` 정렬을 실제로 확인하도록 끝난 순서를 환경 id 순서와 다르게 했다. `keepsNewestTwentyPerEnvironment`에 같은 환경 id를 쓰는 다른 프로젝트 기록이 정리되지 않는지 더했다.
- 고침: 진행 갱신마다 이력 절을 다시 비교하지 않도록 `HistorySectionCache`를 두었다. 고른 환경의 run_id 목록, 저장 여부, 날짜가 같으면 지난 값을 그대로 쓴다. run_id 목록 전체를 키로 삼아 보존 정리로 오래된 기록만 빠져도 다시 계산한다. 날짜를 키에 넣은 이유는 자정이 지나면 시각 문구에 날짜가 붙기 때문이다.
- 고침: 이력 파일을 읽지 못했거나(저장 꺼짐) 저장에 실패한 세션에서는 "다시 시작해도 유지됩니다"라고 말하지 않는다. 기록이 없으면 빈 상태 문구가 사라진다고 알리고, 기록이 있으면 안내 줄 "이력 파일 문제로 지금은 저장하지 않습니다…"를 더한다.
- 알려진 제한에 더함: 같은 환경에서 앱 실행과 터미널 실행이 거의 동시에 끝나면 앞의 것이 화면과 이력에 남지 않을 수 있다(8.3 위험 1과 같은 종류). 잘못된 표시가 아니라 기록 누락이다.
