// 앱의 실행 로직(RunController)을 화면 없이 돌려 보는 개발용 명령줄 도구.
// 사용법 1(환경 하나):
//   pmh-run <python 경로> <프로젝트 폴더> [--data-dir <폴더>] [--stop-after <초>] [--map <scan.py 경로>]
// 사용법 2(여러 환경 동시 실행, [모두 실행]과 같은 startAll):
//   pmh-run --env <이름>=<python 경로> [--env ...] <프로젝트 폴더>
//           [--data-dir <폴더>] [--stop-after <초> [--stop-env <이름>]] [--max <동시 실행 수>]
// 출력의 [화면]·[비교]·[캐릭터]·[알림]·[확인 필요] 줄은 앱 화면과 같은 함수로 만든 값이라, 화면 없이 결과를 확인할 수 있다.
// --data-dir를 줄 때만 실행 이력(history.json)을 불러와 기록하고 [이력 …] 줄을 찍는다(11단계). 한 data-dir에는 한 프로젝트만 쓴다.
// 기본 폴더를 쓸 때 기록하지 않는 이유: 실행 중인 앱이 메모리 값으로 같은 파일을 덮어쓴다.
// --map을 주면(사용법 1만) 결과를 찍은 뒤 같은 python으로 프로젝트를 스캔하고, 맵 창과 같은 MapPresentation·MapReplay 값을
// [맵 …] 줄로 찍는다(12단계). 이 줄도 실제 함수 호출 경로가 아니라 실행 순서와 판정이다.
// 사용법 2는 총 시간과 환경별 소요 시간의 합도 적는다. 합보다 총 시간이 짧으면 동시에 돌았다는 뜻이다.
// 종료 코드: 0 결과를 받음, 2 인수 오류, 3 시작 거절/시간 초과.
import Foundation
import PMHCore

var args = Array(CommandLine.arguments.dropFirst())

/// 같은 옵션이 여러 번 있으면 첫 번째만 쓴다.
func take(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}

/// 이유가 여러 줄이면 grep으로 확인하기 어려워 줄바꿈을 " / "로 바꾼다.
func printAttention(_ tag: String, _ groups: [AttentionGroup]) {
    for group in groups {
        print("\(tag) \(group.summary.replacingOccurrences(of: "\n", with: " / "))")
    }
}

/// 입력 순서를 지킨다.
func takeAll(_ name: String) -> [String] {
    var values: [String] = []
    while let v = take(name) { values.append(v) }
    return values
}

