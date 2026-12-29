import Foundation

/// How a taf uses websites (tafs docs/api.md, "How a taf uses websites: the two ways, and sign-in health"): the cloud
/// browser or the owner's Chrome, and each saved sign-in's health. Every word is tafs cloud's; the app works out nothing,
/// not which way, not "soon", not when a run waits.
enum BrowserWays {
    /// The saved sign-ins Browsers shows under the cloud browser before "and {count} more", which opens the rest in place,
    /// as the iPad's `BrowserWaysSections.sitesShown`.
    static let sitesShown = 6

    /// The sites drawn: the first `sitesShown`, or every one once "and {count} more" was clicked.
    static func shown<Site>(_ sites: [Site], all: Bool) -> [Site] { all ? sites : Array(sites.prefix(sitesShown)) }

    /// How many "and {count} more" counts, or nil when it isn't drawn: every site shows, or was opened.
    static func more(_ sites: Int, all: Bool) -> Int? { !all && sites > sitesShown ? sites - sitesShown : nil }

    /// Whether the sites follow the ways rather than sit under the cloud browser: tafs cloud sent no cloud way.
    static func sitesAfterWays(_ ways: [Way]) -> Bool { !ways.contains { $0.way == "cloud" } }

    /// One of the two ways, as Connect apps lists them for the account, with or without a browser connection.
    struct Way: Decodable, Equatable, Identifiable {
        /// `cloud` or `chrome`.
        let way: String
        let words: Words
        /// `cloud`: whether the hosted browser is offered on this account; nil when tafs cloud didn't say.
        var available: Bool?
        /// `chrome`: whether a Chrome is paired with the account; nil when tafs cloud didn't say (its grants unread too).
        var paired: Bool?
        var id: String { way }

        /// The cloud browser isn't offered on this account: tafs cloud's reason, drawn where Connect would be.
        var notOffered: String? { way == "cloud" && available == false ? words.reason : nil }
        /// No Chrome is paired yet: the card leads to Account › Chrome to pair one.
        var unpairedChrome: Bool { way == "chrome" && paired == false }
        /// Whether the Chrome card ends with Pair a Chrome, as Android's (read back on 194): tafs cloud says none is
        /// paired, or, where it doesn't say, planque's list of this person's Chromes was read and holds none
        /// (`chromesRead`: how many it listed; nil when it wasn't read).
        func leadsToPairing(chromesRead: Int?) -> Bool {
            guard way == "chrome" else { return false }
            return paired.map { !$0 } ?? (chromesRead == 0)
        }

        enum CodingKeys: String, CodingKey { case way, words, available, paired }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            way = try c.decode(String.self, forKey: .way)
            words = try c.decode(Words.self, forKey: .words)
            // A flag of another shape is none said: the card draws as before.
            available = (try? c.decodeIfPresent(Bool.self, forKey: .available)) ?? nil
            paired = (try? c.decodeIfPresent(Bool.self, forKey: .paired)) ?? nil
        }

        struct Words: Decodable, Equatable {
            let title: String
            let line: String
            /// Two short lines about what this way holds.
            let facts: [String]
            /// The way's state on this account ("2 sign-ins saved", "Paired with Office Mac"); nil with nothing to say.
            let status: String?
            /// Why the way isn't offered on this account ("Not offered on this account yet"); nil when it is, or unsaid.
            let reason: String?

