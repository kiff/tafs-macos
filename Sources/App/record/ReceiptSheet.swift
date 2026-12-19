import AppKit
import SwiftUI

/// One Record line's sheet, as the iPad's `ReceiptView`: the line's facts and Open in the taf's chat;
/// then, for a line with a KIFF receipt, what happened (only once the receipt checks out as KIFF's and
/// matches the line) and the check itself. A line without one shows its facts only. Nothing opens
/// outside the app.
struct ReceiptSheet: View {
    @Environment(\.words) private var words
    @Environment(\.openTaf) private var openTaf
    @ObservedObject var model: RecordModel
    let entry: Record.Entry
    /// The person's tafs: the line's own, when listed, opens on its chat.
    var tafs: [Home.Taf] = []
    /// The account's time zone, for When.
    var timeZone: String? = nil
    /// The pictures a paired Chrome kept before this line's steps, read once the sheet opens; none until then.
    @State private var shots: [ChromeShots.Ref] = []
    @State private var openedShot: ChromeShots.Ref?
    /// The receipt's text being shared: macOS's share menu shows it, then this goes back to nil.
    @State private var sharing: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    facts
                    // As the iPad's: no receipt, no check and nothing KIFF signed to show.
                    if entry.receipt != nil {
                        whatHappened
                        checkPanel
                    }
                    shotLinks
                    reportPanel
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .frame(width: 600, height: 640)
        .background(Theme.background)
        .task { await loadShots() }
        .sheet(item: $openedShot) { shot in
            ChromeShotSheet(step: shot.step, read: model.chromeShot, timeZone: timeZone) { openedShot = nil }.environment(\.words, words)
        }
    }

    /// "See the page before this step", one per picture kept for the line's operation, as the iPad's receipt: with its time
    /// when there's more than one. None while planque keeps none, or the list can't be read.
    @ViewBuilder private var shotLinks: some View {
        ForEach(shots) { shot in
            Button { openedShot = shot } label: {
                HStack {
                    Label(words.line("chrome.shot_open"), systemImage: "photo")
                    if shots.count > 1 {
                        Spacer()
                        Text(verbatim: AccountTime(timeZone).zonedShown(shot.takenAt, date: .omitted, time: .standard, words: words))
                            .font(.system(size: 13)).foregroundColor(Theme.dim)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(OutlineButtonStyle())
            .accessibilityIdentifier("record.chromeShot")
        }
    }

    /// A line that was a Chrome step has pictures; anything else, or a list that can't be read, shows none.
    private func loadShots() async {
        guard let operation = entry.proposalID, let list = model.chromeShots else { return }
        shots = (try? await list(operation)) ?? []
    }

    /// How it went, by its kind's colour, then the line, as the iPad's (RecordView.swift:385-391); Done.
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle().fill(kindColor).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(verbatim: entry.receiptLabel(words)).font(.system(size: 14, weight: .semibold)).foregroundColor(kindColor)
                Spacer()
                Button(words.line("common.done")) { model.closeReceipt() }.keyboardShortcut(.cancelAction)
            }
            Text(verbatim: [entry.title, entry.amountText].compactMap { $0 }.joined(separator: " · "))
                .font(Theme.display(24)).foregroundColor(Theme.ink)
        }
    }

    /// The iPad's `RecordEntry.Kind.color`, not a taf's Activity's: started is good, in tafs dim.
    private var kindColor: Color { Theme.recordColor(entry.kind) }

    private var steps: ReceiptSteps { ReceiptSteps(model.receiptRaw ?? Data()) }

    /// The first way the line isn't what KIFF signed (its payment, amount or answer), as a shared key;
    /// nil when it matches. The payment is compared only on a named line (`entry.onValue`).
    private var mismatch: String? {
        steps.mismatchKey(onValue: entry.onValue, amount: entry.amount, answer: entry.answer, sha256: PasskeyCrypto.sha256)
    }

    /// The listed taf the line is from, to open on its chat.
    private var taf: Home.Taf? { tafs.first { $0.tafID == entry.taf.id } }

    /// The line's facts, as the iPad's (RecordView.swift:392-402): its taf, when, what it acted on,
    /// the outcome, KIFF's why and who decided; then Open in the taf's chat.
    @ViewBuilder private var facts: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The listed taf's name, as the iPad's `model.taf(entry.tafID)?.name`; "–" for one not listed.
            fact(words("receipt.fact.taf"), taf?.name ?? "–")
            fact(words("receipt.fact.at"), AccountTime(timeZone).zonedShown(entry.at, date: .abbreviated, time: .standard, words: words))
            if let on = entry.receiptOn { fact(words("receipt.fact.on"), on) }
            fact(words("receipt.fact.outcome"), entry.receiptOutcome(words), bold: true)
            if let reason = entry.reason { fact(words("receipt.fact.why"), reason) }
            fact(words("receipt.fact.decided_by"), entry.receiptDecidedBy(words))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line))
        // The iPad's last button; here under the facts, as this sheet's foot holds the receipt's own.
        if let open = openTaf, let taf {
            Button {
                model.closeReceipt()
                model.closeCase()
                open(taf)
            } label: {
                Text(words.line("record.open_taf_chat")).frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    private func fact(_ name: String, _ value: String, bold: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.system(size: 13)).foregroundColor(Theme.dim).frame(width: 90, alignment: .leading)
            Text(verbatim: value).font(.system(size: 14, weight: bold ? .semibold : .regular)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    /// What KIFF signed for this line: drawn only once this Mac checked the receipt as KIFF's and it
    /// matches the line.
    @ViewBuilder private var whatHappened: some View {
        if !steps.steps.isEmpty, ReceiptCheck.showsWhatHappened(model.receiptCheck, mismatch: mismatch != nil) {
            Eyebrow(text: words.line("receipt.what_happened"))
            ForEach(Array(steps.steps.enumerated()), id: \.offset) { _, step in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Script.firstCapital(step.words, language: words.language)).font(.system(size: 14)).foregroundColor(Theme.ink)
                    if let at = step.at { Text(verbatim: time(at)).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.dim) }
                }
            }
        }
    }

    /// "Report this payment", as the iPad's `ReportPaymentSheet`, at the receipt's foot where tafs cloud offers it: a
    /// payment the person didn't expect. One click reports it and halts its taf; resuming stays behind an approval. The words
    /// are the app's (`record.report.*`), with the line's own taf, amount and date.
    @ViewBuilder private var reportPanel: some View {
        let phase = model.reportPhase[entry.id] ?? .asking
        if phase == .done {
            Text(words.line("record.report.done", ["taf": entry.taf.name])).font(.system(size: 15)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("record.report.done")
        } else if entry.offersReport() {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: words.line("record.report.title"))
                Text(words.line("record.report.intro", ["taf": entry.taf.name, "amount": entry.amountText ?? "", "date": reportDate]))
                    .font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if phase == .failed {
                    Text(words.line("record.report.failed")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.no)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button { Task { await model.report(entry) } } label: {
                    HStack(spacing: 8) {
                        Text(words.line("record.report.submit", ["taf": entry.taf.name]))
                        if phase == .sending { ProgressView().controlSize(.small) }
                    }
                }
                .buttonStyle(OutlineButtonStyle(color: Theme.no))
                .disabled(phase == .sending)
                .accessibilityIdentifier("record.report")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        }
    }

    /// When the payment was made, long, in the person's language: tafs cloud's time for it, else the line's.
    private var reportDate: String {
        AppDates.formatter(words, date: .long).string(from: entry.report?.at ?? entry.at)
    }

    @ViewBuilder private var checkPanel: some View {
        switch model.receiptCheck {
        case .verified? where mismatch != nil:
            // The payment first, then the amount, then the answer, as the iPad's order.
            failed(words(mismatch ?? ""))
        case .verified(let signer)?:
            verified(signer)
        case .notSignedYet?:
            notSignedYet
        case .failed(let why)?:
            failed(words("receipt.changed"), why: words(why.key))
        case nil:
            loading
        }
    }

    private func verified(_ signer: String) -> some View {
        panel(stroke: Theme.ok) {
            Label(words.line("receipt.checked_on_device", ["device": words("device.mac")]), systemImage: "checkmark.seal.fill")
                .font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ok)
            Text(words.line("receipt.checked_why")).font(.system(size: 13)).foregroundColor(Theme.soft)
            receiptFacts
            fullReceipt(signer: signer)
            receiptButtons(share: true)
        }
    }

    private var notSignedYet: some View {
        panel(stroke: Theme.line) {
            Text(words.line("receipt.not_signed_yet")).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
            Text(words.line("receipt.signs_within")).font(.system(size: 13)).foregroundColor(Theme.soft)
            if Date().timeIntervalSince(entry.at) > 10 * 60 {
                Text(words.line("receipt.if_it_stays")).font(.system(size: 13)).foregroundColor(Theme.soft)
                Text(verbatim: entry.receipt?.traceID ?? "").font(.system(size: 11.5, design: .monospaced)).foregroundColor(Theme.dim).textSelection(.enabled)
            }
            // Read again now, as Android's: KIFF may have signed it since.
            Button(words.line("approval.check_again")) { Task { await model.loadReceipt() } }
                .buttonStyle(OutlineButtonStyle())
                .accessibilityIdentifier("receipt.check-again")
        }
    }

    private func failed(_ what: String, why: String? = nil) -> some View {
        panel(stroke: Theme.no) {
            Label(words.line("record.kiff_receipt_does_not_check"), systemImage: "xmark.seal.fill")
                .font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.no)
            Text(words.drawn(what)).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            if let why { Text(words.drawn(why)).font(.system(size: 13)).foregroundColor(Theme.soft) }
            receiptFacts
            fullReceipt(signer: nil)
            receiptButtons(share: false)
        }
    }

    private var loading: some View {
        panel(stroke: Theme.line) {
            if let why = model.receiptError {
                Text(words.line("receipt.not_loaded", ["why": why])).font(.system(size: 13)).foregroundColor(Theme.no)
                Button(words.line("common.try_again")) { Task { await model.loadReceipt() } }.buttonStyle(OutlineButtonStyle())
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(words.line("receipt.checking_on_device", ["device": words("device.mac")])).font(.system(size: 13)).foregroundColor(Theme.soft)
                }
            }
        }
    }

    /// The decision and when KIFF issued it, as the iPad's `receiptFacts` (`RecordView.swift:569-576`),
    /// in the checked and the failed panel; the receipt's id and signer are under "Show the full receipt".
    private var receiptFacts: some View {
        let lines = [entry.decisionWords(words)] + (steps.issuedAt.map { [words("receipt.issued", ["at": dateTime($0)])] } ?? [])
        return Text(verbatim: lines.joined(separator: " · ")).font(.system(size: 11.5, design: .monospaced)).foregroundColor(Theme.dim)
            .textSelection(.enabled)
    }

    /// Every step KIFF signed, with its hash, and the signature, as the iPad's.
    @ViewBuilder private func fullReceipt(signer: String?) -> some View {
        if !steps.steps.isEmpty {
            DisclosureGroup {
                Text(verbatim: fullLines(signer: signer)).font(.system(size: 11.5, design: .monospaced)).foregroundColor(Theme.dim)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            } label: {
                Text(words.line("receipt.show_full")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sky)
            }
        }
    }

    private func fullLines(signer: String?) -> String {
        let trace = entry.receipt?.traceID ?? ""
        var lines = [["receipt \(trace)", signer.map { "signer \($0.prefix(6))…\($0.suffix(4))" }].compactMap { $0 }.joined(separator: " · ")]
        for (i, step) in steps.steps.enumerated() {
            // KIFF's signed message, as it signed it: the full receipt is the receipt, not its words (tafs#1709).
            lines.append("\(i + 1)  \(step.message) · \(step.at.map(time) ?? "")\n   hash \(step.hash)")
        }
        if let sig = steps.signature {
            lines.append("✎  trace \(trace) · secp256k1 + keccak256\n   sig 0x\(sig.prefix(4))…\(sig.suffix(4))")
        }
        return lines.joined(separator: "\n")
    }

    /// Copy receipt, and Share where it checked out, as the iPad's and Android's `receiptButtons`: both the receipt KIFF
    /// served, as it served it, which is what anyone can check again; nothing is added to it here.
    @ViewBuilder private func receiptButtons(share: Bool) -> some View {
        if let text = Self.shared(model.receiptRaw) {
            HStack(spacing: 8) {
                Button(words.line("receipt.copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .buttonStyle(OutlineButtonStyle())
                if share {
                    Button(words.line("receipt.share")) { sharing = text }
                        .buttonStyle(OutlineButtonStyle())
                        .background(ReceiptSharePicker(text: $sharing))
                        .accessibilityIdentifier("receipt.share")
                }
            }
        }
    }

    /// What Copy receipt and Share give: KIFF's receipt as KIFF served it, its action (`action_name`) and what it acted on
    /// (`entity_id`) with it; none when it isn't text.
    static func shared(_ raw: Data?) -> String? { raw.flatMap { String(data: $0, encoding: .utf8) } }

    private func panel<Content: View>(stroke: Color, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(stroke.opacity(0.5)))
    }

    private func time(_ date: Date) -> String { AppDates.formatter(words, time: .medium).string(from: date) }
    private func dateTime(_ date: Date) -> String { AppDates.formatter(words, date: .medium, time: .medium).string(from: date) }
}

/// macOS's share menu for a receipt's text, shown from the button it sits behind when `text` is set.
private struct ReceiptSharePicker: NSViewRepresentable {
    @Binding var text: String?

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        guard text != nil else { return }
        DispatchQueue.main.async {
            // Read again here: two updates before this runs show the menu once.
            guard let shared = text else { return }
            text = nil
            NSSharingServicePicker(items: [shared]).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        }
    }
}
