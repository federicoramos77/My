import AVFoundation
import PersonalCamera
import SwiftUI
import UIKit

/// Full-screen camera capture for the chat composer. Two states:
///
/// 1. **Capture** — live preview (PersonalCamera's `ViewfinderView`) with a
///    shutter button, a top-left close button, and a top-right flip button
///    to swap between front (selfie) and back cameras. Shutter calls
///    `camera.takePhoto()`; the result arrives asynchronously on
///    `photoDataStream`.
/// 2. **Preview** — captured image filling the screen with Retake / Send
///    buttons. Send downscales the JPEG (so SwiftData and the chat callable
///    payload stay small) and hands the bytes to `onSend`.
///
/// We run our own `AVCaptureSession` rather than `PersonalCamera.CameraActor`
/// because the actor hardcodes the back camera with no public API for
/// switching; we still use `ViewfinderView` for the preview layer.
///
/// Privacy: the captured bytes never leave the device path that this view
/// owns until `onSend` fires; that callback persists them locally and ships
/// them to the chat callable in-flight only.
struct ChatCameraView: View {
    let onSend: (Data, String) -> Void
    let onCancel: () -> Void

    @State private var camera = ChatCameraSession()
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
        .onDisappear { camera.stop() }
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
                    flipButton
                }
                .padding(.horizontal, 18)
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

    private var flipButton: some View {
        Button {
            HapticFeedback.tap()
            camera.flip()
        } label: {
            Image(systemName: "arrow.triangle.2.circlepath.camera")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(.black.opacity(0.5), in: Circle())
        }
        .accessibilityLabel("Switch camera")
    }
}

// MARK: - Camera session

@MainActor
@Observable
final class ChatCameraSession {
    enum Status: Equatable {
        case idle
        case running
        case unauthorized
        case failed
    }

    let session = AVCaptureSession()
    private(set) var status: Status = .idle
    private(set) var position: AVCaptureDevice.Position = .back

    private let photoOutput = AVCapturePhotoOutput()
    private var currentInput: AVCaptureDeviceInput?
    private let continuation: AsyncStream<Data>.Continuation
    let photoDataStream: AsyncStream<Data>

    /// `AVCapturePhotoOutput.capturePhoto(with:delegate:)` retains the
    /// delegate only weakly. We hold strong references here for the duration
    /// of each capture and drop them in the completion callback.
    private var pendingDelegates: [PhotoDelegate] = []

    init() {
        var c: AsyncStream<Data>.Continuation!
        self.photoDataStream = AsyncStream { c = $0 }
        self.continuation = c
    }

    deinit {
        continuation.finish()
    }

    func start() async {
        guard status != .running else { return }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard granted else { status = .unauthorized; return }
        case .denied, .restricted:
            status = .unauthorized
            return
        @unknown default:
            status = .unauthorized
            return
        }

        let session = self.session
        let photoOutput = self.photoOutput
        let position = self.position
        let input = await Task.detached(priority: .userInitiated) { () -> AVCaptureDeviceInput? in
            session.beginConfiguration()
            session.sessionPreset = .photo
            if session.canAddOutput(photoOutput) {
                session.addOutput(photoOutput)
            }
            guard let device = AVCaptureDevice.default(
                .builtInWideAngleCamera,
                for: .video,
                position: position
            ),
                  let deviceInput = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(deviceInput) else {
                session.commitConfiguration()
                return nil
            }
            session.addInput(deviceInput)
            session.commitConfiguration()
            session.startRunning()
            return deviceInput
        }.value

