import AppKit
import PMHCore
import SwiftUI

/// 값(정렬, 칸 글자, 경고 문구)은 PMHCore의 EnvComparison이 정한다.
/// 표는 늘 가로 스크롤 안에 둔다. 열 폭이 환경 이름 길이에 따라 달라 몇 열이 들어갈지 미리 알 수 없다.
struct ComparisonView: View {
    static let anchorID = "pmh.comparison"
    /// nodeid는 길어 가운데를 줄이고, 전체 이름은 마우스를 올리면 보인다.
    private static let nameWidth: CGFloat = 140
    /// "수집 오류"가 한 줄에 들어가는 폭.
    private static let cellWidth: CGFloat = 72
    /// 수백 건이 다르면 팝오버가 느려지므로 나머지는 수만 적는다.
    private static let maxRows = 50

    let comparison: EnvComparisonModel
    @ObservedObject var model: PopoverViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("환경 비교").font(.system(size: 12, weight: .semibold))
                if let relation = comparison.relationText {
                    Text(relation).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if let warning = comparison.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Color(nsColor: .systemOrange))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(comparison.notes.enumerated()), id: \.offset) { _, note in
                Text(note).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if comparison.columns.count >= 2 { table }
        }
    }

    /// 늘 가로 스크롤 안에 둔다. 열이 3개뿐이어도 글자 길이에 따라 셋째 열이 잘릴 수 있다.
    private var table: some View {
        ScrollView(.horizontal, showsIndicators: true) { grid.padding(.bottom, 6) }
    }

    private var grid: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
            GridRow {
                Text("테스트").font(.caption2).foregroundStyle(.secondary)
                    .frame(width: Self.nameWidth, alignment: .leading)
                ForEach(comparison.columns) { column in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(column.name).font(.caption.weight(.semibold)).lineLimit(1)
                            .foregroundStyle(column.isSelected ? Color.accentColor : Color.primary)
                        Text(column.pythonText).lineLimit(1)
                        Text(column.sourceText).lineLimit(1)
                        Text(column.finishedText).lineLimit(1)
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(minWidth: Self.cellWidth, alignment: .leading)
                    .help("\(column.name) · \(column.pythonText) · \(column.sourceText) · \(column.finishedText)")
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            if comparison.differingRows.isEmpty {
                GridRow {
                    Text("결과가 다른 테스트가 없습니다.").font(.caption).foregroundStyle(.secondary)
                        .gridCellColumns(comparison.columns.count + 1)
                }
            } else {
                ForEach(comparison.differingRows.prefix(Self.maxRows)) { row in rowView(row) }
                if comparison.differingRows.count > Self.maxRows {
                    GridRow {
                        Text("결과가 다른 테스트 \(comparison.differingRows.count - Self.maxRows)건 더 있음")
                            .font(.caption).foregroundStyle(.secondary)
                            .gridCellColumns(comparison.columns.count + 1)
                    }
                }
            }
            if let same = comparison.sameSummary {
                GridRow {
                    Button(action: { model.toggleComparisonSame() }) {
                        HStack(spacing: 4) {
                            Image(systemName: model.comparisonSameExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption2)
                            Text(same).font(.caption)
                        }
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("모든 환경에서 결과가 같은 테스트입니다. 누르면 펼칩니다.")
                    .gridCellColumns(comparison.columns.count + 1)
                }
                if model.comparisonSameExpanded {
                    ForEach(comparison.sameRows.prefix(Self.maxRows)) { row in rowView(row) }
                }
            }
        }
    }

    private func rowView(_ row: ComparisonRow) -> some View {
        GridRow {
            Text(row.title).font(.system(size: 11, design: .monospaced))
                .lineLimit(1).truncationMode(.middle)
                .frame(width: Self.nameWidth, alignment: .leading)
                .help(row.title)
                .textSelection(.enabled)
            ForEach(Array(row.cells.enumerated()), id: \.offset) { _, cell in
                Text(cell.label).font(.caption).lineLimit(1)
                    .foregroundStyle(cell.tone == .idle ? Color.secondary : toneColor(cell.tone))
                    .frame(minWidth: Self.cellWidth, alignment: .leading)
            }
        }
    }
}