            enum CodingKeys: String, CodingKey { case title, line, facts, status, reason }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                guard let title = BrowserWays.text(c, .title), let line = BrowserWays.text(c, .line) else {
                    throw DecodingError.dataCorruptedError(forKey: .title, in: c, debugDescription: "a way with no words")
                }
                self.title = title
                self.line = line
                facts = (((try? c.decodeIfPresent([String].self, forKey: .facts)) ?? nil) ?? []).compactMap(BrowserWays.shown)
                status = BrowserWays.text(c, .status)
                reason = BrowserWays.text(c, .reason)
            }
        }
    }

    /// A browser connection's way, in tafs cloud's words (`way`, `way_words`).
    struct WayWords: Decodable, Equatable {
        let title: String
        let line: String
        enum CodingKeys: String, CodingKey { case title, line }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let title = BrowserWays.text(c, .title), let line = BrowserWays.text(c, .line) else {
                throw DecodingError.dataCorruptedError(forKey: .title, in: c, debugDescription: "a way with no words")
            }
            self.title = title
            self.line = line
        }
    }

    /// One saved sign-in on a `cloud` connection, as Connect apps lists them (`saved_sign_ins`, one per connection and
    /// site, beside `ways`): the site, which tafs use it, its health, and Sign in again (`sign_in`, the `site_sign_in`
    /// action) in tafs cloud's words.
    struct SavedSignIn: Decodable, Equatable, Identifiable {
        let grant: String
        let site: String
        let usedBy: [String]
        /// Its tafs joined in the person's language ("used by Month end and Payroll"), tafs cloud's words; nil when none uses it.
        let usedByWords: String?
        let health: Health?
        /// Sign in again's title, in tafs cloud's words; nil when tafs cloud offers none.
        let signIn: String?
        var id: String { grant + "|" + site }

        enum CodingKeys: String, CodingKey { case grant, site, usedBy = "used_by", usedByWords = "used_by_words", health, signIn = "sign_in" }
        private struct Action: Decodable { let title: String? }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let grant = BrowserWays.text(c, .grant), let site = BrowserWays.text(c, .site) else {
                throw DecodingError.dataCorruptedError(forKey: .site, in: c, debugDescription: "a sign-in with no connection or site")
            }
            self.grant = grant
            self.site = site
            usedBy = (((try? c.decodeIfPresent([String].self, forKey: .usedBy)) ?? nil) ?? []).compactMap(BrowserWays.shown)
            usedByWords = BrowserWays.text(c, .usedByWords)
            // Health that doesn't read is none: the site is still listed, with nothing said about its sign-in.
            health = (try? c.decodeIfPresent(Health.self, forKey: .health)) ?? nil
            signIn = ((try? c.decodeIfPresent(Action.self, forKey: .signIn)) ?? nil)?.title.flatMap(BrowserWays.shown)
        }
    }

    /// One site of a `cloud` connection in a taf's setup (`connections[].sites[]`), with its sign-in's health.
    struct SetupSite: Decodable, Equatable, Identifiable {
        let site: String
        let health: Health?
        var id: String { site }
        enum CodingKeys: String, CodingKey { case site, health }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let site = BrowserWays.text(c, .site) else {
                throw DecodingError.dataCorruptedError(forKey: .site, in: c, debugDescription: "a site with no name")
            }
            self.site = site
            health = (try? c.decodeIfPresent(Health.self, forKey: .health)) ?? nil
        }
    }

    /// How a taf uses websites, on its setup (`browsing`): its sites, its way and the way's words, Coach's reason in tafs
    /// cloud's words (`why`), and the other way's button, an ask to Coach (`switch`).
    struct Browsing: Decodable, Equatable {
        let sites: [String]
        let way: String
        let wayWords: WayWords
        /// Coach's reason, in tafs cloud's words ("Coach chose the cloud browser because File invoices runs at 8:00, …").
        let why: String?
        /// The other way's button: its words, and what it writes in Coach's box (`ask`); nil when tafs cloud offers none.
        let switchTo: Switch?
        /// A site on this route refused automated browsing (a captcha, a bot check, access denied, an empty page): tafs
        /// cloud's words for it, drawn as sent in the switch's place, and the sites it names. Moving to the owner's Chrome
        /// doesn't change a refusal, so no button is offered beside it, whatever else is sent.
        let refused: Refused?

        struct Refused: Decodable, Equatable {
            let words: String
            let sites: [String]
            enum CodingKeys: String, CodingKey { case words, sites }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                guard let words = BrowserWays.text(c, .words) else {
                    throw DecodingError.dataCorruptedError(forKey: .words, in: c, debugDescription: "a refusal with no words")
                }
                self.words = words
                sites = (((try? c.decodeIfPresent([String].self, forKey: .sites)) ?? nil) ?? []).compactMap(BrowserWays.shown)
            }
        }

        struct Switch: Decodable, Equatable {
            let button: String
            let ask: String
            enum CodingKeys: String, CodingKey { case words, ask }
            private struct Words: Decodable { let button: String? }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                guard let button = ((try? c.decodeIfPresent(Words.self, forKey: .words)) ?? nil)?.button.flatMap(BrowserWays.shown),
                      let ask = BrowserWays.text(c, .ask) else {
                    throw DecodingError.dataCorruptedError(forKey: .ask, in: c, debugDescription: "a switch with no button or ask")
                }
                self.button = button
                self.ask = ask
            }
        }

        enum CodingKeys: String, CodingKey { case sites, way, wayWords = "way_words", why, switchTo = "switch", refused }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let sent = BrowserWays.text(c, .way)
            guard let way = sent, way == "cloud" || way == "chrome" else {
                throw DecodingError.dataCorruptedError(forKey: .way, in: c, debugDescription: "no way this app knows")
            }
            self.way = way
            wayWords = try c.decode(WayWords.self, forKey: .wayWords)
            sites = (((try? c.decodeIfPresent([String].self, forKey: .sites)) ?? nil) ?? []).compactMap(BrowserWays.shown)
            why = BrowserWays.text(c, .why)
            refused = (try? c.decodeIfPresent(Refused.self, forKey: .refused)) ?? nil
            // A refused route offers no switch, even if one came with it. Any `refused` sent, in whatever shape (even one
            // with no words this app can draw), takes the switch away: a refusal is never read as none.
            let anyRefusal = c.contains(.refused) && !((try? c.decodeNil(forKey: .refused)) ?? true)
            switchTo = anyRefusal ? nil : ((try? c.decodeIfPresent(Switch.self, forKey: .switchTo)) ?? nil)
        }
    }

    /// A saved sign-in's health, as tafs cloud decided it from planque's check.
    struct Health: Decodable, Equatable {
        /// `signed_in`, `needs_you_soon`, `stopped` or `unknown`; anything else reads as `unknown`.
        let state: String
        let words: Words

        struct Words: Decodable, Equatable {
            /// "Signed in · checked today 07:00", "Needs you by Tue 2 Dec", "Stopped working at 07:55", "Not checked".
            let line: String
            /// The answer to Why?, when tafs cloud gives one.
            let why: String?
            enum CodingKeys: String, CodingKey { case line, why }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                guard let line = BrowserWays.text(c, .line) else {
                    throw DecodingError.dataCorruptedError(forKey: .line, in: c, debugDescription: "health with no line")
                }
                self.line = line
                why = BrowserWays.text(c, .why)
            }
        }

        enum CodingKeys: String, CodingKey { case state, words }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let sent = (try? c.decode(String.self, forKey: .state)) ?? ""
            state = Health.states.contains(sent) ? sent : "unknown"
            words = try c.decode(Words.self, forKey: .words)
        }

        static let states: Set<String> = ["signed_in", "needs_you_soon", "stopped", "unknown"]

        /// Whether the line is drawn as a warning: soon in amber, stopped in red. `unknown` and `signed_in` warn of nothing.
        var tone: Tone {
            switch state {
            case "needs_you_soon": return .soon
            case "stopped": return .stopped
            default: return .plain
            }
        }
        enum Tone: Equatable { case plain, soon, stopped }

        /// Sign in again is offered when the sign-in needs the owner, soon or now.
        var asksToSignIn: Bool { state == "needs_you_soon" || state == "stopped" }
    }

    /// Text as tafs cloud sent it, direction characters taken out; nil when it's blank.
    static func shown(_ s: String) -> String? {
        let kept = BidiFree.text(s)
        return kept.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : kept
    }

    fileprivate static func text<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap(shown)
    }

    /// The saved sign-ins as Connect apps lists them, each read on its own: one that doesn't read is left out, never the rest.
    /// One site of the cloud browser, once, with the tafs that use it (`cloud_sites`, the Browsers page as drawn on 28
    /// December): tafs cloud's words for its tafs, and for those that need their person to sign in. Nothing is counted here.
    struct CloudSite: Decodable, Equatable, Identifiable {
        /// A taf on the site, with its own connection and its sign-in's health there.
        struct Taf: Decodable, Equatable, Identifiable {
            let id: String
            let name: String
            /// Its connection, for that taf's own Sign in.
            let grant: String?
            let health: Health?
            enum CodingKeys: String, CodingKey { case id, name, grant, health }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                guard let id = BrowserWays.text(c, .id), let name = BrowserWays.text(c, .name) else {
                    throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "a taf with no id or name")
                }
                self.id = id
                self.name = name
                grant = BrowserWays.text(c, .grant)
                health = (try? c.decodeIfPresent(Health.self, forKey: .health)) ?? nil
            }
        }
        let site: String
        let tafs: [Taf]
        /// Its tafs joined in the person's language, tafs cloud's words.
        let tafsWords: String?
        /// "Rae needs you to sign in", or "2 tafs need you to sign in": tafs cloud's line, only where one needs it.
        let needsWords: String?
        var id: String { site }

        enum CodingKeys: String, CodingKey { case site, tafs, tafsWords = "tafs_words", needs }
        private struct Needs: Decodable { let n: Int?; let words: String? }
        private struct LenientTaf: Decodable { let taf: Taf?; init(from decoder: Decoder) throws { taf = try? Taf(from: decoder) } }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let site = BrowserWays.text(c, .site) else {
                throw DecodingError.dataCorruptedError(forKey: .site, in: c, debugDescription: "a site with no name")
            }
            self.site = site
            tafs = (((try? c.decodeIfPresent([LenientTaf].self, forKey: .tafs)) ?? nil) ?? []).compactMap(\.taf)
            tafsWords = BrowserWays.text(c, .tafsWords)
            let needs = (try? c.decodeIfPresent(Needs.self, forKey: .needs)) ?? nil
            // A count of none, or words that don't show, says nothing: no line rather than a wrong one.
            needsWords = (needs?.n ?? 0) > 0 ? needs?.words.flatMap(BrowserWays.shown) : nil
        }
    }

    /// The panel that opens a site's sign-in in a live view of the taf's browser (`cloud_sign_in`), tafs cloud's words.
    struct CloudSignIn: Decodable, Equatable {
        let title: String
        let words: String
        enum CodingKeys: String, CodingKey { case title, words }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let title = BrowserWays.text(c, .title), let words = BrowserWays.text(c, .words) else {
                throw DecodingError.dataCorruptedError(forKey: .title, in: c, debugDescription: "a sign-in panel with no words")
            }
            self.title = title
            self.words = words
        }
    }

    static func cloudSites(_ c: KeyedDecodingContainer<Apps.Page.CodingKeys>) -> [CloudSite] {
        struct Lenient: Decodable { let item: CloudSite?; init(from decoder: Decoder) throws { item = try? CloudSite(from: decoder) } }
        return (((try? c.decodeIfPresent([Lenient].self, forKey: .cloudSites)) ?? nil) ?? []).compactMap(\.item)
    }

    /// The saved sign-ins as Connect apps lists them, each read on its own: one that doesn't read is left out, never the rest.
    static func savedSignIns(_ c: KeyedDecodingContainer<Apps.Page.CodingKeys>) -> [SavedSignIn] {
        struct Lenient: Decodable { let item: SavedSignIn?; init(from decoder: Decoder) throws { item = try? SavedSignIn(from: decoder) } }
        return (((try? c.decodeIfPresent([Lenient].self, forKey: .savedSignIns)) ?? nil) ?? []).compactMap(\.item)
    }

    /// The ways as Connect apps lists them, each read on its own: one that doesn't read is left out, never the rest.
    static func ways(_ c: KeyedDecodingContainer<Apps.Page.CodingKeys>) -> [Way] {
        struct Lenient: Decodable { let way: Way?; init(from decoder: Decoder) throws { way = try? Way(from: decoder) } }
        return (((try? c.decodeIfPresent([Lenient].self, forKey: .ways)) ?? nil) ?? []).compactMap(\.way)
            .filter { $0.way == "cloud" || $0.way == "chrome" }
    }
}
