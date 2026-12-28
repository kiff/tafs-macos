import Foundation

/// Whether a held call of a taf was answered since Needs you was last read, wherever it was answered (on the phone, often
/// minutes later): it was held for this taf's agent then, and isn't now. Its open chat then reads its thread again and
/// follows the run the yes let go on, since the chat's own reads stop once no answer is owed (as Linux' v1.2.48).
enum HeldAnswered {
    /// The ids of the calls held for `agent` among `calls`.
    static func held(_ calls: [HeldCall], agent: String) -> Set<String> {
        Set(calls.filter { $0.subject == agent }.map(\.id))
    }

    /// Whether one of `before` is no longer among `now`: answered, refused or withdrawn, and in each case the taf may write.
    static func answered(before: Set<String>, now: Set<String>) -> Bool {
        !before.subtracting(now).isEmpty
    }
}
