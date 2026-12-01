import Foundation

/// The account's brand kit as tafs cloud reads it (`GET /v1/brand`, kiff/tafs `contracts/brand-kit.json`): the signed kit
/// every mail of the account's tafs draws from, the account's own hosts, the limits as data, and every label and help line
/// in the person's language (Account › Brand, kiff/work `design/brand-kit-and-skills.md`). The app keeps no rule of its own:
/// what a field may hold, and the words for it, are tafs cloud's. Every line tafs cloud sends is read through `visible`, as
/// the phones read them; what was signed (`kit_sha256`) is kept as sent.
struct BrandKit: Decodable, Equatable {
    /// The last signed kit, or nil: mail from the account's tafs is plain text until one is signed.
    let kit: Kit?
    /// The hosts that are the account's own, which a link may point at besides a store page.
    let ownHosts: [String]
    let limits: Limits
    let words: Words

    struct Kit: Decodable, Equatable {
        let version: Int
        let name: String
        let signature: String
        let company: Company
        /// The footer line, by language.
        let footer: [String: String]
        let colours: Colours
        let links: [Link]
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
        }
        struct Colours: Decodable, Equatable {
            let accent: String
            let ink: String
        }
        /// A link as signed, its host in ASCII and as people read it (an IDN's Unicode form).
        struct Link: Decodable, Equatable {
            let label: String
            let url: String
            let hostASCII: String
            let host: String
            enum CodingKeys: String, CodingKey { case label, url, hostASCII = "host_ascii", host }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                label = CallNames.visible(try c.decode(String.self, forKey: .label))
                url = try c.decode(String.self, forKey: .url)
                hostASCII = try c.decode(String.self, forKey: .hostASCII)
                host = CallNames.visible(try c.decode(String.self, forKey: .host))
            }
        }
        struct Logo: Decodable, Equatable {
            let sha256: String
            /// The path tafs cloud serves it at, the account's own only.
            let url: String
        }

        enum CodingKeys: String, CodingKey {
            case version, name, signature, company, footer, colours, links, logo, kitSHA256 = "kit_sha256", signed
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
            links = try c.decode([Link].self, forKey: .links)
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
        enum CodingKeys: String, CodingKey { case title, none, fields, help }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = CallNames.visible(try c.decode(String.self, forKey: .title))
            none = CallNames.visible(try c.decode(String.self, forKey: .none))
            fields = try c.decode([String: String].self, forKey: .fields).mapValues(CallNames.visible)
            help = ((try? c.decodeIfPresent([String: String].self, forKey: .help)) ?? nil)?.mapValues(CallNames.visible) ?? [:]
        }
    }

    enum CodingKeys: String, CodingKey { case kit, ownHosts = "own_hosts", limits, words }
}

extension CloudClient {
    /// The account's brand kit, its limits and its words (`GET /v1/brand`), for Account › Brand.
    func brand() async throws -> BrandKit { try await get("/v1/brand") }
}
