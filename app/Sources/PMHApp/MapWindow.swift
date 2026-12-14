// 12단계 "프로젝트 맵" 창. 스캔 실행, 재생 타이머, 그리기만 맡고 문구·맞추기·재생 계획은 PMHCore(MapPresentation, MapReplay)가 정한다.
// 맵은 정적 정의와 한 실행의 관측 결과를 겹친 것이지 실제 함수 호출 경로가 아니다. 띠 문구를 늘 맨 위에 보인다.
// 화면 자동화가 없어 스캔·재생은 로그(category map)로 확인한다.

import AppKit
import os
import PMHCore
import SwiftUI

/// AppDelegate가 하나 만든다. 메인 스레드에서만 쓴다.
final class MapWindowController: NSObject, NSWindowDelegate {
    static let log = Logger(subsystem: "dev.yohwan.pytest-menu-helper", category: "map")

    /// 캐릭터를 다시 계산하라는 알림. AppDelegate가 updateCharacter로 잇는다.
    var onReplayFrame: () -> Void = {}

    private let scriptURL: URL?
    private let model = MapWindowModel()
    private var window: NSWindow?

    private var projectID: UUID?
    /// 메모리에만 둔다. 등록 경로가 바뀌면(폴더 다시 지정) 스캔하지 않은 것으로 본다.
    private var scans: [UUID: (path: String, state: MapScanState)] = [:]
    /// 늦게 도착한 이전 스캔 결과가 새 스캔을 덮어쓰지 않게 한다.
    private var scanTokens: [UUID: UUID] = [:]
    /// 스캔 상태가 바뀔 때마다 올린다. 큰 스캔 값을 0.25초마다 비교하지 않으려고 이 숫자로 대신한다.
    private var scanGeneration = 0
    /// 창을 연 뒤 아직 자동 스캔하지 못한 프로젝트. 앱을 막 켜 환경 검사가 끝나기 전이면 검사가 끝날 때 스캔한다.
    private var autoScanPending: Set<UUID> = []

    private var registry = Registry()
    private var checks: [String: EnvCheck] = [:]
    private var snapshot = RunSnapshot()
    private var missingFolders: Set<UUID> = []
    private var liveRunning = false
    private var characterVisible = true

    private struct BuildKey: Equatable {
        var projectID: UUID; var path: String; var name: String; var folderMissing: Bool; var scanGeneration: Int
        var blocked: String?; var envID: String?; var envName: String?; var runID: String?; var finishedAt: Date?
        var outcomeTitle: String?; var source: RunSource?; var liveRunning: Bool; var characterVisible: Bool
        var day: DateComponents
    }
    private var lastKey: BuildKey?

    private var player: MapReplayPlayer?
    private var plan: ReplayPlan?
    private var frame: ReplayFrame = .finished
    /// 재생을 시작한 결과. 같은 환경에 새 결과가 오면 재생을 멈춘다.
    private var replayRunID: String?

    init(scriptURL: URL?) {
        self.scriptURL = scriptURL
        super.init()
        model.onRescan = { [weak self] in self?.startScan() }
        model.onSelectEnv = { [weak self] id in self?.selectEnv(id) }
        model.onStartReplay = { [weak self] in self?.startReplay() }
        model.onStopReplay = { [weak self] in self?.stop(note: nil, notify: true, reason: "■") }
        model.onSkipReplay = { [weak self] in self?.player?.skipToEnd() }
    }

    /// 최소화한 창은 isVisible이 거짓이다. 그래도 갱신해야 복원했을 때 지난 결과가 남지 않는다.
    var isOpen: Bool { window.map { $0.isVisible || $0.isMiniaturized } ?? false }

    /// 재생 중이 아니면 nil이라 캐릭터는 실제 상태를 따른다.
    var replayCharacterState: CharacterState? {
        guard let plan = plan else { return nil }
        return MapReplay.characterState(plan: plan, frame: frame)
    }

