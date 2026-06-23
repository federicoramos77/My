import Foundation

/// The Flow-B (create-your-own) steps. A subset of the questionnaire — no
/// age-gate, palette, or notify (those are Flow A / app-level). `.done` is the
/// "Meet X" reveal (`DoneView`); its "Say hi" button dismisses the flow into a
/// fresh chat.
enum CreateStep: Hashable {
    case name
    case relationship
    case personality
    case interests
    case notes
    case style
    case appearance
    case review
    case generating
    case done
}
