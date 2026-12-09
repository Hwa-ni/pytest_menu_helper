import PMHCore
import SwiftUI

struct EnvRowView: View {
    let row: EnvRowModel
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        let color = toneColor(row.tone)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Circle().fill(color).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(row.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text(row.versionText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                        if let text = row.progressText {
                            Text(text).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    if row.indeterminate {
                        // 전체 수를 모를 때는 값 없이 움직이는 바.
                        ProgressView().progressViewStyle(.linear).controlSize(.small)
                    } else if let progress = row.progress {
                        ProgressView(value: progress).progressViewStyle(.linear).controlSize(.small).tint(color)
                    }
                    Text(row.statusText).font(.caption).foregroundStyle(row.tone == .idle ? Color.secondary : color)
                        .lineLimit(1).truncationMode(.tail)
                        .help(row.actionHelp ?? row.statusText) // 긴 이유는 잘리므로 마우스를 올리면 전체를 보여 준다
                }
                actionButton
                moreMenu
            }
            ForEach(row.issues) { line in
                IssueLineView(line: line, copied: model.copiedCommand == line.fixCommand && line.fixCommand != nil) {
                    if let command = line.fixCommand { model.copy(command) }
                }
                .padding(.leading, 16)
            }
        }
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(row.isSelected ? Color.accentColor.opacity(0.15) : Color.clear))
        // 빈 공간을 눌러도 선택되게 한다. 없으면 글자 위를 눌러야만 선택된다.
        .contentShape(Rectangle())
        .onTapGesture { model.selectEnvironment(row.id) }
    }

    /// 버튼 안을 누른 것은 행 선택 제스처보다 버튼이 먼저 받는다.
    @ViewBuilder private var actionButton: some View {
        switch row.action {
        case .run(let enabled):
            Button(action: { model.run(row.id) }) { Image(systemName: "play.fill") }
                .buttonStyle(.borderless).disabled(!enabled).help(row.actionHelp ?? "")
        case .stop(let enabled):
            Button(action: { model.onStop(row.id) }) { Image(systemName: "stop.fill") }
                .buttonStyle(.borderless).disabled(!enabled).help(row.actionHelp ?? "")
        }
    }

    /// 실행 중인 환경은 "환경 제거"를 끄고 이유를 메뉴 안에 보여 준다.
    private var moreMenu: some View {
        Menu {
            Button("이 환경 다시 검사") { model.onRecheckEnvironment(row.id) }
            Divider()
            Button("환경 제거...") {
                guard let projectID = model.state.selectedProjectID else { return }
                model.requestRemoval(.environment(envID: row.id, projectID: projectID))
            }
            .disabled(row.removeBlockedReason != nil)
            if let reason = row.removeBlockedReason { Text(reason) }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("환경 관리")
    }
}

struct IssueLineView: View {
    let line: IssueLine
    let copied: Bool
    let onCopy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.text).font(.caption)
                .foregroundStyle(Color(nsColor: line.isError ? .systemRed : .systemOrange))
                .fixedSize(horizontal: false, vertical: true)
            if let command = line.fixCommand {
                HStack(spacing: 6) {
                    // 명령이 길어 가운데를 줄인다. 전체는 마우스를 올리면 보인다.
                    Text(command).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).help(command)
                    Spacer(minLength: 0)
                    Button(copied ? "복사됨" : "명령 복사", action: onCopy)
                        .controlSize(.small)
                        .help("설치 명령을 클립보드에 복사합니다. 앱은 명령을 실행하지 않습니다.")
                }
            }
        }
    }
}

/// 실행 중이면 [제거]를 끄고 이유를 보여 준다.
struct RemovalConfirmView: View {
    let confirmation: RemovalConfirmation
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(confirmation.title).font(.system(size: 12, weight: .semibold))
            Text(confirmation.message).font(.caption).fixedSize(horizontal: false, vertical: true)
            if let reason = confirmation.blockedReason {
                Text(reason).font(.caption).foregroundStyle(Color(nsColor: .systemRed))
            }
            HStack {
                Spacer()
                Button("취소") { model.cancelRemoval() }
                Button("제거") { model.confirmRemoval() }.disabled(!confirmation.canConfirm)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .systemRed).opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .systemRed).opacity(0.3)))
    }
}

/// 입력값은 뷰 모델의 form에 있어 파일 선택 창 때문에 팝오버가 닫혔다 열려도 남는다.
struct EnvironmentFormView: View {
    let form: EnvironmentFormState
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("환경 추가").font(.system(size: 12, weight: .semibold))
            Text("사용할 Python을 고르세요. 앱은 선택한 Python으로 정보를 읽기만 하고 환경을 바꾸지 않습니다.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if form.candidates.isEmpty && form.customPath == nil {
                Text("자동으로 찾은 후보가 없습니다(프로젝트 .venv, ~/.venvs). \"다른 파일 선택...\"으로 고르세요.")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
            } else {
                Picker("Python", selection: Binding(get: { form.choice }, set: { model.chooseFormPython($0) })) {
                    ForEach(Array(form.candidates.enumerated()), id: \.offset) { i, candidate in
                        Text("\(candidate.label)  (\(candidate.path))").tag(Optional(PythonChoice.candidate(i)))
                    }
                    if let path = form.customPath {
                        Text("직접 고른 파일  (\(path))").tag(Optional(PythonChoice.custom))
                    }
                }
                .labelsHidden()
            }
            Button("다른 파일 선택...") { model.onChoosePythonFile() }
                .help("Python 실행 파일을 직접 고릅니다(기본 폴더 ~/.venvs). 창이 닫히면 이 폼이 다시 열립니다.")
            TextField("환경 이름", text: Binding(get: { model.form?.name ?? "" }, set: { model.editFormName($0) }))
                .textFieldStyle(.roundedBorder)
                .onSubmit { model.submitForm() }
            if let error = form.error {
                Text(error).font(.caption).foregroundStyle(Color(nsColor: .systemRed))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("취소") { model.cancelForm() }
                Button("추가") { model.submitForm() }.buttonStyle(.borderedProminent)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }
}
