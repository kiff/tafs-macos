import Foundation

/// The catalog of apps a taf can use (`GET /v1/connect/apps`), each row with what both
/// phones draw it from. tafs cloud words each row's second line; the app writes none.
enum Apps {
    struct App: Decodable, Identifiable, Equatable {
        /// The catalog entry: what tells one row from another.
        let entry: String
        /// What the row reads as, the app's name for people ("Qonto", "Gmail").
        let name: String
        /// What this entry of the app is, under its name; nil for most.
        let subtitle: String?
        /// `available`, `connected`, `needs_reconnect` or `needs_setup`.
        let state: String
        /// The row's second line in the person's language: how it connects, its status, and
        /// which tafs use it ("Sign in · Connected · Used by Refunds").
        let line: String?
        /// For `needs_setup`: the line shown in place of Connect.
        let words: String?
        /// How it connects: `sign_in` or `key`.
        let method: String?
        /// An older tafs cloud's word for how it connects, read only when `method` is absent.
        let how: String?
        /// For the account's own connections: "Company" or "Yours", as sent.
        let whose: String?
        /// The tafs that use one of the account's own connections, by name, as sent.
        let usedBy: [String]
        /// Who uses one of the account's own, in tafs cloud's words, alone ("Used by Rae", "Not used by any taf"): the
        /// row's grey line under its status. "" when only a taf this person can't see uses it (nothing is said of use);
        /// nil when tafs cloud doesn't know, or is older than it, and then the row says it from `usedBy` and `line`.
        let usedByWords: String?
        /// The app's own icon on tafs cloud, when it has one: only a `/v1/logos/<32 hex>` path
        /// is kept, so no other address is ever fetched for a row.
        let logo: String?
        /// The connection tafs cloud named for this app, when it names one: its page lists it too.
        let grant: String?
        /// The tafs that need this app, by tafs cloud's id and name (`needed_by`), as the iPad's
        /// `neededBy`: nil when tafs cloud doesn't say, or sent a list this app can't read.
        let neededBy: [Named]?
        /// The live connections of this app made for a taf that doesn't use it (`misplaced`).
        let misplaced: [Misplaced]
        /// A browser connection's way (`cloud`, `chrome`) and its words; nil for any other app.
        let way: String?
        let wayWords: BrowserWays.WayWords?
        /// A `chrome` connection's paired Chrome, by the name planque keeps.
        let chromeName: String?
        /// The app's key (`app`, "notion"): one row per app, whichever route it's reached by (the API contract's "One row per app").
        /// nil from a tafs cloud before it, and the row is then its entry's alone.
        let app: String?
        /// Every route to the app, the chosen one first (`routes`); empty from a tafs cloud before it.
        var routes: [Route]
        /// Its connections, grouped by taf as tafs cloud sends them (`connections`); empty from a tafs cloud before it.
        var connections: [Connection]
        /// For how many tafs a sign-in waits on this person, in tafs cloud's words ("Rae needs you to sign in", "2 tafs need you to
        /// sign in"): the row says it, and opens the page. nil where nothing waits, or from a tafs cloud before it.
        var needs: Needs?
        /// The requests nobody finished (`unfinished`): asked, approved and not signed in, or with no tools yet, each with its taf
        /// and planque's own words. The page draws them last, under "Not finished", and leaves them out of the connections above.
        var unfinished: [Unfinished] = []

