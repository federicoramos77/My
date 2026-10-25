#if DEBUG
import ActivityKit
import SwiftUI
import WidgetKit

private extension PersonaCreationAttributes {
    static let preview = PersonaCreationAttributes(requestID: "preview", personaName: "Mira", startedAt: .now.addingTimeInterval(-48), hue: HueOption.rose.value)
    static let readyPreview = ContentState(phase: .ready, headshotBase64: "/9j/2wBDAA0JCgsKCA0LCgsODg0PEyAVExISEyccHhcgLikxMC4pLSwzOko+MzZGNywtQFdBRkxOUlNSMj5aYVpQYEpRUk//2wBDAQ4ODhMREyYVFSZPNS01T09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT09PT0//wAARCABIAEgDASIAAhEBAxEB/8QAGwAAAgMBAQEAAAAAAAAAAAAAAAYDBAUCAQf/xAAxEAACAQMDAgUCBQQDAAAAAAABAgMABBEFEiFBYQYTIjFRMnEUJEJScjM0YoGR0eH/xAAYAQEAAwEAAAAAAAAAAAAAAAADAAIEAf/EABwRAAIDAQEBAQAAAAAAAAAAAAABAgMRMRIhIv/aAAwDAQACEQMRAD8AVDKSzc5FbIRZLZCBS4jMsgTvTjHABaRkDoKCIiFLWU2SCqECquXlOB071s68qrICRkDpWWBuUybFAA60i4cfSRNrj0nHx3qJl2N6gRXqeasjIfSw55qUSEgo45+KjIsIdw/dUgK4HqqNos9Paudm3GTUIa+l2El+lw8U0a+Qu4hj70VnY8kZz70UDhLWPGccO1V1uQzDBzT5GpNnH/EUrXMJabeFOKb4l/JR/wARSxBawRNccNqb49QHGM9ateH9KXVJW818QxkAqP1Gq3iFI4dRby12hhk9+9XNEvLizhCWhBYnLJ5Wc575qTbz4WrS9fRs1HwzZXtmTGnlTKmFZeMfevnl9BJBI0Ev1I2M5r6Bcpc6nYW80OTnloiTjPcdax/EGlXI01Lq4MZuFYA7VCjbmihLBrIaLH1RjB6c1G68c1IjoFbcvGcivDNExwBSawMRyGDYDniiuh5b/FFT2TyMk7hoTimWL+yj/iKVsFLYb+opnjP5GPH7RVoI5JiT4mUyXZIHCHbj4Fa/h+e3jtdsiqXUYyRzVLX1G9wRyWJJ+RWbp13IlyRjIcktx1+apYtQlUvLHXS74JD5cskcaIxOQdzHPbpUPiS4aTRZnlJHAC8YJ544qDSJbJATJIU5zsXjJqPxLvu7FiinaGBUdTigXUaZP8sUJiCp4A+1U1HNWZeV7jioME8D3rWjA+njZX360UNk8HpRXTgzxTG6st5blOKt3PiTy4UhtYlO0Y3t1/1S7Z3O2ynjzycYqMN8/OKqXWMYLXfq1vJPOgkZG27RwBUX4JkfKIFUcbQOlR+Hpwl3JbP9E64x/kPameONkUBwHA9iRzWeyTTNNcU0Z9hbqrbiK054d8X08e1WokjEO3aBnrUxVSg3DPaiGwxL7SbCTTZZZ4BvjQkSL6fYcfekw20ZOY2ZG78inLxXdeRp62wPrnPIHRR/7ik7dj/mtNW4ZrUtKEqPHIVkGDRVm95jQ9QcUUyM7WM7eARKWByDxUTHGe+DRRXEX4TRyNHKJEOGQgg96fbG5W8tI50/UOR8HqKKKC5fNHpf3C2r4Xaan3DGT7Ciis44ga3f/j9RklU5jX0R/Yf91m59WPiiityWLDG3rOLr+mo70UUVZcCl0//Z")
}

#Preview("Creating", as: .content, using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
}

#Preview("Finishing photos", as: .content, using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .portraits)
}

#Preview("Ready with headshot", as: .content, using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.readyPreview
}

#Preview("Failed", as: .content, using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .failed)
}

#Preview("Cancelled", as: .content, using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .cancelled)
}

#Preview("Stale · check progress", as: .content, using: PersonaCreationAttributes.preview) {
    PersonaActivity(isStalePreview: true)
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
}

#Preview("Ready · portrait unavailable", as: .content, using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .ready)
}

#Preview("Dynamic Island · expanded", as: .dynamicIsland(.expanded), using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
    PersonaCreationAttributes.ContentState(phase: .portraits)
    PersonaCreationAttributes.readyPreview
    PersonaCreationAttributes.ContentState(phase: .failed)
    PersonaCreationAttributes.ContentState(phase: .cancelled)
}

#Preview("Dynamic Island · compact", as: .dynamicIsland(.compact), using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
    PersonaCreationAttributes.ContentState(phase: .portraits)
    PersonaCreationAttributes.readyPreview
    PersonaCreationAttributes.ContentState(phase: .failed)
    PersonaCreationAttributes.ContentState(phase: .cancelled)
}

#Preview("Dynamic Island · minimal", as: .dynamicIsland(.minimal), using: PersonaCreationAttributes.preview) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
    PersonaCreationAttributes.ContentState(phase: .portraits)
    PersonaCreationAttributes.readyPreview
    PersonaCreationAttributes.ContentState(phase: .failed)
    PersonaCreationAttributes.ContentState(phase: .cancelled)
}

#Preview("Coral vibe", as: .content, using: PersonaCreationAttributes(requestID: "preview", personaName: "Mira", startedAt: .now, hue: HueOption.coral.value)) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
    PersonaCreationAttributes.ContentState(phase: .portraits)
    PersonaCreationAttributes.readyPreview
}

#Preview("Amber vibe", as: .content, using: PersonaCreationAttributes(requestID: "preview", personaName: "Mira", startedAt: .now, hue: HueOption.amber.value)) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
    PersonaCreationAttributes.ContentState(phase: .portraits)
    PersonaCreationAttributes.readyPreview
}

#Preview("Sage vibe", as: .content, using: PersonaCreationAttributes(requestID: "preview", personaName: "Mira", startedAt: .now, hue: HueOption.sage.value)) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
    PersonaCreationAttributes.ContentState(phase: .portraits)
    PersonaCreationAttributes.readyPreview
}

#Preview("Sky vibe", as: .content, using: PersonaCreationAttributes(requestID: "preview", personaName: "Mira", startedAt: .now, hue: HueOption.sky.value)) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
    PersonaCreationAttributes.ContentState(phase: .portraits)
    PersonaCreationAttributes.readyPreview
}

#Preview("Iris vibe", as: .content, using: PersonaCreationAttributes(requestID: "preview", personaName: "Mira", startedAt: .now, hue: HueOption.iris.value)) {
    PersonaActivity()
} contentStates: {
    PersonaCreationAttributes.ContentState(phase: .generating)
    PersonaCreationAttributes.ContentState(phase: .portraits)
    PersonaCreationAttributes.readyPreview
}

#endif