/// --data-dir가 있을 때만 기록한다. 화면과 같은 HistoryPresentation 값을 줄로 찍는다.
func recordHistory(registry: Registry, snapshot: RunSnapshot, envIDs: [String], tagSuffix: (String) -> String) {
    guard dataDir != nil else { return }
    var keeper = HistoryKeeper(store: HistoryStore(fileURL: paths.historyFile))
    if let warning = keeper.loadWarning { print("[이력 경고] \(warning)") }
    let added = keeper.record(registry: registry, snapshot: snapshot)
    if let failure = keeper.saveError { print("[이력 경고] \(failure)") }
    let history = keeper.history
    for envID in envIDs {
        let s = tagSuffix(envID)
        let section = HistoryPresentation.section(history: history, projectID: historyProjectID, envID: envID, saving: keeper.saving)
        if let empty = section.emptyText { print("[이력 기준\(s)] \(empty)"); continue }
        print("[이력 기록\(s)] 새로 \(added.filter { $0.envID == envID }.count)건 · 전체 \(history.records(projectID: historyProjectID, envID: envID).count)건")
        if let text = section.latestText { print("[이력 마지막\(s)] \(text)") }
        if let text = section.scopeText { print("[이력 기준\(s)] \(text)") }
        for name in section.newFailures { print("[이력 새 실패\(s)] \(name)") }
        for name in section.recovered { print("[이력 회복\(s)] \(name)") }
        if let text = section.summaryText { print("[이력 요약\(s)] \(text)") }
        for note in section.notes { print("[이력 안내\(s)] \(note)") }
        for row in section.recent { print("[이력 최근\(s)] \(row.text)") }
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

let usage = """
사용법: pmh-run <python> <프로젝트 폴더> [--data-dir DIR] [--stop-after SEC] [--map SCAN_PY]
       pmh-run --env 이름=python [--env 이름=python ...] <프로젝트 폴더> [--data-dir DIR] [--stop-after SEC [--stop-env 이름]] [--max N]
"""
/// 사용법 1의 환경 id. 등록 정보 없이 돌리므로 이 이름 하나로 실행·결과를 찾는다.
let singleEnvID = "pmh-run"

let dataDir = take("--data-dir")
let stopAfter = take("--stop-after").flatMap(Double.init)
let stopEnv = take("--stop-env")
let maxRuns = take("--max").flatMap(Int.init)
let envSpecs = takeAll("--env")
/// 자식은 다른 작업 폴더에서 돌므로 상대 경로를 여기서 바꾼다(python 경로는 PATH에도 들어간다).
/// 심볼릭 링크는 풀지 않는다. 풀면 가상환경 밖의 python이 된다.
func absolutePath(_ path: String) -> String {
    URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
}
let mapScript = take("--map").map(absolutePath)

// = 뒤의 ~는 셸이 펼치지 않아 여기서 펼친다. 빠뜨리면 "~/.venvs/..."를 그대로 실행하려다 실패한다.
var targets: [RunTarget] = []
for spec in envSpecs {
    guard let eq = spec.firstIndex(of: "="), eq != spec.startIndex else { fail("--env 값은 이름=python경로 꼴이어야 합니다: \(spec)") }
    let name = String(spec[..<eq])
    let python = absolutePath(String(spec[spec.index(after: eq)...]))
    if targets.contains(where: { $0.envID == name }) { fail("같은 환경 이름을 두 번 줬습니다: \(name)") }
    targets.append(RunTarget(envID: name, pythonPath: python))
}

let multi = !targets.isEmpty
guard args.count == (multi ? 1 : 2) else { fail(usage) }
if stopEnv != nil && !multi { fail("--stop-env는 --env와 함께만 씁니다.\n" + usage) }
if mapScript != nil && multi { fail("--map은 환경 하나(사용법 1)에서만 씁니다.\n" + usage) }
if let s = stopEnv, !targets.contains(where: { $0.envID == s }) { fail("--stop-env \(s)는 --env에 없는 이름입니다.") }
if stopEnv != nil && stopAfter == nil { fail("--stop-env는 --stop-after와 함께 줘야 합니다.") }
if multi && (maxRuns ?? 1) < 1 { fail("--max는 1 이상이어야 합니다.") }
let projectPath = (args[multi ? 0 : 1] as NSString).expandingTildeInPath
if !multi { args[0] = absolutePath(args[0]) }

/// 이력의 프로젝트 id. 등록 정보 없이 돌리므로 고정 값이고, 그래서 data-dir 하나에는 프로젝트 하나만 쓴다.
let historyProjectID = UUID(uuidString: "00000000-0000-0000-0000-00000000A11E")!

let paths = dataDir.map { AppPaths(base: URL(fileURLWithPath: $0)) } ?? AppPaths.default
let done = DispatchSemaphore(value: 0)
/// 같은 문구를 반복해서 찍지 않는다.
var lastText: [String: String] = [:]
/// 시작 전 빈 상태 알림으로 "모두 끝남"을 오판하지 않게 한다.
var armed = false
let wallStart = Date()

// 이 도구에는 메인 런루프가 없어 알림을 별도 직렬 큐로 받는다. 아래 변수는 이 큐에서만 바꾼다.
let notifyQueue = DispatchQueue(label: "pmh-run.notify")
let controller = RunController(paths: paths, maxConcurrentRuns: maxRuns ?? RunController.maxConcurrentRuns,
                               notifyQueue: notifyQueue) { snap in
    for (envID, a) in snap.actives.sorted(by: { $0.key < $1.key }) {
        let text = a.stopping ? "중지하는 중 (\(a.phase.text))" : a.phase.text
        if text != lastText[envID] {
            lastText[envID] = text
            print(multi ? "[진행 \(envID)] \(text)" : "[진행] \(text) run=\(a.runID)")
        }
    }
    if armed && snap.actives.isEmpty { done.signal() }
}

if multi {
    let r = controller.startAll(envs: targets, projectPath: projectPath)
    notifyQueue.sync { armed = true }
    guard let batchID = r.batchID else { print("[거절] 시작한 환경이 없습니다"); exit(3) }
    print("[묶음] \(batchID) · 시작 \(r.started.joined(separator: ", "))"
          + (r.queued.isEmpty ? "" : " · 차례 기다림 \(r.queued.joined(separator: ", "))"))
    for t in targets { print("[시작] \(t.envID) run=\(r.runIDs[t.envID] ?? "-") python=\(t.pythonPath)") }
    // 아주 빨리 모두 실패하면 startAll이 알린 상태가 이미 비었을 수 있어 한 번 더 확인한다.
    notifyQueue.async { if controller.snapshot.actives.isEmpty { done.signal() } }
} else {
    let result = controller.start(envID: singleEnvID, pythonPath: args[0], projectPath: projectPath)
    notifyQueue.sync { armed = true }
    guard case .started(let runID) = result else { print("[거절] \(result)"); exit(3) }
    print("[시작] run=\(runID)")
    notifyQueue.async { if controller.snapshot.actives.isEmpty { done.signal() } }
}

if let delay = stopAfter {
    DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
        if let env = stopEnv {
            print("[중지 요청] \(env)")
            controller.stop(envID: env)
        } else if multi {
            print("[중지 요청] 모든 환경")
            controller.stopAll()
        } else {
            controller.stop(envID: singleEnvID)
        }
    }
}
if done.wait(timeout: .now() + 300) == .timedOut { print("[시간 초과]"); exit(3) }
let wall = Date().timeIntervalSince(wallStart)
let snap = controller.snapshot

if multi {
    var sum: TimeInterval = 0
    for t in targets {
        let outcome = snap.results[t.envID]
        let elapsed = snap.elapsed[t.envID]
        sum += elapsed ?? 0
        let screen = ResultPresentation.detail(envID: t.envID, active: nil, outcome: outcome,
                                               elapsed: elapsed, blockedReason: nil)
        print("[결과 \(t.envID)] \(outcome?.title ?? "없음") · 소요 \(screen.elapsedText) · 묶음 \(snap.batchIDs[t.envID] ?? "-")")
        if let detail = outcome?.detail { print("[상세 \(t.envID)] \(detail)") }
        for entry in screen.failures {
            print("[실패 \(t.envID)] \(entry.statusLabel) \(entry.title) @ \(entry.locationText ?? "-") : \(entry.summary ?? "")")
        }
        printAttention("[확인 필요 \(t.envID)]", screen.attentionGroups)
        if let runID = snap.runIDs[t.envID] {
            print("[파일 \(t.envID)] events=\(paths.eventsFile(runID: runID).path)")
        }
    }
    let batchDone = snap.batchIDs.values.first.flatMap { snap.batches[$0] }?.isFinished
    print(String(format: "[총 시간] %.1f초 · 환경별 소요 합 %.1f초 · 묶음 끝남 %@", wall, sum,
                 batchDone.map { $0 ? "예" : "아니오" } ?? "-"))
    // 등록 정보는 --env 이름을 환경 이름·id로 쓴 임시 프로젝트 하나다.
    let project = Project(path: projectPath, environments: targets.map {
        PMHEnvironment(id: $0.envID, name: $0.envID, pythonPath: $0.pythonPath)
    })
    let registry = Registry(projects: [project])
    recordHistory(registry: Registry(projects: [Project(id: historyProjectID, path: projectPath, environments: project.environments)]),
                  snapshot: snap, envIDs: targets.map(\.envID)) { " \($0)" }
    if let cmp = EnvComparison.build(project: project, checks: [:], snapshot: snap, selectedEnvID: targets.first?.envID) {
        print("[비교] 열 \(cmp.columns.map(\.name).joined(separator: ", ")) · \(cmp.relationText ?? "-")")
        if let warning = cmp.warning { print("[비교 경고] \(warning)") }
        for note in cmp.notes { print("[비교 안내] \(note)") }
        for row in cmp.differingRows {
            let cells = zip(cmp.columns, row.cells).map { "\($0.0.name)=\($0.1.label)" }.joined(separator: " ")
            print("[비교 다름] \(row.title) : \(cells)")
        }
        print("[비교 같음] \(cmp.sameSummary ?? "없음")")
    } else {
        print("[비교] 결과가 있는 환경이 2개 미만이라 비교 절이 보이지 않습니다")
    }
    let character = CharacterPresentation.state(registry: registry, snapshot: snap)
    print("[캐릭터] pose=\(character.pose.rawValue) label=\(character.label) env=\(character.envID ?? "-")")
    for line in character.help.split(separator: "\n") { print("[캐릭터 도움말] \(line)") }
    for decision in NotificationPresentation.decisions(registry: registry, snapshot: snap, handled: [], enabled: true) {
        switch decision {
        case .send(let n): print("[알림] id=\(n.identifier) env=\(n.envID) 제목=\(n.title) 본문=\(n.body.replacingOccurrences(of: "\n", with: " / "))")
        case .skip(let id, _, let reason, _): print("[알림 안 보냄] id=\(id) 이유=\(reason)")
        }
    }
    exit(0)
}

let outcome = snap.results[singleEnvID]
recordHistory(registry: Registry(projects: [Project(id: historyProjectID, path: projectPath,
                                                    environments: [PMHEnvironment(id: singleEnvID, name: singleEnvID, pythonPath: args[0])])]),
              snapshot: snap, envIDs: [singleEnvID]) { _ in "" }
print("[결과] \(outcome?.title ?? "없음")")
if let detail = outcome?.detail { print("[상세] \(detail)") }
let screen = ResultPresentation.detail(envID: singleEnvID, active: nil, outcome: outcome,
                                       elapsed: snap.elapsed[singleEnvID], blockedReason: nil)
print("[화면 제목] \(screen.headline)")
print("[화면 링] 진행 \(screen.progressRing.center) · 통과율 \(screen.passRing.center) (\(screen.passRing.caption)) · 소요 \(screen.elapsedText)")
if !screen.counts.isEmpty {
    print("[화면 건수] " + screen.counts.map { "\($0.label) \($0.value)" }.joined(separator: " · "))
}
for entry in screen.failures {
    print("[화면 실패] \(entry.statusLabel) \(entry.title) @ \(entry.locationText ?? "-") : \(entry.summary ?? "")")
    // traceback은 길어서 줄 수와 마지막 줄만 적는다.
    for section in entry.sections {
        let lines = section.detail?.split(separator: "\n", omittingEmptySubsequences: false) ?? []
        print("[화면 상세]   \(section.title): traceback \(lines.count)줄, 마지막 줄: \(lines.last.map(String.init) ?? "-")")
    }
}
printAttention("[확인 필요]", screen.attentionGroups)
for note in screen.notes { print("[화면 안내] \(note)") }
if let runID = snap.runIDs[singleEnvID] {
    print("[파일] events=\(paths.eventsFile(runID: runID).path)")
    print("[파일] log=\(paths.logFile(runID: runID).path)")
}

/// 맵 창과 같은 함수로 만든 값을 줄로 찍는다. 화면 없이 "샘플이 맵에 나타나고 재생이 결과와 같은지"를 확인한다.
func printMap(script: String, python: String, outcome: RunOutcome?) {
    let started = Date()
    let root = URL(fileURLWithPath: projectPath).standardizedFileURL.path
    let scanOutcome = ProjectScanner.run(runner: SystemProcessRunner(), pythonPath: python, scriptPath: script, root: root)
    let scanSeconds = Date().timeIntervalSince(started)
    print("[맵 안내] \(MapPresentation.bannerText)")
    let state: MapScanState
    switch scanOutcome {
    case .scanned(let scan):
        state = .scanned(scan, at: Date(), envName: singleEnvID)
        print("[맵 스캔] \(MapPresentation.scanCountsText(scan)) · Python \(scan.pythonVersion) · 시간 \(String(format: "%.2f", scanSeconds))초")
    case .failed(let message):
        state = .failed(message: message, at: Date())
        print("[맵 스캔 실패] \(message)")
    }
    let input = MapInput(projectName: (projectPath as NSString).lastPathComponent, projectPath: projectPath,
                         scanState: state, envID: singleEnvID, envName: singleEnvID, outcome: outcome,
                         runID: snap.runIDs[singleEnvID], source: snap.sources[singleEnvID],
                         finishedAt: snap.finishedAt[singleEnvID])
    let model = MapPresentation.build(input)
    for line in model.partialFailures { print("[맵 부분 실패] \(line)") }
    for line in model.unreadFiles { print("[맵 읽지 않음] \(line)") }
    if let text = model.truncatedText { print("[맵 잘림] \(text)") }
    if let text = model.excludedText { print("[맵 제외] \(text)") }
    print("[맵 결과] \(MapPresentation.observedColumnTitle): \(model.resultText ?? model.resultEmptyText ?? "-")")
    for row in model.rows {
        if !row.observed.isEmpty { print("[맵 노드] \(row.id) ← \(row.observed.map(\.text).joined(separator: " · "))") }
        if let note = row.observedNote { print("[맵 수집 안 됨] \(row.id) · \(note)") }
    }
    if let match = model.match {
        let byLocation = match.methods.values.filter { $0 == .location }.count
        print("[맵 맞춤] 위치 \(byLocation) · 이름 \(match.methods.count - byLocation) · 없음 \(match.unmatched.count)")
    }
    for line in model.unmatched { print("[맵 없음] \(line)") }
    for note in model.notes { print("[맵 안내] \(note)") }
    guard model.replay.enabled, let match = model.match, let outcome = outcome,
          let plan = MapReplay.plan(runID: snap.runIDs[singleEnvID] ?? "-", envID: singleEnvID, envName: singleEnvID,
                                    outcome: outcome, source: snap.sources[singleEnvID], match: match) else {
        print("[맵 재생 불가] \(model.replay.help)")
        return
    }
    print("[맵 재생 안내] \(model.replay.help) · 테스트당 \(String(format: "%.2f", plan.stepDuration))초 · 총 \(String(format: "%.1f", plan.totalDuration))초")
    for step in plan.steps {
        let node = step.nodeID.map { " · 노드 \($0)" } ?? MapPresentation.unmatchedSuffix
        print("[맵 재생] \(step.index + 1)/\(plan.steps.count) \(step.nodeid) · \(step.cell.label)\(node) · 포즈 \(step.pose.rawValue)")
    }
    if let first = MapReplay.characterState(plan: plan, frame: .showing(0)) {
        print("[맵 캐릭터] label=\(first.label) key=\(first.key) help=\(first.help)")
    }
    if let end = MapReplay.characterState(plan: plan, frame: .ending) {
        print("[맵 재생 끝] \(ResultPresentation.resultStatusText(outcome, source: snap.sources[singleEnvID])) · 포즈 \(end.pose.rawValue)")
        for line in end.help.split(separator: "\n").dropFirst() { print("[맵 재생 끝 안내] \(line)") }
    }
}

if let script = mapScript { printMap(script: script, python: args[0], outcome: outcome) }
