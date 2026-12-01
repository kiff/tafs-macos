import Foundation

extension BrandKit {
    /// A kit's fields as the edit screen holds them, in `signed_form`'s shape (kiff/tafs `contracts/brand-kit-check.json`):
    /// what's sent to be checked, and what a check's signed form must be read back as before it's drawn. The app checks
    /// none of their rules: tafs cloud trims, lower-cases the colours, drops an empty footer line and says why it refuses.
    struct Fields: Equatable {
        struct Link: Equatable {
            var label: String
            var url: String
        }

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
        var links: [Link] = []
        /// The logo tafs cloud keeps, by its SHA-256, or "" for none.
        var logoSHA256 = ""

        init() {}

        /// The fields of a kit as it was signed, to edit from.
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
            links = kit.links.map { Link(label: $0.label, url: $0.url) }
            logoSHA256 = kit.logo?.sha256 ?? ""
        }

        /// The fields read from a signed form: every member it must hold, each a string, and nothing more; nil for any
        /// other shape, so a check's form is never drawn with a member missing or one the sheet doesn't show.
        init?(_ form: JCS.Value) {
            guard let name = form["name"]?.string, let signature = form["signature"]?.string, let company = form["company"],
                  let legal = company["legal_name"]?.string, let registry = company["registry"]?.string,
                  let address = company["address"]?.string, let vat = company["vat"]?.string,
                  case .object(let footer)? = form["footer"], let accent = form["colours"]?["accent"]?.string,
                  let ink = form["colours"]?["ink"]?.string, let links = form["links"]?.array,
                  let logo = form["logo_sha256"]?.string else { return nil }
            var lines: [String: String] = [:]
            for (language, line) in footer {
                guard let line = line.string else { return nil }
                lines[language] = line
            }
            var read: [Link] = []
            for link in links {
                guard let label = link["label"]?.string, let url = link["url"]?.string else { return nil }
                read.append(Link(label: label, url: url))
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
            self.links = read
            logoSHA256 = logo
            guard value == form else { return nil }
        }

        /// The fields as `signed_form`'s object, which tafs cloud checks and hashes.
        var value: JCS.Value {
            .object([
                "name": .string(name),
                "signature": .string(signature),
                "company": .object(["legal_name": .string(legalName), "registry": .string(registry),
                                    "address": .string(address), "vat": .string(vat)]),
                "footer": .object(footer.mapValues { .string($0) }),
                "colours": .object(["accent": .string(accent), "ink": .string(ink)]),
                "links": .array(links.map { .object(["label": .string($0.label), "url": .string($0.url)]) }),
                "logo_sha256": .string(logoSHA256),
            ])
        }

        /// Every line the sign sheet draws.
        var lines: [String] {
            [name, signature, legalName, registry, address, vat, accent, ink, logoSHA256]
                + footer.keys + footer.values + links.flatMap { [$0.label, $0.url] }
        }

        /// The hosts the links name, as tafs cloud names them in its prompt: each signed URL's own host, https only, in
        /// ASCII and lower case, once each, in the links' order. Nil when a link has none, so its check is never signed.
        var hosts: [String]? {
            var hosts: [String] = []
            for link in links {
                guard let url = URL(string: link.url), url.scheme == "https", let host = url.host?.lowercased(), !host.isEmpty else { return nil }
                if !hosts.contains(host) { hosts.append(host) }
            }
            return hosts
        }
    }
}

/// tafs cloud's check of a kit before it's signed (`POST /v1/brand/check`, kiff/tafs `contracts/brand-kit-check.json`),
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
                       "Accept-Language": language, "User-Agent": "tafs-macos"]
        let body = try JCS.canonical(fields.value)
        let (status, answer) = try await transport.send(HTTPRequest(method: "POST", path: "/v1/brand/check", headers: headers, body: body))
        guard (200..<300).contains(status) else { throw CloudRefusal(status: status, body: answer) }
        guard let check = BrandCheck.read(answer, sha256: sha256) else { throw KIFFError.unreadable }
        return check
    }
}
