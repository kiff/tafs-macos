import Foundation

/// The words a confirm is made with: the shared keys as the shared strings write them in English.
private let linkWords = Words(language: "en", lines: [
    "chat.link_confirm_title": .text("Open this link?"),
    "chat.link_confirm_body": .text("It came from a page Coach read. It goes to: {address}"),
    "chat.link_confirm_body_live": .text("This answer is still being written. This link goes to: {address}"),
    "chat.link_confirm_body_taf": .text("It came from a page {taf} read. It goes to: {address}"),
    "chat.link_confirm_body_plain": .text("This link opens in your browser. It goes to: {address}"),
    "chat.link_blocked_title": .text("This link won't open"),
    "chat.link_blocked_body": .text("tafs opens only secure web pages from a chat. This link goes to: {address}"),
    "chat.link_blocked_self_body": .text("A link in a chat never opens tafs itself. This link goes to: {address}"),
])

/// The spans of a line that link somewhere: their words and address.
private func links(_ text: String) -> [(String, String)] {
    Rich.spans(text).compactMap { span in span.link.map { (span.text, $0) } }
}

/// Links in an answer (docs/chat.md, "The confirm"): a link's label and address come from a page, so both are
/// untrusted. Only a clean https address to a host that isn't tafs or KIFF asks to open; the confirm names the host
/// the address really goes to; nothing opens but the address as written.
let coachChatLinkTests: [Test] = [
    Test("a line with an openable link is known as one, so the Mac leaves it unselectable and its click reaches the confirm") {
        try expect(Rich.opensAnAddress([Rich.Span(text: "See "), Rich.Span(text: "the page", link: "https://shop.example/item")]))
        try expect(!Rich.opensAnAddress([Rich.Span(text: "No link here")]))
        // A link that never opens (another scheme, tafs' own host) is its words only, so the line stays selectable.
        try expect(!Rich.opensAnAddress([Rich.Span(text: "x", link: "javascript:alert(1)")]))
        try expect(!Rich.opensAnAddress([Rich.Span(text: "x", link: "http://shop.example")]))
    },
    Test("the answer's lines are selectable unless they carry a link, and its code stays selectable (sources)") {
        let view = try String(contentsOfFile: "Sources/App/coach/CoachView.swift", encoding: .utf8)
        try expect(view.contains("if Rich.opensAnAddress(spans) { text } else { text.textSelection(.enabled) }"))
        try expect(view.contains(".environment(\\.openURL, OpenURLAction { url in"))
    },
    Test("a clean https address asks to open, with its real host") {
        guard case .open(let url, let host) = ChatLink.ask("https://www.otto.de/p/55-zoll-fernseher?ref=a%20b") else { throw Failure(description: "a clean address didn't ask to open") }
        try expectEqual(host, "www.otto.de")
        try expectEqual(url.absoluteString, "https://www.otto.de/p/55-zoll-fernseher?ref=a%20b")
    },
    Test("no other scheme opens: http, javascript, intent, data, file, content, tel, mailto, a custom one") {
        for address in ["http://otto.de", "javascript:alert(1)", "intent://scan/#Intent;scheme=zxing;end", "data:text/html,<b>x</b>",
                        "file:///etc/passwd", "content://media/1", "tel:+33100000000", "mailto:a@b.c", "tafs://open", "zoom://join", "https:/otto.de", "https://"] {
            guard case .blocked = ChatLink.ask(address) else { throw Failure(description: "\(address) didn't refuse") }
        }
    },
    Test("an address with a user or password never opens: the host it names isn't the one it goes to") {
        for address in ["https://otto.de@evil.example/p", "https://user:pass@evil.example/", "https://otto.de:x@evil.example"] {
            guard case .blocked = ChatLink.ask(address) else { throw Failure(description: "\(address) didn't refuse") }
        }
    },
    Test("tafs, KIFF, tafs cloud and planque, and anything under them, never open from a chat") {
        for address in ["https://kiff.dev/needs-you/exc_1", "https://planque.kiff.dev/signin?x=1", "https://cloud.tafs.kiff.dev/v1/me",
                        "https://anything.kiff.dev/", "https://KIFF.dev/"] {
            guard case .blockedSelf = ChatLink.ask(address) else { throw Failure(description: "\(address) didn't refuse as tafs itself") }
        }
        // A look-alike isn't KIFF.
        guard case .open(_, let host) = ChatLink.ask("https://kiff.dev.evil.example/") else { throw Failure(description: "a look-alike didn't ask") }
        try expectEqual(host, "kiff.dev.evil.example")
        guard case .open = ChatLink.ask("https://notkiff.dev/") else { throw Failure(description: "another domain ending in kiff.dev refused") }
        // Every spelling of them a browser would resolve to them: escaped, escaped twice, a dot at an end,
        // fullwidth letters and an ideographic full stop.
        for address in ["https://planque%2Ekiff%2Edev/", "https://planque%252Ekiff%252Edev/", "https://%6B%69%66%66.dev/", "https://KIFF.DEV./",
                        "https://planque.kiff.dev../", "https://ｋｉｆｆ\u{3002}dev/",
                        // Default-ignorables a browser drops from a host: soft hyphen, zero-width space, BOM, word joiner,
                        // combining grapheme joiner, a variation selector, a Hangul filler.
                        "https://ki%C2%ADff.dev/", "https://ki%E2%80%8Bff.dev/", "https://kiff%EF%BB%BF.dev/", "https://kiff%E2%81%A0.dev/",
                        "https://ki%CD%8Fff.dev/", "https://ki%EF%B8%8Fff.dev/", "https://ki%E3%85%A4ff.dev/"] {
            switch ChatLink.ask(address) {
            case .open: throw Failure(description: "\(address) asked to open")
            default: break
            }
        }
    },
    Test("a browser's spelling of tafs is tafs: escapes, compatibility forms, full stops and ignorables fold away") {
        try expectEqual(ChatLink.comparable("ki%CD%8Fff%2Edev"), "kiff.dev")
        try expectEqual(ChatLink.comparable("Planque%252Ekiff%252Edev."), "planque.kiff.dev")
        try expectEqual(ChatLink.comparable("ｋｉｆｆ\u{3002}dev"), "kiff.dev")
        try expectEqual(ChatLink.comparable("ki\u{3164}ff.dev"), "kiff.dev")
    },
    Test("the host is read as written, whatever the system's URL makes of it") {
        try expectEqual(ChatLink.writtenHost("https://оtto.de/p"), "оtto.de")
        try expectEqual(ChatLink.writtenHost("https://ｏｔｔｏ.de:443/p?q"), "ｏｔｔｏ.de")
        try expectEqual(ChatLink.writtenHost("https://otto%2Ede#x"), "otto%2Ede")
        try expect(ChatLink.writtenHost("https://a@b.example/") == nil, "a user was taken")
    },
    Test("a host that needs folding to be read opens nothing, whoever it is") {
        for address in ["https://otto%2Ede/", "https://OTTO.de./", "https://ｏｔｔｏ.de/"] {
            switch ChatLink.ask(address) {
            case .open: throw Failure(description: "\(address) asked to open")
            default: break
            }
        }
        guard case .open(_, let host) = ChatLink.ask("https://OTTO.de/") else { throw Failure(description: "upper case refused") }
        try expectEqual(host, "otto.de")
    },
    Test("nothing that could make what's read differ from what opens: a written space, a control, a direction character, another kind of space") {
        for address in ["https://otto.de/a b", "https://otto.de/%E2%80%AEtxt.exe", "https://otto.de/\u{202E}x", "https://otto.de/%0Ax",
                        "https://shop.example/a%C2%A0b", "https://shop.example/a%E3%80%80b", "https://shop.example/a%E2%80%A8b", "https://shop%20example.com/"] {
            guard case .blocked = ChatLink.ask(address) else { throw Failure(description: "\(address) didn't refuse") }
        }
    },
    Test("an address that doesn't percent-decode never opens: its raw escapes can't stand in for what they carry") {
        for address in ["https://shop.example/%FF%E2%80%AE.exe", "https://shop.example/a%ZZ", "https://shop%FF.example/", "https://shop.example/?q=%C3"] {
            guard case .blocked = ChatLink.ask(address) else { throw Failure(description: "\(address) didn't refuse") }
        }
        // What's drawn of one is its escapes as written, never a partial decode.
        try expectEqual(ChatLink.shown("https://shop.example/%FF%E2%80%AE.exe"), "shop.example/%FF%E2%80%AE.exe")
    },
    Test("an escaped ASCII space in a path or query opens after the confirm, as a shop's search link has it") {
        for address in ["https://www.otto.de/suche/55%20zoll%20fernseher/", "https://shop.example/a%20b", "https://www.otto.de/?q=55%20zoll"] {
            guard case .open = ChatLink.ask(address) else { throw Failure(description: "\(address) didn't ask to open") }
        }
    },
    Test("a host in another script doesn't open; its punycode form does, and is shown as punycode") {
        guard case .blocked = ChatLink.ask("https://оtto.de/") else { throw Failure(description: "a Cyrillic look-alike host opened") }
        guard case .open(_, let host) = ChatLink.ask("https://xn--tto-ted.de/") else { throw Failure(description: "a punycode host didn't ask") }
        try expectEqual(host, "xn--tto-ted.de")
    },
    Test("the confirm names the real host on its own line, then the whole address; Open only for a clean link") {
        let otto = ChatLink.ask("https://www.otto.de/p/1")
        let coach = ChatLink.confirm(otto, taf: nil, live: false, words: linkWords)
        try expectEqual(coach.title, "Open this link?")
        try expect(coach.opens, "a clean link offered no Open")
        try expect(coach.message.hasPrefix("\u{2066}otto.de\u{2069}\n\n"), "the registrable domain isn't first: \(coach.message)")
        try expect(coach.message.contains("Coach read") && coach.message.contains("\u{2066}https://www.otto.de/p/1\u{2069}"), coach.message)
        // In a taf's chat every link asks, with the taf's own line.
        try expect(ChatLink.confirm(otto, taf: "Shopping scout", live: false, words: linkWords).message.contains("opens in your browser"), "a taf's link")
        try expect(ChatLink.confirm(otto, taf: "Shopping scout", pageTurn: true, live: false, words: linkWords).message.contains("a page Shopping scout read"), "a taf's page")
        try expect(ChatLink.confirm(otto, taf: nil, live: true, words: linkWords).message.contains("still being written"), "Coach still writing")
        let blocked = ChatLink.confirm(ChatLink.ask("https://otto.de@evil.example/"), taf: nil, live: false, words: linkWords)
        try expect(!blocked.opens && blocked.title == "This link won't open", "a refused link")
        let own = ChatLink.confirm(ChatLink.ask("https://planque.kiff.dev/signin"), taf: nil, live: false, words: linkWords)
        try expect(!own.opens && own.message.hasPrefix("\u{2066}kiff.dev\u{2069}") && own.message.contains("never opens tafs itself"), own.message)
        // A look-alike's confirm names the domain it really goes to.
        try expect(ChatLink.confirm(ChatLink.ask("https://otto.de.evil.example/p"), taf: nil, live: false, words: linkWords).message.hasPrefix("\u{2066}evil.example\u{2069}"), "the look-alike's registrable domain")
    },
    Test("an answer's links keep their address with their words; an image doesn't link; marks inside a label still read") {
        let found = links("See [**Otto**: 55 zoll](https://www.otto.de/p/1) or ![a picture](https://img.example/x.png).")
        try expectEqual(found.map(\.0), ["Otto", ": 55 zoll"])
        try expect(found.allSatisfy { $0.1 == "https://www.otto.de/p/1" }, "\(found)")
        try expect(Rich.spans("See [**Otto**](https://www.otto.de/p/1)").contains { $0.bold && $0.link != nil }, "the bold label lost its link")
        try expect(!Rich.spans("![a picture](https://img.example/x.png)").contains { $0.link != nil }, "an image linked")
        // A label that is only the address shows the address decoded, host first.
        try expectEqual(links("[](https://www.otto.de/p/55%20zoll)").map(\.0), ["www.otto.de/p/55 zoll"])
    },
    Test("a label that names another host than its address says the real one; one that names the same host, or is words, doesn't") {
        try expectEqual(links("[otto.de](https://evil.example/p)").map(\.0), ["otto.de (evil.example)"])
        try expectEqual(links("[https://www.otto.de/p](https://otto.de.evil.example/p)").map(\.0), ["https://www.otto.de/p (otto.de.evil.example)"])
        try expectEqual(links("[otto.de](https://www.otto.de/p)").map(\.0), ["otto.de"])
        try expectEqual(links("[Otto: 55 zoll](https://evil.example/p)").map(\.0), ["Otto: 55 zoll"])
        try expect(ChatLink.labelHost("Otto: 55 zoll") == nil && ChatLink.labelHost("otto.de") == "otto.de", "label hosts")
    },
    Test("the domain the owner reads is the registered one: two labels, three under a country's second level or a shared host") {
        try expectEqual(ChatLink.registrable("www.otto.de"), "otto.de")
        try expectEqual(ChatLink.registrable("otto.de.evil.example"), "evil.example")
        try expectEqual(ChatLink.registrable("shop.co.uk"), "shop.co.uk")
        try expectEqual(ChatLink.registrable("a.shop.co.uk"), "shop.co.uk")
        try expectEqual(ChatLink.registrable("otto.github.io"), "otto.github.io")
        try expectEqual(ChatLink.registrable("a.evil.github.io"), "evil.github.io")
        try expectEqual(ChatLink.registrable("192.168.1.10"), "192.168.1.10")
    },
    Test("a drawn link carries only its sealed form: nothing the system opens, and only the chat unseals it") {
        let address = "https://www.otto.de/suche/55%20zoll?x=a+b/c"
        let sealed = ChatLink.sealed(address)
        try expectEqual(sealed.scheme, ChatLink.sealedScheme)
        try expect(!sealed.absoluteString.contains("otto") && !sealed.absoluteString.contains("https"), "the sealed link shows its address: \(sealed)")
        try expectEqual(ChatLink.unsealed(sealed), address)
        try expect(ChatLink.unsealed(URL(string: "https://www.otto.de/")!) == nil, "an unsealed https link was taken")
        try expect(ChatLink.unsealed(URL(string: "x-tafs-answer-link:")!) == nil, "an empty seal was taken")
    },
    Test("a bare https address links, drawn decoded with its host first and capped; the address opens as written") {
        let found = links("Found it: https://www.otto.de/suche/55%20zoll%20fernseher. Want more?")
        try expectEqual(found.count, 1)
        try expectEqual(found[0].0, "www.otto.de/suche/55 zoll fernseher")
        try expectEqual(found[0].1, "https://www.otto.de/suche/55%20zoll%20fernseher")
        try expect(links("(https://otto.de/a)").first?.1 == "https://otto.de/a", "parentheses")
        try expect(links("no link: http://otto.de nor xhttps://otto.de").isEmpty, "plain http or mid-word linked")
        let long = "https://www.otto.de/" + String(repeating: "a", count: 200)
        try expectEqual(ChatLink.shown(long).count, ChatLink.longestShown)
        try expect(ChatLink.shown(long).hasSuffix("…"), "not capped with …")
        // A direction character never reaches the drawn words.
        try expect(!ChatLink.shown("https://otto.de/%E2%80%AEexe").unicodeScalars.contains { $0.value == 0x202E }, "an override was drawn")
    },
]
