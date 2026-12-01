import CryptoKit
import SwiftUI

/// Account › Brand: the account's brand kit, as tafs cloud reads it (`GET /v1/brand`), kept only when what's drawn is what
/// was signed (`BrandKit.read`). Every word on it is tafs cloud's; the app writes none of its own. This page shows the
/// signed kit; changing it, the logo and signing come with the screen's edit and sign steps.
@MainActor
final class BrandModel: ObservableObject {
    /// The last read, nil until the first one comes: Account shows no row before it.
    @Published private(set) var brand: BrandKit?
    /// Why the last read failed, in the app's words; what was shown stays.
    @Published private(set) var error: String?
    private let read: () async throws -> BrandKit

    init(read: @escaping () async throws -> BrandKit) { self.read = read }

    convenience init(cloud: CloudClient) {
        self.init(read: { try await cloud.brand(sha256: { Data(SHA256.hash(data: $0)) }) })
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
                    if brand.kitUnread {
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
                } else if let error = model.error {
                    Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no)
                }
            }
            .padding(24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task { await model.load() }
    }

    /// The signed kit, each field under tafs cloud's label for it.
    private func kitPanel(_ kit: BrandKit.Kit, words: BrandKit.Words) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            field(words.fields["name"], kit.name)
            field(words.fields["signature"], kit.signature)
            field(words.fields["legal_name"], kit.company.legalName)
            field(words.fields["registry"], kit.company.registry)
            field(words.fields["address"], kit.company.address)
            field(words.fields["vat"], kit.company.vat)
            footers(kit, label: words.fields["footer"])
            colours(kit, accent: words.fields["accent"], ink: words.fields["ink"])
            links(kit, label: words.fields["links"])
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

    /// A `#rrggbb` colour, as tafs cloud keeps it; nil for anything else.
    static func colour(_ hex: String) -> Color? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
