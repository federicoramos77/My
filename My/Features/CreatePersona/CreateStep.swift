import Foundation

/// The Flow-B (create-your-own) steps. A subset of the questionnaire — no
/// age-gate, palette, done, or notify (those are Flow A / app-level). The
/// reveal is `GeneratingView`'s own "Ready." state; success dismisses the flow.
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
}
