import SwiftUI

enum FirstRunStep: Hashable {
    case ageGate
    case picker
    case preview(PresetPersona)
    case palette
    case notify
}

extension FirstRunStep {
    /// Numbered steps shown in the progress header: age gate, pick, palette.
    /// (Preview shares the pick step; notify has no header.)
    static let totalProgressSteps = 3
}
