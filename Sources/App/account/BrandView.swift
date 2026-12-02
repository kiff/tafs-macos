import CryptoKit
import SwiftUI

/// Account › Brand: the account's brand kit, as tafs cloud reads it (`GET /v1/brand`), kept only when what's drawn is what
/// was signed (`BrandKit.read`). Every word on it is tafs cloud's; the app writes none of its own. This page shows the
/// signed kit; Change opens the edit form (`BrandEditForm`), and Check and sign opens the sign sheet (`BrandSignSheet`).
@MainActor
final class BrandModel: ObservableObject {
    /// The last read, nil until the first one comes: Account shows no row before it.
    @Published private(set) var brand: BrandKit?
    /// Why the last read failed, in the app's words; what was shown stays.
    @Published private(set) var error: String?
    /// The fields being changed, nil while the signed kit is only shown.
    @Published var draft: BrandKit.Fields?
    /// The check tafs cloud gave for the draft, rebuilt here (`BrandCheck.read`): the sign sheet draws it.
    @Published var check: BrandCheck?
    /// Why the last check, upload or signature didn't go: tafs cloud's words, or the app's.
    @Published private(set) var problem: String?
    /// A check, an upload or a signature is under way.
    @Published private(set) var busy = false
    /// Signs one act on this Mac's security key or passkey, named in its sheet; nil on a Mac without one, where the
    /// kit can't be signed here.
    var approveWithKey: ((KeyAct, String) async throws -> Data)?
    private let read: () async throws -> BrandKit
    private let checking: (BrandKit.Fields) async throws -> BrandCheck
    private let uploading: (Data) async throws -> String
    private let logo: (String) async throws -> Data?
    private let previewing: (BrandKit.Fields) async throws -> BrandPreview
    /// The draft as mail, from tafs cloud (`POST /v1/brand/preview`); the last one that came, until the next.
    @Published private(set) var preview: BrandPreview?

    init(read: @escaping () async throws -> BrandKit,
         check: @escaping (BrandKit.Fields) async throws -> BrandCheck = { _ in throw KIFFError.unreadable },
         upload: @escaping (Data) async throws -> String = { _ in throw KIFFError.unreadable },
         logo: @escaping (String) async throws -> Data? = { _ in nil },
         preview: @escaping (BrandKit.Fields) async throws -> BrandPreview = { _ in throw KIFFError.unreadable }) {
        self.read = read
        checking = check
        uploading = upload
        self.logo = logo
        previewing = preview
    }

    /// Asks tafs cloud for the draft as mail. A draft it refuses keeps the last preview: Check and sign says why.
    func refreshPreview() async {
        guard let draft else { return }
        if let fresh = try? await previewing(draft), self.draft == draft { preview = fresh }
    }

    convenience init(cloud: CloudClient) {
        let sha256: (Data) -> Data = { Data(SHA256.hash(data: $0)) }
        self.init(read: { try await cloud.brand(sha256: sha256) },
                  check: { try await cloud.brandCheck($0, sha256: sha256) },
                  upload: { try await cloud.uploadBrandLogo($0) },
                  logo: { try await cloud.brandLogo($0, hash: sha256) },
                  preview: { try await cloud.brandPreview($0) })
    }

    /// Opens the form on the kit as signed, or on empty fields when none is.
    func edit() {
        draft = brand?.kit.map(BrandKit.Fields.init) ?? BrandKit.Fields()
        problem = nil
    }

    func cancel() {
        draft = nil
        preview = nil
        check = nil
        problem = nil
    }

    /// Checks the draft with tafs cloud. A refused field says tafs cloud's words; a check this Mac can't rebuild says
    /// `check_unread` and opens nothing, so nothing is signed.
    func checkDraft() async {
        guard let draft, !busy else { return }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            check = try await checking(draft)
        } catch KIFFError.unreadable {
            problem = brand?.words.checkUnread ?? Words.app("common.could_not_read_why", ["what": brand?.words.title ?? "", "why": NeedsYouModel.why(KIFFError.unreadable)])
        } catch {
            problem = NeedsYouModel.why(error)
        }
    }

    /// Uploads a picked logo; the draft takes the hash tafs cloud gave the logo it drew again.
    func uploadLogo(_ data: Data) async {
        guard draft != nil, !busy else { return }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            draft?.logoSHA256 = try await uploading(data)
        } catch {
            problem = NeedsYouModel.why(error)
        }
    }

    /// The logo named by a signed hash, read from its own path and verified; nil when it can't be.
    func logoBytes(_ sha256: String) async -> Data? {
        try? await logo(sha256)
    }

    /// Signs the checked kit on this Mac's key or passkey, under tafs cloud's prompt. Closed, it sends nothing; on
    /// "Approve on your phone instead" or a refusal, it says why. Signed, the kit is read again and the form closes.
    func sign() async -> Bool {
        guard let check, !busy else { return false }
        // With no security key here, a kit is signed only once one is added: this Mac has nothing else that signs it.
        guard let approveWithKey else {
            problem = Words.app("approval.security_key.add_title")
            return false
        }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            _ = try await approveWithKey(.signBrand(check), check.prompt)
        } catch is CancellationError {
            return false
        } catch {
            problem = NeedsYouModel.why(error)
            return false
        }
        self.check = nil
        draft = nil
        preview = nil
        await load()
        return true
    }

    func load() async {
        do {
            brand = try await read()
            error = nil
        } catch {
            // A read that fails keeps what was shown, and says why.
            self.error = Words.app("common.could_not_read_why", ["what": brand?.words.title ?? "", "why": NeedsYouModel.why(error)])
        }
    }
}

