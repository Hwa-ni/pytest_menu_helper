// 여러 화면이 같이 쓰는 작은 조각. 상태를 갖지 않는다(@State를 못 쓰는 제약은 PopoverViewModel.swift 머리 참고).

import AppKit
import SwiftUI

enum AppLog {
    /// 번들 id와 같은 값. Logger 하위 시스템 이름과 번들 id 대체값에 같이 쓴다.
    static let subsystem = "dev.yohwan.pytest-menu-helper"
}

enum Mascot {
    /// 매번 새 NSImage를 돌려준다. 메뉴 막대는 size를 18x18로 바꾸므로 인스턴스를 나누면 맵의 크기까지 바뀐다.
    static func loadImage() -> NSImage? {
        for (name, ext) in [("mascot-fox-menubar", "svg"), ("mascot-fox-menubar@2x", "png")] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext),
               let image = NSImage(contentsOf: url), image.isValid { return image }
        }
        return nil
    }
}

/// 보조 설명 한 줄(회색 작은 글씨). selectable이면 글씨를 선택·복사할 수 있다.
struct NoteText: View {
    let text: String
    var selectable = false

    init(_ text: String, selectable: Bool = false) {
        self.text = text
        self.selectable = selectable
    }

    var body: some View {
        let base = Text(text).font(.caption).foregroundStyle(.secondary)
        if selectable {
            base.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        } else {
            base.fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 같은 문장이 겹칠 수 있어 id는 위치(offset)로 둔다.
struct NoteList: View {
    let items: [String]
    var selectable = false

    init(_ items: [String], selectable: Bool = false) {
        self.items = items
        self.selectable = selectable
    }

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, text in NoteText(text, selectable: selectable) }
    }
}

/// nodeid는 길어 가운데를 줄이고, 전체 이름은 마우스를 올리면 보인다.
/// width를 주면 그 폭으로 고정한다(표 칸). help가 nil이면 name을 보여 준다.
struct NodeIDText: View {
    let name: String
    var size: CGFloat = 11
    var selectable = true
    var width: CGFloat?
    var help: String?

    init(_ name: String, size: CGFloat = 11, selectable: Bool = true, width: CGFloat? = nil, help: String? = nil) {
        self.name = name
        self.size = size
        self.selectable = selectable
        self.width = width
        self.help = help
    }

    var body: some View {
        let text = Text(name).font(.system(size: size, design: .monospaced))
            .lineLimit(1).truncationMode(.middle)
        let sized = framed(text).help(help ?? name)
        if selectable { sized.textSelection(.enabled) } else { sized }
    }

    @ViewBuilder private func framed<V: View>(_ view: V) -> some View {
        if let width { view.frame(width: width, alignment: .leading) } else { view }
    }
}

struct DisclosureChevron: View {
    let isExpanded: Bool
    var font: Font = .caption
    var width: CGFloat?

    var body: some View {
        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
            .font(font).foregroundStyle(.secondary).frame(width: width)
    }
}

extension Set {
    mutating func toggle(_ element: Element) {
        if contains(element) { remove(element) } else { insert(element) }
    }
}

extension View {
    /// 제거 확인 상자·표 행처럼 색이 다른 변형은 합치지 않았다. 이 모양만 쓴다.
    func cardBackground() -> some View {
        background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
    }
}

/// 원형 지표(RingView, ElapsedView)가 같이 쓰는 바탕 링과 크기.
struct RingFrame<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 6)
            content
        }
        .frame(width: 58, height: 58)
    }
}

struct RingLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal, 6)
    }
}
