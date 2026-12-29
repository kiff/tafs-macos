import Foundation

/// kiff/tafs's contract fixtures at the pin, as `scripts/shared.sh fetch` leaves them.
private let folder = URL(fileURLWithPath: ".shared/contracts")

/// The fixtures this app reads today, and the ones whose screens haven't arrived, each with
/// the pull request that will read it. A fixture in neither list fails the test below.
private let read = ["brief.json", "home-ran-out.json", "home-coach-waiting-older.json", "calendar.json", "conversation-waiting-unread.json", "suggestions.json", "taf-versions.json", "taf-work.json", "voice-consent.json", "record.json", "taf-dial.json", "taf-handling.json", "taf-handling-closed.json", "voice-call.json", "voice-call-socket.json", "data-export.json", "doors-covered.json", "door-case-knock-gone.json", "door-case-messages-cut.json", "door-case-unrecorded.json", "door-case-sent.json", "door-case-concerns.json", "door-case.json", "door-cases.json", "door-case-reason.json", "ai-consent.json", "home.json", "home-paused.json", "recipes-home.json", "taf-runs.json", "taf-run-report.json", "taf-run-report-running.json", "taf-run-report-terminated.json", "taf-activity.json", "taf-setup.json", "taf-setup-connected.json", "taf-setup-reconnect.json", "coach-wider.json",
                         // A version its person declined: its word and no yes, read by the taf part's VersionDeclinedTests.
                         "taf-versions-declined.json",
                         // KIFF's "Allow this from now on" draft: its keys and its change, read by the approvals part's HoldAllowTests.
                         "kiff-agent-draft-from-hold.json",
                         // A held call's arguments under Details, read by the approvals part's HeldCallTests.
                         "held-arguments.json",
                         // A taf's items, read by the taf part's TafItemsTests: the contract's lists and every fixture.
                         "taf-item.json", "items-fixtures.json",
                         // Connect apps' first page, read by the connections part's AppsTests (every sign-in under Yours).
                         "connect-apps.json",
                         // A held purchase (Thune): its approval and the answer's signed line, read by the approvals part's
                         // PurchaseTests; its receipt comes with the Record's receipt screen.
                         "purchase.json",
                         // Account › Brand's read (the signed kit, its limits and words), read by the account part's
                         // BrandKitTests, its hash rebuilt from signed_form in BrandKitMacTests.
                         "brand-kit.json",
                         // Account › Brand's check before signing (rebuilt byte for byte) and its refusals, read by the
                         // account part's BrandCheckMacTests.
                         "brand-kit-check.json", "brand-kit-refused.json", "brand-kit-v2.json", "brand-kit-v2-check.json",
                         // KIFF's Solo plans (store.plans), read by the usage part's PlansTests.
                         "kiff-usage-plans.json",
                         // KIFF's offering on kiff.dev, read by the usage part's OfferingTests against kiff/tafs's buy vector.
                         "kiff-offering-web.json", "kiff-offering-web-billed-elsewhere.json", "kiff-offering-web-no-plan.json",
                         // KIFF's can_buy.tiers as tafs cloud's balance.buy.tiers, read by the usage part's PlansTests.
                         "tafs-balance-buy-tiers.json"]
