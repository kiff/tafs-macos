import Foundation

extension BrandKit {
    /// A kit's fields as the edit screen holds them, in `signed_form`'s shape 2 (kiff/tafs `contracts/brand-kit-v2-check.json`):
    /// what's sent to be checked, and what a check's signed form must be read back as before it's drawn. Its links are
    /// named slots, each absent when empty. The app checks none of their rules: tafs cloud trims, lower-cases the colours
    /// and the support address's domain, drops an empty footer line, and says why it refuses.
    struct Fields: Equatable {
        var name = ""
        var signature = ""
        var legalName = ""
        var registry = ""
        var address = ""
        var vat = ""
        /// The footer line, by language.
        var footer: [String: String] = [:]
        var accent = ""
        var ink = ""
        /// The named link slots, each "" when empty.
        var website = ""
        var privacy = ""
        var terms = ""
        var support = ""
        var supportEmail = ""
        var otherLabel = ""
        var otherURL = ""
        /// The logo tafs cloud keeps, by its SHA-256, or "" for none.
        var logoSHA256 = ""

        /// The URL slots' keys, in tafs cloud's slot order.
        static let urlSlots = ["website", "privacy", "terms", "support"]

        init() {}

        /// The fields of a kit as it was signed, to edit from. A shape 1 kit's list of links has no slots to go in, so
        /// they start empty, and the kit is signed again in the new form.
        init(_ kit: Kit) {
            name = kit.name
            signature = kit.signature
            legalName = kit.company.legalName
            registry = kit.company.registry
            address = kit.company.address
            vat = kit.company.vat
            footer = kit.footer
            accent = kit.colours.accent
            ink = kit.colours.ink
            if let slots = kit.slots {
                website = slots.website?.url ?? ""
                privacy = slots.privacy?.url ?? ""
                terms = slots.terms?.url ?? ""
                support = slots.support?.url ?? ""
                supportEmail = slots.supportEmail?.address ?? ""
                otherLabel = slots.other?.label ?? ""
                otherURL = slots.other?.url ?? ""
            }
            logoSHA256 = kit.logo?.sha256 ?? ""
        }

        /// The fields read from a signed form: every member it must hold, each a string, its links as named slots, and
        /// nothing more; nil for any other shape, so a check's form is never drawn with a member missing or one the
        /// sheet doesn't show.
        init?(_ form: JCS.Value) {
            guard let name = form["name"]?.string, let signature = form["signature"]?.string, let company = form["company"],
                  let legal = company["legal_name"]?.string, let registry = company["registry"]?.string,
                  let address = company["address"]?.string, let vat = company["vat"]?.string,
                  case .object(let footer)? = form["footer"], let accent = form["colours"]?["accent"]?.string,
                  let ink = form["colours"]?["ink"]?.string, case .object(let links)? = form["links"],
                  let logo = form["logo_sha256"]?.string else { return nil }
            var lines: [String: String] = [:]
            for (language, line) in footer {
                guard let line = line.string else { return nil }
                lines[language] = line
            }
            func slot(_ key: String) -> String? {
                guard let value = links[key] else { return "" }
                return value.string
            }
            guard let website = slot("website"), let privacy = slot("privacy"), let terms = slot("terms"),
                  let support = slot("support"), let email = slot("support_email") else { return nil }
            var otherLabel = "", otherURL = ""
            if let other = links["other"] {
                guard let label = other["label"]?.string, let url = other["url"]?.string else { return nil }
                otherLabel = label
                otherURL = url
            }
            self.name = name
            self.signature = signature
            legalName = legal
            self.registry = registry
            self.address = address
            self.vat = vat
            self.footer = lines
            self.accent = accent
            self.ink = ink
            self.website = website
            self.privacy = privacy
            self.terms = terms
            self.support = support
            supportEmail = email
            self.otherLabel = otherLabel
            self.otherURL = otherURL
            logoSHA256 = logo
            // An empty slot is absent in tafs cloud's form, so one sent as "" isn't this form.
            guard value == form else { return nil }
        }

        /// The URL in a URL slot, by its key.
        func url(_ slot: String) -> String {
            switch slot {
            case "website": return website
            case "privacy": return privacy
            case "terms": return terms
            case "support": return support
            default: return ""
            }
        }

