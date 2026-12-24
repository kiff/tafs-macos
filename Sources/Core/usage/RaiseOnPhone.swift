import Foundation

/// Raise limit on a Mac that approves nothing itself. KIFF refuses a raise from such a session (`view_only`: what lets more
/// be spent is signed only on a device that approves, kiff/cloud#973), so the Mac says where it's done, in Plan & usage on the
/// phone, before any confirm, and again if KIFF refuses it anyway: never "Not raised" with no way on.
enum RaiseOnPhone {
    /// The line's key and the words key of where it's done; nil where this Mac raises it itself.
    static func line(viewOnly: Bool, refused code: String? = nil) -> (key: String, placeKey: String)? {
        guard viewOnly || code == "view_only" else { return nil }
        return ("approval.go_on_on_phone", "usage.title")
    }
}
