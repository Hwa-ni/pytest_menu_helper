import PMHCore
import SwiftUI

/// 목록은 최대 300pt까지만 커지고 넘으면 스크롤한다(팝오버가 화면을 넘지 않게).
struct FailureListView: View {
    let envID: String
    let entries: [FailureEntry]
    /// 위치를 열 때 파일이 이 시각 뒤에 수정됐는지 비교한다.
    let finishedAt: Date?
    /// @State를 쓸 수 없어 뷰 모델이 기억한다(PopoverViewModel.swift 머리 참고).
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("실패한 테스트 \(entries.count)").font(.system(size: 12, weight: .semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entries) { entry in
                        let key = envID + "|" + entry.id
                        FailureRowView(entry: entry, isExpanded: model.expandedFailures.contains(key),
                                       feedback: model.openFeedback[key], toggle: {
                            model.toggleFailure(key)
                        }, openLocation: {
                            model.openLocation(key: key, entry: entry, finishedAt: finishedAt)
                        })
                    }
                }
            }
            .frame(maxHeight: 300)
        }
    }
}

/// 펼치기 Button과 위치 Button을 형제로 둔다. 위치 Button을 펼치기 Button 안에 넣으면 누름이 겹친다.
/// 이렇게 두면 키보드 포커스와 VoiceOver가 진짜 버튼 둘만 읽는다. 상태 줄의 빈 곳은 탭 제스처로 마우스로만 펼친다.
struct FailureRowView: View {
    let entry: FailureEntry
    let isExpanded: Bool
    /// 없으면 줄을 그리지 않는다.
    let feedback: EditorOpenFeedback?
    let toggle: () -> Void
    let openLocation: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Button(action: toggle) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption).foregroundStyle(.secondary).frame(width: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            // nodeid가 길어 접힌 상태에서는 가운데를 줄인다(파일명과 테스트 이름이 둘 다 보이게).
                            Text(entry.title).font(.system(size: 11, design: .monospaced))
                                .lineLimit(isExpanded ? nil : 1).truncationMode(.middle)
                            if !isExpanded, let summary = entry.summary {
                                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // 화살표 폭만큼 들여 쓴다.
                HStack(spacing: 6) {
                    Text(entry.statusLabel).foregroundStyle(toneColor(entry.tone))
                        .contentShape(Rectangle()).onTapGesture(perform: toggle)
                    if let location = entry.locationText, entry.target != nil {
                        Button(action: openLocation) {
                            Text(location).foregroundStyle(Color.accentColor).lineLimit(1).truncationMode(.head)
                        }
                        .buttonStyle(.plain)
                        .help("VS Code에서 열기")
                    } else {
                        // 위치가 없으면 눌러 볼 곳이 없으므로 이유를 처음부터 적어 둔다.
                        Text(EditorOpener.noLocationReason).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                        .contentShape(Rectangle()).onTapGesture(perform: toggle)
                }
                .font(.caption)
                .padding(.leading, 16)
                if let feedback = feedback, let message = feedback.message {
                    Text(message).font(.caption)
                        .foregroundStyle(toneColor(feedback.isFailure ? .failed : .attention))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 16)
                }
            }
            if isExpanded {
                ForEach(Array(entry.sections.enumerated()), id: \.offset) { _, section in
                    SectionView(section: section)
                }
                .padding(.leading, 16)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }
}

/// 이 절에는 따로 스크롤을 두지 않는다. 오른쪽 단이 이미 세로 스크롤이라, 안에 또 두면 바퀴 스크롤이 안쪽에 걸려
/// 아래 "환경 비교" 절로 내려가기 어렵다. 대신 그룹당 이름은 최대 50개만 그린다.
struct AttentionListView: View {
    let envID: String
    let title: String
    let groups: [AttentionGroup]
    /// @State를 쓸 수 없어 뷰 모델이 기억한다(PopoverViewModel.swift 머리 참고).
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold))
            ForEach(groups) { group in
                let key = envID + "|" + group.id
                AttentionGroupView(group: group, isExpanded: model.expandedAttention.contains(key)) {
                    model.toggleAttention(key)
                }
            }
        }
    }
}

struct AttentionGroupView: View {
    let group: AttentionGroup
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: toggle) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption).foregroundStyle(.secondary).frame(width: 10)
                    // 상태 라벨만 색을 칠한다. 이유가 길어도 읽기 쉽게 하려는 것이다.
                    Text(group.statusLabel).foregroundStyle(toneColor(group.tone))
                    // 이유는 여러 줄일 수 있어 접힌 상태에서는 2줄까지만 보인다.
                    Text("\(group.count) · \(group.reasonText)")
                        .lineLimit(isExpanded ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .font(.caption)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(group.summary)
            if isExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(group.shownTitles.enumerated()), id: \.offset) { _, name in
                        // nodeid가 길어 가운데를 줄인다. 전체 이름은 마우스를 올리면 보인다.
                        Text(name).font(.system(size: 11, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle)
                            .help(name)
                            .textSelection(.enabled)
                    }
                    if let more = group.moreText {
                        Text(more).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 16)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }
}
