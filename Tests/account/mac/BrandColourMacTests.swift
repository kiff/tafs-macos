import SwiftUI

/// Account › Brand's colour picker writes a colour as tafs cloud keeps it: `#rrggbb`, in sRGB, lower case, and reads back
/// through `BrandView.colour` as the same value.
let accountBrandColourMacTests: [Test] = [
    Test("a picked colour is written as #rrggbb in sRGB, and reads back as itself") {
        for hex in ["#ff9a1a", "#111318", "#000000", "#ffffff", "#2d6cdf"] {
            guard let colour = BrandView.colour(hex) else { throw Failure(description: "\(hex) doesn't read") }
            try expectEqual(BrandEditForm.hex(colour), hex)
        }
        try expectEqual(BrandEditForm.hex(Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 1)), "#ff0000")
    },
]
