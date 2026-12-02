import Foundation

/// The account's brand kit as tafs cloud reads it (`GET /v1/brand`, kiff/tafs `contracts/brand-kit.json`): the signed kit
/// every mail of the account's tafs draws from, the account's own hosts, the limits as data, and every label and help line
/// in the person's language (Account › Brand). The app keeps no rule of its own:
/// what a field may hold, and the words for it, are tafs cloud's. Every line tafs cloud sends is read through `visible`, as
/// the phones read them; what was signed (`kit_sha256`) is kept as sent.
struct BrandKit: Decodable, Equatable {
    /// The last signed kit, or nil: mail from the account's tafs is plain text until one is signed.
    private(set) var kit: Kit?
    /// tafs cloud sent a kit whose `kit_sha256` doesn't rebuild from its `signed_form`: it isn't drawn as the kit mail
    /// uses, and the screen says it couldn't be read (`read(_:sha256:)`), as the iPhone's read.
    private(set) var kitUnread = false
    /// The hosts that are the account's own, which a link may point at besides a store page.
    let ownHosts: [String]
    let limits: Limits
    let words: Words

    struct Kit: Decodable, Equatable {
        /// The kit's form: 1, links as a list (kept as signed, drawn read-only with `words.reshape`), or 2, links by
        /// named slot (`slots`).
        let shape: Int
        let version: Int
        let name: String
        let signature: String
        let company: Company
        /// The footer line, by language.
        let footer: [String: String]
        let colours: Colours
        /// A shape 1 kit's links, as signed; none for shape 2.
        let links: [Link]
        /// A shape 2 kit's links, by slot; nil for shape 1.
        let slots: Slots?
        /// The logo tafs cloud re-encoded, by its SHA-256, or nil for none.
        let logo: Logo?
        /// The SHA-256 of the signed form (JCS, RFC 8785), as the owner signed it.
        let kitSHA256: String
        /// When it was signed.
        let signedAt: String?