    func show(projectID: UUID, envID: String?) {
        if self.projectID != projectID || model.selectedEnvID != envID {
            stop(note: nil, notify: true, reason: "프로젝트·환경 바뀜")
        }
        self.projectID = projectID
        model.selectedEnvID = envID
        model.replayNote = nil
        let window = self.window ?? makeWindow()
        // 이번 앱 실행에서 처음 여는 프로젝트면 한 번 자동으로 스캔한다. 그 뒤는 [다시 스캔]으로만.
        if case .notScanned = currentScanState() { autoScanPending.insert(projectID) }
        lastKey = nil
        recompute()
        // Dock 없는 앱이라 활성화하지 않으면 다른 앱 창 뒤에 뜬다.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func update(registry: Registry, checks: [String: EnvCheck], snapshot: RunSnapshot,
                missingFolders: Set<UUID>, liveRunning: Bool, characterVisible: Bool) {
        self.registry = registry; self.checks = checks; self.snapshot = snapshot
        self.missingFolders = missingFolders; self.liveRunning = liveRunning; self.characterVisible = characterVisible
        // 창을 그리지 않는 동안에도 본다. 재생 중인 환경·프로젝트가 지워지면 캐릭터가 지운 환경을 계속 재생한다.
        if let plan = plan, let reason = MapSessionRules.replayStopReason(
            planEnvID: plan.envID, planRunID: replayRunID, registry: registry, projectID: projectID,
            selectedEnvID: model.selectedEnvID, currentRunID: snapshot.runIDs[plan.envID]) {
            stop(note: nil, notify: true, reason: reason)
        }
        guard isOpen else { return }
        recompute()
    }

    /// AppDelegate.updateCharacter가 부른다. 부르는 쪽이 바로 실제 상태를 넣으므로 다시 알리지 않는다.
    func stopReplay(note: String?) {
        stop(note: note, notify: false, reason: note ?? "요청")
    }

    func windowWillClose(_ notification: Notification) {
        stop(note: nil, notify: true, reason: "창 닫힘")
    }

    /// 키가 같으면 recompute가 바로 돌아오므로 여러 번 불려도 비용이 없다.
    func windowDidDeminiaturize(_ notification: Notification) { recompute() }
    func windowDidBecomeKey(_ notification: Notification) { recompute() }

