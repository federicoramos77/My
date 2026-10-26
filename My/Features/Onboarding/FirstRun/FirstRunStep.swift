import SwiftUI

enum FirstRunStep: Hashable {
    case picker
    case preview(PresetPersona)
    case palette
    case notify
}

extension FirstRunStep {
    /// Numbered steps shown in the progress header: age gate, palette, pick.
    /// (Preview shares the pick step; notify has no header.)
    static let totalProgressSteps = 3
}