        guard let input else {
            status = .failed
            return
        }
        currentInput = input
        applyMirroring()
        status = .running
    }

    func stop() {
        let s = session
        Task.detached { s.stopRunning() }
    }

    /// Toggles between front (selfie) and back cameras. Reconfigures the
    /// session off the main thread — preview goes black for a frame, then
    /// resumes on the new device.
    func flip() {
        let next: AVCaptureDevice.Position = position == .back ? .front : .back
        let session = self.session
        let previous = currentInput
        Task.detached(priority: .userInitiated) { [weak self] in
            session.beginConfiguration()
            if let previous {
                session.removeInput(previous)
            }
            let newInput: AVCaptureDeviceInput?
            if let device = AVCaptureDevice.default(
                .builtInWideAngleCamera,
                for: .video,
                position: next
            ),
               let input = try? AVCaptureDeviceInput(device: device),
               session.canAddInput(input) {
                session.addInput(input)
                newInput = input
            } else {
                if let previous, session.canAddInput(previous) {
                    session.addInput(previous)
                }
                newInput = nil
            }
            session.commitConfiguration()
            guard let newInput else { return }
            await MainActor.run {
                guard let self else { return }
                self.currentInput = newInput
                self.position = next
                self.applyMirroring()
            }
        }
    }

    func takePhoto() {
        let delegate = PhotoDelegate { [weak self] data, sender in
            Task { @MainActor in
                guard let self else { return }
                self.continuation.yield(data)
                self.pendingDelegates.removeAll { $0 === sender }
            }
        }
        pendingDelegates.append(delegate)
        photoOutput.capturePhoto(with: AVCapturePhotoSettings(), delegate: delegate)
    }

    /// Selfie mirroring: match what the user sees in the (mirrored) preview
    /// so the saved photo isn't horizontally flipped relative to it. Set
    /// once per device change rather than on each shot.
    private func applyMirroring() {
        let mirror = position == .front
        guard let connection = photoOutput.connection(with: .video),
              connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = mirror
    }
}

private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let onData: @Sendable (Data, PhotoDelegate) -> Void

    init(onData: @escaping @Sendable (Data, PhotoDelegate) -> Void) {
        self.onData = onData
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        guard let data = photo.fileDataRepresentation() else { return }
        onData(data, self)
    }
}

#if DEBUG
/// The live capture session cannot run inside Xcode previews — it requires
/// a real `AVCaptureSession`, which the preview process can't open. These
/// previews stub the chrome so the layout (close button, flip button,
/// shutter, retake/send buttons, error states) can still be iterated
/// visually.
private struct CameraChromePreview: View {
    enum Stub {
        case viewfinder
        case preview(UIImage)
        case unauthorized
        case failed
    }

    let stub: Stub

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch stub {
            case .viewfinder: viewfinder
            case .preview(let image): preview(image: image)
            case .unauthorized:
                unavailable(
                    title: "Camera permission needed",
                    body: "Allow camera access in Settings to send photos."
                )
            case .failed:
                unavailable(
                    title: "Camera unavailable",
                    body: "We couldn't start the camera. Try again later."
                )
            }
        }
        .preferredColorScheme(.dark)
    }

    private var viewfinder: some View {
        ZStack {
            LinearGradient(
                colors: [.gray.opacity(0.9), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack {
                HStack { closeButton; Spacer(); flipButton }
                    .padding(.horizontal, 18).padding(.top, 12)
                Spacer()
                ZStack {
                    Circle().stroke(.white.opacity(0.7), lineWidth: 4)
                        .frame(width: 84, height: 84)
                    Circle().fill(.white).frame(width: 70, height: 70)
                }
                .padding(.bottom, 36)
            }
        }
    }

    private func preview(image: UIImage) -> some View {
        ZStack {
            Image(uiImage: image)
                .resizable().scaledToFit().ignoresSafeArea()

            VStack {
                HStack { closeButton; Spacer() }
                    .padding(.leading, 18).padding(.top, 12)
                Spacer()
                HStack(spacing: 16) {
                    Text("Retake")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(.black.opacity(0.55), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.6))
                    Text("Send")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(.white, in: Capsule())
                }
                .padding(.horizontal, 24).padding(.bottom, 36)
            }
        }
    }

    private func unavailable(title: String, body: String) -> some View {
        VStack(spacing: 16) {
            HStack { closeButton; Spacer() }
                .padding(.leading, 18).padding(.top, 12)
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
        Image(systemName: "xmark")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(.black.opacity(0.5), in: Circle())
    }

    private var flipButton: some View {
        Image(systemName: "arrow.triangle.2.circlepath.camera")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(.black.opacity(0.5), in: Circle())
    }
}

private let cameraStubImage: UIImage = PreviewSupport.gradientImage(
    size: CGSize(width: 480, height: 720),
    colors: [
        UIColor(red: 0.30, green: 0.20, blue: 0.45, alpha: 1),
        UIColor(red: 0.10, green: 0.10, blue: 0.20, alpha: 1),
    ]
)

#Preview("Viewfinder (stub)") {
    CameraChromePreview(stub: .viewfinder)
}

#Preview("Captured preview (stub)") {
    CameraChromePreview(stub: .preview(cameraStubImage))
}

#Preview("Permission denied") {
    CameraChromePreview(stub: .unauthorized)
}

#Preview("Camera failed") {
    CameraChromePreview(stub: .failed)
}
#endif
