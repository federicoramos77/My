import SwiftUI

struct HuePickerView: View {
    @Environment(Palette.self) private var palette

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    HuePickerPreview()
                        .padding(.top, 12)
                    HueGrid()
                    Text("Choose any palette. The chat surface stays dark; only the accent shifts.")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Palette")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

struct HuePickerPreview: View {
    @Environment(Palette.self) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer()
                Text("Hey, you up?")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .padding(.vertical, Theme.Bubble.verticalPadding)
                    .padding(.horizontal, Theme.Bubble.horizontalPadding)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
                            .fill(Theme.Ink.card)
                    )
            }
            HStack {
                Text("yeah, just got back. how was your day?")
                    .font(.system(size: 16))
                    .foregroundStyle(palette.onAccent)
                    .padding(.vertical, Theme.Bubble.verticalPadding)
                    .padding(.horizontal, Theme.Bubble.horizontalPadding)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
                            .fill(palette.accent)
                    )
                Spacer()
            }
        }
        .padding(.horizontal, 24)
    }
}

struct HueGrid: View {
    @Environment(Palette.self) private var palette

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(HueOption.all) { option in
                HueSwatchButton(option: option, isSelected: palette.hue == option.value) {
                    if palette.hue != option.value {
                        HapticFeedback.selection()
                    }
                    withAnimation(.smooth(duration: 0.25)) {
                        palette.hue = option.value
                    }
                }
            }
        }
        .padding(.horizontal, 24)
    }
}

struct HueSwatchButton: View {
    let option: HueOption
    let isSelected: Bool
    let action: () -> Void

    @Environment(Palette.self) private var palette

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(option.swatch)
                        .frame(width: 72, height: 72)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? Theme.Ink.textPrimary : Color.clear, lineWidth: 2)
                                .padding(-5)
                        )
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Theme.Ink.surface)
                    }
                }
                Text(option.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Theme.Ink.textPrimary : Theme.Ink.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.Ink.card)
            .clipShape(.rect(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isSelected ? option.swatch : Theme.Ink.separator, lineWidth: isSelected ? 1.5 : 0.6)
            )
        }
        .buttonStyle(.plain)
        .animation(.smooth(duration: 0.18), value: isSelected)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        HuePickerView()
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