    // MARK: 창

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = MapPresentation.titlePrefix
        window.contentMinSize = NSSize(width: 640, height: 420)
        window.contentViewController = NSHostingController(rootView: MapRootView(model: model))
        window.setContentSize(NSSize(width: 900, height: 640))
        window.delegate = self
        window.center()
        self.window = window
        return window
    }

    // MARK: 값 만들기

    private var project: Project? { projectID.flatMap { id in registry.projects.first { $0.id == id } } }

    private func currentScanState() -> MapScanState {
        guard let project = project, let cached = scans[project.id], cached.path == project.path else { return .notScanned }
        return cached.state
    }

    private func recompute() {
        guard let project = project else {
            // 등록에서 빠진 프로젝트의 맵을 남기지 않는다.
            if projectID != nil { window?.close() }
            return
        }
        let envs = project.environments
        let selected = MapSessionRules.resolveSelectedEnv(current: model.selectedEnvID, envIDs: envs.map(\.id))
        if selected.changed {
            // 고른 환경이 지워져 다른 환경으로 바뀌었다. 설계 4.4: 맵의 환경이 바뀌면 재생을 멈춘다.
            stop(note: nil, notify: true, reason: "고른 환경이 등록에서 빠짐")
            model.selectedEnvID = selected.envID
        }
        let envID = model.selectedEnvID
        let env = envs.first { $0.id == envID }
        let folderMissing = missingFolders.contains(project.id)
        let blocked = MapPresentation.scanBlockedReason(folderMissing: folderMissing, scriptAvailable: scriptURL != nil,
                                                        hasEnvironment: env != nil, check: envID.flatMap { checks[$0] })
        let outcome = envID.flatMap { snapshot.results[$0] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let key = BuildKey(projectID: project.id, path: project.path, name: project.name, folderMissing: folderMissing,
                           scanGeneration: scanGeneration, blocked: blocked, envID: envID, envName: env?.name,
                           runID: envID.flatMap { snapshot.runIDs[$0] }, finishedAt: envID.flatMap { snapshot.finishedAt[$0] },
                           outcomeTitle: outcome?.title, source: envID.flatMap { snapshot.sources[$0] },
                           liveRunning: liveRunning, characterVisible: characterVisible,
                           day: calendar.dateComponents([.year, .month, .day], from: Date()))
        let options = envs.map { MapEnvOption(id: $0.id, name: $0.name) }
        if model.envOptions != options { model.envOptions = options }
        // pushPopoverState는 진행 갱신마다(0.25초) 불린다. 입력이 같으면 맞추기를 다시 하지 않는다.
        if key == lastKey { return }
        lastKey = key
        let input = MapInput(projectName: project.name, projectPath: project.path, folderMissing: folderMissing,
                             scanState: currentScanState(), scanBlockedReason: blocked, envID: envID, envName: env?.name,
                             outcome: outcome, runID: key.runID, source: key.source, finishedAt: key.finishedAt,
                             liveRunning: liveRunning, characterVisible: characterVisible)
        let next = MapPresentation.build(input)
        if next.defaultExpandedFiles != model.lastDefaults {
            // 새 스캔이나 새 결과가 오면 기본 펼침으로 돌아간다. 그 사이 사용자가 접고 편 것은 유지한다.
            model.lastDefaults = next.defaultExpandedFiles
            model.expandedFiles = next.defaultExpandedFiles
        }
        if model.model != next { model.model = next }
        window?.title = next.title
        if autoScanPending.contains(project.id), next.canScan {
            autoScanPending.remove(project.id)
            if case .notScanned = input.scanState { startScan() }
        }
    }

    // MARK: 스캔

    private func startScan() {
        guard let project = project, let envID = model.selectedEnvID,
              let env = project.environments.first(where: { $0.id == envID }) else { return }
        if case .scanning = currentScanState() { return }
        guard let script = scriptURL?.path else { return }
        stop(note: nil, notify: true, reason: "다시 스캔")
        let token = UUID()
        scanTokens[project.id] = token
        setScan(project.id, path: project.path, .scanning(envName: env.name))
        let python = env.pythonPath, root = project.path, projectID = project.id, envName = env.name
        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = ProjectScanner.run(runner: SystemProcessRunner(), pythonPath: python, scriptPath: script, root: root)
            let elapsed = Date().timeIntervalSince(started)
            MainRunLoop.perform {
                guard let self = self, self.scanTokens[projectID] == token else { return }
                let current = self.registry.projects.first(where: { $0.id == projectID })
                guard MapSessionRules.scanResultApplies(requestedPath: root, currentPath: current?.path) else {
                    // 스캔 도중 폴더를 다시 지정했다. 옛 폴더의 맵을 새 경로로 저장하면 안 된다.
                    self.scans[projectID] = nil
                    self.scanGeneration += 1
                    self.recompute()
                    Self.log.notice("[맵 스캔 버림] 스캔 도중 프로젝트 경로가 바뀜")
                    return
                }
                switch outcome {
                case .scanned(let scan):
                    self.setScan(projectID, path: root, .scanned(scan, at: Date(), envName: envName))
                    Self.log.notice("[맵 스캔] 파일 \(scan.files.count) · 정의 \(scan.nodeCount) · 부분 실패 \(scan.failedFiles.count) · 제외 \(scan.excludedDirCount) · 시간 \(String(format: "%.2f", elapsed), privacy: .public)초 · Python \(scan.pythonVersion, privacy: .public) · root=\(scan.root, privacy: .public)")
                case .failed(let message):
                    self.setScan(projectID, path: root, .failed(message: message, at: Date()))
                    Self.log.notice("[맵 스캔 실패] \(message, privacy: .public)")
                }
            }
        }
    }

    /// path는 스캔을 요청한 경로다. 지금 등록 경로를 쓰면 다시 지정한 폴더에 옛 맵이 붙는다.
    private func setScan(_ projectID: UUID, path: String, _ state: MapScanState) {
        scans[projectID] = (path, state)
        scanGeneration += 1
        recompute()
    }

    private func selectEnv(_ id: String) {
        guard model.selectedEnvID != id else { return }
        stop(note: nil, notify: true, reason: "환경 바뀜")
        model.selectedEnvID = id
        recompute()
    }

    // MARK: 재생

    private func startReplay() {
        if let envID = model.selectedEnvID, let built = model.model,
           !MapSessionRules.modelIsCurrent(modelRunID: built.runID, liveRunID: snapshot.runIDs[envID]) {
            // 갱신을 건너뛴 사이 새 결과가 왔다. 옛 맞추기로 새 결과를 재생하지 않게 먼저 다시 만든다.
            lastKey = nil
            recompute()
        }
        guard let current = model.model, current.replay.enabled, let match = current.match,
              let envID = model.selectedEnvID,
              MapSessionRules.modelIsCurrent(modelRunID: current.runID, liveRunID: snapshot.runIDs[envID]),
              let outcome = snapshot.results[envID],
              let env = project?.environments.first(where: { $0.id == envID }) else { NSSound.beep(); return }
        let runID = snapshot.runIDs[envID] ?? "unknown"
        guard let plan = MapReplay.plan(runID: runID, envID: envID, envName: env.name, outcome: outcome,
                                        source: snapshot.sources[envID], match: match) else { NSSound.beep(); return }
        stop(note: nil, notify: false, reason: "새 재생")
        self.plan = plan
        replayRunID = snapshot.runIDs[envID]
        model.replayNote = nil
        model.replaying = true
        Self.log.notice("[맵 재생 시작] run=\(runID, privacy: .public) env=\(env.name, privacy: .public) 단계 \(plan.steps.count) · 테스트당 \(String(format: "%.2f", plan.stepDuration), privacy: .public)초")
        let player = MapReplayPlayer(plan: plan) { [weak self] frame in self?.frameChanged(frame) }
        self.player = player
        player.start()
    }

    private func frameChanged(_ next: ReplayFrame) {
        guard let plan = plan else { return }
        frame = next
        switch next {
        case .moving(let i), .showing(let i):
            let step = plan.steps[i]
            model.replayNodeID = step.nodeID
            // 재생 노드가 접힌 파일 안이면 펼친다.
            if let node = step.nodeID, let row = model.model?.rows.first(where: { $0.id == node }),
               !model.expandedFiles.contains(row.fileID) {
                model.expandedFiles.insert(row.fileID)
            }
            if case .showing = next {
                Self.log.notice("[맵 재생] run=\(plan.runID, privacy: .public) \(i + 1)/\(plan.steps.count) node=\(step.nodeID ?? "-", privacy: .public) nodeid=\(step.nodeid, privacy: .public) 판정=\(step.cell.label, privacy: .public)")
            }
        case .ending:
            model.replayNodeID = nil
            Self.log.notice("[맵 재생 끝] run=\(plan.runID, privacy: .public) \(plan.endLabel, privacy: .public)")
        case .finished:
            stop(note: nil, notify: true, reason: "끝까지 재생함")
            return
        }
        model.replayLine = MapReplay.lineText(plan: plan, frame: next)
        onReplayFrame()
    }

    private func stop(note: String?, notify: Bool, reason: String) {
        guard plan != nil else {
            if let note = note { model.replayNote = note }
            return
        }
        player?.stop()
        player = nil
        plan = nil
        frame = .finished
        replayRunID = nil
        model.replaying = false
        model.replayNodeID = nil
        model.replayLine = nil
        model.replayNote = note
        Self.log.notice("[맵 재생 멈춤] \(reason, privacy: .public)")
        if notify { onReplayFrame() }
    }
}