        /// The fields as `signed_form`'s object, which tafs cloud checks and hashes: each slot only when it has a value.
        var value: JCS.Value {
            var links: [String: JCS.Value] = [:]
            for key in Self.urlSlots where !url(key).isEmpty { links[key] = .string(url(key)) }
            if !supportEmail.isEmpty { links["support_email"] = .string(supportEmail) }
            if !otherLabel.isEmpty || !otherURL.isEmpty {
                links["other"] = .object(["label": .string(otherLabel), "url": .string(otherURL)])
            }
            return .object([
                "name": .string(name),
                "signature": .string(signature),
                "company": .object(["legal_name": .string(legalName), "registry": .string(registry),
                                    "address": .string(address), "vat": .string(vat)]),
                "footer": .object(footer.mapValues { .string($0) }),
                "colours": .object(["accent": .string(accent), "ink": .string(ink)]),
                "links": .object(links),
                "logo_sha256": .string(logoSHA256),
            ])
        }

        /// Every line the sign sheet draws.
        var lines: [String] {
            [name, signature, legalName, registry, address, vat, accent, ink, logoSHA256, website, privacy, terms, support,
             supportEmail, otherLabel, otherURL] + footer.keys + footer.values
        }

        /// The hosts the links name, as tafs cloud names them in its prompt: each URL slot's own host (https only), then
        /// the support address's domain, then the other link's host, in ASCII and lower case, once each, in slot order.
        /// Nil when a filled slot names none, so its check is never signed.
        var hosts: [String]? {
            func host(_ value: String) -> String? {
                guard let url = URL(string: value), url.scheme == "https", let host = url.host?.lowercased(), !host.isEmpty else { return nil }
                return host
            }
            var found: [String] = []
            func add(_ host: String) { if !found.contains(host) { found.append(host) } }
            for key in Self.urlSlots where !url(key).isEmpty {
                guard let h = host(url(key)) else { return nil }
                add(h)
            }
            if !supportEmail.isEmpty {
                let parts = supportEmail.split(separator: "@", omittingEmptySubsequences: false)
                guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
                add(parts[1].lowercased())
            }
            if !otherURL.isEmpty {
                guard let h = host(otherURL) else { return nil }
                add(h)
            }
            return found
        }
    }
}

/// tafs cloud's check of a kit before it's signed (`POST /v1/brand/check`, kiff/tafs `contracts/brand-kit-v2-check.json`),
/// never kept: the form it would sign, as it normalised it, that form's exact JCS bytes and their SHA-256, the hosts and
/// the prompt the key is asked with. The sign sheet draws `fields`, the form itself, never what was typed, so what's
/// drawn is what's signed; and the Mac signs only a check it rebuilt here (`read`).
struct BrandCheck: Equatable {
    /// The form to sign, as tafs cloud normalised it.
    let fields: BrandKit.Fields
    /// Its JCS form (RFC 8785), exactly as tafs cloud hashed it.
    let jcs: Data
    /// The SHA-256 of `jcs`, in lower-case hex: what signing names.
    let kitSHA256: String
    /// The hosts the kit's links name, in ASCII: each its signed URL's own.
    let hostsASCII: [String]
    /// tafs cloud's line the key is asked with, in the person's language.
    let prompt: String

    /// A check the Mac may sign, or nil. Each of these must hold, or it's never drawn nor signed:
    /// - `signed_form` reads as a kit's fields, every member a string and nothing more (`BrandKit.Fields`);
    /// - `jcs` is that form's JCS form, byte for byte, and `kit_sha256` is the SHA-256 of those bytes;
    /// - `hosts_ascii` are exactly the hosts the form's links name, in order, so the sheet shows no host but a signed one;
    /// - no line of the form, nor the prompt, holds a character `visible` would take out (tafs cloud refuses them);
    /// - the prompt names the sender and every host, so the key isn't asked over another kit's words.
    /// SHA-256 is given, as `BrandKit.read`'s, so Core builds without CryptoKit.
    static func read(_ answer: Data, sha256: (Data) -> Data) -> BrandCheck? {
        guard let sent = try? JCS.parse(answer), let form = sent["signed_form"], let fields = BrandKit.Fields(form),
              let jcs = sent["jcs"]?.string, let bytes = try? JCS.canonical(form), Data(jcs.utf8) == bytes,
              let sha = sent["kit_sha256"]?.string, sha == sha256(bytes).map({ String(format: "%02x", $0) }).joined(),
              let hosts = sent["hosts_ascii"]?.array?.map(\.string), let prompt = sent["prompt"]?.string,
              let signed = fields.hosts, hosts == signed.map(Optional.some),
              (fields.lines + [prompt]).allSatisfy({ CallNames.visible($0) == $0 }),
              !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, prompt.contains(fields.name),
              signed.allSatisfy(prompt.contains) else { return nil }
        return BrandCheck(fields: fields, jcs: bytes, kitSHA256: sha, hostsASCII: signed, prompt: prompt)
    }

