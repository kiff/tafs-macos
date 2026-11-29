import Foundation

/// A link in an answer, a taf's or Coach's, as the Mac draws and opens it (docs/chat.md, "The confirm"; the security
/// bar for links in a chat). Its label and address come from a page the answer's writer read, so both are untrusted:
/// a page, or words injected into it, chooses them. A link is drawn, never fetched, and a tap opens nothing by
/// itself: it asks first, naming the host the address really goes to, and Open hands exactly that address to the
/// system browser. A link that isn't a clean `https` address, or that goes to tafs or KIFF themselves, opens nothing:
/// "This link won't open", with Cancel alone.
enum ChatLink {
    /// What a tap on a link asks.
    enum Ask: Equatable {
        /// A clean `https` address, to `host`: "Open this link?", with Open and Cancel.
        case open(URL, host: String)
        /// Not a clean `https` address: "This link won't open", with Cancel alone.
        case blocked(address: String)
        /// An `https` address to tafs or KIFF themselves: "This link won't open", with Cancel alone.
        case blockedSelf(address: String, host: String)
    }

    /// The hosts that are tafs and KIFF themselves, from the app's own endpoints: KIFF (the passkey origin), tafs
    /// cloud and planque. A link from a page never opens them, nor anything under them: planque serves sign-in and
    /// approval links, and one handed over by a shop page must never act on the owner's account in their browser.
    static var selfDomains: [String] {
        [Passkeys.origin, CloudClient.base, PlanqueClient.baseURL].compactMap { URL(string: $0)?.host?.lowercased() }
    }

    /// The longest address drawn in place of a link's missing label; past it, "…". As the iPhone's.
    static let longestShown = 64

