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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: view.who).font(.system(size: 16, weight: .bold)).foregroundColor(Theme.ink)
            if let subject = view.subject, !subject.isEmpty {
                Text(verbatim: subject).font(.system(size: 14)).foregroundColor(Theme.soft)
            }
            ForEach(Array(view.messages.enumerated()), id: \.offset) { _, m in CaseMessageCard(message: m) }
            // The taf's own one-line reason: its words, under its label, plain; never the app's voice, never deciding a button.
            if let reason = view.proposal?.reason, reason.shown {
                DoorPanel {
                    Text(verbatim: reason.label).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.soft)
                    Text(verbatim: reason.text).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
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
            ForEach(view.drawnActions) { action in actionButton(action) }
        }
        .accessibilityIdentifier("case.thread")
        .onAppear { edited = view.proposal?.draft?.text ?? "" }
    }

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
        if action.isSigned {
            Button { tap(action) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "key.fill").accessibilityHidden(true)
                    Text(verbatim: action.label)
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!enabled)
            .accessibilityIdentifier("case.action.\(action.id)")
        } else if action.id != "connect_app" || openConnect != nil {
            Button(action.label) { tap(action) }
                .buttonStyle(OutlineButtonStyle())
                .disabled(!enabled)
                .accessibilityIdentifier("case.action.\(action.id)")
        }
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

/// One message on the thread: who wrote it, its text as kept, and its attachments by name, or by count when tafs cloud
/// names none.
struct CaseMessageCard: View {
    @Environment(\.words) private var words
    let message: DoorCase.Message

    var body: some View {
        DoorPanel {
            Text(verbatim: message.name.flatMap { $0.isEmpty ? nil : $0 } ?? message.from)
                .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(1)
            if let text = message.text, !text.isEmpty {
                Text(verbatim: text).font(.system(size: 14)).foregroundColor(Theme.ink).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let names = message.attachmentNames, !names.isEmpty {
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    Text(verbatim: name).font(.system(size: 12)).foregroundColor(Theme.soft).lineLimit(1)
                }
            } else if let count = message.attachments, count > 0 {
                Text(words.lineCount("door.knock.attachments", count)).font(.system(size: 12)).foregroundColor(Theme.dim)
            }
        }
        .accessibilityIdentifier(message.dir == "in" ? "case.message_in" : "case.message_out")
    }
}
