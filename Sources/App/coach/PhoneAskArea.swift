import SwiftUI

/// An act this Mac asks its phone for (3.1), as a held call's Approve once asked of the phone (M1-M3): while the ask waits,
/// the phone's name, the time left and Cancel; once it's over, its outcome in one line, and Ask again where the design offers
/// it. Coach's start and Coach's tools step draw it alike, each naming its own act (`what`) and first button (`first`).
struct PhoneAskArea: View {
    @Environment(\.words) private var words
    /// The ask as last read: nil before the first.
    let ask: PhoneAsk.State?
    /// While the ask is being sent.
    let asking: Bool
    /// The act in the outcome's line ("{what} didn't go through"), in the person's words.
    let what: String
    /// The first button's words, before any ask (and after one was cancelled); Ask again after.
    let first: String
    let send: () async -> Void
    let cancel: (() async -> Void)?
    /// The accessibility identifiers' stem: `{id}_ask`, `{id}_ask_phone`, `{id}_ask_cancel`, `{id}_add_phone`.
    let id: String
    /// Adds this Mac with a phone, once KIFF said there's none to ask (`SignDoor.after` is `.addPhone`): nil draws no button.
    var addPhone: (() -> Void)? = nil

    var body: some View {
        let phone = ask?.asked?.phoneName ?? ask?.phoneName ?? words("settings.devices.unnamed")
        VStack(alignment: .leading, spacing: 8) {
            if let ask {
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    let shown = ask.asked.map { ask.shown == .cancelled ? .cancelled : HeldAsk.shown($0, now: context.date) } ?? ask.shown
                    VStack(alignment: .leading, spacing: 6) {
                        if case .waiting = shown {
                            Text(words.line("approval.sent_to_device", ["device": phone])).font(.system(size: 13)).foregroundColor(Theme.ink)
                        }
                        if let line = HeldAsk.line(shown, device: ask.asked?.phoneName ?? ask.phoneName ?? "") {
                            Text(words.line(line.key, line.values.merging(["what": what]) { kept, _ in kept }))
                                .font(.system(size: 13))
                                .foregroundColor(shown == .approved ? Theme.ink : Theme.soft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if case .waiting = shown, let cancel {
                            Button(words.line("common.cancel")) { Task { await cancel() } }
                                .buttonStyle(OutlineButtonStyle())
                                .accessibilityIdentifier("\(id)_ask_cancel")
                        }
                    }
                }
            }
            if let addPhone, let refused = ask?.refused, SignDoor.after(refused) == .addPhone {
                // No phone to ask: nothing moves until this Mac is added with one.
                Button(action: addPhone) { Text(words.line("pair.view_only.add", ["device": words("device.mac")])) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("\(id)_add_phone")
            } else if ask.map({ HeldAsk.asksAgain($0.shown) }) ?? true {
                Button { Task { await send() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "iphone").accessibilityHidden(true)
                        if ask == nil || ask?.shown == .cancelled {
                            Text(verbatim: first)
                        } else if ask?.shown == .notRead {
                            // Reads the same ask again; nothing is sent (`PhoneAsk.unread`).
                            Text(words.line("approval.check_again"))
                        } else {
                            Text(words.line("approval.ask_again"))
                        }
                        if asking { ProgressView().controlSize(.small) }
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(asking)
                .accessibilityIdentifier("\(id)_ask_phone")
            }
        }
        .accessibilityIdentifier("\(id)_ask")
    }
}
