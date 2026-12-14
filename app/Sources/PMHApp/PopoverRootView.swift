// 메뉴 막대 아이콘을 누르면 열리는 팝오버. 앱의 모든 동작이 이 화면 안에 있고, 종료만 아이콘 오른쪽 클릭 메뉴에 있다.
// 팝오버 뷰들은 그리기만 한다. 문구·건수·기본 선택·제거 가능 여부는 PMHCore에서 정하고 단위 테스트로 고정했다.
// 색은 시스템 색과 .secondary만 쓴다. 다크·라이트 모드의 대비를 시스템이 맞추게 하려는 것이다.

import AppKit
import PMHCore
import SwiftUI

/// 다크·라이트 모드에 맞춰 시스템이 밝기를 조정하는 색만 쓴다.
func toneColor(_ tone: StatusTone) -> Color {
    switch tone {
    case .idle: return Color.secondary
    case .checking, .unavailable: return Color(nsColor: .systemGray)
    case .running: return Color(nsColor: .systemBlue)
    case .passed: return Color(nsColor: .systemGreen)
    case .failed: return Color(nsColor: .systemRed)
    case .attention: return Color(nsColor: .systemOrange)
    }
}

/// 왼쪽 단은 무엇을 볼지 고르는 곳(프로젝트, 환경 목록), 오른쪽 단은 고른 것의 결과(상세, 환경 비교)다. 두 단은 따로 스크롤한다.
struct PopoverRootView: View {
    @ObservedObject var model: PopoverViewModel

    /// 머리 줄(Picker 최대 200, "+ 프로젝트", "⋯")과 환경 행이 한 줄에 들어가는 폭. 더 줄이면 Picker와 버전 글자가 먼저 잘린다.
    static let leftWidth: CGFloat = 320
    /// 링 3개와 건수 4열, 비교 표 열 2~3개가 가로 스크롤 없이 들어가는 폭.
    static let rightWidth: CGFloat = 460
    static let columnSpacing: CGFloat = 12
    /// 동시 실행 상한인 환경 10개가 스크롤 없이 들어가는 높이(행 약 56pt × 10 + 머리 등).
    /// 작은 화면에서는 bodyHeight가 화면 높이 기준 상한으로 더 줄인다.
    static let preferredBodyHeight: CGFloat = 720

    /// 내용 양과 상관없이 고정해 환경을 바꾸거나 실패를 펼쳐도 팝오버 크기가 출렁이지 않게 한다.
    /// 화면 높이 상한을 따르지 않으면 팝오버 아래가 화면 밖으로 나가 [완료 알림] 줄이 안 보인다.
    private var bodyHeight: CGFloat {
        let screenCap = CGFloat(ManagementPresentation.maxScrollHeight(
            visibleScreenHeight: NSScreen.main.map { Double($0.visibleFrame.height) }))
        return min(screenCap, Self.preferredBodyHeight)
    }

