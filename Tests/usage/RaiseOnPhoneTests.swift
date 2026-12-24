import Foundation

/// Raise limit on a Mac that approves nothing itself goes to the phone, before any confirm and after KIFF's refusal.
let usageRaiseOnPhoneTests: [Test] = [
    Test("a Mac that approves nothing says the raise is done on the phone, in Plan & usage; one that approves raises it") {
        let line = RaiseOnPhone.line(viewOnly: true)
        try expectEqual(line?.key, "approval.go_on_on_phone")
        try expectEqual(line?.placeKey, "usage.title")
        try expect(RaiseOnPhone.line(viewOnly: false) == nil, "a Mac that approves raises it itself")
        // KIFF's refusal of a session it reads as view-only says the same, whatever this Mac believed of itself.
        try expectEqual(RaiseOnPhone.line(viewOnly: false, refused: "view_only")?.key, "approval.go_on_on_phone")
        try expect(RaiseOnPhone.line(viewOnly: false, refused: "limit_changed") == nil, "another refusal keeps its own words")
    },
]