private let notYet = [
    "conversation-ended.json": "an approval and two sign-in cards whose request ended: the Mac draws a card whose request ended in its next version, and reads this answer then",
    "home-changed.json": "Home's mark of an open computer (changed, GET /v1/home/changed): the Mac reads Home again on that mark in a version after this one",
    "home-reconnects.json": "two tafs signed out of one app, a row for each on Home and the brief's decision for it: the Mac's Sign in again rows, with Connect apps as drawn, in its next version",
    "home-unread.json": "Home where a read failed: the Mac's Overview and brief say which part couldn't be read, never that nothing waits, with Home's one call in its next version",
    "kiff-agent-draft-change.json": "a change that waits for its yes, as KIFF lists its draft with what goes and what stays: the Mac's change card says only what changes in its next version, and reads this draft then",
    "version-declined-yes.json": "a yes to a declined version, refused 409 version_declined with its words: the Mac's, with Decline on a version, in its next version",
    "version-declined.json": "a new version's card declined (Decline on a version, kiff/tafs#4199): the Mac draws Decline on a version's card and its sheet in its next version, and reads this answer then",
    "knob-declined.json": "a change's card declined (Decline on a changes card, kiff/tafs#4199): the Mac draws Decline on a change's card in its next version (b-tc-a-changes-card-can-be-declined), and reads this answer then",
    "cloud-routes.json": "every address tafs cloud answers and the file of each look's answer, for tafs cloud's own route test: the Mac's own routes test scans its sources, and reads no index of tafs cloud's",
    "halts.json": "KIFF's word of a halt and its resume step (GET /v1/halt, /v1/resume-steps/{tenant}): the Mac reads a halt from tafs cloud's Home, never KIFF's halt routes",
    "approval-on-the-phone.json": "a whole job's card approved from a computer with a passkey, answered `phone_only`: the Mac asks the phone for that card before any approve of its own (the shared table's J1), so the route's answer never reaches it; read when the Mac approves such a card itself",
    "start-card.json": "Coach's Start card, a confirm whose first option's value goes back as it is: the Mac draws a confirm as a choice already, and reads this card here with its own Start, which on a Mac that can't sign is handed to the phone",
    "web-cloud-routes.json": "the routes and headers tafs cloud's CORS allows the web app (tafs on the web); the Mac calls tafs cloud natively, never from a browser origin, so it reads none of it",
    "app-words.json": "tafs cloud's served words (GET /v1/app/words): the Mac's served-words reader, after the iPhone's (it compiles the shared rule, ServedWords)",
    "voice-call-turns.json": "a call's turns in the chat (from: owner or voice, spoken): the Mac draws the voice's turns once the redrawn call mockup is in; until then a voice turn is left out (Thread.Message.senders)",
    "hosted-choices.json": "the hosted browser's choices the account keeps: the Mac's, after the phones' and the extension's",
    "door-case-holding.json": "a case whose taf's run waits on a call KIFF holds for the owner (holding, holding_line, no action): the Mac's cases list draws it once the case card in an item's shape is in, after the iPhone's and Android's",
    "home-refusals.json": "the refusals Home lists for the person, for Needs you: the Mac's, after the iPhone's and Android's",
    "items-products.json": "the products item kind (the purchase companion's picks), for the product cards: the Mac's, after Android's",
    "setup-start-items.json": "Coach's first start with the item tools in its batch (X-Tafs-Item-Tools): the Mac doesn't give Coach's tools (that approval is the phone's), so it sends no such header; read when the Mac gives Coach's tools",
    "coach-replay-refused.json": "Coach's replayed chats' refusals, for tafs cloud's and kiff/agents' own tests: no app draws them",
    "card-answers.json": "the answers kiff/agents takes to a card whose answer is a word, for tafs cloud's and kiff/agents' own check: the Mac sends a card's answer through tafs cloud, never to kiff/agents, so it reads none of it",
    "payment-ways.json": "the ways a paying job may take and the held needs_way answer, for KIFF's and tafs cloud's own rule (buy-route's wayFor): no app reads it yet; the Mac's purchase ask follows the phones' once they draw it",
    "welcome.json": "tafs cloud's first-run welcome (show once per person), for the welcome sheet: the Mac's welcome-once change, after the iPhone's",
    "tax-ids.json": "a company's tax id by its country, with the Brand kit's VAT field (BrandCheck): its shape checked from this data, in the region batch",
    "kiff-offering-apple.json": "KIFF's offering for app 1.2's plan screens: the iPhone and iPad's (App Store channel); the Mac's Buy goes through kiff.dev's /upgrade",
    "kiff-offering-apple-billed-elsewhere.json": "KIFF's offering for app 1.2's plan screens: the iPhone and iPad's (App Store channel)",
    "kiff-offering-google.json": "KIFF's offering for app 1.2's plan screens: Android's (Google Play channel)",
    "kiff-offering-none.json": "KIFF's offering for app 1.2's plan screens, with nothing on sale: the phones'",
    "tafs-ready.json": "Get tafs ready, the checklist on Home in app 1.2, with the Mac's Overview",
    "tafs-ready-some.json": "Get tafs ready partway, with the Mac's Overview in app 1.2",
    "connect-apps-saved-sign-ins.json": "the sites a tafs browser connection keeps a sign-in for, with the Mac's Connect apps",
    "home-sign-ins.json": "a run a stopped sign-in holds and a sign-in that needs the owner soon, with the Mac's Overview",
    "held-sign-in-skip.json": "Skip this run for a stopped sign-in, with the Mac's Overview",
    "needs-you-sign-in-later.json": "Later on a sign-in that needs the owner, with the Mac's Needs you",
    "taf-setup-sign-in-health.json": "each site's saved sign-in health in a taf's Setup, with the Mac's taf Setup screen",
    "taf-setup-unused.json": "a connection no version uses, offered to disconnect, with the Mac's taf Setup screen",
    "disconnect-check.json": "the check before disconnecting an unused connection, with the Mac's taf Setup screen",
    "disconnect-check-in-use.json": "the check before disconnecting, refused as in use, with the Mac's taf Setup screen",
    "sign-in-view.json": "the sign-in view's states, with the Mac's sign-in screens",
    "sign-in-view-signing-in.json": "the sign-in view while signing in, with the Mac's sign-in screens",
    "sign-in-view-refused.json": "the sign-in view refused, with the Mac's sign-in screens",
    "taf-try-cardless.json": "a version tried with no Card of its own (door-only Try), with the Mac's door-only Try, which reads it once kiff/tafs's cardless trial words are in",
    "commerce-v1.json": "the commerce contract (shopping with a taf), with the Mac's commerce screens; its fixtures are in commerce-v1-fixtures",
    "coach-result-fields.json": "the taf fields tafs cloud reads from a Coach result: tafs cloud's contract with its runtime, which no Mac screen reads",
    "buying-places.json": "what Settings › Buying offers to choose from (where documents go), with the Mac's Settings once it has Buying",
    "pay-ended.json": "the steps a hosted-browser pay that bought nothing may end at: planque's contract with tafs cloud, which no Mac screen reads",
    "tafs.json": "its schedule and time-zone words, with the screens that show them; the tafs list is home.json",
    "tafs-paused.json": "its schedule and time-zone words, with the screens that show them; the tafs list is home.json",
    "setup-start.json": "Coach's first start, with the Coach screens",
    "doors-api.json": "a taf's doors (its API door), with the taf screens' Doors",
    "doors-api-draft.json": "a draft taf's door, with the taf screens' Doors",
    "files-list.json": "the files a taf delivered, with the Files screen",
    "files-file.json": "one delivered file, with the Files screen",
    "files-download.json": "a delivered file's download, with the Files screen",
    "taf-setup-reconnect-fresh.json": "Connect again with fresh: true (a new sign-in), with the taf's Setup screen's Connect again",
    "setup-start-draft-alone.json": "Coach's first start, with the Coach screens",
    "setup-time-zone.json": "a new account's zone, with the Coach screens",
    "setup-coach.json": "Coach's own read, with the Coach screens",
    "coach-chats.json": "Coach's conversations, with the pull request that reads them",
    "coach-conversation.json": "Coach's conversations, with the pull request that reads them",
    "conversation-failed.json": "a run that ended refused says so in the chat (failed), with the Coach screens",
    "connect-apps-search.json": "Connect apps' pages and search, read against these with that screen",
    "connect-apps-next.json": "Connect apps' pages and search, read against these with that screen",
    "connect-apps-removed.json": "Connect apps' pages and search, read against these with that screen",
    "chrome-welcome.json": "planque's welcome to a Chrome, for the Chrome extension: no desktop app reads it",
    "chrome-connections.json": "planque's list of a Chrome's connections, for the Chrome extension: no desktop app reads it",
    "sealed-claim-v1.json": "KIFF's claim sealed to tafs cloud, opened only there: the Mac sends it to /v1/setup as it came, never opens it",
    "hpke-rfc9180-base-x25519-sha256-aes256gcm.json": "RFC 9180's vector for the sealed claim's suite, for tafs cloud's opener: no app opens a seal",
]

