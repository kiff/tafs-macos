import SwiftUI

/// One row of a taf's mail threads on Activity (kiff/tafs `docs/doors.md`, "Cases"): who wrote and the subject, as tafs
/// cloud sends them. A thread waiting on the owner has the amber edge every "needs you" has; a click opens `CaseThreadView`
/// (as the iPad's and Android's `CaseRowCard`).
struct CaseRowCard: View {
    @Environment(\.words) private var words
    let row: DoorCaseRow
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            DoorPanel(stroke: row.status == "waiting_on_you" ? Theme.amber.opacity(0.45) : Theme.line) {
                Text(verbatim: row.who).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(1)
                if let subject = row.subject, !subject.isEmpty {
                    Text(verbatim: subject).font(.system(size: 13)).foregroundColor(Theme.soft).lineLimit(1)
                }
                // What the row can no longer show, in tafs cloud's own words (a knock gone, messages cut, a reply unsaved).
                ForEach(row.notes, id: \.self) { note in
                    Text(verbatim: words.served(note)).font(.system(size: 12)).foregroundColor(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("case.\(row.id)")
    }
}

/// One case's thread, as tafs cloud serves it: each message as mail, then the taf's proposal (its reason, labelled as the
/// taf's, and the draft that would go), then the buttons tafs cloud offers now and no others. Edit opens the draft in a box,
/// and Send then goes with the edited text and its own hash. Send and Reply myself go on the security key behind tafs cloud's
/// prompt. Do it asks what to do first, as a knock's does. Connect an app opens the apps screen, for someone who manages the
/// taf (as the iPad's and Android's `CaseThread`).
struct CaseThreadView: View {
    @Environment(\.words) private var words
    let view: DoorCase
    @ObservedObject var doors: DoorsModel
    /// Connect apps; nil for someone who doesn't manage the taf, so Connect an app isn't drawn.
    var openConnect: (() -> Void)? = nil
    @State private var editing = false
    @State private var edited = ""
    @State private var replying = false
    @State private var own = ""
    @State private var asking = false
    @State private var say = Words.app("door.do_it.default")

    /// The thread's width: under `narrow`, the note's and the draft's short lines are drawn (frames 3 and 6).
    @State private var width: CGFloat = 600
    static let narrow: CGFloat = 460

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ForEach(Array(view.messages.enumerated()), id: \.offset) { _, m in
                CaseMessageCard(message: m, source: view.sourceLine)
            }
            // The taf's own one-line reason: its words, under tafs cloud's line saying it went to nobody (else its label),
            // apart from the mail; never the app's voice, never deciding a button.
            if let reason = view.proposal?.reason, reason.shown {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: Self.pick(wide: reason.line, short: reason.shortLine, narrow: width < Self.narrow) ?? reason.label)
                            .font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.soft)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("case.reason_line")
                        Spacer(minLength: 8)
                        time(reason.at)
                    }
                    Text(verbatim: reason.text).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous)
                    .stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .accessibilityIdentifier("case.reason")
            }
            concernLines
            if let draft = view.proposal?.draft { draftPanel(draft) }
            if replying { box($own, id: "case.own_reply") }
            if asking {
                Text(verbatim: words.line("door.what_should_it_do")).font(.system(size: 13)).foregroundColor(Theme.soft)
                box($say, id: "case.say")
            }
            if let error = doors.error {
                Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("case.error")
            }
            // One bar, in tafs cloud's order, wrapping only when it doesn't fit: Send is the only main button.
            let bar = barActions
            if !bar.isEmpty {
                WrapRow(count: bar.count, spacing: 6) { index in actionButton(bar[index]) }
                    .accessibilityIdentifier("case.bar")
            }
        }
        .background(GeometryReader { space in Color.clear.preference(key: CaseThreadWidth.self, value: space.size.width) })
        .onPreferenceChange(CaseThreadWidth.self) { width = $0 }
        .accessibilityIdentifier("case.thread")
        .onAppear { edited = view.proposal?.draft?.text ?? "" }
    }

    /// The name, tafs cloud's status in its words and tone, the subject, and "Since …".
    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: view.who).font(.system(size: 16, weight: .bold)).foregroundColor(Theme.ink)
                Spacer(minLength: 8)
                if let label = DoorCase.line(view.state?.label), let tone = view.state?.tone {
                    let color = TafItemCardView.color(TafItem.drawnTone(tone))
                    Text(verbatim: label).font(.system(size: 11, weight: .semibold)).foregroundColor(color)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(color.opacity(0.14)))
                        .accessibilityIdentifier("case.state")
                }
            }
            if let subject = view.subject, !subject.isEmpty {
                Text(verbatim: subject).font(.system(size: 14)).foregroundColor(Theme.soft)
            }
            if let since = view.sinceLine {
                Text(verbatim: since).font(.system(size: 12)).foregroundColor(Theme.dim).accessibilityIdentifier("case.since")
            }
        }
    }

    @ViewBuilder private func time(_ at: String?) -> some View {
        if let at, let shown = CaseTime.line(at, words: words) {
            Text(verbatim: shown).font(.system(size: 11)).foregroundColor(Theme.dim).lineLimit(1).fixedSize()
        }
    }

    /// The wide line, or the short one in a narrow window; either when only one is served.
    static func pick(wide: String?, short: String?, narrow: Bool) -> String? {
        let wide = DoorCase.line(wide), short = DoorCase.line(short)
        return narrow ? (short ?? wide) : (wide ?? short)
    }

    /// The buttons drawn: tafs cloud's, in its order; Connect an app only for someone who manages the taf.
    private var barActions: [DoorCase.Action] { view.drawnActions.filter { $0.id != "connect_app" || openConnect != nil } }

    /// Only Send is the main button: a signed action keeps its key mark and its sheet, but signing doesn't make it main.
    static func isMain(_ action: DoorCase.Action) -> Bool { action.id == "send" }

    /// Why the draft was held, in tafs cloud's words, before the draft and Send: one click would send what they name. Any that
    /// can't be read says so, right above Send, which stays.
    @ViewBuilder private var concernLines: some View {
        ForEach(Array((view.proposal?.concerns ?? []).enumerated()), id: \.offset) { _, concern in
            Text(verbatim: concern).font(.system(size: 13)).foregroundColor(Theme.amberText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("case.concern")
        }
        if view.proposal?.concernsUnread == true {
            Text(verbatim: words.line("door.held_reason_unread")).font(.system(size: 13)).foregroundColor(Theme.amberText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("case.concern_unread")
        }
    }

    @ViewBuilder private func draftPanel(_ draft: DoorCase.Draft) -> some View {
        DoorPanel(stroke: Theme.amber.opacity(0.45)) {
            // Who it goes to and that it isn't sent yet, in tafs cloud's words; the draft is drawn whole at every width.
            if let line = Self.pick(wide: draft.line, short: draft.shortLine, narrow: width < Self.narrow) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: line).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.amberText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("case.draft_line")
                    Spacer(minLength: 8)
                    time(draft.at)
                }
            }
            if !draft.subject.isEmpty {
                Text(verbatim: draft.subject).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.soft)
            }
            if editing {
                box($edited, id: "case.draft_edit")
            } else {
                // The exact text Send signs the hash of, and all that goes.
                Text(verbatim: draft.text).font(.system(size: 14)).foregroundColor(Theme.ink).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("case.draft_text")
            }
        }
    }

    private func box(_ text: Binding<String>, id: String) -> some View {
        TextEditor(text: text)
            .font(.system(size: 14))
            .frame(minHeight: 72, maxHeight: 200)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.soft.opacity(0.08)))
            .accessibilityIdentifier(id)
    }

    private func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    @ViewBuilder private func actionButton(_ action: DoorCase.Action) -> some View {
        let enabled = !doors.busy && (action.id != "reply_myself" || !replying || !blank(own))
            && (action.id != "do_it" || !asking || !blank(say))
            && (action.id != "send" || !editing || !blank(edited))
        Button { tap(action) } label: {
            HStack(spacing: 6) {
                if action.isSigned { Image(systemName: "key.fill").font(.system(size: 11)).accessibilityHidden(true) }
                Text(verbatim: action.label)
            }
        }
        .buttonStyle(CaseBarButtonStyle(main: Self.isMain(action)))
        .disabled(!enabled)
        .accessibilityIdentifier("case.action.\(action.id)")
    }

    private func tap(_ action: DoorCase.Action) {
        switch action.id {
        case "edit":
            editing.toggle()
        case "connect_app":
            openConnect?()
        case "reply_myself":
            if !replying { replying = true; return }
            Task { if await doors.act(view, action, text: own) { replying = false; own = "" } }
        case "do_it":
            if !asking { asking = true; return }
            Task { if await doors.act(view, action, text: say.trimmingCharacters(in: .whitespacesAndNewlines)) { asking = false } }
        case "send":
            Task { if await doors.act(view, action, text: editing ? edited : nil) { editing = false } }
        default:
            Task { await doors.act(view, action, text: nil) }
        }
    }
}

