import SwiftUI

struct TypingIndicatorView: View {
    @State private var phase: Int = 0

    var body: some View {
        HStack(alignment: .center, spacing: 5) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Theme.Ink.textSecondary)
                    .frame(width: 7, height: 7)
                    .opacity(phase == index ? 1.0 : 0.3)
                    .scaleEffect(phase == index ? 1.15 : 0.85)
            }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
                .fill(Theme.Ink.card)
        )
        .accessibilityLabel("Typing")
        .onAppear {
            startAnimation()
        }
    }

    private func startAnimation() {
        Task { @MainActor in
            var i = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(280))
                i = (i + 1) % 3
                withAnimation(.easeInOut(duration: 0.28)) {
                    phase = i
                }
            }
        }
    }
}

struct TypingIndicatorRow: View {
    var body: some View {
        HStack {
            TypingIndicatorView()
            Spacer(minLength: 60)
        }
        .padding(.horizontal, 16)
    }
}

#if DEBUG
#Preview {
    TypingIndicatorRow()
        .padding(.vertical, 40)
        .background(Theme.Ink.surface)
        .preferredColorScheme(.dark)
}
#endif