        /// How many tafs wait on this person's sign-in, and tafs cloud's line for it.
        struct Needs: Decodable, Equatable {
            let n: Int
            let words: String
            enum CodingKeys: String, CodingKey { case n, words }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                n = try c.decode(Int.self, forKey: .n)
                words = CallNames.shownText(try c.decode(String.self, forKey: .words))
                guard n > 0, !words.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .n, in: c, debugDescription: "nothing waits") }
            }
        }

        /// A request nobody finished: its grant (what Remove ends), the taf it was for, and planque's words for where it stopped.
        struct Unfinished: Decodable, Equatable, Identifiable {
            let grant: String
            let taf: Connection.Taf
            var words: String?
            var id: String { grant }
            enum CodingKeys: String, CodingKey { case grant, taf, words }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                grant = try c.decode(String.self, forKey: .grant)
                guard !grant.isEmpty else { throw DecodingError.dataCorruptedError(forKey: .grant, in: c, debugDescription: "no grant") }
                taf = try c.decode(Connection.Taf.self, forKey: .taf)
                words = ((try? c.decodeIfPresent(String.self, forKey: .words)) ?? nil).map { CallNames.shownText($0) }.flatMap { $0.isEmpty ? nil : $0 }
            }
        }

        /// The connections the page lists above "Not finished": tafs cloud's order (those signed out that wait on this person
        /// first), without one that stands under "Not finished" too, as the API asks of an app that draws `unfinished`.
        var listed: [Connection] {
            let unfinishedGrants = Set(unfinished.map(\.grant))
            return connections.filter { !unfinishedGrants.contains($0.grant) }
        }

        var id: String { entry }
        /// The key a row is one of per list: the app's, else its entry's.
        var rowKey: String { app ?? entry }
        /// Every connection to the app, through any route: the row's own and each route's, once each.
        var grants: [String] {
            var seen = Set<String>()
            return ([grant] + routes.map(\.grant)).compactMap { $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
        }
        /// Every entry the app is reached by: the row's own and each route's.
        var entries: Set<String> { Set([entry] + routes.map(\.entry)) }

        enum CodingKeys: String, CodingKey {
            case entry, name, title, subtitle, state, line, words, whose, method, how, logo, grant, usedBy = "used_by", usedByWords = "used_by_words", neededBy = "needed_by", misplaced
            case way, wayWords = "way_words", chromeName = "chrome_name", app, routes, connections, needs, unfinished
        }
        private struct User: Decodable { let name: String? }
        private struct LenientUser: Decodable {
            let name: String?
            init(from decoder: Decoder) throws { name = (try? User(from: decoder))?.name }
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entry = try c.decode(String.self, forKey: .entry)
            state = try c.decode(String.self, forKey: .state)
            func text(_ key: CodingKeys) -> String? {
                guard let value = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil,
                      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return value
            }
            // An older tafs cloud sends only the title: a row always has something to read as.
            guard let shown = text(.name) ?? text(.title) else {
                throw DecodingError.dataCorruptedError(forKey: .name, in: c, debugDescription: "a row with no name")
            }
            // tafs cloud's words are read through `visible` where they're decoded, as the phones do (tafs#2524/#2525): no
            // direction character in a name or a line can reorder what's beside it. Ids and codes are kept as sent.
            name = CallNames.visible(shown)
            subtitle = text(.subtitle).map(CallNames.visible)
            line = text(.line).map(CallNames.visible)
            words = text(.words).map(CallNames.visible)
            whose = text(.whose).map(CallNames.visible)
            method = text(.method)
            how = text(.how)
            logo = text(.logo).flatMap { Apps.logoPath($0) }
            // A user that doesn't read is left out, never the row.
            let users = ((try? c.decodeIfPresent([LenientUser].self, forKey: .usedBy)) ?? nil) ?? []
            usedBy = users.compactMap { $0.name?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.map(CallNames.visible)
            // Kept as sent, "" included: empty says something here ("nothing to say"), unlike absent.
            usedByWords = (((try? c.decodeIfPresent(String.self, forKey: .usedByWords)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines)).map(CallNames.visible)
            grant = text(.grant)
            // A list it can't read is none sent, as the iPad's: never a guess from half a list.
            neededBy = ((try? c.decodeIfPresent([Named].self, forKey: .neededBy)) ?? nil)?.filter { !$0.taf.isEmpty }
            misplaced = ((try? c.decodeIfPresent([Misplaced].self, forKey: .misplaced)) ?? nil) ?? []
            let sentWay = text(.way)
            way = sentWay == "cloud" || sentWay == "chrome" ? sentWay : nil
            wayWords = way == nil ? nil : (try? c.decodeIfPresent(BrowserWays.WayWords.self, forKey: .wayWords)) ?? nil
            chromeName = way == "chrome" ? text(.chromeName).flatMap(BrowserWays.shown) : nil
            app = text(.app)
            // Each route read on its own: one that doesn't read is left out, never the row.
            struct LenientRoute: Decodable { let route: Route?; init(from decoder: Decoder) throws { route = try? Route(from: decoder) } }
            routes = (((try? c.decodeIfPresent([LenientRoute].self, forKey: .routes)) ?? nil) ?? []).compactMap(\.route)
            // Each connection read on its own: one that doesn't read is left out, never the row.
            struct LenientConnection: Decodable { let connection: Connection?; init(from decoder: Decoder) throws { connection = try? Connection(from: decoder) } }
            connections = (((try? c.decodeIfPresent([LenientConnection].self, forKey: .connections)) ?? nil) ?? []).compactMap(\.connection)
            // A count that doesn't read, or says nothing waits, is none said.
            needs = (try? c.decodeIfPresent(Needs.self, forKey: .needs)) ?? nil
            // Each request read on its own, each once by its grant: one that doesn't read is left out, never the list.
            struct LenientUnfinished: Decodable { let item: Unfinished?; init(from decoder: Decoder) throws { item = try? Unfinished(from: decoder) } }
            var seenUnfinished = Set<String>()
            unfinished = (((try? c.decodeIfPresent([LenientUnfinished].self, forKey: .unfinished)) ?? nil) ?? []).compactMap(\.item)
                .filter { seenUnfinished.insert($0.grant).inserted }
        }

        /// The grey line under the status: tafs cloud's `used_by_words` when sent (nothing when it's ""), else nil, and the
        /// row says who uses it from `usedBy` as before.
        var usageWords: String? { usedByWords.flatMap { $0.isEmpty ? nil : $0 } }

        /// The shared key for how it connects, by the iPad's rule: a key when tafs cloud says
        /// `key` (an older one, in `how`), else Sign in.
        var howKey: String { (method ?? how) == "key" ? "connect.how.key" : "connect.how.sign_in" }

        /// One of the account's own connections: connected, to sign in again, or signed in with no taf using it yet
        /// (planque's `signed_in`: a sign-in Coach made whose actions are still to choose). Every sign-in the account
        /// holds is under Yours, so the owner can always end it.
        var isYours: Bool { state == "connected" || state == "needs_reconnect" || isSignedIn }
        /// Signed in, with its actions still to choose and no taf using it: it opens its connections, where
        /// Remove unfinished connection ends it. tafs cloud's line says so ("Sign in · Signed in · Not used by any taf").
        var isSignedIn: Bool { state == "signed_in" }
        /// Its row opens its connections from anywhere on it: connected, or a sign-in still to finish.
        var opensConnections: Bool { isConnected || isSignedIn || needs != nil }
        /// Its sign-in is no longer taken: it needs the person.
        var needsReconnect: Bool { state == "needs_reconnect" }
        /// Connected, with nothing to do: the row ends with a green check.
        var isConnected: Bool { state == "connected" }
        /// Not set up for anyone to connect yet: tafs cloud's words say so, and there is no Connect.
        var needsSetup: Bool { state == "needs_setup" }

        /// The icon's address on tafs cloud, when it sent one.
        var logoURL: URL? { logo.flatMap { URL(string: CloudClient.base + $0) } }
    }

    /// One route to an app (`routes[]`): our own registered app (`own`) or the managed sign-in (`managed`), as tafs cloud lists it.
    struct Route: Decodable, Equatable {
        let entry: String
        var kind = ""
        var state = "available"
        var grant: String?
        /// How it connects (`oauth` or `key`), as tafs cloud says; "" from one before it.
        var how = ""
        /// Who holds the sign-in, in tafs cloud's words ("Composio", "GitHub"); nil when it doesn't say.
        var holder: String?
        /// The connector's own disclaimer, drawn under the route as sent; nil when it has none.
        var disclaimer: String?
        /// Who keeps its sign-in or key, in the person's language ("Composio holds it", "tafs keeps it encrypted").
        var holderWords: String?
        enum CodingKeys: String, CodingKey { case entry, kind, state, grant, how, holder, disclaimer, holderWords = "holder_words" }
        init(entry: String, kind: String = "", state: String = "available", grant: String? = nil) {
            self.entry = entry; self.kind = kind; self.state = state; self.grant = grant
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entry = try c.decode(String.self, forKey: .entry)
            kind = ((try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil) ?? ""
            state = ((try? c.decodeIfPresent(String.self, forKey: .state)) ?? nil) ?? "available"
            grant = ((try? c.decodeIfPresent(String.self, forKey: .grant)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
            how = ((try? c.decodeIfPresent(String.self, forKey: .how)) ?? nil) ?? ""
            func words(_ k: CodingKeys) -> String? {
                ((try? c.decodeIfPresent(String.self, forKey: k)) ?? nil).map { CallNames.shownText($0) }
                    .flatMap { $0.isEmpty ? nil : $0 }
            }
            holder = words(.holder)
            disclaimer = words(.disclaimer)
            holderWords = words(.holderWords)
        }
    }

    /// One connection of an app, as tafs cloud's one connection model gives it (`connections[]`): the taf it was made for,
    /// the account, the route it came by, its health, since when and last used, and a browser connection's sites. Every
    /// word is tafs cloud's; the app works nothing out.
    struct Connection: Decodable, Equatable, Identifiable {
        struct Route: Decodable, Equatable {
            let entry: String
            var how = ""
            var holder: String?
            /// Who keeps it, in the person's language ("Composio holds it").
            var holderWords: String?
            enum CodingKeys: String, CodingKey { case entry, how, holder, holderWords = "holder_words" }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                entry = try c.decode(String.self, forKey: .entry)
                how = ((try? c.decodeIfPresent(String.self, forKey: .how)) ?? nil) ?? ""
                func words(_ k: CodingKeys) -> String? {
                    ((try? c.decodeIfPresent(String.self, forKey: k)) ?? nil).map { CallNames.shownText($0) }
                        .flatMap { $0.isEmpty ? nil : $0 }
                }
                holder = words(.holder)
                holderWords = words(.holderWords)
            }
        }
        /// Its health: tafs cloud's status (`working`, `needs_reconnect`, …) and its words for it.
        struct Health: Decodable, Equatable {
            let status: String
            var words: String?
            enum CodingKeys: String, CodingKey { case status, words }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                status = try c.decode(String.self, forKey: .status)
                words = ((try? c.decodeIfPresent(String.self, forKey: .words)) ?? nil).map { CallNames.shownText($0) }
                    .flatMap { $0.isEmpty ? nil : $0 }
            }
        }
        /// A browser connection's site access: `limited` with its list, or `full`.
        struct Sites: Decodable, Equatable {
            let access: String
            var list: [String] = []
            var full: Bool { access == "full" }
            enum CodingKeys: String, CodingKey { case access, list }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                access = try c.decode(String.self, forKey: .access)
                guard access == "limited" || access == "full" else {
                    throw DecodingError.dataCorruptedError(forKey: .access, in: c, debugDescription: "an access this app doesn't know")
                }
                list = (((try? c.decodeIfPresent([String].self, forKey: .list)) ?? nil) ?? []).map(CallNames.visible)
            }
        }
        /// The taf it was made for, by tafs cloud's id and name.
        struct Taf: Decodable, Equatable {
            let id: String
            let name: String
            enum CodingKeys: String, CodingKey { case id, name }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = try c.decode(String.self, forKey: .id)
                name = CallNames.visible(try c.decode(String.self, forKey: .name))
            }
        }
        let grant: String
        let taf: Taf
        var account: String?
        var route: Route?
        /// Who keeps a key route's key, in tafs cloud's words; nil when tafs's own vault does (or it isn't a key).
        var keyKeptBy: String?
        var health: Health?
        /// The day it was made, `YYYY-MM-DD`, for the app to word.
        var since: String?
        var lastUsed: String?
        var sites: Sites?
        /// Signed out, and this person manages its taf (`needs_you`): its own Sign in again. One somebody else manages has none.
        var needsYou = false
        var id: String { grant }

        /// The connection's one line under its name, in tafs cloud's words only: the account, who keeps its sign-in or
        /// key ("Composio holds it") and its health. Nil with nothing said. `since` is a day (`YYYY-MM-DD`) for the app to
        /// word with its own "since {date}" line, which comes with the shared Connect apps words; it isn't drawn raw.
        var line: String? {
            let parts = [account, route?.holderWords, health?.words].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }

        /// The taf tafs cloud placed it under, or nil while it isn't placed yet: an unanswered request (`pending`), a kept
        /// sign-in (`listed`) or one `ending` stays under the taf this Mac knows it by.
        var placedTaf: String? {
            ["pending", "listed", "ending"].contains(health?.status ?? "") ? nil : taf.name
        }
        enum CodingKeys: String, CodingKey { case grant, taf, account, route, health, since, sites, keyKeptBy = "key_kept_by", lastUsed = "last_used", needsYou = "needs_you" }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            grant = try c.decode(String.self, forKey: .grant)
            taf = try c.decode(Taf.self, forKey: .taf)
            func words(_ k: CodingKeys) -> String? {
                ((try? c.decodeIfPresent(String.self, forKey: k)) ?? nil).map { CallNames.shownText($0) }
                    .flatMap { $0.isEmpty ? nil : $0 }
            }
            account = words(.account)
            route = (try? c.decodeIfPresent(Route.self, forKey: .route)) ?? nil
            keyKeptBy = words(.keyKeptBy)
            // Health that doesn't read is none said, never the connection.
            health = (try? c.decodeIfPresent(Health.self, forKey: .health)) ?? nil
            since = words(.since)
            lastUsed = words(.lastUsed)
            // Sites that don't read are none said: the row shows no site access, never a guess.
            sites = (try? c.decodeIfPresent(Sites.self, forKey: .sites)) ?? nil
            // Anything but true is false: a connection is never offered a sign-in on a guess.
            needsYou = ((try? c.decodeIfPresent(Bool.self, forKey: .needsYou)) ?? nil) == true
        }
    }

    /// A further page's apps added to those shown, as the iPhone's `ConnectApps.merged`: one row per app (`rowKey`), in the
    /// earlier row's spot. A later page can list an app by another route only, so a connection already made keeps its row:
    /// the earlier row stays when it's the person's own and the later one isn't, else the later read takes the spot. Either
    /// way the row keeps every route both pages listed, so each connection stays reachable.
    static func merged(_ shown: [App], _ page: [App]) -> [App] {
        var rows = shown
        for app in page {
            guard let at = rows.firstIndex(where: { $0.rowKey == app.rowKey }) else { rows.append(app); continue }
            let earlier = rows[at]
            var row = earlier.isYours && !app.isYours ? earlier : app
            let other = row.entry == earlier.entry && row.grant == earlier.grant ? app : earlier
            var seen = Set(row.routes.map(\.entry))
            if row.routes.isEmpty { row.routes = [Route(entry: row.entry, state: row.state, grant: row.grant)]; seen = [row.entry] }
            let others = other.routes.isEmpty ? [Route(entry: other.entry, state: other.state, grant: other.grant)] : other.routes
            row.routes += others.filter { seen.insert($0.entry).inserted }
            rows[at] = row
        }
        return rows
    }

    /// A taf as tafs cloud names it beside an app (`needed_by`, a removed taf's connection's
    /// `used_by`): its id at tafs cloud and its name, as the iPad's `UsedBy`.
    struct Named: Decodable, Equatable {
        let taf: String
        let name: String
        init(taf: String, name: String) { self.taf = taf; self.name = name }
        enum CodingKeys: String, CodingKey { case taf, name }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            taf = try c.decodeIfPresent(String.self, forKey: .taf) ?? ""
            name = CallNames.visible(try c.decodeIfPresent(String.self, forKey: .name) ?? "")
        }
    }

    /// A live connection of an app made for a taf that doesn't use it, as the iPad's `Misplaced`.
    struct Misplaced: Decodable, Equatable {
        let grant: String
        let taf: String
        let name: String
        enum CodingKeys: String, CodingKey { case grant, taf, name }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            grant = try c.decode(String.self, forKey: .grant)
            taf = try c.decodeIfPresent(String.self, forKey: .taf) ?? ""
            name = CallNames.visible(try c.decodeIfPresent(String.self, forKey: .name) ?? "")
        }
    }

    /// A taf removed since, by its KIFF agent (`removed_tafs`), as the iPad's `RemovedTaf`: a
    /// connection whose agent is one is a removed taf's. `grants` only with this Mac's signed
    /// read of its connections, and only when tafs cloud could read them: nil, nothing is cleared.
    struct RemovedTaf: Decodable, Equatable {
        /// A removed taf's live connection, with the live tafs whose Cards still use it.
        struct Grant: Decodable, Equatable {
            let grant: String
            let usedBy: [Named]
            enum CodingKeys: String, CodingKey { case grant, usedBy = "used_by" }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                grant = try c.decode(String.self, forKey: .grant)
                usedBy = try c.decodeIfPresent([Named].self, forKey: .usedBy) ?? []
            }
        }
        let agent: String
        let grants: [Grant]?
    }

    struct Page: Decodable, Equatable {
        let apps: [App]
        let nextCursor: String?
        /// The catalog read stopped with pages left: an app that isn't listed isn't absent.
        let partial: Bool
        /// Coach can connect an app that isn't listed, from its own docs, with a key: the
        /// screen then ends with "Not listed? Ask Coach", as on the iPad.
        let byKey: Bool
        /// The tafs removed since (`removed_tafs`); none from a tafs cloud without it, or one that
        /// sent a list this app can't read.
        let removedTafs: [RemovedTaf]
        /// tafs cloud's line when the removed tafs couldn't be read (`removed_tafs_note`, beside `removed_tafs_unread`):
        /// nothing is offered to clear, and the page says why, in tafs cloud's words, never an empty list read as none.
        let removedTafsNote: String?
        /// The two ways a taf uses websites, for the account, with or without a browser connection; none from a tafs cloud
        /// before them.
        let ways: [BrowserWays.Way]
        /// The account's saved sign-ins on its `cloud` connections, each with its health (`saved_sign_ins`).
        let savedSignIns: [BrowserWays.SavedSignIn]
        /// The cloud browser's sites, each once with its tafs (`cloud_sites`); none from a tafs cloud before them.
        let cloudSites: [BrowserWays.CloudSite]
        /// The words of the panel that opens a site's sign-in (`cloud_sign_in`); nil from a tafs cloud before it.
        let cloudSignIn: BrowserWays.CloudSignIn?

        enum CodingKeys: String, CodingKey {
            case apps, nextCursor = "next_cursor", partial, byKey = "by_key", removedTafs = "removed_tafs", removedTafsNote = "removed_tafs_note", ways, savedSignIns = "saved_sign_ins"
            case cloudSites = "cloud_sites", cloudSignIn = "cloud_sign_in"
        }
        private struct Lenient: Decodable {
            let app: App?
            init(from decoder: Decoder) throws { app = try? App(from: decoder) }
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            // The list must be there; a row this app can't read is left out, never the page.
            apps = try c.decode([Lenient].self, forKey: .apps).compactMap(\.app)
            nextCursor = (try? c.decodeIfPresent(String.self, forKey: .nextCursor)) ?? nil
            partial = ((try? c.decodeIfPresent(Bool.self, forKey: .partial)) ?? nil) ?? false
            byKey = ((try? c.decodeIfPresent(Bool.self, forKey: .byKey)) ?? nil) ?? false
            removedTafs = ((try? c.decodeIfPresent([RemovedTaf].self, forKey: .removedTafs)) ?? nil) ?? []
            let note = (((try? c.decodeIfPresent(String.self, forKey: .removedTafsNote)) ?? nil) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            removedTafsNote = note.isEmpty ? nil : note
            ways = BrowserWays.ways(c)
            savedSignIns = BrowserWays.savedSignIns(c)
            cloudSites = BrowserWays.cloudSites(c)
            cloudSignIn = (try? c.decodeIfPresent(BrowserWays.CloudSignIn.self, forKey: .cloudSignIn)) ?? nil
        }
    }

    /// The longest search sent.
    static let longestSearch = 100

    /// A logo's path as the iPad keeps it: `/v1/logos/` and 32 lowercase hex digits, else nil.
    static func logoPath(_ path: String) -> String? {
        let prefix = "/v1/logos/"
        guard path.hasPrefix(prefix) else { return nil }
        let key = path.utf8.dropFirst(prefix.utf8.count)
        guard key.count == 32, key.allSatisfy({ (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }) else { return nil }
        return path
    }

    /// One way to connect an app on the Connect screen, as the iPhone's `ConnectWays.Way`.
    struct Way: Equatable {
        let entry: String
        /// A key, by `how`; from a tafs cloud before `how`, the app's own route when the app takes a key.
        let key: Bool
        /// The app's own server (`kind` "own"), never a connection provider's.
        let own: Bool
        var holderWords: String?

        /// Its line, as the connection rows say it: how it connects, then who keeps it ("Sign-in · Composio holds it").
        func line(_ words: (String) -> String) -> String {
            [words(key ? "connect.v2.key" : "connect.custom.sign_in"), holderWords].compactMap { $0 }.joined(separator: " · ")
        }
        /// An other way's name: the app's key, its own server, or a sign-in to it through a connection provider.
        var titleKey: String { key ? "connect.v2.app_key" : own ? "connect.v2.app_server" : "connect.v2.sign_in_to" }
        /// An other way's button: Use a key for a key, else Connect.
        var buttonKey: String { key ? "connect.v2.use_key" : "connect.apps.connect" }
        /// The leading way's heading: Key on a key route, else Sign in.
        var leadHeadingKey: String { key ? "connect.v2.key" : "connect.how.sign_in" }
        /// The leading way's button: Use a key on a key route, else Sign in to {app}.
        var leadButtonKey: String { key ? "connect.v2.use_key" : "connect.v2.sign_in_to" }
    }

    /// The Connect screen's ways, as the iPhone's `ConnectWays.of`: tafs cloud's chosen route leads (it ranks a sign-in
    /// before a key), then the other ways in its order, nothing reordered. A route not set up for anyone yet is left
    /// out, and an app from a tafs cloud before `routes` has its own entry as its one way.
    static func connectWays(_ app: App) -> (lead: Way?, others: [Way]) {
        let takesKey = app.howKey == "connect.how.key"
        let ways: [Way]
        if app.routes.isEmpty {
            ways = app.needsSetup ? [] : [Way(entry: app.entry, key: takesKey, own: !app.entry.hasPrefix("connector:"))]
        } else {
            ways = app.routes.filter { $0.state != "needs_setup" }.map { r in
                // A route from a tafs cloud before `how` says nothing of it: the row's own how stands for its own route.
                Way(entry: r.entry, key: r.how.isEmpty ? (r.entry == app.entry && takesKey) : r.how == "key",
                    own: r.kind == "own", holderWords: r.holderWords)
            }
        }
        return (ways.first, Array(ways.dropFirst()))
    }

    /// Whom a Discover row's button connects for, as the iPad's `ConnectRow.ConnectFor`.
    enum ConnectFor: Equatable {
        /// The taf the list was opened from.
        case taf(String)
        /// The person picks the taf.
        case ask
        /// No taf needs it: Coach sets one up.
        case askCoach
        /// No taf can have it.
        case noTaf
    }

    /// The iPad's `ConnectRow.connectFor` (`ConnectAppsView.swift:345-367`): only a taf the person
    /// named, among those that need the app when tafs cloud says (`needed`). With `needed_by`,
    /// none, or a taf opened from that doesn't need it, is Ask Coach. Without it, every taf
    /// they manage. `connectable` is tafs cloud's ids.
    static func connectFor(openedFrom taf: String?, connectable: [String], needed: Bool = false) -> ConnectFor {
        guard needed else {
            if let taf { return .taf(taf) }
            return connectable.isEmpty ? .noTaf : .ask
        }
        if let taf { return connectable.contains(taf) ? .taf(taf) : .askCoach }
        return connectable.isEmpty ? .askCoach : .ask
    }

    /// The tafs an app can be connected for, as the iPad's `connectableTafs(_:needed:cloudID:)`
    /// (`AppModel.swift:2809-2812`): of the tafs on tafs cloud this person manages, the ones tafs
    /// cloud says need it, in its order; without `needed_by`, every one.
    static func connectable(_ tafs: [Home.Taf], needed: [Named]?) -> [Home.Taf] {
        guard let needed else { return tafs }
        return needed.compactMap { n in tafs.first { $0.tafID == n.taf } }
    }

    /// Whom a row's Connect is for, as the iPad's `route(_:)` (`ConnectAppsView.swift:281-285`), from
    /// Connect apps itself (not opened from a taf). `.noTaf` turns the button off, and "Make one
    /// first" says why.
    static func route(_ app: App, connectable: [Home.Taf]) -> ConnectFor {
        connectFor(openedFrom: nil, connectable: Self.connectable(connectable, needed: app.neededBy).compactMap(\.tafID),
                   needed: app.neededBy != nil)
    }

    /// "Make one first" shows over Discover only, where connecting needs a taf, as the iPad's
    /// `ConnectRow.saysMakeATaf` (`ConnectAppsView.swift:410-412`): there are apps to connect, the
    /// list wasn't opened from a taf, and no taf can have them. Never over Yours.
    static func saysMakeATaf(discover: [App], forTaf: Bool, connectable: [Home.Taf]) -> Bool {
        !discover.isEmpty && !forTaf && connectable.isEmpty
    }

    /// The words of a row's button, as the iPad's `trailing` (`ConnectAppsView.swift:195-220`):
    /// "Ask Coach" where no taf needs the app, else Sign in again or Connect. Here every one of
    /// them opens Coach, where an app is connected on this Mac.
    static func buttonKey(_ app: App, connectable: [Home.Taf]) -> String {
        if route(app, connectable: connectable) == .askCoach { return "coach.ask" }
        return app.needsReconnect ? "connect.sign_in_again" : "connect.apps.connect"
    }
}

extension CloudClient {
    /// One page of the catalog, searched by `q`; `cursor` continues the same search. `proof` is
    /// this Mac's signed read of its connections (`Planque-Device-Signature`), as the iPad's
    /// `connectApps(_:proof:)`: with it, tafs cloud says which removed taf's connections there are.
    func apps(_ q: String = "", cursor: String? = nil, proof: String? = nil) async throws -> Apps.Page {
        var query = ["q=\(Self.query(String(q.prefix(Apps.longestSearch))))"]
        if let cursor { query.append("cursor=\(Self.query(cursor))") }
        return try await get("/v1/connect/apps?" + query.joined(separator: "&"), headers: proof.map { ["Planque-Device-Signature": $0] } ?? [:])
    }
}