/// One message on the thread: who wrote it (a reply, tafs cloud's "Sent by …"), where it came in, its time, its text as
/// kept, and its attachments by name, or by count when tafs cloud names none. A message in sits left, a reply right.
struct CaseMessageCard: View {
    @Environment(\.words) private var words
    let message: DoorCase.Message
    /// The case's source line ("By email"), as tafs cloud words it.
    var source: String? = nil

    private var out: Bool { message.dir == "out" }

    /// Who the message is from: a reply's served "Sent by …" line, else the writer's name, else how the door has them.
    var sender: String {
        if out, let by = DoorCase.line(message.byLine) { return by }
        return message.name.flatMap { $0.isEmpty ? nil : $0 } ?? message.from
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: sender).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(1)
                if let source {
                    Text(verbatim: "· " + source).font(.system(size: 12)).foregroundColor(Theme.dim).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let shown = CaseTime.line(message.at, words: words) {
                    Text(verbatim: shown).font(.system(size: 11)).foregroundColor(Theme.dim).lineLimit(1).fixedSize()
                        .accessibilityIdentifier("case.message_time")
                }
            }
            if let text = message.text, !text.isEmpty {
                Text(verbatim: text).font(.system(size: 14)).foregroundColor(Theme.ink).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let names = message.shownAttachmentNames
            if !names.isEmpty {
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    Text(verbatim: name).font(.system(size: 12)).foregroundColor(Theme.soft).lineLimit(1)
                }
            } else if let count = message.attachments, count > 0 {
                Text(words.lineCount("door.knock.attachments", count)).font(.system(size: 12)).foregroundColor(Theme.dim)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(out ? Theme.ok.opacity(0.06) : Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(out ? Theme.ok.opacity(0.25) : Theme.line))
        .padding(out ? .leading : .trailing, 36)
        .accessibilityIdentifier(out ? "case.message_out" : "case.message_in")
    }
}