    /// What a tap on `address` asks. Open is offered only for an `https` address with a host and no user or password,
    /// with nothing in it that could make what's read differ from what opens (`clean`: no control or format character,
    /// such as a direction mark, an override or an isolate; no space but an escaped ASCII one in the path or query),
    /// and not at tafs or KIFF.
    static func ask(_ address: String) -> Ask {
        // The host exactly as written, read from the address itself: Foundation decodes escapes, and newer systems turn
        // another script into punycode or fold fullwidth letters before anyone sees them, which would hide one.
        guard let url = URL(string: address), url.scheme?.lowercased() == "https", let written = writtenHost(address),
              url.user == nil, url.password == nil, clean(address) else {
            return .blocked(address: address)
        }
        // The host as a browser resolves it. tafs and KIFF are refused by that, so no spelling of them opens; and
        // any host that needed folding (an escape, a compatibility form, another full stop, a dot at an end, a
        // letter outside ASCII) opens nothing, since what's read wouldn't be what's reached.
        let host = comparable(written)
        if selfDomains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
            return .blockedSelf(address: address, host: host)
        }
        guard host == written.lowercased(), host.unicodeScalars.allSatisfy(\.isASCII) else {
            return .blocked(address: address)
        }
        return .open(url, host: host)
    }

    /// The host of an `https` address as its characters are written: after "https://", before the path, query or
    /// fragment, with no user or password and no port. Nil when there's none, or a user or password is written.
    static func writtenHost(_ address: String) -> String? {
        guard let start = address.range(of: "://") else { return nil }
        var authority = String(address[start.upperBound...])
        if let cut = authority.firstIndex(where: { "/?#\\".contains($0) }) { authority = String(authority[..<cut]) }
        guard !authority.contains("@") else { return nil }
        if let colon = authority.lastIndex(of: ":"), authority[authority.index(after: colon)...].allSatisfy(\.isNumber) {
            authority = String(authority[..<colon])
        }
        return authority.isEmpty ? nil : authority
    }

    /// A host as a browser resolves it: escapes decoded until nothing changes, compatibility forms folded (NFKC),
    /// default-ignorable code points dropped (a soft hyphen, a zero-width space, a combining grapheme joiner, a
    /// variation selector, a Hangul filler), the ideographic and fullwidth full stops made dots, lowercased, and the
    /// dots at either end trimmed.
    static func comparable(_ host: String) -> String {
        var text = host
        for _ in 0..<8 {
            // Stops when nothing changes or nothing decodes; `ask` refuses an address that doesn't decode (`clean`)
            // before a host is ever compared.
            guard let decoded = text.removingPercentEncoding, decoded != text else { break }
            text = decoded
        }
        text = text.precomposedStringWithCompatibilityMapping
        text = String(String.UnicodeScalarView(text.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint }))
        for stop in ["\u{3002}", "\u{FF0E}", "\u{FF61}"] { text = text.replacingOccurrences(of: stop, with: ".") }
        return text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    /// As written: no space, control, format or separator character at all. Decoded: still none of those, except an
    /// ASCII space, which a search page's path or query carries all the time (`55%20zoll`). It can't pass for another
    /// site: the host is checked on its own (`comparable`), and the confirm names it apart from the address. Every
    /// other space (no-break, ideographic, the typographic ones) stays refused.
    private static func clean(_ address: String) -> Bool {
        func refused(_ scalar: Unicode.Scalar, decoded: Bool) -> Bool {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return true
            case .spaceSeparator: return !(decoded && scalar == " ")
            default: return false
            }
        }
        if address.unicodeScalars.contains(where: { refused($0, decoded: false) }) { return false }
        // An address that doesn't decode isn't clean: checking its raw escapes instead would hide what they carry.
        guard let decoded = address.removingPercentEncoding else { return false }
        return !decoded.unicodeScalars.contains(where: { refused($0, decoded: true) })
    }

    /// An address as drawn where a link has no label of its own (a bare `https://…` in an answer): percent-decoded for
    /// reading (the address that opens stays as written), its scheme left off so the host comes first, capped at
    /// `longestShown`.
    static func shown(_ address: String) -> String {
        // Display only, never a check: an address that doesn't decode is drawn with its escapes as written (and `ask`
        // has already refused it), never partly decoded.
        var text = address.removingPercentEncoding ?? address
        for scheme in ["https://", "http://"] where text.lowercased().hasPrefix(scheme) {
            text = String(text.dropFirst(scheme.count))
        }
        text = String(text.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format: return false
            default: return true
            }
        }.map(Character.init))
        return text.count > longestShown ? String(text.prefix(longestShown - 1)) + "…" : text
    }

    /// The host a link's label names, when the label reads as an address or a host ("otto.de",
    /// "https://www.otto.de/p"); nil for words.
    static func labelHost(_ label: String) -> String? {
        var text = label.trimmingCharacters(in: .whitespaces).lowercased()
        for scheme in ["https://", "http://"] where text.hasPrefix(scheme) { text = String(text.dropFirst(scheme.count)) }
        if let cut = text.firstIndex(where: { "/?#".contains($0) }) { text = String(text[..<cut]) }
        if let at = text.lastIndex(of: "@") { text = String(text[text.index(after: at)...]) }
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }),
              labels.last!.count >= 2, labels.last!.allSatisfy(\.isLetter) else { return nil }
        return text
    }

    /// What's drawn after a link's label when the label names a host the address doesn't go to:
    /// " (evil.example)" for `[otto.de](https://evil.example)`; nil when the label is words or names the same host.
    static func realHostNote(label: String, address: String) -> String? {
        guard let named = labelHost(label), case .open(_, let host) = ask(address) else { return nil }
        let to = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let from = named.hasPrefix("www.") ? String(named.dropFirst(4)) : named
        return to == from ? nil : " (" + host + ")"
    }

    // MARK: Sealed

    /// The only link a drawn answer carries: this scheme, then the address as unpadded base64url. The system has nothing
    /// that opens it, so a right-click's Open Link or Copy Link, or a drag to a browser, carries nothing that opens; the
    /// chat's own tap handler alone unseals it, and asks (`ask`), as the iPhone's `ChatLinks`.
    static let sealedScheme = "x-tafs-answer-link"

    /// The sealed link for `address`.
    static func sealed(_ address: String) -> URL {
        let code = Data(address.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return URL(string: "\(sealedScheme):\(code)") ?? URL(string: "\(sealedScheme):")!
    }

    /// The address a sealed link carries, as written; nil for any other link.
    static func unsealed(_ link: URL) -> String? {
        guard link.scheme?.lowercased() == sealedScheme else { return nil }
        let text = link.absoluteString
        guard let colon = text.firstIndex(of: ":") else { return nil }
        var code = String(text[text.index(after: colon)...]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while code.count % 4 != 0 { code += "=" }
        guard let data = Data(base64Encoded: code), let address = String(data: data, encoding: .utf8), !address.isEmpty else { return nil }
        return address
    }

    // MARK: The host shown

    /// The part of a host someone registered, which is what the owner should read: its last two labels, or three under a
    /// country's second level (`shop.co.uk`) or a host anyone can publish under (`someone.github.io`). An IP address is
    /// itself. As the iPhone's `ChatLinks.registrable`.
    static func registrable(_ host: String) -> String {
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count > 2, !labels.allSatisfy({ Int($0) != nil }) else { return host }
        let secondLevels: Set<String> = ["co", "com", "net", "org", "gov", "edu", "ac", "or", "ne", "go", "gob", "nic", "ltd", "plc", "mil"]
        let n = labels.count
        let shared = sharedSuffixes.contains(labels.suffix(2).joined(separator: "."))
        let take = shared || (labels[n - 1].count == 2 && secondLevels.contains(labels[n - 2])) ? 3 : 2
        return labels.suffix(take).joined(separator: ".")
    }

    /// Hosts under which anyone can publish their own site, so the site is the label before them. As the iPhone's.
    static let sharedSuffixes: Set<String> = [
        "github.io", "gitlab.io", "netlify.app", "vercel.app", "pages.dev", "workers.dev", "web.app", "firebaseapp.com",
        "herokuapp.com", "appspot.com", "blogspot.com", "azurewebsites.net", "cloudfront.net", "amazonaws.com", "glitch.me",
        "onrender.com", "fly.dev", "ngrok.io", "ngrok-free.app", "wordpress.com", "wixsite.com", "myshopify.com",
    ]

    /// An address set apart left to right, so an Arabic, Hebrew or Urdu sentence around it never reorders its parts.
    static func isolated(_ text: String) -> String { "\u{2066}" + text + "\u{2069}" }

    /// The confirm's words: its title, its line with the registrable domain on a line of its own above the whole
    /// address (`evil.example` for `otto.de.evil.example`), and
    /// whether Open is offered. `taf` is the taf whose answer it is; nil in Coach's chat. `pageTurn`: the taf's answer
    /// from a page it read. `live`: Coach's answer still being written.
    static func confirm(_ ask: Ask, taf: String?, pageTurn: Bool = false, live: Bool, words: Words) -> (title: String, message: String, opens: Bool) {
        let mark = "\u{E000}"
        func line(_ key: String, _ values: [String: String] = [:]) -> String {
            words(key, values.merging(["address": mark]) { own, _ in own })
        }
        func placed(_ text: String, _ address: String) -> String {
            text.replacingOccurrences(of: "\u{2068}" + mark + "\u{2069}", with: isolated(address))
                .replacingOccurrences(of: mark, with: isolated(address))
        }
        switch ask {
        case .open(let url, let host):
            let text: String
            if let taf { text = pageTurn ? line("chat.link_confirm_body_taf", ["taf": taf]) : line("chat.link_confirm_body_plain") } else if live { text = line("chat.link_confirm_body_live") } else { text = line("chat.link_confirm_body") }
            return (words("chat.link_confirm_title"), isolated(registrable(host)) + "\n\n" + placed(text, url.absoluteString), true)
        case .blocked(let address):
            return (words("chat.link_blocked_title"), placed(line("chat.link_blocked_body"), address), false)
        case .blockedSelf(let address, let host):
            return (words("chat.link_blocked_title"), isolated(registrable(host)) + "\n\n" + placed(line("chat.link_blocked_self_body"), address), false)
        }
    }
}