    var body: some View {
        let state = model.state
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(model.notices.enumerated()), id: \.offset) { _, notice in
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Color(nsColor: .systemOrange))
                    .fixedSize(horizontal: false, vertical: true)
            }
            // 경고가 아니라 안내라 회색으로 보인다.
            if let notice = state.terminalNotice {
                Label(notice, systemImage: "terminal")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state.projects.isEmpty {
                // 프로젝트가 없으면 두 단으로 나누지 않고 추가 버튼만 크게 보인다.
                emptyProjects(state)
            } else {
                HStack(alignment: .top, spacing: Self.columnSpacing) {
                    leftColumn(state)
                        .frame(width: Self.leftWidth, alignment: .topLeading)
                    Divider()
                    rightColumn(state)
                        .frame(width: Self.rightWidth, alignment: .topLeading)
                }
                // 높이를 고정해야 두 단의 ScrollView가 이 높이 안에서 각자 스크롤한다.
                .frame(height: bodyHeight, alignment: .top)
            }
            Divider()
            HStack {
                // @State를 쓸 수 없어 뷰 모델 값을 읽고 쓰는 Binding을 직접 만든다. 저장은 AppDelegate가 한다.
                Toggle("캐릭터 보이기", isOn: Binding(get: { model.characterVisible },
                                                    set: { model.onToggleCharacter($0) }))
                    .toggleStyle(.checkbox)
                    .help("화면 구석의 여우 캐릭터를 보이거나 숨깁니다. 캐릭터를 누르면 이 팝오버가 열립니다.")
                // 끄면 권한과 상관없이 보내지 않는다.
                Toggle("완료 알림", isOn: Binding(get: { model.notificationsEnabled },
                                                 set: { model.onToggleNotifications($0) }))
                    .toggleStyle(.checkbox)
                    .help("pytest 실행이 끝나면 macOS 알림을 보냅니다. 직접 중지한 실행은 보내지 않습니다.")
                Spacer()
            }
            // 권한이 없어도 팝오버·캐릭터·실행은 동작하므로 막지 않고 고치는 길만 알려 준다.
            if let notice = model.notificationNotice {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(notice).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("설정 열기") { model.onOpenNotificationSettings() }
                        .controlSize(.small)
                        .help("시스템 설정의 알림 화면을 엽니다.")
                }
            }
        }
        .padding(12)
        // 왼쪽 단 + 간격 + 구분선(1pt) + 간격 + 오른쪽 단 + 바깥 여백(양쪽 12pt).
        .frame(width: Self.leftWidth + Self.columnSpacing * 2 + 1 + Self.rightWidth + 24, alignment: .leading)
        // 가운데 높이를 고정했으므로 경고·안내 줄이 있을 때만 그만큼 커진다.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 조금 늦춰 부른다. 요청은 팝오버를 띄우기 직전에 오는데, 그 차례에는 새 내용이 아직 그려지지 않아
    /// 절의 위치를 모른다. 바로 부르면 아무 일도 일어나지 않는다.
    private func scrollToComparison(_ proxy: ScrollViewProxy) {
        guard model.comparisonScrollPending else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard model.comparisonScrollPending else { return }
            model.comparisonScrollPending = false
            withAnimation { proxy.scrollTo(ComparisonView.anchorID, anchor: .top) }
        }
    }

    @ViewBuilder private func emptyProjects(_ state: PopoverState) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "folder.badge.plus").font(.system(size: 28)).foregroundStyle(.secondary)
            Button(action: { model.onAddProject() }) {
                Text("프로젝트 추가").frame(minWidth: 160)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            if let message = state.emptyMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    /// 프로젝트 머리를 스크롤 밖에 둔다. 환경 목록을 내려도 어느 프로젝트를 보는지와 프로젝트 전환이 늘 보이게 하려는 것이다.
    @ViewBuilder private func leftColumn(_ state: PopoverState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(state)
            if let confirmation = model.removal, case .project = confirmation.target {
                RemovalConfirmView(confirmation: confirmation, model: model)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    environmentHeading(state)
                    if let message = state.emptyMessage {
                        Text(message).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        environmentList(state)
                    }
                    if let form = model.form {
                        EnvironmentFormView(form: form, model: model)
                    } else {
                        Button(action: { model.openAddForm() }) {
                            Label("환경 추가", systemImage: "plus")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                // 세로 스크롤 막대가 행 오른쪽 "⋯" 버튼을 덮지 않게 조금 띄운다.
                .padding(.trailing, 4)
            }
        }
    }

    /// 상세도 비교도 없으면 스크롤 대신 가운데 안내를 보인다. 빈 칸으로 두면 고장처럼 보인다.
    @ViewBuilder private func rightColumn(_ state: PopoverState) -> some View {
        if state.detail == nil && state.comparison == nil {
            VStack(spacing: 8) {
                Image(systemName: "list.bullet.rectangle").font(.system(size: 28)).foregroundStyle(.secondary)
                Text(state.rows.isEmpty ? "환경을 추가하면 실행 결과가 여기에 보입니다." : "왼쪽에서 환경을 고르세요.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        selectedTitle(state)
                        if let detail = state.detail {
                            DetailView(detail: detail, model: model)
                        }
                        // 같은 환경의 시간 변화라 환경 간 비교보다 위, 상세 바로 아래에 둔다.
                        if let history = state.history {
                            Divider()
                            HistoryView(section: history)
                        }
                        // 결과가 있는 환경이 2개 이상일 때만 값이 있다.
                        if let comparison = state.comparison {
                            Divider()
                            ComparisonView(comparison: comparison, model: model).id(ComparisonView.anchorID)
                        }
                    }
                    .padding(.trailing, 4)
                }
                .onChange(of: model.comparisonScrollRequest) { _ in scrollToComparison(proxy) }
                .onAppear { scrollToComparison(proxy) }
            }
        }
    }

    /// 두 단이 좌우로 떨어져 있어, 무엇의 결과인지 바로 보이게 환경 이름을 위에 둔다.
    @ViewBuilder private func selectedTitle(_ state: PopoverState) -> some View {
        if let row = state.rows.first(where: \.isSelected) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.name).font(.headline).lineLimit(1)
                Text(row.versionText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                if let projectID = state.selectedProjectID {
                    Button { model.onOpenMap(projectID, row.id) } label: { Label("프로젝트 맵", systemImage: "map") }
                        .controlSize(.small)
                        .help(MapPresentation.openButtonHelp)
                }
            }
        }
    }

    @ViewBuilder private func header(_ state: PopoverState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if state.projects.count > 1 {
                    Picker("프로젝트", selection: Binding(get: { state.selectedProjectID },
                                                        set: { model.selectProject($0) })) {
                        ForEach(state.projects) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200)
                } else {
                    Text(state.projects.first?.name ?? "pytest Menu Helper").font(.headline).lineLimit(1)
                }
                Button(action: { model.onAddProject() }) {
                    Label("프로젝트", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .help("프로젝트 폴더를 추가합니다")
                Spacer()
                if let projectID = state.selectedProjectID {
                    Menu {
                        Button("환경 전체 다시 검사") { model.onRecheckProject(projectID) }
                        Divider()
                        Button("프로젝트 제거...") { model.requestRemoval(.project(projectID)) }
                            .disabled(state.projectRemoveBlockedReason != nil)
                        // 꺼진 이유를 메뉴 안에 바로 보여 준다.
                        if let reason = state.projectRemoveBlockedReason { Text(reason) }
                    } label: {
                        Image(systemName: "ellipsis.circle").imageScale(.large)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("프로젝트 관리")
                }
            }
            if let path = state.selectedProjectPath {
                Text(path).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(path)
            }
            // 등록한 폴더가 없어졌으면 경로 바로 아래에 오류와 고치는 버튼을 둔다. ▶를 누르기 전에 원인이 보인다.
            // 왼쪽 단이 좁아 긴 오류 문장이 잘리지 않게 세로 크기를 내용에 맞춘다.
            if let error = state.projectFolderError, let projectID = state.selectedProjectID {
                HStack(spacing: 6) {
                    Label(error, systemImage: "folder.badge.questionmark")
                        .font(.caption).foregroundStyle(Color(nsColor: .systemRed))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("폴더 다시 지정") { model.onRelocateProject(projectID) }
                        .controlSize(.small)
                        .help("옮기거나 이름을 바꾼 폴더를 고릅니다. 등록한 환경은 그대로 둡니다.")
                }
                .padding(.top, 2)
            }
        }
    }

    /// [모두 실행]을 프로젝트 머리가 아니라 여기에 둔다. 머리 한 줄에 다 들어가지 않고, 움직이는 대상(환경 행) 바로 위라 뜻이 분명하다.
    @ViewBuilder private func environmentHeading(_ state: PopoverState) -> some View {
        HStack(spacing: 6) {
            Text("환경").font(.system(size: 12, weight: .semibold))
            if !state.rows.isEmpty {
                Text("\(state.rows.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Spacer()
            // 꺼진 이유와 건너뛸 환경은 도움말에 있다. 값과 문구는 ResultPresentation.projectRunAction이 정한다.
            if let projectID = state.selectedProjectID, let action = state.projectRunAction {
                switch action {
                case .runAll(let enabled, let help):
                    Button(action: { model.onRunAll(projectID) }) { Label("모두 실행", systemImage: "play.fill") }
                        .controlSize(.small).disabled(!enabled).help(help)
                case .stopAll(let enabled, let help):
                    Button(action: { model.onStopAll(projectID) }) { Label("모두 중지", systemImage: "stop.fill") }
                        .controlSize(.small).disabled(!enabled).help(help)
                }
            }
        }
    }

    /// 제거 확인 상자는 그 환경 행 바로 아래에 붙인다. 어느 환경을 지우는지 헷갈리지 않게 하려는 것이다.
    /// 왼쪽 단 전체가 스크롤하므로 목록에 스크롤을 또 두지 않는다.
    @ViewBuilder private func environmentList(_ state: PopoverState) -> some View {
        VStack(spacing: 2) {
            ForEach(state.rows) { row in
                EnvRowView(row: row, model: model)
                if let confirmation = model.removal,
                   case .environment(let envID, _) = confirmation.target, envID == row.id {
                    RemovalConfirmView(confirmation: confirmation, model: model)
                }
            }
        }
    }
}