/// A message's time as the thread draws it, in the app's language and on this Mac's clock: the hour alone today, the day
/// and hour before ("14 Dec, 09:12"), with the year when it isn't this one. Nil for a time that doesn't read.
enum CaseTime {
    static func line(_ iso: String, words: Words, now: Date = Date(), zone: TimeZone = .current,
                     region: String? = Locale.current.regionCode, twentyFour: Bool = HourCycle.macTwentyFour) -> String? {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = precise.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let hour = twentyFour ? "Hmm" : "hmm"
        let template: String
        if calendar.isDate(date, inSameDayAs: now) {
            template = hour
        } else if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            template = "dMMM" + hour
        } else {
            template = "dMMMy" + hour
        }
        let formatter = DateFormatter()
        formatter.locale = AppDates.locale(words, region: region)
        formatter.timeZone = zone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}

/// The case bar's buttons: compact, so four fit on one row of a narrow window; Send on the brand, the others outlined.
struct CaseBarButtonStyle: ButtonStyle {
    let main: Bool

    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, main: main) }

    private struct Look: View {
        let configuration: Configuration
        let main: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .foregroundColor(ink)
                .background(fill.clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(edge))
                .contentShape(Rectangle())
                .opacity(main || isEnabled ? 1 : 0.4)
        }

        private var ink: Color {
            guard main else { return Theme.ink }
            return isEnabled ? .white : Theme.soft
        }

        @ViewBuilder private var fill: some View {
            if !main {
                Theme.ink.opacity(configuration.isPressed ? 0.08 : 0)
            } else if isEnabled {
                Theme.brand.opacity(configuration.isPressed ? 0.8 : 1)
            } else {
                Theme.dim.opacity(0.22)
            }
        }

        private var edge: Color { main ? Color.clear : Theme.ink.opacity(0.25) }
    }
}

private struct CaseThreadWidth: PreferenceKey {
    static var defaultValue: CGFloat = 600
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
