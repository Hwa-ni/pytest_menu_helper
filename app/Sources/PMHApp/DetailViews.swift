import PMHCore
import SwiftUI

struct DetailView: View {
    let detail: EnvDetailModel
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !detail.info.isEmpty {
                // 경로를 복사할 수 있게 선택 가능으로 둔다.
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(detail.info.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack(spacing: 6) {
                Circle().fill(toneColor(detail.tone)).frame(width: 8, height: 8)
                Text(detail.headline).font(.system(size: 13, weight: .semibold)).lineLimit(2)
            }
            HStack(spacing: 0) {
                RingView(ring: detail.progressRing, color: toneColor(.running)).frame(maxWidth: .infinity)
                RingView(ring: detail.passRing, color: toneColor(.passed)).frame(maxWidth: .infinity)
                ElapsedView(text: detail.elapsedText, startedAt: detail.liveStartedAt).frame(maxWidth: .infinity)
            }
            if !detail.counts.isEmpty { CountsView(items: detail.counts) }
            ForEach(Array(detail.notes.enumerated()), id: \.offset) { _, note in
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !detail.failures.isEmpty {
                Divider()
                FailureListView(envID: detail.envID, entries: detail.failures, finishedAt: detail.runFinishedAt, model: model)
            }
            // 판정과 관계없이 skip·xfail·xpass가 1건 이상이면 보인다.
            if let title = detail.attentionTitle {
                Divider()
                AttentionListView(envID: detail.envID, title: title, groups: detail.attentionGroups, model: model)
            }
        }
    }
}

/// fraction이 nil이면 바탕 링만 그린다(값을 모름).
struct RingView: View {
    let ring: RingModel
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 6)
                if let fraction = ring.fraction {
                    Circle().trim(from: 0, to: fraction)
                        .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        // 기본은 3시 방향이라 12시 방향에서 시작하게 돌린다.
                        .rotationEffect(.degrees(-90))
                }
                Text(ring.center).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 6)
            }
            .frame(width: 58, height: 58)
            Text(ring.caption).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// TimelineView를 쓰는 이유: 실행 상태 알림은 진행이 바뀔 때만 와서, 긴 테스트 하나가 도는 동안 시간이 멈춰 보인다.
/// 0.1초 간격인 이유: 1초 간격이면 그리는 시각이 시작 시각과 거의 정수 초만큼 떨어져 소수 자리가 늘 .0으로 보인다.
/// 팝오버가 닫혀 있으면 그려지지 않아 비용은 열려 있는 동안에만 든다.
struct ElapsedView: View {
    let text: String
    let startedAt: Date?

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 6)
                if let start = startedAt {
                    TimelineView(.periodic(from: .now, by: 0.1)) { context in
                        label(ResultPresentation.formatElapsed(context.date.timeIntervalSince(start)))
                    }
                } else {
                    label(text)
                }
            }
            .frame(width: 58, height: 58)
            Text("소요 시간").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 6)
    }
}

struct CountsView: View {
    let items: [CountItem]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: 4),
                  alignment: .leading, spacing: 6) {
            ForEach(items) { item in
                HStack(spacing: 4) {
                    Circle().fill(toneColor(item.tone)).frame(width: 6, height: 6)
                    Text(item.label).lineLimit(1)
                    Text("\(item.value)").fontWeight(.semibold).monospacedDigit()
                }
                .font(.caption)
                .opacity(item.isZero ? 0.4 : 1)
            }
        }
    }
}

struct SectionView: View {
    let section: FailureSection

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section.title).font(.caption).fontWeight(.semibold)
            if let message = section.message {
                Text(message).font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if let detail = section.detail, !detail.isEmpty {
                // 긴 traceback은 이 상자 안에서만 스크롤한다(최대 220pt). 팝오버 높이를 넘지 않게 하려는 것이다.
                ScrollView {
                    Text(detail)
                        .font(.system(size: 10.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
                .frame(maxHeight: 220)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.25)))
            }
        }
    }
}