        struct Company: Decodable, Equatable {
            let legalName: String
            let registry: String
            let address: String
            let vat: String
            enum CodingKeys: String, CodingKey { case legalName = "legal_name", registry, address, vat }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                legalName = CallNames.visible(try c.decode(String.self, forKey: .legalName))
                registry = CallNames.visible(try c.decode(String.self, forKey: .registry))
                address = CallNames.visible(try c.decode(String.self, forKey: .address))
                vat = CallNames.visible(try c.decode(String.self, forKey: .vat))
            }
        }
        struct Colours: Decodable, Equatable {
            let accent: String
            let ink: String
        }
        /// A link as signed. Its host is drawn from the signed URL itself, never from what tafs cloud sends beside it, so a
        /// link signed to one site can't be shown as another; tafs cloud's `host_ascii` must say the same, or the kit is unread.
        struct Link: Decodable, Equatable {
            let label: String
            let url: String
            /// The host tafs cloud sent for the URL, in ASCII: checked against the URL, never drawn.
            let sentHostASCII: String
            /// The host the signed URL names, in ASCII and lower case (an IDN reads as its `xn--` form): the one drawn.
            var host: String { URL(string: url)?.host?.lowercased() ?? "" }
            /// Whether tafs cloud's host is the one the signed URL names.
            var hostMatches: Bool { !host.isEmpty && sentHostASCII.lowercased() == host }
            enum CodingKeys: String, CodingKey { case label, url, hostASCII = "host_ascii" }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                label = CallNames.visible(try c.decode(String.self, forKey: .label))
                url = try c.decode(String.self, forKey: .url)
                sentHostASCII = try c.decode(String.self, forKey: .hostASCII)
            }
        }
        /// A shape 2 kit's links by named slot (kiff/tafs `contracts/brand-kit-v2.json`), each absent when empty. Each URL's
        /// host is drawn from the signed URL itself; tafs cloud's `host_ascii` must say the same, or the kit is unread.
        struct Slots: Decodable, Equatable {
            /// A link in a named slot: its signed URL, and the host tafs cloud read from it.
            struct URLSlot: Decodable, Equatable {
                let url: String
                let sentHostASCII: String
                var host: String { URL(string: url)?.host?.lowercased() ?? "" }
                var hostMatches: Bool { !host.isEmpty && sentHostASCII.lowercased() == host }
                enum CodingKeys: String, CodingKey { case url, sentHostASCII = "host_ascii" }
            }
            /// The support address, drawn as text, and the domain tafs cloud read from it.
            struct EmailSlot: Decodable, Equatable {
                let address: String
                let sentHostASCII: String
                /// The address's domain, lower case: what's after its one `@`.
                var domain: String {
                    let parts = address.split(separator: "@", omittingEmptySubsequences: false)
                    return parts.count == 2 ? parts[1].lowercased() : ""
                }
                var hostMatches: Bool { !domain.isEmpty && sentHostASCII.lowercased() == domain }
                enum CodingKeys: String, CodingKey { case address, sentHostASCII = "host_ascii" }
            }
            /// The one link with a label of its own.
            struct OtherSlot: Decodable, Equatable {
                let label: String
                let url: String
                let sentHostASCII: String
                var host: String { URL(string: url)?.host?.lowercased() ?? "" }
                var hostMatches: Bool { !host.isEmpty && sentHostASCII.lowercased() == host }
                enum CodingKeys: String, CodingKey { case label, url, sentHostASCII = "host_ascii" }
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    label = CallNames.visible(try c.decode(String.self, forKey: .label))
                    url = try c.decode(String.self, forKey: .url)
                    sentHostASCII = try c.decode(String.self, forKey: .sentHostASCII)
                }
            }

            var website: URLSlot?
            var privacy: URLSlot?
            var terms: URLSlot?
            var support: URLSlot?
            var supportEmail: EmailSlot?
            var other: OtherSlot?
            enum CodingKeys: String, CodingKey { case website, privacy, terms, support, supportEmail = "support_email", other }

            /// The URL slots, in tafs cloud's slot order, each with its key.
            var urls: [(key: String, slot: URLSlot)] {
                [("website", website), ("privacy", privacy), ("terms", terms), ("support", support)].compactMap { key, slot in slot.map { (key, $0) } }
            }
            /// Every host tafs cloud sent is the one its signed value names.
            var hostsMatch: Bool {
                urls.allSatisfy(\.slot.hostMatches) && (supportEmail?.hostMatches ?? true) && (other?.hostMatches ?? true)
            }
        }

        struct Logo: Decodable, Equatable {
            let sha256: String
            /// The path tafs cloud serves it at, the account's own only.
            let url: String
        }

        enum CodingKeys: String, CodingKey {
            case shape, version, name, signature, company, footer, colours, links, logo, kitSHA256 = "kit_sha256", signed
        }
        enum SignedKeys: String, CodingKey { case at }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decode(Int.self, forKey: .version)
            name = CallNames.visible(try c.decode(String.self, forKey: .name))
            signature = CallNames.visible(try c.decode(String.self, forKey: .signature))
            company = try c.decode(Company.self, forKey: .company)
            footer = try c.decode([String: String].self, forKey: .footer).mapValues(CallNames.visible)
            colours = try c.decode(Colours.self, forKey: .colours)
            shape = try c.decodeIfPresent(Int.self, forKey: .shape) ?? 1
            switch shape {
            case 1:
                links = try c.decode([Link].self, forKey: .links)
                slots = nil
            case 2:
                links = []
                slots = try c.decode(Slots.self, forKey: .links)
            default:
                // A form this app doesn't know is unread (`BrandKit.init`), never drawn half.
                throw DecodingError.dataCorruptedError(forKey: .shape, in: c, debugDescription: "brand kit shape \(shape)")
            }
            logo = try c.decodeIfPresent(Logo.self, forKey: .logo)
            kitSHA256 = try c.decode(String.self, forKey: .kitSHA256)
            let signed = try? c.nestedContainer(keyedBy: SignedKeys.self, forKey: .signed)
            signedAt = (try? signed?.decodeIfPresent(String.self, forKey: .at)) ?? nil
        }
    }

    /// What a kit may hold, checked by tafs cloud and sent as data, so the app checks a file before it uploads it.
    struct Limits: Decodable, Equatable {
        let nameChars: Int
        let signatureChars: Int
        let lineChars: Int
        let linksMax: Int
        let labelChars: Int
        let logo: LogoLimits
        /// The languages a footer line may be written in.
        let languages: [String]

        struct LogoLimits: Decodable, Equatable {
            let types: [String]
            let maxBytes: Int
            let maxPx: Int
            let sourceMaxPx: Int
            enum CodingKeys: String, CodingKey { case types, maxBytes = "max_bytes", maxPx = "max_px", sourceMaxPx = "source_max_px" }

            /// Whether a picked file may be uploaded: one of the types tafs cloud takes, within its bytes. Its pixels are
            /// checked once it's read; tafs cloud checks everything again and says why it refuses.
            func accepts(type: String, bytes: Int) -> Bool { types.contains(type.lowercased()) && bytes > 0 && bytes <= maxBytes }
        }
        enum CodingKeys: String, CodingKey {
            case nameChars = "name_chars", signatureChars = "signature_chars", lineChars = "line_chars", linksMax = "links_max"
            case labelChars = "label_chars", logo, languages
        }
    }

    /// tafs cloud's words for the screen, in the person's language: the app writes none of its own.
    struct Words: Decodable, Equatable {
        let title: String
        /// What the screen says when no kit is signed yet.
        let none: String
        /// Each field's label, by its key (`name`, `signature`, `legal_name`, …).
        let fields: [String: String]
        /// Help lines, by field, and `sign` for what signing does.
        let help: [String: String]
        /// The screen's buttons, by what they do (`edit`, `check`, `logo_add`, `link_add`, …). One that isn't sent isn't drawn.
        let actions: [String: String]
        /// The sign sheet's heading, and its lines over the footers and the links signed.
        let signHeading: String?
        let signFooters: String?
        let signHosts: String?
        /// What the screen says when a kit came that can't be shown as signed (`BrandKit.kitUnread`).
        let unread: String?
        /// What the screen says when a check came back that this Mac can't rebuild (`BrandCheck.read`): nothing was signed.
        let checkUnread: String?
        /// Where each field shows in the mail, by field (`name`, `signature`, `company`, `footer`, `accent`, `ink`,
        /// `logo`, `links`), and by slot in `whereSlots`: drawn under each, as Stripe says where each part shows.
        var whereShown: [String: String] = [:]
        var whereSlots: [String: String] = [:]
        /// Each named link slot's name ("Website", "Privacy policy", …), by its key.
        var slots: [String: String] = [:]
        /// The preview's heading and its note that nothing is sent or kept.
        var previewTitle: String? = nil
        var previewNote: String? = nil
        /// What a shape 1 kit, signed in the earlier form, says above it: sign it again to use the new fields.
        var reshape: String? = nil
        enum CodingKeys: String, CodingKey {
            case title, none, fields, help, actions, signHeading = "sign_heading", signFooters = "sign_footers", signHosts = "sign_hosts", unread
            case checkUnread = "check_unread", whereShown = "where", slots, preview, reshape
        }
        private struct Preview: Decodable { var title: String?; var note: String? }
        /// `where`: a line per field, and `slots`, a line per slot.
        private struct Where: Decodable {
            var lines: [String: String] = [:]
            var slots: [String: String] = [:]
            struct Key: CodingKey {
                var stringValue: String
                var intValue: Int? { nil }
                init?(stringValue: String) { self.stringValue = stringValue }
                init?(intValue: Int) { nil }
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Key.self)
                for key in c.allKeys {
                    if key.stringValue == "slots" {
                        slots = ((try? c.decode([String: String].self, forKey: key)) ?? [:]).compactMapValues(brandLine)
                    } else if let line = brandLine((try? c.decode(String.self, forKey: key)) ?? nil) {
                        lines[key.stringValue] = line
                    }
                }
            }
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = CallNames.visible(try c.decode(String.self, forKey: .title))
            none = CallNames.visible(try c.decode(String.self, forKey: .none))
            fields = try c.decode([String: String].self, forKey: .fields).mapValues(CallNames.visible)
            help = ((try? c.decodeIfPresent([String: String].self, forKey: .help)) ?? nil)?.mapValues(CallNames.visible) ?? [:]
            // Read leniently: a word that isn't a line is none, and that button or line isn't drawn.
            actions = (((try? c.decodeIfPresent([String: String].self, forKey: .actions)) ?? nil) ?? [:]).compactMapValues(brandLine)
            func line(_ key: CodingKeys) -> String? { brandLine((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) }
            signHeading = line(.signHeading)
            signFooters = line(.signFooters)
            signHosts = line(.signHosts)
            unread = line(.unread)
            checkUnread = line(.checkUnread)
            let shown = (try? c.decodeIfPresent(Where.self, forKey: .whereShown)) ?? nil
            whereShown = shown?.lines ?? [:]
            whereSlots = shown?.slots ?? [:]
            slots = (((try? c.decodeIfPresent([String: String].self, forKey: .slots)) ?? nil) ?? [:]).compactMapValues(brandLine)
            let preview = (try? c.decodeIfPresent(Preview.self, forKey: .preview)) ?? nil
            previewTitle = brandLine(preview?.title)
            previewNote = brandLine(preview?.note)
            reshape = line(.reshape)
        }
    }

    enum CodingKeys: String, CodingKey { case kit, ownHosts = "own_hosts", limits, words }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A kit this app can't decode (a later shape, say, with its links as named slots) is unread, never the page:
        // the screen says mail still uses the last one signed, and draws none of it.
        if (try? c.decodeNil(forKey: .kit)) ?? true {
            kit = nil
        } else if let read = try? c.decode(Kit.self, forKey: .kit) {
            kit = read
        } else {
            kit = nil
            kitUnread = true
        }
        ownHosts = try c.decode([String].self, forKey: .ownHosts).map(CallNames.visible)
        limits = try c.decode(Limits.self, forKey: .limits)
        words = try c.decode(Words.self, forKey: .words)
    }

    /// Reads tafs cloud's answer, and keeps its kit only when what the screen draws is what was signed:
    /// - `kit_sha256` is the SHA-256 of `signed_form`'s JCS form (RFC 8785), the bytes the owner signed;
    /// - the kit's own name, signature, company, footer, colours, links (label and URL) and logo hash, as sent, are
    ///   exactly `signed_form`'s, so no member drawn can differ from a signed one;
    /// - each link's host, as tafs cloud sent it, is the one its signed URL names (the host drawn is the URL's own);
    /// - and no signed line holds a direction character, which `visible` would take out of what's drawn.
    /// Anything else is unread, never the kit. SHA-256 is given, as Commerce's, so Core builds without CryptoKit.
    static func read(_ answer: Data, sha256: (Data) -> Data) throws -> BrandKit {
        var read = try AccountClient.decoder.decode(BrandKit.self, from: answer)
        guard let kit = read.kit else { return read }
        let sent: JCS.Value? = (try? JCS.parse(answer))?["kit"]
        let form = sent?["signed_form"]
        let rebuilt = form
            .flatMap { try? JCS.canonical($0) }
            .map { sha256($0).map { String(format: "%02x", $0) }.joined() }
        let drawnForm = drawn(sent)
        if rebuilt != kit.kitSHA256.lowercased() || form == nil || drawnForm != form
            || !kit.links.allSatisfy(\.hostMatches) || !(kit.slots?.hostsMatch ?? true)
            || !lines(drawnForm).allSatisfy({ CallNames.visible($0) == $0 }) {
            read.kit = nil
            read.kitUnread = true
        }
        return read
    }

    /// Every line in a value, so a signed line that `visible` would change (a direction character in it) makes the kit
    /// unread, as the iPhone's read: the screen never shows a line other than the one signed.
    private static func lines(_ value: JCS.Value?) -> [String] {
        switch value {
        case .string(let s)?: return [s]
        case .array(let a)?: return a.flatMap { lines($0) }
        case .object(let o)?: return o.values.flatMap { lines($0) }
        default: return []
        }
    }

    /// The members the screen draws, as tafs cloud sent them, in `signed_form`'s shape: a link's label and URL only, or in
    /// shape 2 each slot's URL or address (its hosts are tafs cloud's reading of them), and the logo by its hash, "" for
    /// none. Nil when one is missing.
    private static func drawn(_ kit: JCS.Value?) -> JCS.Value? {
        guard let kit, let name = kit["name"], let signature = kit["signature"], let company = kit["company"],
              let footer = kit["footer"], let colours = kit["colours"], let sentLinks = kit["links"] else { return nil }
        let logo: JCS.Value = kit["logo"]?["sha256"] ?? .string("")
        let links: JCS.Value
        switch sentLinks {
        case .array(let list):
            // Shape 1: each link's label and URL.
            links = .array(list.map { .object(["label": $0["label"] ?? .null, "url": $0["url"] ?? .null]) })
        case .object(let slots):
            // Shape 2: each slot's URL, the support address, and the other link's label and URL, as signed.
            var drawn: [String: JCS.Value] = [:]
            for (key, slot) in slots {
                switch key {
                case "support_email": drawn[key] = slot["address"] ?? .null
                case "other": drawn[key] = .object(["label": slot["label"] ?? .null, "url": slot["url"] ?? .null])
                default: drawn[key] = slot["url"] ?? .null
                }
            }
            links = .object(drawn)
        default:
            return nil
        }
        return .object(["name": name, "signature": signature, "company": company, "footer": footer, "colours": colours,
                        "links": links, "logo_sha256": logo])
    }
}

extension CloudClient {
    /// The account's brand kit, its limits and its words (`GET /v1/brand`), for Account › Brand. Its kit is kept only when
    /// its hash rebuilds from what was signed (`BrandKit.read`).
    func brand(sha256: (Data) -> Data) async throws -> BrandKit {
        let body = try await read("/v1/brand")
        do { return try BrandKit.read(body, sha256: sha256) } catch { throw KIFFError.unreadable }
    }
}

/// A word from tafs cloud as the screen draws it: no direction character, and blank only after that, so a value of nothing
/// but marks is no word, and its button or line isn't drawn.
private func brandLine(_ value: String?) -> String? {
    guard let value else { return nil }
    let clean = CallNames.visible(value)
    return clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clean
}
