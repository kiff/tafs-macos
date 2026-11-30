import Foundation

/// Connections v2 (the connections v2 design): Account › Connect apps as tafs cloud sends it, already grouped,
/// ordered and worded. This Mac draws the list as it comes: it never groups, sorts or words a line itself. Behind a flag
/// (`ConnectionGroups.enabled`) until tafs cloud's contract file replaces the design's fixtures.
enum ConnectionGroups {
    /// Off until tafs cloud's `connect-apps` contract carries `groups` (design §7); the fixtures stand in until then.
    static var enabled = false

    /// One browser block: a taf's sites on one browser, with its identity line (design §3, §4).
    struct Block: Decodable, Equatable, Identifiable {
        let taf: String
        let tafName: String
        let grantIDs: [String]
        /// In the order to draw, a site that needs the person first (the server's order).
        let sites: [String]
        let identityWords: String
        let healthWords: String?
        let usedByWords: String?
        let status: String
        let statusWords: String
        let ref: String?
        /// A Setup tile's third line ("2 actions · …"), when the block is a taf's tile.
        let actionsWords: String?

        var id: String { grantIDs.joined(separator: ",") + "|" + taf }

        enum CodingKeys: String, CodingKey {
            case taf, tafName = "taf_name", grantIDs = "grant_ids", sites, identityWords = "identity_words",
                 healthWords = "health_words", usedByWords = "used_by_words", status, statusWords = "status_words", ref,
                 actionsWords = "actions_words"
        }
    }

    /// One app connection's row (design §3, Apps).
    struct Row: Decodable, Equatable, Identifiable {
        let grantID: String
        let titleWords: String
        let identityWords: String
        let usedByWords: String?
        let status: String
        let statusWords: String
        var id: String { grantID }

        enum CodingKeys: String, CodingKey {
            case grantID = "grant_id", titleWords = "title_words", identityWords = "identity_words",
                 usedByWords = "used_by_words", status, statusWords = "status_words"
        }
    }

    /// A group: a browser's, with its blocks, or the apps', with their rows.
    enum Group: Equatable, Identifiable {
        case browser(way: String, chrome: String?, chromeName: String?, ref: String?, titleWords: String, blocks: [Block])
        case apps(rows: [Row])

        var id: String {
            switch self {
            case let .browser(way, chrome, _, ref, _, _): return "browser|" + way + "|" + (chrome ?? "") + "|" + (ref ?? "")
            case .apps: return "apps"
            }
        }
    }

    /// Why the list can't be drawn as sent: a group of a kind this app doesn't know, or a field missing. The page then
    /// says it couldn't load, never a part of the list.
    struct Unreadable: Error, Equatable { let why: String }

    /// The `groups` of tafs cloud's answer, strictly: every group's kind known and every line's words present. A list
    /// drawn in part would show the owner fewer connections than they have.
    static func decode(_ data: Data) throws -> [Group] {
        guard let top = try JSONSerialization.jsonObject(with: data) as? [String: Any], let groups = top["groups"] as? [Any] else {
            throw Unreadable(why: "no groups")
        }
        var out: [Group] = []
        for (i, raw) in groups.enumerated() {
            guard let g = raw as? [String: Any], let kind = g["kind"] as? String else { throw Unreadable(why: "group \(i)") }
            let item = try JSONSerialization.data(withJSONObject: g)
            switch kind {
            case "browser":
                struct Browser: Decodable {
                    let way: String
                    let chrome: String?
                    let chromeName: String?
                    let ref: String?
                    let titleWords: String
                    let blocks: [Block]
                    enum CodingKeys: String, CodingKey { case way, chrome, chromeName = "chrome_name", ref, titleWords = "title_words", blocks }
                }
                guard let b = try? JSONDecoder().decode(Browser.self, from: item), b.way == "chrome" || b.way == "cloud",
                      !b.titleWords.isEmpty, b.blocks.allSatisfy({ !$0.identityWords.isEmpty && !$0.statusWords.isEmpty }) else {
                    throw Unreadable(why: "browser group \(i)")
                }
                out.append(.browser(way: b.way, chrome: b.chrome, chromeName: b.chromeName, ref: b.ref, titleWords: b.titleWords, blocks: b.blocks))
            case "apps":
                struct Apps: Decodable { let rows: [Row] }
                guard let a = try? JSONDecoder().decode(Apps.self, from: item),
                      a.rows.allSatisfy({ !$0.titleWords.isEmpty && !$0.identityWords.isEmpty && !$0.statusWords.isEmpty }) else {
                    throw Unreadable(why: "apps group \(i)")
                }
                out.append(.apps(rows: a.rows))
            default:
                throw Unreadable(why: "a group of kind \(kind)")
            }
        }
        return out
    }

