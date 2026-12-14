import PMHCore
import SwiftUI

/// 값(문구, 목록, 건수)은 PMHCore의 HistoryPresentation이 정한다. 여기서는 그리기만 한다.
/// 글꼴과 색은 ComparisonView와 같다.
struct HistoryView: View {
    let section: HistorySectionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("실행 이력").font(.system(size: 12, weight: .semibold))
                Text("같은 환경의 지난 실행과 비교").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let empty = section.emptyText {
                note(empty)
            } else {
                if let latest = section.latestText { note(latest) }
                if let scope = section.scopeText {
                    // 환경 바뀜만 주황이다. 나머지 "비교하지 않음"은 오류가 아니라 중립 안내다.
                    Text(scope).font(.caption)
                        .foregroundStyle(section.scopeTone == .idle ? Color.secondary : toneColor(section.scopeTone))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if section.newFailureCount > 0 {
                    list("새 실패 \(section.newFailureCount)", .failed, section.newFailures, more: section.newFailuresMoreText)
                }
                if section.recoveredCount > 0 {
                    list("회복 \(section.recoveredCount)", .passed, section.recovered, more: section.recoveredMoreText)
                }
                if let summary = section.summaryText {
                    Text(summary).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(section.notes.enumerated()), id: \.offset) { _, text in note(text) }
                if !section.recent.isEmpty { recent }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func list(_ title: String, _ tone: StatusTone, _ names: [String], more: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(toneColor(tone))
            ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                // nodeid는 길어 가운데를 줄이고, 전체 이름은 마우스를 올리면 보인다.
                Text(name).font(.system(size: 11, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle).help(name)
                    .textSelection(.enabled)
                    .padding(.leading, 8)
            }
            if let more = more { Text(more).font(.caption).foregroundStyle(.secondary).padding(.leading, 8) }
        }
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("최근 기록").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(section.recent) { row in
                Text(row.text).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.tail).help(row.text)
                    .padding(.leading, 8)
            }
        }
    }
}