struct BrandView: View {
    @ObservedObject var model: BrandModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let brand = model.brand {
                    Text(verbatim: brand.words.title).font(Theme.display(26)).foregroundColor(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let error = model.error {
                        Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no)
                    }
                    if model.draft != nil {
                        BrandEditForm(model: model, words: brand.words, limits: brand.limits)
                        BrandPreviewPanel(model: model, words: brand.words)
                    } else if brand.kitUnread {
                        // A kit came that can't be shown as signed: tafs cloud's words say mail keeps the last one signed.
                        Text(verbatim: brand.words.unread ?? brand.words.none).font(.system(size: 14)).foregroundColor(Theme.amberText)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("brand.unread")
                    } else if let kit = brand.kit {
                        kitPanel(kit, words: brand.words)
                    } else {
                        Text(verbatim: brand.words.none).font(.system(size: 14)).foregroundColor(Theme.soft)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("brand.none")
                    }
                    // Change opens the form on the kit as signed. A kit shown as unread isn't changed from here: the
                    // form would start from fields this Mac couldn't read.
                    if model.draft == nil, !brand.kitUnread, let edit = brand.words.actions["edit"] {
                        Button(edit) { model.edit() }
                            .buttonStyle(OutlineButtonStyle())
                            .accessibilityIdentifier("brand.change")
                    }
                } else if let error = model.error {
                    Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no)
                }
            }
            .padding(Look.inset)
            .pageColumn(.reading)
        }
        .background(Theme.background)
        .task { await model.load() }
        // The sign sheet opens only on a check this Mac rebuilt (`BrandCheck.read`).
        .sheet(isPresented: Binding(get: { model.check != nil }, set: { if !$0 { model.check = nil } })) {
            if let check = model.check, let words = model.brand?.words {
                BrandSignSheet(model: model, check: check, words: words)
            }
        }
    }

    /// The signed kit, each field under tafs cloud's label for it.
    private func kitPanel(_ kit: BrandKit.Kit, words: BrandKit.Words) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            // A kit signed in the earlier form is shown as signed, with tafs cloud's line to sign it again.
            if kit.shape == 1, let reshape = words.reshape {
                Text(verbatim: reshape).font(.system(size: 13)).foregroundColor(Theme.amberText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("brand.reshape")
            }
            Group {
                field(words.fields["name"], kit.name)
                field(words.fields["signature"], kit.signature)
                field(words.fields["legal_name"], kit.company.legalName)
                field(words.fields["registry"], kit.company.registry)
                field(words.fields["address"], kit.company.address)
                field(words.fields["vat"], kit.company.vat)
            }
            footers(kit, label: words.fields["footer"])
            colours(kit, accent: words.fields["accent"], ink: words.fields["ink"])
            links(kit, label: words.fields["links"])
            slots(kit, words: words)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .accessibilityIdentifier("brand.kit")
    }

    /// One field under its label; a field tafs cloud gives no label, or an empty value, isn't drawn.
    @ViewBuilder private func field(_ label: String?, _ value: String) -> some View {
        if let label, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                Text(verbatim: value).font(.system(size: 14)).foregroundColor(Theme.ink).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The footer line, by language, in the order of the languages tafs cloud lists.
    @ViewBuilder private func footers(_ kit: BrandKit.Kit, label: String?) -> some View {
        if let label, !kit.footer.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                ForEach(kit.footer.keys.sorted(), id: \.self) { language in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: language).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.dim)
                        Text(verbatim: kit.footer[language] ?? "").font(.system(size: 14)).foregroundColor(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// The two colours, each a swatch beside its value.
    @ViewBuilder private func colours(_ kit: BrandKit.Kit, accent: String?, ink: String?) -> some View {
        HStack(spacing: 24) {
            if let accent { swatch(accent, kit.colours.accent) }
            if let ink { swatch(ink, kit.colours.ink) }
        }
    }

    private func swatch(_ label: String, _ hex: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Self.colour(hex) ?? .clear).frame(width: 20, height: 20)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Theme.soft.opacity(0.4)))
                    .accessibilityHidden(true)
                Text(verbatim: hex).font(.system(size: 13, design: .monospaced)).foregroundColor(Theme.ink)
            }
        }
    }

    /// The links, each its label and the host its signed URL names (never one sent beside it).
    @ViewBuilder private func links(_ kit: BrandKit.Kit, label: String?) -> some View {
        if let label, !kit.links.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                ForEach(Array(kit.links.enumerated()), id: \.offset) { _, link in
                    HStack(spacing: 8) {
                        Text(verbatim: link.label).font(.system(size: 14)).foregroundColor(Theme.ink)
                        Text(verbatim: link.host).font(.system(size: 13)).foregroundColor(Theme.soft)
                    }
                    .accessibilityIdentifier("brand.link")
                }
            }
        }
    }

    /// A shape 2 kit's links, each under its slot's name: its signed URL, or the support address as text.
    @ViewBuilder private func slots(_ kit: BrandKit.Kit, words: BrandKit.Words) -> some View {
        if let slots = kit.slots {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(slots.urls, id: \.key) { key, slot in
                    slotRow(words.slots[key], slot.url)
                }
                if let email = slots.supportEmail {
                    slotRow(words.slots["support_email"], email.address)
                }
                if let other = slots.other {
                    slotRow(other.label, other.url)
                }
            }
        }
    }

    /// One slot: its name, then its signed URL or address in full, which names its own host.
    @ViewBuilder private func slotRow(_ name: String?, _ value: String) -> some View {
        if let name {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                Text(verbatim: value).font(.system(size: 14)).foregroundColor(Theme.ink).textSelection(.enabled)
            }
            .accessibilityIdentifier("brand.slot")
        }
    }

    /// A `#rrggbb` colour, as tafs cloud keeps it; nil for anything else.
    static func colour(_ hex: String) -> Color? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