    /// A block's sites as drawn (design §3): the first six in the server's order, then "and {count} more" for the rest,
    /// which opens them in place. The server puts a site that needs the person first, so it's never behind the cut.
    static let shownSites = 6
    static func cut(_ sites: [String], open: Bool) -> (shown: [String], more: Int) {
        if open || sites.count <= shownSites { return (sites, 0) }
        return (Array(sites.prefix(shownSites)), sites.count - shownSites)
    }

    /// Every block's id, in the server's order: what the detail column selects among.
    static func blockIDs(_ groups: [Group]) -> [String] {
        groups.flatMap { g -> [String] in
            switch g {
            case let .browser(_, _, _, _, _, blocks): return blocks.map(\.id)
            case let .apps(rows): return rows.map(\.id)
            }
        }
    }

    /// The selection after a removal on a screen with the detail beside the list (design §8): the next block in the
    /// server's order, else the one before, else none (the column's empty state). Never the removed one.
    static func selection(afterRemoving removed: String, before: [String], after: [String]) -> String? {
        guard let i = before.firstIndex(of: removed) else { return after.first }
        for id in before[(i + 1)...] where after.contains(id) { return id }
        for id in before[..<i].reversed() where after.contains(id) { return id }
        return nil
    }

    /// Remove access, step by step (design §6): the sheet never assumes the outcome. The server's answer decides.
    enum Removal: Equatable {
        /// The confirm sheet, with the server's `remove_words`.
        case confirm
        /// After the fingerprint (or the phone's approval): buttons off, "Removing access…".
        case removing
        /// The server said removed: "Access removed" for about two seconds, then the block leaves and the list is read
        /// again. `leftovers` is the server's words for what stayed (a tool KIFF kept, a vendor's revoke that failed).
        case removed(leftovers: String?)
        /// Refused or failed: the server's words and Try again. Nothing leaves the list.
        case refused(words: String)
        /// No answer in 20 seconds: "Checking whether access was removed…", and one plain read of the grant.
        case checking
        /// That read still shows the grant connected: the removal may still be in flight, so "Not confirmed yet" with
        /// Try again, never "wasn't removed" (design §6). Try again is safe: removing is idempotent.
        case notConfirmed
    }

    /// The deadline on the remove call (design §6): it starts once the approval is given and the call is sent.
    static let removeDeadline: TimeInterval = 20

    /// The server's answer to the remove call, as the design names it.
    enum RemoveAnswer: Equatable {
        case removed(leftovers: String?)
        case refused(words: String)
        case unknown
    }

    /// The next state from the remove call's answer, or from no answer by the deadline (`nil`).
    static func next(_ answer: RemoveAnswer?) -> Removal {
        switch answer {
        case let .removed(leftovers)?: return .removed(leftovers: leftovers)
        case let .refused(words)?: return .refused(words: words)
        case .unknown?, nil: return .checking
        }
    }

    /// After "checking", the one plain read of the grant: disconnected means removed; still connected means not confirmed
    /// yet, with Try again. Removing never runs a second time unless the person taps Try again.
    static func afterCheck(stillConnected: Bool) -> Removal {
        stillConnected ? .notConfirmed : .removed(leftovers: nil)
    }
}
