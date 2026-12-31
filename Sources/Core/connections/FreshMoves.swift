import Foundation

/// One connection a fresh sign-in brings back, as planque serves it (`fresh_moves` on a grant): its id, and its taf's name
/// ("" for none). Read leniently: an entry with no id is no connection, and a list with one never fails its grant.
struct FreshMove: Decodable, Equatable {
    var id = ""
    var taf = ""
    enum CodingKeys: String, CodingKey { case id, taf }
    init(id: String, taf: String) { self.id = id; self.taf = taf }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = ((try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil) ?? ""
        taf = ((try? c.decodeIfPresent(String.self, forKey: .taf)) ?? nil) ?? ""
    }
}

/// The hash a fresh sign-in's yes names (`with_sha256`) of the list of connections it brings back, as the phones work it
/// out: SHA-256, lower-case hex, of each connection's id, a tab, its taf's name and a line break, in the list's order, as
/// UTF-8. planque works the same out of the list it would move, and refuses a yes over another (`fresh_list_changed`); the
/// shared cases are `vectors/fresh-moves.json`.
enum FreshMoves {
    /// Core has no hash of its own: the app hands it in (`sha256`), as for a commerce approval's words.
    static func sha256(_ moves: [FreshMove], sha256: (Data) -> Data) -> String {
        let text = moves.map { $0.id + "\t" + $0.taf + "\n" }.joined()
        return sha256(Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Sign in again on a connection planque marks `reconnect: "fresh"`, on a Mac that hands it to the phone: the ask and the
/// connections it brings back, from the grant read alone. The phone reads the grant itself and signs over its own read; this
/// Mac only shows the list and asks.
enum FreshSignIn {
    struct Ready: Equatable {
        /// planque's `connect-fresh`, with the grant's digest, its profile's hash where it has one, and the list's hash.
        let ask: Ask
        /// The other connections it brings back, each by its taf's name, in planque's order: this one left out.
        let others: [FreshMove]
    }

    /// Nil where nothing may be asked: no grant, or one planque doesn't mark fresh; a digest that doesn't match what it
    /// covers, or none; no list, an empty one (planque never serves one), or one not read whole. The phone's ask needs the
    /// list's hash, so a new sign-in with no list is the phone's own Sign in again.
    static func ready(_ grant: AppConnections.Grant?, tenant: String, sha256: (Data) -> Data) -> Ready? {
        guard let grant, grant.reconnectsFresh, grant.digestMatches == true, let digest = grant.digest,
              let moves = grant.freshMoves, !moves.isEmpty, grant.freshMovesWhole else { return nil }
        var profile: Ask.GrantProfile?
        if let value = grant.profile {
            guard let hash = try? ProfileWords.digest(value, sha256: sha256) else { return nil }
            profile = Ask.GrantProfile(profileSHA256: hash)
        }
        guard let ask = Ask.planqueFresh(grant.id, tenant: tenant, ownTenant: tenant, digest: digest, profile: profile,
                                         withSHA256: FreshMoves.sha256(moves, sha256: sha256)) else { return nil }
        return Ready(ask: ask, others: moves.filter { $0.id != grant.id })
    }
}