/// A fixture's cases (`{about, cases: [{name, status, body}]}`), each body as the bytes the app would read.
private func cases(_ file: String) throws -> [(name: String, status: Int, body: Data)] {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(file))) as? [String: Any]
    guard let all = root?["cases"] as? [[String: Any]] else { throw Failure(description: "\(file) has no cases") }
    return try all.map { c in
        guard let name = c["name"] as? String, let status = c["status"] as? Int, let body = c["body"] else {
            throw Failure(description: "\(file): a case without a name, a status or a body")
        }
        return (name, status, try JSONSerialization.data(withJSONObject: body))
    }
}

/// One field of a fixture's answer, as the bytes the app would read where it reads that field alone.
private func answerPart(_ file: String, _ key: String) throws -> Data {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(file))) as? [String: Any]
    guard let part = (root?["answer"] as? [String: Any])?[key] else { throw Failure(description: "\(file) has no answer.\(key)") }
    return try JSONSerialization.data(withJSONObject: part)
}

/// A fixture's one answer (`{about, answer}`), as the bytes the app would read.
private func answer(_ file: String) throws -> Data {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(file))) as? [String: Any]
    guard let answer = root?["answer"] else { throw Failure(description: "\(file) has no answer") }
    return try JSONSerialization.data(withJSONObject: answer)
}

