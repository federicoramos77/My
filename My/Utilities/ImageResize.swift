import UIKit

/// Downscales a JPEG (or any UIImage-decodable) blob so chat photos stay
/// cheap to persist in SwiftData and small enough to ship as a base64 data
/// URI in the chat callable payload. Aspect ratio is preserved; the longest
/// edge is clamped to `maxDimension`. Re-encodes as JPEG at `quality`.
///
/// Returns the original bytes unchanged if decoding fails or if the image
/// already fits — the caller can always treat the result as "the bytes to
/// send".
func downscaleJPEG(
    _ data: Data,
    maxDimension: CGFloat = 1024,
    quality: CGFloat = 0.7
) -> Data {
    guard let image = UIImage(data: data) else { return data }
    let size = image.size
    let longest = max(size.width, size.height)
    guard longest > 0 else { return data }

    let scale = longest > maxDimension ? maxDimension / longest : 1
    let target = CGSize(
        width: (size.width * scale).rounded(),
        height: (size.height * scale).rounded()
    )

    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: target, format: format)
    let resized = renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: target))
    }
    return resized.jpegData(compressionQuality: quality) ?? data
}
