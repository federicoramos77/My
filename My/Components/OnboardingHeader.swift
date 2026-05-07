import SwiftUI

struct OnboardingHeader: View {
    let step: Int          // 1-based; 0 = no progress shown
    let totalSteps: Int
    let title: String
    let subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if step > 0 {
                ProgressBar(current: step, total: totalSteps)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(Theme.Typography.serif(size: 28, weight: .medium))
                    .foregroundStyle(Theme.Ink.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.Ink.textSecondary)
                }
            }
        }
    }
}

struct ProgressBar: View {
    let current: Int
    let total: Int

    @Environment(Palette.self) private var palette

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Ink.separatorStrong)
                Capsule()
                    .fill(palette.accent)
                    .frame(width: max(0, geo.size.width * progress))
            }
        }
        .frame(height: 3)
        .animation(.smooth(duration: 0.28), value: current)
    }

    private var progress: Double {
        guard total > 0 else { return 0 }
        return min(1.0, max(0.0, Double(current) / Double(total)))
    }
}

struct ChipFlow<Item: Hashable & Identifiable>: View {
    let items: [Item]
    let label: (Item) -> String
    @Binding var selection: Set<String>
    var idForItem: (Item) -> String

    @Environment(Palette.self) private var palette

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items) { item in
                let id = idForItem(item)
                let isSelected = selection.contains(id)
                Button {
                    if isSelected { selection.remove(id) } else { selection.insert(id) }
                } label: {
                    Text(label(item))
                        .font(.system(size: 15, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .foregroundStyle(isSelected ? palette.onAccent : Theme.Ink.textPrimary)
                        .background(isSelected ? palette.accent : Theme.Ink.card)
                        .clipShape(.capsule)
                        .overlay(
                            Capsule()
                                .stroke(isSelected ? Color.clear : Theme.Ink.separator, lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
                .animation(.smooth(duration: 0.12), value: isSelected)
            }
        }
    }
}

struct StringChips: View {
    let items: [String]
    @Binding var selection: Set<String>
    var capitalize: Bool = true

    @Environment(Palette.self) private var palette

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.self) { item in
                let isSelected = selection.contains(item)
                Button {
                    if isSelected { selection.remove(item) } else { selection.insert(item) }
                } label: {
                    Text(capitalize ? item.capitalized : item)
                        .font(.system(size: 15, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .foregroundStyle(isSelected ? palette.onAccent : Theme.Ink.textPrimary)
                        .background(isSelected ? palette.accent : Theme.Ink.card)
                        .clipShape(.capsule)
                        .overlay(
                            Capsule()
                                .stroke(isSelected ? Color.clear : Theme.Ink.separator, lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
                .animation(.smooth(duration: 0.12), value: isSelected)
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var totalHeight: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let s = subview.sizeThatFits(.unspecified)
            if rowWidth + s.width > maxWidth {
                totalHeight += rowHeight + spacing
                rowWidth = s.width + spacing
                rowHeight = s.height
            } else {
                rowWidth += s.width + spacing
                rowHeight = max(rowHeight, s.height)
            }
        }
        totalHeight += rowHeight
        return CGSize(width: maxWidth.isFinite ? maxWidth : rowWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = bounds.minX
        var y: CGFloat = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let s = subview.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}
