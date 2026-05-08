import PersonalCamera
import SwiftUI
import UIKit

/// Full-screen camera capture for the chat composer. Two states:
///
/// 1. **Capture** — live `ViewfinderView` with a shutter button and a
///    top-left close button. Shutter calls `camera.takePhoto()`; the result
///    arrives asynchronously on `photoDataStream`.
/// 2. **Preview** — captured image filling the screen with Retake / Send
///    buttons. Send downscales the JPEG (so SwiftData and the chat callable
///    payload stay small) and hands the bytes to `onSend`.
///
/// Privacy: the captured bytes never leave the device path that this view
/// owns until `onSend` fires; that callback persists them locally and ships
/// them to the chat callable in-flight only.
struct ChatCameraView: View {
    let onSend: (Data, String) -> Void
    let onCancel: () -> Void

    @State private var camera = CameraManager()
    @State private var captured: Data?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
        }
        .statusBar(hidden: true)
        .preferredColorScheme(.dark)
        .task { await camera.start() }
        .task {
            for await data in camera.photoDataStream {
                captured = data
                HapticFeedback.tap(.medium)
            }
        }
        .onDisappear { camera.stopCapturing() }
    }

    @ViewBuilder
    private var content: some View {
        if let captured, let image = UIImage(data: captured) {
            preview(image: image, data: captured)
        } else if camera.status == .unauthorized {
            unavailable(
                title: "Camera permission needed",
                body: "Allow camera access in Settings to send photos."
            )
        } else if camera.status == .failed {
            unavailable(
                title: "Camera unavailable",
                body: "We couldn't start the camera. Try again later."
            )
        } else {
            viewfinder
        }
    }

    private var viewfinder: some View {
        ZStack {
            ViewfinderView(session: camera.session)
                .ignoresSafeArea()

            VStack {
                HStack {
                    closeButton
                    Spacer()
                }
                .padding(.leading, 18)
                .padding(.top, 12)

                Spacer()

                Button {
                    HapticFeedback.tap()
                    camera.takePhoto()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(.white.opacity(0.7), lineWidth: 4)
                            .frame(width: 84, height: 84)
                        Circle()
                            .fill(.white)
                            .frame(width: 70, height: 70)
                    }
                }
                .padding(.bottom, 36)
            }
        }
    }

    private func preview(image: UIImage, data: Data) -> some View {
        ZStack {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .ignoresSafeArea()

            VStack {
                HStack {
                    closeButton
                    Spacer()
                }
                .padding(.leading, 18)
                .padding(.top, 12)

                Spacer()

                HStack(spacing: 16) {
                    Button {
                        HapticFeedback.tap()
                        captured = nil
                    } label: {
                        Text("Retake")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(.black.opacity(0.55), in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.6))
                    }

                    Button {
                        HapticFeedback.success()
                        let payload = downscaleJPEG(data)
                        onSend(payload, ChatMessage.defaultImageMimeType)
                    } label: {
                        Text("Send")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(.white, in: Capsule())
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 36)
            }
        }
    }

    private func unavailable(title: String, body: String) -> some View {
        VStack(spacing: 16) {
            HStack {
                closeButton
                Spacer()
            }
            .padding(.leading, 18)
            .padding(.top, 12)

            Spacer()

            VStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                Text(body)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)

            Spacer()
        }
    }

    private var closeButton: some View {
        Button(action: onCancel) {
            Image(systemName: "xmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(.black.opacity(0.5), in: Circle())
        }
    }
}
