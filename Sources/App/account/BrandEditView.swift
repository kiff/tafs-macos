import AppKit
import SwiftUI

/// Account › Brand's form: the kit's fields under tafs cloud's labels and help, its buttons in tafs cloud's words. The app
/// checks none of the fields' rules: Check and sign sends them to tafs cloud, which says why it refuses one.
struct BrandEditForm: View {
    @ObservedObject var model: BrandModel
    let words: BrandKit.Words
    let limits: BrandKit.Limits
    /// The footer language picked to add next.
    @State private var language = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Who the mail is from, apart from how it looks, as Stripe keeps business details apart from branding.
            group {
                text("name", \.name)
                text("signature", \.signature)
                text("legal_name", \.legalName)
                text("registry", \.registry)
                text("address", \.address)
                text("vat", \.vat)
            }
            group {
                logo
                HStack(alignment: .top, spacing: 24) {
                    colour("accent", \.accent)
                    colour("ink", \.ink)
                }
            }
            group {
                links
                footers
            }
            if let problem = model.problem {
                Text(verbatim: problem).font(.system(size: 13)).foregroundColor(Theme.no)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("brand.problem")
            }
            HStack(spacing: 12) {
                if let check = words.actions["check"] {
                    Button(check) { Task { await model.checkDraft() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.busy)
                        .accessibilityIdentifier("brand.check")
                }
                Button(Words.app("common.cancel")) { model.cancel() }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(model.busy)
            }
            if let line = words.help["sign"] { help(line) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .accessibilityIdentifier("brand.edit")
    }

    /// One group of fields, set apart on the form.
    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.background.opacity(0.6)))
    }

    /// A field's label, with an ⓘ that says tafs cloud's help line for it on hover, as well as below it.
    @ViewBuilder private func label(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
            if let help = words.help[key] {
                Image(systemName: "info.circle").font(.system(size: 11)).foregroundColor(Theme.dim)
                    .help(help)
                    .accessibilityHidden(true)
            }
        }
    }

    /// A colour: a swatch that opens the system colour picker, beside its hex value, which stays editable. The picker
    /// writes `#rrggbb`; tafs cloud checks it, and the contrast, and says why it refuses one.
    @ViewBuilder private func colour(_ key: String, _ path: WritableKeyPath<BrandKit.Fields, String>) -> some View {
        if let name = words.fields[key] {
            VStack(alignment: .leading, spacing: 4) {
                label(key, name)
                HStack(spacing: 8) {
                    ColorPicker(selection: Binding(
                        get: { BrandView.colour(model.draft?[keyPath: path] ?? "") ?? .clear },
                        set: { if let hex = Self.hex($0) { model.draft?[keyPath: path] = hex } }
                    ), supportsOpacity: false) { EmptyView() }
                        .labelsHidden()
                        .accessibilityLabel(Text(verbatim: name))
                    TextField("#rrggbb", text: binding(path))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(width: 110)
                        .accessibilityLabel(Text(verbatim: name))
                }
                if let line = words.help[key] { help(line) }
                shown(key)
            }
        }
    }

    /// A picked colour as `#rrggbb`, in sRGB, as tafs cloud keeps it; nil for one that can't be read.
    static func hex(_ colour: Color) -> String? {
        guard let rgb = NSColor(colour).usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }

    /// One field under tafs cloud's label, with its help line when it sends one. A field without a label isn't drawn.
    @ViewBuilder private func text(_ key: String, _ path: WritableKeyPath<BrandKit.Fields, String>) -> some View {
        if let label = words.fields[key] {
            VStack(alignment: .leading, spacing: 4) {
                self.label(key, label)
                TextField("", text: binding(path))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(Text(verbatim: label))
                if let line = words.help[key] { help(line) }
                shown(key)
            }
        }
    }

    /// Where a field shows in the mail, in tafs cloud's words (`words.where`). The company lines share one, drawn once,
    /// under the last of them.
    @ViewBuilder private func shown(_ key: String) -> some View {
        let field = key == "vat" ? "company" : key
        if !["legal_name", "registry", "address"].contains(key), let line = words.whereShown[field] {
            Text(verbatim: line).font(.system(size: 12)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("brand.where.\(field)")
        }
    }

    private func help(_ line: String) -> some View {
        Text(verbatim: line).font(.system(size: 12)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
    }

    private func binding(_ path: WritableKeyPath<BrandKit.Fields, String>) -> Binding<String> {
        Binding(get: { model.draft?[keyPath: path] ?? "" }, set: { model.draft?[keyPath: path] = $0 })
    }

    /// A footer line per language: those the draft has, and a language from tafs cloud's list to add another.
    @ViewBuilder private var footers: some View {
        if let label = words.fields["footer"] {
            let lines = model.draft?.footer ?? [:]
            VStack(alignment: .leading, spacing: 6) {
                self.label("footer", label)
                shown("footer")
                ForEach(lines.keys.sorted(), id: \.self) { code in
                    HStack(spacing: 8) {
                        Text(verbatim: code).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.dim).frame(width: 52, alignment: .leading)
                        TextField("", text: Binding(get: { model.draft?.footer[code] ?? "" }, set: { model.draft?.footer[code] = $0 }))
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(Text(verbatim: "\(label) \(code)"))
                    }
                }
                let left = limits.languages.filter { lines[$0] == nil }
                if let add = words.actions["footer_add"], !left.isEmpty {
                    HStack(spacing: 8) {
                        Picker(selection: $language, label: EmptyView()) {
                            ForEach(left, id: \.self) { Text(verbatim: $0).tag($0) }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Button(add) {
                            let code = left.contains(language) ? language : left[0]
                            model.draft?.footer[code] = ""
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    /// The links, by named slot (shape 2): each under tafs cloud's name for it, with where it shows; the support address
    /// as text; and one other link with a label of its own. A slot left empty isn't sent.
    @ViewBuilder private var links: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let label = words.fields["links"] { self.label("links", label) }
            ForEach(BrandKit.Fields.urlSlots, id: \.self) { key in
                slot(key, binding(Self.slotPath(key)), prompt: "https://")
            }
            slot("support_email", binding(\.supportEmail), prompt: "name@example.com")
            if let name = words.slots["other"] {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: name).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                    HStack(spacing: 8) {
                        TextField("", text: binding(\.otherLabel)).textFieldStyle(.roundedBorder).frame(width: 140)
                            .accessibilityLabel(Text(verbatim: name))
                        TextField("https://", text: binding(\.otherURL)).textFieldStyle(.roundedBorder)
                            .accessibilityLabel(Text(verbatim: name))
                    }
                    if let line = words.whereSlots["other"] { help(line) }
                }
            }
        }
    }

    /// One named slot under tafs cloud's name for it, with where it shows; a slot tafs cloud names nothing isn't drawn.
    @ViewBuilder private func slot(_ key: String, _ value: Binding<String>, prompt: String) -> some View {
        if let name = words.slots[key] {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: name).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                TextField(prompt, text: value).textFieldStyle(.roundedBorder)
                    .accessibilityLabel(Text(verbatim: name))
                if let line = words.whereSlots[key] { help(line) }
            }
        }
    }

    static func slotPath(_ key: String) -> WritableKeyPath<BrandKit.Fields, String> {
        switch key {
        case "website": return \.website
        case "privacy": return \.privacy
        case "terms": return \.terms
        default: return \.support
        }
    }

    /// The logo: added, changed or removed. A picked file goes to tafs cloud, which draws it again and names it.
    @ViewBuilder private var logo: some View {
        if let label = words.fields["logo"] {
            let has = !(model.draft?.logoSHA256.isEmpty ?? true)
            VStack(alignment: .leading, spacing: 6) {
                self.label("logo", label)
                HStack(spacing: 12) {
                    if let sha = model.draft?.logoSHA256, has { BrandLogoImage(model: model, sha256: sha, verified: .constant(false)) }
                    if let pick = words.actions[has ? "logo_change" : "logo_add"] {
                        Button(pick) { choose() }.buttonStyle(.borderless).disabled(model.busy)
                    }
                    if has, let remove = words.actions["logo_remove"] {
                        Button(remove) { model.draft?.logoSHA256 = "" }.buttonStyle(.borderless)
                    }
                }
                if let line = words.help["logo"] { help(line) }
                shown("logo")
            }
        }
    }

    /// The open panel, for one PNG or JPEG; tafs cloud checks it again and says why it refuses one.
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .jpeg]
        panel.begin { response in
            guard response == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
            Task { @MainActor in await model.uploadLogo(data) }
        }
    }
}