/// Home's `coach_waiting_older` part alone, read by the app's own reader for it (`CoachWaitingOlder.read`).
private struct CoachWaitingOlderPart: Decodable {
    let older: CoachWaitingOlder?
    enum CodingKeys: String, CodingKey { case older = "coach_waiting_older" }
    init(from decoder: Decoder) throws { older = CoachWaitingOlder.read(try decoder.container(keyedBy: CodingKeys.self), .older) }
}

let contractsTests: [Test] = [
    Test("Home's Coach chats waiting more than a day read as tafs cloud serves them: their number, its line and the button to Coach's list") {
        let older = try AccountClient.decoder.decode(CoachWaitingOlderPart.self, from: try answer("home-coach-waiting-older.json")).older
        try expectEqual(older, CoachWaitingOlder(count: 1, line: "1 setup with Coach isn't finished.", open: "Open Coach"))
    },
    Test("Home's questions that ran out read as tafs cloud serves them: each with its taf, what it showed, when it was asked and ran out, and what wasn't done") {
        // The fixture is Home's `ran_out` part alone, read by the app's own reader for it.
        let page = try AccountClient.decoder.decode(RanOutPart.self, from: try answer("home-ran-out.json"))
        try expectEqual(page.ranOut.map(\.id), ["exc_2", "exc_1"])
        try expectEqual(page.ranOut.first?.taf.name, "Rae")
        try expectEqual(page.ranOut.first?.title, "Refund a payment")
        try expectEqual(page.ranOut.first?.amount, "€120.00")
        try expectEqual(page.ranOut.first?.about, "Order 1042, the wrong size")
        try expectEqual(page.ranOut.map(\.nothingKey), ["needs_you.ran_out.nothing_paid", "needs_you.ran_out.nothing_done"])
        try expect(page.ranOut.last?.amount == nil && !page.ranOutUnread, "a question with no sum, and a list that was read")
    },
    Test("the cloud browser's sites read as tafs cloud serves them: each site once, its tafs, and those that need their person in its words") {
        let page = try JSONDecoder().decode(Apps.Page.self, from: try answer("connect-apps-saved-sign-ins.json"))
        try expectEqual(page.cloudSites.map(\.site), ["portal.example", "shop.example", "news.example"])
        try expectEqual(page.cloudSites.first?.tafs.map(\.name), ["Rae"])
        try expectEqual(page.cloudSites.first?.tafs.first?.grant, "grt_cloud")
        try expectEqual(page.cloudSites.first?.tafsWords, "Rae")
        try expectEqual(page.cloudSites.map(\.needsWords), ["Rae needs you to sign in", "Rae needs you to sign in", nil])
        try expectEqual(page.cloudSites[1].tafs.first?.health?.state, "stopped")
        try expectEqual(page.cloudSites[1].tafs.first?.health?.words.line, "Stopped working at 06:55")
        try expectEqual(page.cloudSignIn?.title, "Sign in to a site")
        try expect(page.cloudSignIn?.words.hasPrefix("You sign in yourself") == true, "the panel's words as served")
    },
    Test("the running list's page reads as tafs cloud serves it: a case waiting on the person in Needs you, and once closed in Today") {
        guard let open = HandlingPage.read(try answer("taf-handling.json")) else { throw Failure(description: "taf-handling.json doesn't read") }
        try expectEqual(open.sections.map(\.group), [.needYou])
        try expectEqual(open.sections[0].title, "Needs you")
        try expectEqual(open.sections[0].rows.map(\.line), ["Needs you"])
        try expectEqual(open.sections[0].rows[0].item, "c-0000000000000000000000")
        guard let closed = HandlingPage.read(try answer("taf-handling-closed.json")) else { throw Failure(description: "taf-handling-closed.json doesn't read") }
        try expectEqual(closed.sections.map(\.group), [.today])
        try expectEqual(closed.sections[0].title, "Heute")
        try expectEqual(closed.sections[0].rows.map(\.line), ["Geschlossen"])
        try expectEqual(closed.next, nil)
    },
    Test("a taf's dial reads as tafs cloud answers it: what it does, each wake with its follow-up, and How often's choices") {
        let knob = try JSONDecoder().decode(Knob.self, from: try answer("taf-dial.json"))
        try expectEqual(knob.does.label, "Refund")
        try expectEqual(knob.wakes.map(\.id), ["trg_schedule", "trg_fu-1", "run_now"])
        try expectEqual(knob.wakes[0].size?.label, "How often")
        try expectEqual(knob.wakes[0].size?.index, 1)
        try expectEqual(knob.wakes[0].size?.choices.map(\.label).prefix(2).map { $0 }, ["Every 15 minutes", "Every 30 minutes"])
        try expectEqual(knob.wakes[1].followUp, "fu-1")
        try expectEqual(knob.wakes[1].words, "Checks again Thu, 1 Jan 2099 09:00: Check it again")
        try expectEqual(knob.wakes[1].ok, "remove_follow_up")
    },
    Test("the Record searched for a word reads as tafs cloud answers it: a payment that can be reported, and one that can't") {
        let page = try AccountClient.decoder.decode(Record.Page.self, from: try answer("record.json"))
        try expectEqual(page.hint, "Search by order, invoice, amount or action")
        try expectEqual(page.entries.first?.title, "Pay at the checkout")
        try expectEqual(page.entries.count, 2)
        try expectEqual(page.entries.map { $0.offersReport() }, [true, false])
        try expectEqual(page.endWords, "Nothing older in this view")
        try expectEqual(page.groups.map(\.title), ["Today"])
    },
    Test("the brief, the calendar, a waiting conversation, the suggestions, the versions, a taf's work and the voice consent read as tafs cloud answers them") {
        try expectEqual(try JSONDecoder().decode(Brief.self, from: try answer("brief.json")).decisions.count, 2)
        let calendar = try AccountClient.decoder.decode(Agenda.Page.self, from: try answer("calendar.json"))
        try expectEqual(calendar.timeZone, "Europe/Paris")
        try expectEqual(calendar.events.count, 1)
        try expectEqual(calendar.words, "1 to come")
        let waiting = try JSONDecoder().decode(Thread.Page.self, from: try answer("conversation-waiting-unread.json"))
        try expectEqual(waiting.steering?.untaken.map(\.text), ["And tell them it's on its way"])
        let suggestions = try JSONDecoder().decode(Suggestions.self, from: try answerPart("suggestions.json", "suggestions"))
        try expectEqual(suggestions.show, true)
        try expectEqual(suggestions.words, "Suggestions show in a new conversation with Coach until the account's first taf is live.")
        try expectEqual(try AccountClient.decoder.decode(TafVersions.State.self, from: try answer("taf-versions.json")).versions.count, 2)
        try expectEqual(try AccountClient.decoder.decode(TafWork.self, from: try answer("taf-work.json")).requests.count, 1)
        let voice = try JSONDecoder().decode(VoiceConsentRead.self, from: try answer("voice-consent.json"))
        try expectEqual(voice.on, true)
        try expectEqual(voice.consent, nil)
        try expectEqual(voice.versionInForce, "2026-12-11")
    },
    Test("every fixture at the pin is read here, or named as not yet read") {
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }
        try expect(!files.isEmpty, "fixtures in .shared/contracts")
        for file in files {
            try expect(read.contains(file) || notYet[file] != nil, "\(file) is new: read it, or say which screen will")
        }
        for file in read + Array(notYet.keys) {
            try expect(files.contains(file), "\(file) is no longer in kiff/tafs: take it off the list")
        }
    },
    Test("Coach's chat read with the device's proof: the approval tafs cloud marks wider carries its words to the card") {
        let page = try JSONDecoder().decode(Thread.Page.self, from: try answer("coach-wider.json"))
        let cards = page.items.compactMap { item -> Thread.Card? in if case .card(let card, _) = item { return card } else { return nil } }
        let marked = cards.filter { $0.widerWords != nil }
        try expect(!marked.isEmpty, "a card marked wider")
        for card in marked {
            try expectEqual(card.type, "approval")
            try expect(card.widerWords?.contains("can only use the tools allowed on its Card") == true, "tafs cloud's words, as sent: \(card.widerWords ?? "")")
        }
    },
    Test("the AI consent reads as tafs cloud answers it") {
        let all = try cases("ai-consent.json")
        try expect(all.count >= 5, "at least 5 cases, got \(all.count)")
        for (name, status, body) in all {
            switch status {
            case 200:
                guard let consent = TafsCloud.consent(in: body) else { throw Failure(description: "\(name): no consent read") }
                try expect(consent.drawable, "\(name): the screen has its words")
                // A yes to an earlier version still stands (v5's `upgrade`): only what's new is shown over it, and a Not now on
                // what's new (`upgrade-seen`) keeps that yes as it was.
                try expectEqual(consent.given, ["given", "an earlier yes, with what's new", "an earlier yes, Not now on what's new"].contains(name))
            case 403:
                let refusal = TafsCloud.Refusal(status: status, body: body)
                try expectEqual(refusal.code, TafsCloud.aiConsentRequired)
                try expect(refusal.error?.isEmpty == false, "\(name): tafs cloud's line for the person")
                try expectEqual(refusal.consent?.drawable, true)
            case 409:
                let refusal = TafsCloud.Refusal(status: status, body: body)
                try expectEqual(refusal.consent?.drawable, true)
                try expectEqual(refusal.consent?.given, false)
            default:
                throw Failure(description: "\(name): an answer the app doesn't read (\(status))")
            }
        }
    },
    Test("Home's line for an account with no taf reads as tafs cloud sends it") {
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("recipes-home.json"))) as? [String: Any]
        guard let answer = root?["answer"] else { throw Failure(description: "recipes-home.json has no answer") }
        let words = try JSONDecoder().decode(HomeWords.self, from: JSONSerialization.data(withJSONObject: answer))
        try expectEqual(words.shown, true)
        try expect(words.line?.isEmpty == false, "Home's line")
        // Not shown, or no words: no line, and never a failure.
        try expectEqual(try JSONDecoder().decode(HomeWords.self, from: Data(#"{"home":{"shown":false,"words":"Pick a job."}}"#.utf8)).line, nil)
        try expectEqual(try JSONDecoder().decode(HomeWords.self, from: Data(#"{"home":7}"#.utf8)).line, nil)
        try expectEqual(try JSONDecoder().decode(HomeWords.self, from: Data("{}".utf8)).line, nil)
    },
    Test("Home's tafs read as tafs cloud answers them, live and paused, with what the sidebar and Overview draw") {
        let live = try AccountClient.decoder.decode(Home.Page.self, from: answer("home.json"))
        try expectEqual(live.headline, "0 tafs working.")
        try expectEqual(live.needsYouCount, 0)
        try expectEqual(live.needsYouWords, "Nothing needs you.")
        try expectEqual(live.tafs.count, 1)
        let rae = live.tafs[0]
        try expectEqual(rae.id, "rae")
        try expectEqual(rae.tafID, "taf-aaaa0000000000000000")
        try expectEqual(rae.name, "Rae")
        try expectEqual(rae.state, "working")
        try expectEqual(rae.attention, true)
        // Flagged by tafs cloud (`work.attention`): "Now" is its work line, never its next run (kiff/tafs `docs/api.md`).
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(rae.now(words, time: { _ in "–" }), "Its last 2 checks found work too big for one run, so nothing ran")
        // What went wrong last is its work line, flagged by tafs cloud: the sidebar shows it.
        try expectEqual(rae.healthNow, "Its last 2 checks found work too big for one run, so nothing ran")
        try expectEqual(rae.nextRunWords, "Next run Fri 16 Oct 12:30")
        try expect(rae.trouble?.hasPrefix("Its last 2 checks") == true, "its failing health's first line")
        // Its fix is tafs cloud's: Coach, with its words to put in Coach's box.
        try expectEqual(rae.health?.failing, true)
        try expectEqual(rae.health?.fixes(for: 0).map(\.kind), ["coach"])
        try expect(rae.health?.fixes(for: 0).first?.say?.isEmpty == false, "Coach's words")
        try expectEqual(rae.cards.map(\.title), ["Create refund"])
        try expectEqual(rae.cards.first?.rules.count, 1)
        // tafs cloud sends calls.used as null: no figure from calls, the money left is the figure.
        try expect(rae.cards.first?.calls != nil && rae.cards.first?.calls?.used == nil, "calls.used is null")
        guard case .money? = rae.cards.first?.figure(Words(language: "en", lines: [:])) else { throw Failure(description: "the figure is the money left") }
        // A working taf that needs the person shows no state chip: its Activity says why.
        try expect(TafState.chip(state: rae.state, attention: rae.attention) == nil, "no chip")
        let paused = try AccountClient.decoder.decode(Home.Page.self, from: answer("home-paused.json")).tafs[0]
        try expectEqual(paused.state, "paused")
        try expectEqual(paused.attention, false)
        try expectEqual(paused.now(words, time: { _ in "–" }), "Paused")
        try expectEqual(paused.healthNow, nil)
        try expectEqual(TafState.chip(state: paused.state, attention: paused.attention)?.key, "taf.state.paused")
    },
    Test("a taf's runs and a run's report read as tafs cloud answers, and give the Overview's Last result") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let runs = try AccountClient.decoder.decode(Runs.Page.self, from: answer("taf-runs.json")).runs
        try expectEqual(runs.map(\.session), ["sess3", "sess1"])
        try expectEqual(runs[0].error, nil)
        try expect(runs[1].error?.isEmpty == false, "why the second stopped")
        let ended = try AccountClient.decoder.decode(Runs.Report.self, from: answer("taf-run-report.json"))
        let running = try AccountClient.decoder.decode(Runs.Report.self, from: answer("taf-run-report-running.json"))
        let stopped = try AccountClient.decoder.decode(Runs.Report.self, from: answer("taf-run-report-terminated.json"))
        try expectEqual([ended.status, running.status, stopped.status], ["idle", "running", "terminated"])
        let time: (Date) -> String = { _ in "12:00" }
        // An ended run: its answer's first line.
        try expectEqual(Runs.line(latest: runs[0], newest: runs[0], report: ended, words: words, time: time), ended.text.components(separatedBy: "\n")[0])
        // A run still working has no answer yet: when it last ran.
        try expectEqual(Runs.line(latest: runs[0], newest: runs[0], report: running, words: words, time: time), "Last ran at 12:00")
        // A run that stopped on an error: why, from the runs list, since a report never says.
        try expectEqual(Runs.line(latest: runs[1], newest: runs[1], report: stopped, words: words, time: time), runs[1].error)
        try expectEqual(Runs.line(latest: nil, newest: nil, report: nil, words: words, time: time), "Nothing yet")
    },
    Test("a taf's Activity reads as tafs cloud answers it") {
        let activity = try AccountClient.decoder.decode(TafActivity.self, from: answer("taf-activity.json"))
        try expectEqual(activity.groups.map(\.title), ["Today"])
        try expectEqual(activity.groups[0].entries.map(\.kind), ["done"])
        try expectEqual(activity.groups[0].entries[0].title, "Read a case")
        try expectEqual(activity.groups[0].entries[0].detail, "Done, within its Card")
        try expectEqual(activity.groups[0].entries[0].time, "12:00")
        try expectEqual(activity.filters.map(\.id), ["all", "done", "held", "refused"])
        try expectEqual(activity.filter, "all")
        try expect(activity.revision?.isEmpty == false, "a revision to send back")
        try expectEqual(activity.endWords, "Nothing older in this view")
        try expectEqual(activity.exceptions, [])
    },
    Test("a taf's Setup reads as tafs cloud answers it") {
        let setup = try AccountClient.decoder.decode(TafSetup.self, from: answer("taf-setup.json"))
        try expectEqual(setup.workflow, TafSetup.Part(title: "Workflow", summary: "Ask Coach to set its workflow"))
        try expectEqual(setup.memory, TafSetup.Part(title: "0 notes", summary: nil))
        try expectEqual(setup.versions, TafSetup.Part(title: "Changes to how it runs", summary: "Runs its original definition"))
        try expectEqual(setup.connections, [])
        try expectEqual(setup.connectAgain, nil)
        try expect(setup.connectionsError?.isEmpty == false, "tafs cloud's line for unread connections")
        try expectEqual(setup.exceptions.map(\.title), ["Rae needs a USD limit"])
        try expect(setup.exceptions[0].words?.isEmpty == false, "its words")
        try expect(setup.exceptions[0].history?.isEmpty == false, "its history")
    },
    Test("a taf's Setup lists its connections, and says when one must connect again, as tafs cloud answers") {
        let connected = try AccountClient.decoder.decode(TafSetup.self, from: answer("taf-setup-connected.json"))
        try expectEqual(connected.connections.count, 1)
        let app = connected.connections[0]
        try expect(!app.name.isEmpty, "its name")
        try expectEqual(app.reconnect, false)
        try expect(app.statusWords?.isEmpty == false, "its status in words")
        try expect(app.actionWords?.isEmpty == false, "its actions in words")
        try expect(!app.actions.isEmpty && !app.actions[0].title.isEmpty, "each action's title")
        try expect(app.statsWords?.isEmpty == false, "its week in words")
        try expectEqual(app.actionCount, 1)
        try expectEqual(app.running, false)
        // Its week opens the taf's Activity with tafs cloud's own query, kept as a query.
        try expect(app.activityQuery.flatMap(CloudClient.activityQuery) != nil, "its Activity query")
        try expectEqual(TafSetup.nodes(connected.connections).map(\.app.id), [app.id])
        try expectEqual(connected.connectAgain, nil)
        let expired = try AccountClient.decoder.decode(TafSetup.self, from: answer("taf-setup-reconnect.json"))
        try expectEqual(expired.connections.map(\.reconnect), [true])
        try expect(expired.connectAgain?.title.isEmpty == false, "Connect again's title")
        try expect(expired.connectAgain?.words?.isEmpty == false, "Connect again's words")
        try expect(expired.connectAgain?.grant.isEmpty == false, "the connection to sign in again")
        try expect(expired.connectAgain?.usable == true, "drawn, as the iPad's usable")
    },
    Test("the consent's words come in the person's language, as sent") {
        let french = try cases("ai-consent.json").first { $0.name.contains("French") }
        guard let body = french?.body, let consent = TafsCloud.consent(in: body) else { throw Failure(description: "no French case") }
        try expect(consent.words.title != "Your data and the AI", "the French title")
    },
    Test("a consent without its words is no screen, and a refusal that doesn't read says nothing") {
        let bare = Data(#"{"consent":{"given":false,"version":"1","words":{"title":" ","lines":[],"allow":"Allow","not_now":"Not now","withdraw":"w","given":"g"}}}"#.utf8)
        try expectEqual(TafsCloud.consent(in: bare)?.drawable, false)
        try expectEqual(TafsCloud.consent(in: Data(#"{"consent":{"given":true}}"#.utf8)), nil)
        let refusal = TafsCloud.Refusal(status: 502, body: Data("<html>".utf8))
        try expectEqual(refusal, TafsCloud.Refusal(status: 502, body: Data()))
        try expectEqual(refusal.code, nil)
    },
]

/// Home's `ran_out` part, read as Home.Page reads it (`RanOut.list`), for a fixture that carries that part alone.
private struct RanOutPart: Decodable {
    let ranOut: [RanOut]
    let ranOutUnread: Bool
    enum CodingKeys: String, CodingKey { case ranOut = "ran_out", ranOutUnread = "ran_out_unread" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ranOut = RanOut.list(c, .ranOut)
        ranOutUnread = ((try? c.decodeIfPresent(Bool.self, forKey: .ranOutUnread)) ?? nil) == true
    }
}