struct MapEnvOption: Equatable, Identifiable {
    var id: String
    var name: String
}

/// @State는 이 SDK·Command Line Tools에서 컴파일되지 않아 화면 상태를 모두 여기 둔다(PopoverViewModel.swift 1~3행).
final class MapWindowModel: ObservableObject {
    @Published var model: ProjectMapModel?
    @Published var expandedFiles: Set<String> = []
    @Published var replayNodeID: String?
    @Published var replayLine: String?
    @Published var replayNote: String?
    @Published var replaying = false
    @Published var selectedEnvID: String?
    @Published var envOptions: [MapEnvOption] = []
    var lastDefaults: Set<String> = []

    var onRescan: () -> Void = {}
    var onSelectEnv: (String) -> Void = { _ in }
    var onStartReplay: () -> Void = {}
    var onStopReplay: () -> Void = {}
    var onSkipReplay: () -> Void = {}

    func toggleFile(_ id: String) {
        if expandedFiles.contains(id) { expandedFiles.remove(id) } else { expandedFiles.insert(id) }
    }
}

/// 경과 시간만 계산해 ReplayPlan.frame에 넘긴다. 프레임이 바뀔 때만 콜백한다.
final class MapReplayPlayer {
    private let plan: ReplayPlan
    private let onFrame: (ReplayFrame) -> Void
    private var timer: Timer?
    private var startedAt = Date()
    private var last: ReplayFrame?