/// A logo by its signed hash: read from `/v1/brand/logo/<sha256>` only, drawn only once its bytes hash to that value.
struct BrandLogoImage: View {
    @ObservedObject var model: BrandModel
    let sha256: String
    /// Set once the logo drawn is verified: the sign sheet offers Approve only then.
    @Binding var verified: Bool
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 96, maxHeight: 64)
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.soft.opacity(0.15)).frame(width: 64, height: 64)
            }
        }
        .accessibilityIdentifier("brand.logo")
        .task(id: sha256) {
            image = nil
            verified = false
            guard let data = await model.logoBytes(sha256), let read = PictureBound.image(data, PictureBound.delivered) else { return }
            image = read
            verified = true
        }
    }
}

/// What the key signs: tafs cloud's form of the kit as this Mac rebuilt it (`BrandCheck`), never what was typed. Every
/// signed part is drawn: the sender, the signature, the company, every footer, the colours, every link by its label and
/// URL with its host, and the logo itself once verified. Approve is offered only then, under tafs cloud's prompt.
struct BrandSignSheet: View {
    @ObservedObject var model: BrandModel
    let check: BrandCheck
    let words: BrandKit.Words
    /// Whether the logo drawn is verified: true for a kit with no logo, set by `BrandLogoImage` once one's bytes hash to
    /// the signed value. Set once, here, so the sheet appearing again never resets a verified logo.
    @State private var logoVerified: Bool

