import SwiftUI

struct HueOption: Identifiable, Hashable {
    let id: String
    let name: String
    let value: Double

    static let coral = HueOption(id: "coral", name: "Coral", value: 25)
    static let amber = HueOption(id: "amber", name: "Amber", value: 55)
    static let sage  = HueOption(id: "sage",  name: "Sage",  value: 145)
    static let sky   = HueOption(id: "sky",   name: "Sky",   value: 220)
    static let iris  = HueOption(id: "iris",  name: "Iris",  value: 285)
    static let rose  = HueOption(id: "rose",  name: "Rose",  value: 340)

    static let all: [HueOption] = [.coral, .amber, .sage, .sky, .iris, .rose]

    var swatch: Color { Color(oklchL: 0.78, c: 0.13, h: value) }
    var swatchDeep: Color { Color(oklchL: 0.70, c: 0.14, h: value) }
}