    init(plan: ReplayPlan, onFrame: @escaping (ReplayFrame) -> Void) {
        self.plan = plan
        self.onFrame = onFrame
    }

    func start() {
        startedAt = Date()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        // 기본 모드면 팝오버 안 메뉴가 열린 동안 멈춘다(MainRunLoop.swift와 같은 이유).
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func skipToEnd() {
        startedAt = Date().addingTimeInterval(-plan.endingStart)
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let next = plan.frame(at: Date().timeIntervalSince(startedAt))
        guard next != last else { return }
        last = next
        if next == .finished { stop() }
        onFrame(next)
    }
}

// MARK: 화면

struct MapRootView: View {
    @ObservedObject var model: MapWindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let map = model.model {
                header(map)
                Divider()
                columnHeads
                rows(map)
                Divider()
                footer(map)
            } else {
                Label(MapPresentation.bannerText, systemImage: "info.circle")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(minWidth: 640, minHeight: 420, alignment: .topLeading)
    }

    // MARK: 머리

    @ViewBuilder private func header(_ map: ProjectMapModel) -> some View {
        Label(map.bannerText, systemImage: "info.circle")
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.12)))
        Text(map.legendText).font(.caption).foregroundStyle(.secondary)
        HStack(spacing: 8) {
            Text(map.scanText).font(.caption)
                .foregroundStyle(map.scanTone == .idle ? Color.secondary : toneColor(map.scanTone))
                .lineLimit(2)
            Spacer()
            Button(map.scanButtonTitle) { model.onRescan() }
                .controlSize(.small)
                .disabled(!map.canScan)
                .help(map.scanBlockedText ?? "파일을 읽기만 하고 실행하지 않습니다.")
        }
        if let blocked = map.scanBlockedText {
            Text(blocked).font(.caption).foregroundStyle(Color(nsColor: .systemOrange))
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 8) {
            Text(MapPresentation.observedColumnTitle).font(.caption.weight(.semibold))
            if model.envOptions.count > 1 {
                Picker("환경", selection: Binding(get: { model.selectedEnvID ?? "" },
                                                set: { model.onSelectEnv($0) })) {
                    ForEach(model.envOptions) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
                .frame(maxWidth: 180)
            }
            Text(map.resultText ?? map.resultEmptyText ?? "").font(.caption).foregroundStyle(.secondary)
                .lineLimit(2).help(map.resultText ?? map.resultEmptyText ?? "")
        }
        replayBar(map)
    }

    @ViewBuilder private func replayBar(_ map: ProjectMapModel) -> some View {
        HStack(spacing: 8) {
            Button { model.onStartReplay() } label: { Label("캐릭터로 재생", systemImage: "play.fill") }
                .controlSize(.small)
                .disabled(!map.replay.enabled || model.replaying)
                .help(map.replay.help)
            if model.replaying {
                if let line = model.replayLine {
                    Text(line).font(.caption).lineLimit(1).truncationMode(.middle).help(line)
                }
                Button { model.onStopReplay() } label: { Image(systemName: "stop.fill") }
                    .controlSize(.small)
                    .help("재생을 멈춥니다")
                    .accessibilityLabel("재생 멈춤")
                Button("건너뛰기") { model.onSkipReplay() }
                    .controlSize(.small)
                    .help("끝 포즈로 바로 갑니다")
            } else if !map.replay.enabled {
                Text(map.replay.help).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        if let note = model.replayNote {
            Text(note).font(.caption).foregroundStyle(Color(nsColor: .systemOrange))
        }
    }

    private var columnHeads: some View {
        HStack(spacing: 0) {
            Text(MapPresentation.staticColumnTitle).frame(maxWidth: .infinity, alignment: .leading)
            Text(MapPresentation.observedColumnTitle).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
    }

    // MARK: 행

    private func rows(_ map: ProjectMapModel) -> some View {
        let visible = map.rows.filter { $0.kind == .file || model.expandedFiles.contains($0.fileID) }
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(visible) { row in rowView(row).id(row.id) }
                }
            }
            .onChange(of: model.replayNodeID) { id in
                guard let id = id else { return }
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func rowView(_ row: MapNodeRow) -> some View {
        let current = row.id == model.replayNodeID
        return HStack(alignment: .top, spacing: 8) {
            staticCell(row, current: current).frame(maxWidth: .infinity, alignment: .leading)
            observedCell(row).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
        .background(current ? Color.accentColor.opacity(0.18) : Color.clear)
    }

    private func staticCell(_ row: MapNodeRow, current: Bool) -> some View {
        HStack(spacing: 4) {
            // 재생 중인 노드 표시. 메뉴 막대와 같은 여우 그림이다.
            Group {
                if current { Image(nsImage: MapRootView.foxImage).resizable().frame(width: 14, height: 14) }
                else { Color.clear.frame(width: 14, height: 14) }
            }
            .accessibilityHidden(!current)
            .accessibilityLabel(current ? "재생 위치" : "")
            if row.depth > 0 { Color.clear.frame(width: CGFloat(row.depth) * 16, height: 1) }
            if row.kind == .file {
                Button { model.toggleFile(row.id) } label: {
                    Image(systemName: model.expandedFiles.contains(row.id) ? "chevron.down" : "chevron.right")
                        .font(.caption2).frame(width: 12)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.expandedFiles.contains(row.id) ? "\(row.title) 접기" : "\(row.title) 펼치기")
            }
            Image(systemName: Self.icon(row.kind)).font(.caption)
            Text(row.title).font(.system(size: 12, design: .monospaced))
                .lineLimit(1).truncationMode(.middle).help(row.id)
                .textSelection(.enabled)
            if let line = row.lineText { Text(line).font(.caption) }
            ForEach(row.staticTags, id: \.self) { Text($0).font(.caption2) }
            if let problem = row.fileProblem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.caption)
            }
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private func observedCell(_ row: MapNodeRow) -> some View {
        if !row.observed.isEmpty || row.observedNote != nil {
            VStack(alignment: .leading, spacing: 2) {
                if !row.observed.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) { ForEach(row.observed) { chip($0) } }
                    }
                }
                if let note = row.observedNote {
                    Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(note)
                }
            }
        }
    }

    private func chip(_ chip: ObservedChip) -> some View {
        Text(chip.text).font(.caption).lineLimit(1)
            .foregroundStyle(toneColor(chip.tone))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(toneColor(chip.tone).opacity(0.6)))
            .help(chip.help)
    }

    // MARK: 아래 안내

    private func footer(_ map: ProjectMapModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                if let title = map.partialFailureTitle {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color(nsColor: .systemOrange))
                    lines(map.partialFailures)
                }
                lines(map.unreadFiles)
                if let text = map.truncatedText { note(text) }
                if let text = map.excludedText { note(text) }
                if let title = map.unmatchedTitle {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    lines(map.unmatched)
                }
                ForEach(Array(map.notes.enumerated()), id: \.offset) { _, text in note(text) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .frame(maxHeight: 130)
    }

    private func lines(_ items: [String]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, text in
            Text(text).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle).help(text).padding(.leading, 8)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    static func icon(_ kind: MapRowKind) -> String {
        switch kind {
        case .file: return "doc.text"
        case .classDef: return "c.square"
        case .function, .method: return "function"
        }
    }

    /// 메뉴 막대 그림과 같은 파일. 번들에 없으면(swift run) 발자국 기호.
    static let foxImage: NSImage = {
        for (name, ext) in [("mascot-fox-menubar", "svg"), ("mascot-fox-menubar@2x", "png")] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext),
               let image = NSImage(contentsOf: url), image.isValid { return image }
        }
        return NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "재생 위치") ?? NSImage()
    }()
}
