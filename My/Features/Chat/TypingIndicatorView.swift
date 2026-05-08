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

/// Shown while the persona's reply contains a photo and Replicate is still
/// generating it. Mirrors the typing indicator's silhouette so layout stays
/// stable, but signals "image incoming" rather than "more text incoming".
struct SendingPhotoIndicatorRow: View {
    @State private var isPulsing: Bool = false

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.Ink.textSecondary)
                Text("sending a photo…")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.Ink.textSecondary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .background(
                RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
                    .fill(Theme.Ink.card)
            )
            .opacity(isPulsing ? 0.6 : 1.0)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    isPulsing = true
                }
            }
            Spacer(minLength: 60)
        }
        .padding(.horizontal, 16)
        .accessibilityLabel("Sending a photo")
    }
}

#if DEBUG
#Preview("Typing") {
    TypingIndicatorRow()
        .padding(.vertical, 40)
        .background(Theme.Ink.surface)
        .preferredColorScheme(.dark)
}

#Preview("Sending photo") {
    SendingPhotoIndicatorRow()
        .padding(.vertical, 40)
        .background(Theme.Ink.surface)
        .preferredColorScheme(.dark)
}

#Preview("Both") {
    VStack(spacing: 20) {
        TypingIndicatorRow()
        SendingPhotoIndicatorRow()
    }
    .padding(.vertical, 40)
    .background(Theme.Ink.surface)
    .preferredColorScheme(.dark)
}
#endif
