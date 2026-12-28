import SwiftUI

/// A card's yes on a Mac that can't sign, drawn as one card for every computer (Windows, Mac and Linux alike): before the
/// tap, **Approve**, with Decline beside it
/// at the same height; after it, one panel in the buttons' place, at their height, so nothing on the card moves: the phone,
/// where the ask is, and one button (Cancel, Ask again, Check again, or adding this Mac with a phone). Coach's cards, its start
/// and its tools step draw it alike, each naming its own act (`what`) and first button (`first`).
struct PhoneAskArea: View {
    @Environment(\.words) private var words
    /// The ask as last read: nil before the first.
    let ask: PhoneAsk.State?
    /// While the ask is being sent.
    let asking: Bool
    /// The act in the outcome's line ("{what} didn't go through"), in the person's words.
    let what: String
    /// The first button's words: the card's own Approve.
    let first: String
    let send: () async -> Void
    let cancel: (() async -> Void)?
    /// The accessibility identifiers' stem: `{id}_ask`, `{id}_ask_phone`, `{id}_ask_cancel`, `{id}_add_phone`.
    let id: String
    /// Adds this Mac with a phone: opened by itself once KIFF says there's none to ask (`SignDoor.after` is `.addPhone`).
    var addPhone: (() -> Void)? = nil
    /// The card's Decline, beside Approve before the tap: its words and what it does. Nil draws none.
    var decline: (title: String, action: () -> Void)? = nil
    /// Another answer on this card is going: neither button is pressed meanwhile.
    var busy: Bool = false

    var body: some View {
        Group {
            if let ask, ask.shown != .cancelled {
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    let shown = ask.shown(at: context.date)
                    VStack(alignment: .leading, spacing: 12) {
                        PhoneAskPanel(shown: shown, named: ask.asked?.phoneName ?? ask.phoneName, what: what,
                                      again: send, cancel: cancel, addPhone: addPhone, busy: asking || busy, id: id)
                        // Once the ask ended with no yes, Decline under the panel, for somebody who won't ask again
                        // (`HeldAsk.declines`): never while the phone has it, or where its end couldn't be read.
                        if HeldAsk.declines(shown), let decline {
                            Button(action: decline.action) { Text(verbatim: decline.title) }
                                .buttonStyle(OutlineButtonStyle())
                                .fixedSize()
                                .disabled(asking || busy)
                                .accessibilityIdentifier("\(id)_decline")
                        }
                    }
                }
            } else {
                // Approve first, then Decline, at one height: the same order on the three computers.
                HStack(spacing: 10) {
                    Button { Task { await send() } } label: {
                        HStack(spacing: 8) {
                            Text(verbatim: first)
                            if asking { ProgressView().controlSize(.small) }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(asking || busy)
                    .accessibilityIdentifier("\(id)_ask_phone")
                    if let decline {
                        Button(action: decline.action) { Text(verbatim: decline.title) }
                            .buttonStyle(OutlineButtonStyle(minHeight: 54))
                            .disabled(asking || busy)
                            .accessibilityIdentifier("\(id)_decline")
                    }
                }
            }
        }
        // With no phone to ask, Approve opens the guide that adds one, as the design says, once KIFF has said so.
        .onChange(of: Self.noPhone(ask)) { none in
            if none, let addPhone { addPhone() }
        }
        .accessibilityIdentifier("\(id)_ask")
        .requestButtonsFit()
    }

    /// Whether KIFF refused the ask for want of a phone to ask, so adding this Mac with one is what comes next.
    static func noPhone(_ ask: PhoneAsk.State?) -> Bool {
        // A phone KIFF named is there and signed out: adding this Mac with a phone isn't what helps, signing in there is.
        ask?.shown != .phoneSignedOut && (ask?.refused.map { SignDoor.after($0) == .addPhone } ?? false)
    }
}

/// The panel in the buttons' place once this Mac asked its phone (design/card-on-a-computer): the phone, the sent line and
/// the time left while it waits, then how it ended, and one button where the design puts its link. At the buttons' height.
/// Coach's cards and Needs you's held calls draw this one panel.
struct PhoneAskPanel: View {
    @Environment(\.words) private var words
    let shown: HeldAsk.Shown
    /// KIFF's name for the phone, if it gave one.
    let named: String?
    /// The act, for a line that says it didn't go through.
    let what: String
    /// Ask again, or Check again where the end couldn't be read (`HeldAsk.buttonKey`): it reads, and sends nothing.
    let again: (() async -> Void)?
    let cancel: (() async -> Void)?
    var addPhone: (() -> Void)? = nil
    var busy: Bool = false
    let id: String

    var body: some View {
        let phone: String = named ?? words("settings.devices.unnamed")
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "iphone")
                .font(.system(size: 20))
                .foregroundColor(shown == .approved ? Theme.ok : Theme.soft)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if case .waiting = shown {
                    Text(words.line("approval.sent_to_device", ["device": phone]))
                        .font(.system(size: 13, weight: .medium)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let line = HeldAsk.line(shown, device: named ?? "") {
                    Text(words.line(line.key, line.values.merging(["what": what]) { kept, _ in kept }))
                        .font(.system(size: 13))
                        .foregroundColor(shown == .approved ? Theme.ink : Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let how = HeldAsk.how(shown) {
                    Text(words.line(how))
                        .font(.system(size: 13)).foregroundColor(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("\(id)_how")
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(id)_panel")
    }

    @ViewBuilder private var trailing: some View {
        if case .waiting = shown {
            if let cancel {
                linkButton(words.line("common.cancel"), "\(id)_ask_cancel") { await cancel() }
            }
        } else if shown == .noPhone, let addPhone {
            linkButton(words.line("pair.view_only.add", ["device": words("device.mac")]), "\(id)_add_phone") { addPhone() }
        } else if HeldAsk.asksAgain(shown), let again {
            linkButton(words.line(HeldAsk.buttonKey(shown) ?? "approval.ask_again"), "\(id)_ask_phone") { await again() }
        }
    }

    private func linkButton(_ title: String, _ identifier: String, _ action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            HStack(spacing: 6) {
                Text(verbatim: title).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.coach)
                if busy { ProgressView().controlSize(.small) }
            }
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier(identifier)
    }
}
