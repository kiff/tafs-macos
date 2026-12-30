import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

let homePage = #"""
{"tafs":[
  {"id":"taf_1","name":"Refunds","kiff_agent":"agent_refunds","color":1,"state":"working","waiting":2,
   "job_summary":"Refunds orders within its limit.","work":{"status":"working","line":"Working on 3 refunds","needs_you":2},
   "next_run_words":"Next run Mon 08:00","health":{"level":"healthy","lines":[]},"card":{"ids":["c1"]}},
  {"id":"taf_2","name":"Invoices","kiff_agent":"agent_invoices","color":4,"state":"idle","waiting":0,
   "work":{"status":"idle","line":"  ","attention":true},"next_run_words":"Next run Mon 08:00",
   "health":{"level":"degraded","lines":["Its bank connection needs signing in again.","Second line"]}},
  {"name":"Bare","kiff_agent":"agent_bare","state":"stopped"}
],"headline":{"words":"1 taf working."},"needs_you":{"count":2,"words":"2 need you."},"limits":{"text":4000}}
"""#

private func cloud(_ answers: [(Int, String)]) -> (CloudClient, CannedTransport) {
    let transport = CannedTransport(answers)
    return (CloudClient(transport: transport, session: session, language: "fr"), transport)
}

let overviewHomeTests: [Test] = [
    Test("Home's look: the mascot's motion read leniently, none when Home sends no look, still under Reduce Motion, sizes by the drawn face") {
        func page(_ look: String) throws -> Home.Page {
            try JSONDecoder().decode(Home.Page.self, from: Data(#"{"tafs":[]\#(look)}"#.utf8))
        }
        try expectEqual(try page("").mascotMotion, nil as MascotMotion?)
        try expectEqual(try page(#","look":{"mascot_motion":" RICH "}"#).mascotMotion, .rich as MascotMotion?)
        // Still is the person's own Reduce Motion, never tafs cloud's: a served one is simple.
        try expectEqual(try page(#","look":{"mascot_motion":"still"}"#).mascotMotion, .simple as MascotMotion?)
        try expectEqual(try page(#","look":{"mascot_motion":"fancy"}"#).mascotMotion, .simple as MascotMotion?)
        try expectEqual(try page(#","look":"rich""#).mascotMotion, .simple as MascotMotion?)
        for served in [MascotMotion.simple, .rich, .still] { try expectEqual(served.shown(reduceMotion: true), .still) }
        try expectEqual(MascotMotion.rich.shown(reduceMotion: false), .simple)
    },
    Test("the mascot's body moves as the shared vector says, sample for sample, as the iPhone's MascotBody") {
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/mascot-motion.json"))) as? [String: Any]
        guard let states = (root?["body"] as? [String: Any])?["states"] as? [String: [String: Any]] else {
            throw Failure(description: "the vector's body states")
        }
        let names: [String: MascotState] = ["idle": .idle, "calling": .calling, "working": .working, "needs_you": .needsYou, "success": .success]
        try expectEqual(Set(states.keys), Set(names.keys))
        for (name, state) in names {
            guard let spec = states[name], let pivot = spec["pivot"] as? [Double], let samples = spec["samples"] as? [[Double]],
                  !samples.isEmpty else { throw Failure(description: "\(name)'s pivot and samples") }
            try expect(abs(MascotBody.pivot(state).x - pivot[0]) < 0.000_01 && abs(MascotBody.pivot(state).y - pivot[1]) < 0.000_01, "\(name)'s pivot")
            for sample in samples {
                let pose = MascotBody.pose(state, sample[0] / 1000)
                let got = [pose.dx, pose.dy, pose.sx, pose.sy, pose.rot]
                for (i, value) in got.enumerated() {
                    try expect(abs(value - sample[i + 1]) < 0.000_01, "\(name) at \(sample[0]) ms: \(got) against \(Array(sample.dropFirst()))")
                }
            }
        }
        // Idle's three breaths and Success's one jump end on their still; the others loop.
        try expect(MascotBody.moves(.idle, 9.5) && !MascotBody.moves(.idle, 9.6), "Idle ends after three breaths")
        try expect(MascotBody.moves(.success, 1.9) && !MascotBody.moves(.success, 2.0), "Success after one jump")
        try expect(MascotBody.moves(.calling, 600), "Calling loops")
        try expect(abs(MascotBody.pose(.idle, 9.6).dy) < 0.000_01, "Idle ends at rest")
    },
    Test("a taf's status is tafs cloud's, active when it isn't sent, as the iPad's CloudTaf.status") {
        func taf(_ fields: String) throws -> Home.Taf {
            try AccountClient.decoder.decode(Home.Taf.self, from: Data((#"{"kiff_agent":"a1","name":"Refunds","#  + fields + "}").utf8))
        }
        try expectEqual(try taf(#""state":"waiting","status":"paused""#).paused, true)
        try expectEqual(try taf(#""state":"paused""#).status, "active")
        try expectEqual(try taf(#""state":"paused""#).paused, false)
        try expect((try? taf(#""state":"idle","status":7"#)) == nil, "a status that isn't words doesn't read")
    },
    Test("the list is read as tafs cloud sends it, with its own counts and words", awaiting: {
        let (client, transport) = cloud([(200, homePage)])
        let page = try await client.home()
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET " + Home.path)
        try expectEqual(transport.sent[0].headers["Accept-Language"], "fr")
        try expectEqual(page.headline, "1 taf working.")
        try expectEqual(page.needsYouCount, 2)
        try expectEqual(page.needsYouWords, "2 need you.")
        try expectEqual(page.tafs.map(\.name), ["Refunds", "Invoices", "Bare"])
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(page.tafs[0].now(words, time: { _ in "08:00" }), "Next run Mon 08:00")
        try expectEqual(page.tafs[0].healthNow, nil)
        try expectEqual(page.tafs[0].waiting, 2)
        try expectEqual(page.tafs[0].trouble, nil)
    }),
    Test("the sidebar lists a taf by tafs cloud's relevant_now, else by the iPad's rule: waiting on the person, or run or changed in a day") {
        func taf(_ json: String) throws -> Home.Taf { try AccountClient.decoder.decode(Home.Taf.self, from: Data(json.utf8)) }
        let base = #""kiff_agent":"a","name":"A","state":"idle""#
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let waitingBase = #""kiff_agent":"a","name":"A","state":"waiting""#
        // Which tafs the sidebar lists (the iPad's `relevantNow`): tafs cloud's word first, else the iPad's own rule.
        let day: TimeInterval = 24 * 60 * 60
        func iso(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }
        try expect(try taf("{\(base),\"relevant_now\":true}").relevant(held: false, now: now), "tafs cloud says now")
        try expect(!(try taf("{\(waitingBase),\"relevant_now\":false}").relevant(held: true, now: now)),
                   "tafs cloud's no wins, as on every app")
        let quiet = try taf("{\(base),\"last_run\":\"\(iso(now - 2 * day))\"}")
        try expect(!quiet.relevant(held: false, now: now), "nothing in two days: on the Overview only")
        try expect(quiet.relevant(held: true, now: now), "a call held for the person")
        try expect(try taf("{\(waitingBase)}").relevant(held: false, now: now), "waiting on the person")
        try expect(try taf("{\(base),\"last_run\":\"\(iso(now - day + 60))\"}").relevant(held: false, now: now), "ran within a day")
        let changed = try taf("{\(base),\"last_change\":\"\(iso(now - 3600))\"}")
        try expectEqual(changed.lastChange, now - 3600)
        try expect(changed.relevant(held: false, now: now), "changed within a day")
        try expect(try taf("{\(base),\"relevant_now\":\"yes\",\"last_change\":7}").relevantNow == nil, "a field of another shape is none")
    },
    Test("who may ask a taf is tafs cloud's may_ask on Home, a JSON true alone, and Coach's ask_taf card goes by it with no rule of the Mac's") {
        func taf(_ json: String) throws -> Home.Taf { try AccountClient.decoder.decode(Home.Taf.self, from: Data(json.utf8)) }
        let base = #""kiff_agent":"a","name":"A","state":"idle""#
        try expect(try taf("{\(base),\"may_ask\":true}").mayAsk, "tafs cloud says yes")
        try expect(!(try taf("{\(base),\"may_ask\":false}").mayAsk), "tafs cloud says no")
        try expect(!(try taf("{\(base)}").mayAsk), "an older tafs cloud says nothing: no button")
        try expect(!(try taf("{\(base),\"may_ask\":\"true\"}").mayAsk), "a field of another shape is no")
        let view = try String(contentsOfFile: "Sources/App/shell/SignedInView.swift")
        try expect(view.contains("usesTaf: { id in overview.tafs.first { $0.tafID == id }?.mayAsk == true },"), "the card goes by may_ask")
        try expect(!view.contains("$0.use || $0.manage"), "no rule of the Mac's own")
    },
    Test("now follows the state as the iPad's mapping; what went wrong is the work line, only when flagged", awaiting: {
        let page = try await cloud([(200, homePage)]).0.home()
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let at: (Date) -> String = { _ in "12:30" }
        // Idle: acting under KIFF. A blank work line is no line, flagged or not.
        try expectEqual(page.tafs[1].now(words, time: at), "Acting under KIFF")
        try expectEqual(page.tafs[1].attention, true)
        try expectEqual(page.tafs[1].healthNow, nil)
        try expectEqual(page.tafs[1].trouble, "Its bank connection needs signing in again.")
        // Any state it doesn't know: its Card isn't active.
        try expectEqual(page.tafs[2].now(words, time: at), "Card not active")
        func taf(_ json: String) throws -> Home.Taf { try AccountClient.decoder.decode(Home.Taf.self, from: Data(json.utf8)) }
        let base = #""kiff_agent":"a","name":"A""#
        try expectEqual(try taf("{\(base),\"state\":\"waiting\"}").now(words, time: at), "Waiting for you")
        try expectEqual(try taf("{\(base),\"state\":\"halted\"}").now(words, time: at), "Halted · resume it from Halt")
        try expectEqual(try taf("{\(base),\"state\":\"working\",\"unscheduled\":true}").now(words, time: at), "Works from its chat")
        // tafs cloud's line wins when it sends one (tafs#2515: a taf with an open door); a blank one is none.
        try expectEqual(try taf("{\(base),\"state\":\"working\",\"unscheduled\":true,\"work\":{\"line\":\"Works from its doors and its chat\"}}").now(words, time: at), "Works from its doors and its chat")
        try expectEqual(try taf("{\(base),\"state\":\"working\",\"unscheduled\":true,\"work\":{\"line\":\"  \"}}").now(words, time: at), "Works from its chat")
        // As the phones draw it: a direction character in the line never reaches the screen.
        try expectEqual(try taf("{\(base),\"state\":\"working\",\"unscheduled\":true,\"work\":{\"line\":\"Works from its \u{202E}doors\"}}").now(words, time: at), CallNames.visible("Works from its \u{202E}doors"))
        try expect(!(try taf("{\(base),\"state\":\"working\",\"unscheduled\":true,\"work\":{\"line\":\"Works from its \u{202E}doors\"}}").now(words, time: at)).unicodeScalars.contains { $0.value == 0x202E }, "no U+202E drawn")
        try expectEqual(try taf("{\(base),\"state\":\"working\",\"next_run\":\"2026-11-16T12:30:00Z\"}").now(words, time: at), "Next run 12:30")
        try expectEqual(try taf("{\(base),\"state\":\"working\"}").now(words, time: at), "Running")
        // A setup stopped partway says tafs cloud's words, with its chat; without the chat it's none.
        try expectEqual(try taf("{\(base),\"state\":\"idle\",\"finish\":{\"taf\":\"t\",\"session\":\"s\",\"words\":\"Finish setting it up\"}}").now(words, time: at), "Finish setting it up")
        try expectEqual(try taf("{\(base),\"state\":\"idle\",\"finish\":{\"words\":\"Finish\"}}").finishWords, nil)
        // An idle taf that isn't healthy says what went wrong, flagged or not.
        let idle = try taf("{\(base),\"state\":\"idle\",\"work\":{\"status\":\"idle\",\"line\":\"Its bank needs signing in again\"},\"health\":{\"level\":\"degraded\",\"lines\":[\"x\"]}}")
        try expectEqual(idle.healthNow, "Its bank needs signing in again")
        // The attention line and the trouble line too, as the phones draw them: no direction character reaches the screen.
        let flipped = try taf("{\(base),\"state\":\"idle\",\"work\":{\"status\":\"idle\",\"line\":\"Its \u{202E}bank\"},\"health\":{\"level\":\"degraded\",\"lines\":[\"Sign \u{202E}in\"]}}")
        try expect(!(flipped.healthNow ?? "").unicodeScalars.contains { $0.value == 0x202E }, "no U+202E in the attention line")
        try expect(!(flipped.trouble ?? "").unicodeScalars.contains { $0.value == 0x202E }, "no U+202E in the trouble line")
        let fine = try taf("{\(base),\"state\":\"idle\",\"work\":{\"status\":\"idle\",\"line\":\"Checked 3 cases\"},\"health\":{\"level\":\"healthy\",\"lines\":[]}}")
        try expectEqual(fine.healthNow, nil)
        try expectEqual(page.tafs[2].color, 0)
        try expectEqual(page.tafs[2].health, nil)
    }),
    Test("a list that isn't one is unreadable, never \"no tafs\", and a missing headline is just absent", awaiting: {
        for body in ["{}", "<html>", #"{"tafs":[{"name":"No agent","state":"idle"}]}"#] {
            do { _ = try await cloud([(200, body)]).0.home(); throw Failure(description: "\(body) was read") } catch let error as KIFFError { try expectEqual(error, .unreadable) }
        }
        let bare = try await cloud([(200, #"{"tafs":[],"headline":7,"needs_you":"soon"}"#)]).0.home()
        try expectEqual(bare.tafs.count, 0)
        try expectEqual(bare.headline, nil)
        try expectEqual(bare.needsYouCount, nil)
    }),
    Test("a last result is its report's first line without Markdown's marks", awaiting: {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let report = try JSONDecoder().decode(Runs.Report.self, from: Data(#"{"report":{"status":"idle","text":"\n## **Done:** 3 refunds\nMore"}}"#.utf8))
        try expectEqual(Runs.line(latest: nil, newest: nil, report: report, words: words, time: { _ in "" }), "Done: 3 refunds")
        // The newest run with a chat is the one whose report is read.
        let page = try AccountClient.decoder.decode(Runs.Page.self, from: Data(#"{"runs":[{"session":null,"error":"x"},{"session":"s2"}]}"#.utf8))
        try expectEqual(Runs.latest(page.runs)?.session, "s2")
        let transport = CannedTransport([(200, #"{"runs":[]}"#)])
        _ = try await CloudClient(transport: transport, session: Session(accessToken: "t", expiresIn: 60, tenant: "t1", subject: "u", deviceID: nil)).runs(of: "taf-1")
        try expectEqual(transport.sent.map { "\($0.method) \($0.path)" }, ["GET /v1/tafs/taf-1/runs"])
    }),
    Test("the recipes read as the iPad reads them: by category, each led by the problem it ends, its Card in zones") {
        let json = #"""
        {"categories":[{"id":"money","title":"Money","color":{"light":"#1F7A4D","dark":"#4CC38A"}},{"id":"support","title":"Support","color":{"light":"green","dark":"#000000"}},{"id":"empty","title":"Empty"}],
         "recipes":[{"id":"r1","title":"Refunds","category":"money","headline":"Refunds wait days","line":"Refunds within its limit","say":" Refund orders under €150 ","today":"About 2 hours a week","card":{"allows":["Refund up to €150"],"holds":["Refunds over €150"],"never":[]},"apps":[{"name":"Stripe"},{"logo":"x"}],"proved":" Proved on a test shop. "},
                    {"id":"r2","title":"Replies","category":"support","say":"Answer tickets","headline":7}],
         "home":{"shown":true,"words":"Pick a job for your first taf.","own_words":{"title":"Say it in your own words","line":"Coach builds the taf with you."}},
         "labels":{"allows":"Does on its own","holds":"Asks you first","never":"Never does","hand":"Hand it to Coach"}}
        """#
        let recipes = try JSONDecoder().decode(Recipes.self, from: Data(json.utf8))
        try expectEqual(recipes.byCategory.map(\.category.id), ["money", "support"])
        try expectEqual(recipes.categories[0].color, Shade(light: 0x1F7A4D, dark: 0x4CC38A))
        try expectEqual(recipes.categories[1].color, nil)
        try expectEqual(recipes.homeListsRecipes, true)
        try expectEqual(recipes.groups(picked: "support").map(\.category.id), ["support"])
        try expectEqual(recipes.groups(picked: "gone").count, 2)
        let refunds = recipes.recipes[0]
        try expectEqual(refunds.lead, "Refunds wait days")
        try expectEqual(recipes.recipes[1].lead, "Replies")
        try expectEqual(refunds.apps.map(\.name), ["Stripe"])
        try expectEqual(refunds.proved, "Proved on a test shop.")
        // `say` goes in Coach's box as sent: only `proved` and `sample` are trimmed.
        try expectEqual(refunds.say, " Refund orders under €150 ")
        try expectEqual(recipes.zones(of: refunds).map(\.title), ["Does on its own", "Asks you first"])
        try expectEqual(recipes.handWords, "Hand it to Coach")
        try expectEqual(recipes.homeOwnWords?.title, "Say it in your own words")
        try expectEqual(recipes.homeWords, "Pick a job for your first taf.")
    },
    Test("the recipes are as strict as the iPad's: a category or recipe that doesn't read fails the whole read") {
        func reads(_ json: String) -> Recipes? { try? JSONDecoder().decode(Recipes.self, from: Data(json.utf8)) }
        let ok = #"{"id":"r1","title":"Refunds","category":"money"}"#
        try expect(reads(#"{"categories":[{"id":"money","title":"Money"}],"recipes":[\#(ok)]}"#) != nil, "the plain answer reads")
        for broken in [#"{"recipes":[\#(ok),{"title":"no id"}]}"#, #"{"recipes":[{"id":"r1","title":"Refunds","category":7}]}"#,
                       #"{"recipes":[{"id":"r1","title":"Refunds","say":["x"]}]}"#, #"{"recipes":[{"id":"r1","title":"Refunds","line":false}]}"#,
                       #"{"categories":[{"id":"money"}]}"#, #"{"shown":"yes"}"#] {
            try expect(reads(broken) == nil, "\(broken) fails the read")
        }
        // The rest reads leniently, as the iPad's: a label that isn't words is "", and Home's own
        // words with no title isn't a row.
        let lenient = reads(#"{"categories":[{"id":"money","title":"Money","color":"green"}],"recipes":[\#(ok)],"labels":{"allows":"Does on its own","hand":7},"home":{"shown":true,"words":7,"own_words":{"title":" ","line":"x"}}}"#)
        try expectEqual(lenient?.labels?.allows, "Does on its own")
        try expectEqual(lenient?.handWords, nil)
        try expectEqual(lenient?.homeListsRecipes, true)
        try expectEqual(lenient?.homeWords, nil)
        try expect(lenient?.homeOwnWords == nil, "no own-words row without a title")
        // A first taf to try (first run v2): drawn only as served, and only whole. A missing or empty field, or one that
        // isn't words, is no card; tafs cloud serves it only in the person's language.
        let first = reads(#"{"recipes":[\#(ok)],"home":{"shown":false,"words":"x","first_taf":{"title":"Acknowledge every ticket","line":" Acknowledges each new ticket. ","say":"Set up Acknowledge every ticket"}}}"#)
        try expectEqual(first?.homeFirstTaf, Recipes.Home.FirstTaf(title: "Acknowledge every ticket", line: "Acknowledges each new ticket.", say: "Set up Acknowledge every ticket"))
        for partial in [#""first_taf":{"title":"A","line":"","say":"s"}"#, #""first_taf":{"title":"A","line":"l"}"#, #""first_taf":{"title":7,"line":"l","say":"s"}"#, #""first_taf":"A""#] {
            let read = reads(#"{"recipes":[\#(ok)],"home":{"shown":false,"words":"x",\#(partial)}}"#)
            try expect(read != nil, "\(partial) doesn't fail the read")
            try expect(read?.homeFirstTaf == nil, "\(partial) is no card")
        }
        try expect(reads(#"{"recipes":[\#(ok)],"home":{"shown":false,"words":"x"}}"#)?.homeFirstTaf == nil, "none served, no card")
        // The card leads Home's list, only while Home lists the jobs (docs/onboarding.md › A first taf to try): served with
        // the list hidden, it isn't drawn.
        try expect(first?.homeFirstTafCard == nil, "the list not shown, no card")
        try expectEqual(lenient?.homeFirstTafCard, lenient?.homeFirstTaf)
    },
    Test("who may use Coach, as the iPad's mayUseCoach: KIFF's answer for Setup, else an account admin") {
        try expectEqual(Access.mayUseCoach(setup: Access(use: true), capabilities: nil), true)
        try expectEqual(Access.mayUseCoach(setup: Access(use: false), capabilities: ["members.manage"]), false)
        try expectEqual(Access.mayUseCoach(setup: nil, capabilities: ["members.manage"]), true)
        try expectEqual(Access.mayUseCoach(setup: nil, capabilities: ["cards.manage"]), false)
        try expectEqual(Access.mayUseCoach(setup: nil, capabilities: nil), false)
    },
    Test("tafs cloud's recipes contract reads: Home's line, its own-words row and the sheet's words") {
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/recipes-home.json"))) as? [String: Any]
        guard let answer = root?["answer"] else { throw Failure(description: "no answer") }
        let recipes = try JSONDecoder().decode(Recipes.self, from: try JSONSerialization.data(withJSONObject: answer))
        try expectEqual(recipes.home?.shown, true)
        try expect(recipes.homeWords?.isEmpty == false, "Home's line")
        try expect(recipes.homeOwnWords?.title.isEmpty == false, "own words")
        try expect(recipes.handWords?.isEmpty == false, "the sheet's button")
        // The contract leaves the recipes out: nothing listed, never an empty list drawn.
        try expectEqual(recipes.homeListsRecipes, false)
    },
    Test("the gallery reads as the iPad's: a job or category that doesn't read is left out, missing words are none", awaiting: {
        let json = #"""
        {"categories":[{"id":"money","title":"Money"},{"title":"no id"}],
         "recipes":[{"id":"r1","title":"Refunds","category":"money","say":"Refund"},{"id":"r2","title":"Disputes","category":"money"},{"id":"r3","title":"Invoices","category":"money"},{"title":"no id"},{"id":"r4","title":"x","say":7}],
         "strip":{"shown":true,"title":"Jobs to try","ids":["r3","gone","r1"]},
         "words":{"title":"New taf","all":"All jobs","own_words":"Say it in your own words","explore":" Explore jobs ","see_all":"See all jobs","try":"Try it with Coach","sample":"What it reported","own_words_line":7},
         "labels":{"hand":"Set it up with Coach"}}
        """#
        let (client, transport) = cloud([(200, json), (200, "{}")])
        let gallery = try await client.recipesGallery()
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/recipes/gallery")
        try expectEqual(gallery.categories.map(\.id), ["money"])
        try expectEqual(gallery.recipes.map(\.id), ["r1", "r2", "r3"])
        // The strip in tafs cloud's order, an id it doesn't list skipped.
        try expectEqual(gallery.stripRecipes.map(\.id), ["r3", "r1"])
        try expectEqual(gallery.seeAll, "See all jobs")
        try expectEqual(gallery.explore, "Explore jobs")
        try expectEqual(gallery.title(browse: true), "Explore jobs")
        try expectEqual(gallery.title(browse: false), "New taf")
        try expectEqual(gallery.handWords(browse: true, labels: gallery.labels), "Try it with Coach")
        try expectEqual(gallery.handWords(browse: false, labels: gallery.labels), "Set it up with Coach")
        try expectEqual(gallery.sampleLabel, "What it reported")
        try expectEqual(gallery.words.ownWordsLine, "")
        try expectEqual(gallery.category(of: gallery.recipes[0])?.title, "Money")
        try expectEqual(gallery.asRecipes().labels?.hand, "Set it up with Coach")
        try expectEqual(gallery.asRecipes().byCategory.first?.recipes.map(\.id), ["r1", "r2", "r3"])
        let empty = try await client.recipesGallery()
        try expectEqual(empty.recipes, [])
        try expectEqual(empty.explore, nil)
        try expectEqual(empty.seeAll, nil)
        try expectEqual(empty.stripRecipes, [])
        try expectEqual(empty.title(browse: true), "")
        try expectEqual(empty.handWords(browse: true, labels: nil), nil)
        try expectEqual(empty.sampleLabel, nil)
    }),
    Test("the strip's See all is tafs cloud's, else its All jobs, and none when the strip shows every job; it shows only when tafs cloud says") {
        let gallery = { (strip: String, words: String) in
            try JSONDecoder().decode(Gallery.self, from: Data((#"{"recipes":[{"id":"r1","title":"A"},{"id":"r2","title":"B"}],"strip":"# + strip + #","words":"# + words + "}").utf8))
        }
        try expectEqual(try gallery(#"{"shown":true,"ids":["r1"]}"#, #"{"all":"All jobs"}"#).seeAll, "All jobs")
        try expectEqual(try gallery(#"{"shown":true,"ids":["r1","r2"]}"#, #"{"see_all":"See all"}"#).seeAll, nil)
        try expectEqual(try gallery(#"{"shown":true,"ids":["r1"]}"#, #"{"see_all":"  "}"#).seeAll, nil)
        try expectEqual(try gallery(#"{"shown":false,"ids":["r1"]}"#, "{}").stripRecipes, [])
        // The sheet's words from /v1/recipes, where the gallery sends none.
        let recipes = try JSONDecoder().decode(Recipes.self, from: Data(#"{"labels":{"hand":"Hand it over"}}"#.utf8))
        try expectEqual(try gallery("{}", "{}").asRecipes(labels: recipes.labels).labels?.hand, "Hand it over")
    },
    Test("the list last read is kept for its account alone, as the iPad's remembered list, and forgotten at sign-out", awaiting: {
        let name = "tafs.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { throw Failure(description: "no defaults") }
        defer { defaults.removePersistentDomain(forName: name) }
        let (client, transport) = cloud([(200, homePage)])
        let read = try await client.homeRead()
        try expectEqual(transport.sent.map(\.path), [Home.path])
        try expectEqual(read.page, try AccountClient.decoder.decode(Home.Page.self, from: Data(homePage.utf8)))
        RememberedHome.remember(read.body, tenant: "t1", in: defaults)
        try expectEqual(RememberedHome.shown(tenant: "t1", in: defaults)?.tafs, read.page.tafs)
        // Another account's list never shows.
        try expectEqual(RememberedHome.shown(tenant: "t2", in: defaults), nil)
        RememberedHome.forget(in: defaults)
        try expectEqual(RememberedHome.shown(tenant: "t1", in: defaults), nil)
    }),
    Test("only the tafs are kept, as the iPad's remembered list: never the rest of Home", awaiting: {
        let name = "tafs.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { throw Failure(description: "no defaults") }
        defer { defaults.removePersistentDomain(forName: name) }
        let home = #"{"tafs":[{"name":"Bare","kiff_agent":"agent_bare","state":"stopped"}],"coach_waiting":{"chat":"c1","line":"Your draft is waiting."},"headline":{"words":"1 taf."}}"#
        RememberedHome.remember(Data(home.utf8), tenant: "t1", in: defaults)
        guard let data = defaults.data(forKey: RememberedHome.key), let kept = String(data: data, encoding: .utf8) else { throw Failure(description: "nothing kept") }
        // Kept as base64 inside the record: read it back to look for what mustn't be there.
        let record = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let inner = (record?["home"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw Failure(description: "no list in \(kept)") }
        let body = try JSONSerialization.jsonObject(with: inner) as? [String: Any]
        try expectEqual(body.map { Array($0.keys) }, ["tafs"])
        try expectEqual(RememberedHome.shown(tenant: "t1", in: defaults)?.tafs.map(\.name), ["Bare"])
        try expectEqual(RememberedHome.shown(tenant: "t1", in: defaults)?.headline, nil)
        // An answer without tafs keeps nothing.
        RememberedHome.forget(in: defaults)
        RememberedHome.remember(Data(#"{"coach_waiting":{"chat":"c1"}}"#.utf8), tenant: "t1", in: defaults)
        try expectEqual(defaults.data(forKey: RememberedHome.key), nil)
    }),
    Test("a taf's health keeps tafs cloud's fixes for its lines, only of the kinds the app acts on", awaiting: {
        let json = #"{"tafs":[{"kiff_agent":"a","name":"A","state":"idle","health":{"level":"at_risk","lines":["Its bank needs signing in again.","  ","Credits are low."],"fixes":[{"line":0,"kind":"coach","words":"Fix it with Coach","say":"Sign my bank in again"},{"line":0,"kind":"coach","words":"No say"},{"line":1,"kind":"credits","words":"Add credits"},{"line":0,"kind":"teleport","words":"Beam it"},{"kind":7}]}}]}"#
        let taf = try await cloud([(200, json)]).0.home().tafs[0]
        guard let health = taf.health else { throw Failure(description: "no health") }
        try expectEqual(health.lines, ["Its bank needs signing in again.", "Credits are low."])
        try expectEqual(health.needsAttention, true)
        try expectEqual(health.failing, false)
        try expectEqual(health.fixes(for: 0).map(\.words), ["Fix it with Coach"])
        try expectEqual(health.fixes(for: 1).map(\.kind), ["credits"])
        try expectEqual(health.fixes(for: 0).first?.say, "Sign my bank in again")
    }),
    Test("a health line that isn't words is left out, never the others, as the iPad's LenientItem", {
        let health = try JSONDecoder().decode(Home.Taf.Health.self, from: Data(#"{"level":"failing","lines":["A",null,"B",7]}"#.utf8))
        try expectEqual(health.lines, ["A", "B"])
        try expectEqual(health.failing, true)
    }),
    Test("while tafs cloud flags a taf (work.attention), its line is its status everywhere: no state chip, no next run; unflagged, as before") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let at: (Date) -> String = { _ in "12:30" }
        func taf(_ json: String) throws -> Home.Taf { try AccountClient.decoder.decode(Home.Taf.self, from: Data(json.utf8)) }
        let base = #""kiff_agent":"a","name":"Inbox summaries","state":"working","next_run_words":"Next run Sun 02:40","next_run":"2026-11-16T12:30:00Z""#
        // Signed out of Outlook: tafs cloud's line, on the Overview's Now, the sidebar's row and the taf's head alike.
        let line = "Outlook needs you to sign in again"
        let flagged = try taf("{\(base),\"work\":{\"status\":\"idle\",\"line\":\"\(line)\",\"attention\":true}}")
        try expectEqual(flagged.now(words, time: at), line)
        try expectEqual(flagged.healthNow, line)
        try expectEqual(TafState.head(state: flagged.state, attention: flagged.attention, workStatus: flagged.workStatus, workLine: flagged.workLine), .line(line))
        // Never "Running", "Ready" or "Working", nor its next run, while it is.
        for state in ["working", "idle"] {
            let t = try taf("{\"kiff_agent\":\"a\",\"name\":\"A\",\"state\":\"\(state)\",\"next_run_words\":\"Next run Sun 02:40\",\"work\":{\"status\":\"idle\",\"line\":\"\(line)\",\"attention\":true}}")
            try expectEqual(t.now(words, time: at), line)
            try expectEqual(TafState.head(state: t.state, attention: t.attention, workStatus: t.workStatus, workLine: t.workLine), .line(line))
        }
        // Flagged with no line to draw: no chip, and Now as before.
        let blank = try taf("{\(base),\"work\":{\"status\":\"idle\",\"line\":\" \",\"attention\":true}}")
        try expectEqual(TafState.head(state: blank.state, attention: blank.attention, workStatus: blank.workStatus, workLine: blank.workLine), nil)
        try expectEqual(TafState.attentionLine(state: "working", attention: true, workLine: " "), nil)
        // Only Ready and Working give way: a waiting, paused, halted or stopped taf keeps its own state under attention.
        for kept in ["waiting", "paused", "halted", "revoked"] {
            let t = try taf("{\"kiff_agent\":\"a\",\"name\":\"A\",\"state\":\"\(kept)\",\"work\":{\"status\":\"idle\",\"line\":\"\(line)\",\"attention\":true}}")
            try expect(t.now(words, time: at) != line, "\(kept) keeps its own Now")
            try expect(TafState.head(state: t.state, attention: t.attention, workStatus: t.workStatus, workLine: t.workLine) != .line(line), "\(kept) keeps its chip")
            try expectEqual(TafState.attentionLine(state: kept, attention: true, workLine: line), nil)
        }
        // Not flagged: unchanged, its next run and its chip.
        let fine = try taf("{\(base),\"work\":{\"status\":\"working\",\"line\":\"Checking the inbox\"}}")
        try expectEqual(fine.now(words, time: at), "Next run Sun 02:40")
        try expectEqual(fine.healthNow, nil)
        try expectEqual(TafState.head(state: fine.state, attention: fine.attention, workStatus: fine.workStatus, workLine: fine.workLine), .chip(key: "taf.state.working", tone: .ok))
        try expectEqual(TafState.attentionLine(state: "working", attention: false, workLine: line), nil)
        // The three screens read the same helper.
        for path in ["Sources/App/overview/OverviewView.swift", "Sources/App/shell/ShellView.swift"] {
            let src = try String(contentsOfFile: path, encoding: .utf8)
            try expect(src.contains("taf.now(words, time: { clock.string(from: $0) })"), "\(path) draws Now")
        }
        let head = try String(contentsOfFile: "Sources/App/taf/TafView.swift", encoding: .utf8)
        try expect(head.contains("switch TafState.head(state: taf.state, attention: taf.attention, workStatus: taf.workStatus, workLine: taf.workLine) {"), "the head")
    },
]