    init(model: BrandModel, check: BrandCheck, words: BrandKit.Words) {
        self.model = model
        self.check = check
        self.words = words
        _logoVerified = State(initialValue: check.fields.logoSHA256.isEmpty)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let heading = words.signHeading {
                    Text(verbatim: heading).font(Theme.display(22)).foregroundColor(Theme.ink).accessibilityAddTraits(.isHeader)
                }
                Group {
                    line("name", check.fields.name)
                    line("signature", check.fields.signature)
                    line("legal_name", check.fields.legalName)
                    line("registry", check.fields.registry)
                    line("address", check.fields.address)
                    line("vat", check.fields.vat)
                }
                footers
                HStack(spacing: 24) {
                    line("accent", check.fields.accent)
                    line("ink", check.fields.ink)
                }
                links
                logo
                Text(verbatim: check.prompt).font(.system(size: 14, weight: .medium)).foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("brand.sign-prompt")
                buttons
            }
            .padding(24)
        }
        .frame(minWidth: 460, idealWidth: 520, minHeight: 420)
        .background(Theme.background)
    }

    /// Every footer, by language.
    @ViewBuilder private var footers: some View {
        if !check.fields.footer.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: words.signFooters ?? words.fields["footer"] ?? "").font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                ForEach(check.fields.footer.keys.sorted(), id: \.self) { code in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: code).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.dim)
                        Text(verbatim: check.fields.footer[code] ?? "").font(.system(size: 14)).foregroundColor(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// Every link by its slot's name and its URL or address, as it goes into each mail, then the hosts they name.
    @ViewBuilder private var links: some View {
        let f = check.fields
        let rows: [(String, String)] = BrandKit.Fields.urlSlots.compactMap { key in
            f.url(key).isEmpty ? nil : (words.slots[key] ?? key, f.url(key))
        } + (f.supportEmail.isEmpty ? [] : [(words.slots["support_email"] ?? "support_email", f.supportEmail)])
          + (f.otherURL.isEmpty ? [] : [(f.otherLabel, f.otherURL)])
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: words.signHosts ?? words.fields["links"] ?? "").font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: row.0).font(.system(size: 14)).foregroundColor(Theme.ink)
                        Text(verbatim: row.1).font(.system(size: 12)).foregroundColor(Theme.soft).textSelection(.enabled)
                    }
                    .accessibilityIdentifier("brand.sign-link")
                }
                Text(verbatim: check.hostsASCII.joined(separator: ", ")).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.dim)
            }
        }
    }

    /// The logo itself, drawn from verified bytes only.
    @ViewBuilder private var logo: some View {
        if !check.fields.logoSHA256.isEmpty, let label = words.fields["logo"] {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                BrandLogoImage(model: model, sha256: check.fields.logoSHA256, verified: $logoVerified)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if let problem = model.problem {
            Text(verbatim: problem).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 12) {
            Button(Words.app("approval.approve")) { Task { _ = await model.sign() } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!Self.approvable(check, logoVerified: logoVerified, busy: model.busy))
                .accessibilityIdentifier("brand.sign")
            Button(Words.app("common.cancel")) { model.check = nil }
                .buttonStyle(OutlineButtonStyle())
                .disabled(model.busy)
        }
    }

    /// Approve only when nothing is under way and the logo, if the kit has one, is drawn from verified bytes.
    static func approvable(_ check: BrandCheck, logoVerified: Bool, busy: Bool) -> Bool {
        !busy && (check.fields.logoSHA256.isEmpty || logoVerified)
    }

    @ViewBuilder private func line(_ key: String, _ value: String) -> some View {
        if let label = words.fields[key], !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.soft)
                Text(verbatim: value).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
