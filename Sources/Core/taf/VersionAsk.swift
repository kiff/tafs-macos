import Foundation

/// Installing a version from a Mac that asks its phone (it has no security key to sign with), as tafs-windows'
/// `TafSwitch.AskAsync`: the phone is asked to sign the switch itself, so the taf runs as it is until its person says yes,
/// and what came of it is read from the versions, never taken from the yes. A version that changes what the taf may do then
/// waits for its Card, which is asked of the phone as KIFF's confirm of that very draft: a second yes. A card a
/// computer can't sign is handed to the phone by one button.
enum VersionAsk {
    /// The switch the phone is asked to sign: tafs cloud's own request, with the body `beginSwitch` sends. Nil for one KIFF
    /// wouldn't take as an ask.
    static func switchAsk(taf: String, n: Int) -> Ask? {
        Ask.of(method: "POST", path: "/v1/tafs/\(CloudClient.escaped(taf))/versions/\(n)/switch",
               body: Data(#"{"redraft":false,"stop_blocking":false}"#.utf8))
    }

    /// The Card a switch waits for, asked as KIFF's confirm of that draft at the version this Mac read and showed.
    static func cardAsk(draft: String, version: String) -> Ask? {
        guard !draft.isEmpty, !version.isEmpty else { return nil }
        return Ask.of(.confirmDraft(id: draft, version: version))
    }

    /// Where version `n` stands, by a read of the versions.
    enum Look: Equatable {
        /// It's the live version: nothing is asked.
        case live
        /// Its switch is under way and waits for its Card, KIFF's draft `draft`: the Card is what's asked next.
        case waitsForCard(draft: String)
        /// Neither: its switch is what's asked.
        case neither
    }

    static func look(versions: [TafVersions.Version]?, switching: TafVersions.Switching?, n: Int) -> Look {
        if let switching, switching.n == n, let draft = switching.draft, !draft.isEmpty { return .waitsForCard(draft: draft) }
        if versions?.contains(where: { $0.n == n && $0.live }) == true { return .live }
        return .neither
    }

    /// After a yes the versions are read this often, and this many times, until the version is live or waits for its Card:
    /// the yes is counted before tafs cloud has installed anything. As Windows' `LookEvery` and `Looks`.
    static let lookEvery: UInt64 = 2_000_000_000
    static let looks = 9
}
