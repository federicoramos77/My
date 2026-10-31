import Foundation

enum AIConsentError: LocalizedError {
    case permissionRequired

    var errorDescription: String? {
        "AI features are paused. Review AI data sharing in Settings to give permission."
    }
}