    /// The signing request's body (`PUT /v1/brand`): the form's members exactly as checked, at the top level with no
    /// wrapper, and `kit_sha256` beside them, as tafs cloud reads it (`kitFieldsOf` on the body itself). tafs cloud hashes
    /// the fields again and refuses a kit that changed since (`brand_changed`); its normalising is the same twice, so the
    /// checked form is the one stored.
    var signBody: Data {
        // `fields.value` rebuilt the check's form (`BrandKit.Fields.init?`), whose JCS form was made in `read`.
        guard case .object(var members) = fields.value else { return Data() }
        members["kit_sha256"] = .string(kitSHA256)
        return (try? JCS.canonical(.object(members))) ?? Data()
    }
}

extension CloudClient {
    /// Checks the fields as typed (`POST /v1/brand/check`), sent as their JCS bytes. A field tafs cloud refuses throws
    /// `CloudRefusal`, with its words (`brand_*`, kiff/tafs `contracts/brand-kit-refused.json`); a check the Mac can't
    /// rebuild is unreadable (`BrandCheck.read`), never signed.
    func brandCheck(_ fields: BrandKit.Fields, sha256: (Data) -> Data) async throws -> BrandCheck {
        let headers = ["Authorization": "Bearer \(session.accessToken)", "Accept": "application/json", "Content-Type": "application/json",
                       "Accept-Language": language, "User-Agent": "tafs-macos", "X-Tafs-App": CloudClient.app()]
        let body = try JCS.canonical(fields.value)
        let (status, answer) = try await transport.send(HTTPRequest(method: "POST", path: "/v1/brand/check", headers: headers, body: body))
        guard (200..<300).contains(status) else { throw CloudRefusal(status: status, body: answer) }
        guard let check = BrandCheck.read(answer, sha256: sha256) else { throw KIFFError.unreadable }
        return check
    }
}

/// tafs cloud's preview of a draft (`POST /v1/brand/preview`): the draft through the same mail as real mail, as HTML,
/// never sent or kept. The Mac draws it in a view with no script and no network (`BrandPreviewView`), so what it holds
/// can't run or reach anything; its logo is inlined by tafs cloud as `data:`.
struct BrandPreview: Equatable {
    /// A support reply, as KIFF's support mail would draw it.
    let replyHTML: String
    /// A mail to the owner, as tafs would draw it.
    let ownerHTML: String?

    /// Read from the preview's answer; nil without a reply's HTML.
    static func read(_ answer: Data) -> BrandPreview? {
        guard let sent = try? JCS.parse(answer), let reply = sent["reply"]?["html"]?.string, !reply.isEmpty else { return nil }
        return BrandPreview(replyHTML: reply, ownerHTML: sent["owner"]?["html"]?.string)
    }
}

extension CloudClient {
    /// The draft rendered as mail (`POST /v1/brand/preview`), sent as its JCS bytes, as `/check` is. A field tafs cloud
    /// refuses throws `CloudRefusal` with its words; an answer without a reply's HTML is unreadable.
    func brandPreview(_ fields: BrandKit.Fields) async throws -> BrandPreview {
        let headers = ["Authorization": "Bearer \(session.accessToken)", "Accept": "application/json", "Content-Type": "application/json",
                       "Accept-Language": language, "User-Agent": "tafs-macos", "X-Tafs-App": CloudClient.app()]
        let body = try JCS.canonical(fields.value)
        let (status, answer) = try await transport.send(HTTPRequest(method: "POST", path: "/v1/brand/preview", headers: headers, body: body))
        guard (200..<300).contains(status) else { throw CloudRefusal(status: status, body: answer) }
        guard let preview = BrandPreview.read(answer) else { throw KIFFError.unreadable }
        return preview
    }
}
