import SwiftUI

/// An approval in Coach's chat, waiting, failed or opened again, drawn up to the approval as the
/// iPad's `SetupApproval.card` (SetupChatView.swift:1620-1802): its state, Coach's words for it, the
/// connection's line or, while it isn't made, planque's own words for the request with its terms under
/// Details and KIFF's words for its profile (what the phone's Approve shows and signs), and a warning when
/// planque's digest doesn't match what it sent; the Card KIFF drafted for it (or tafs cloud's words for a Card approved next),
/// the wider line, why it didn't go through, then Decline and, in Approve's place, where to
/// approve. Approving grants at planque or confirms KIFF's Card: the phone's, so nothing here
/// approves. A card a newer request for the same connection replaced is history: its words only.
struct SetupApprovalCard: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    /// No internet: Approve is off, with the line that says it works again once it's back (design/no-internet-mockup). An
    /// approval never waits for the internet.
    @ObservedObject private var internet = Internet.shared
    let card: Thread.Card
    let replaced: Bool
    let state: ApprovalLines.State
    let grant: AppConnections.Grant?
    /// Whether this Mac can sign an approval: never yet, so Approve's place says where to approve.
    let canApprove: Bool
    /// Opened again from its folded line: Fold folds it.
    let open: Bool
    let fold: () -> Void
    /// Asks the phone to approve this connection, or the taf's own Card (3.1), where this Mac can't: nil keeps "approve on
    /// another device".
    var askPhone: (() async -> Void)? = nil
    var cancelAsk: (() async -> Void)? = nil
    /// Adds this Mac with a phone (Coach closes, so that page is seen), where there's no phone to ask: nil draws no button.
    var addPhone: (() -> Void)? = nil

    /// The line under an Approve that's off for want of the internet; nothing with it.
    @ViewBuilder private var offlineApprove: some View {
        if !internet.here {
            Text(words.line("chat.offline.approve")).font(.system(size: 12)).foregroundColor(Theme.soft)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("approval.offline")
        }
    }

    var body: some View {
        let (eyebrow, tone) = ApprovalLines.eyebrow(state, replaced: replaced, words)
        let stroke: Color = replaced ? Theme.line : state == .done ? Theme.ok : state.isFailure ? Theme.no : Theme.amber
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow(text: eyebrow, color: Self.color(tone))
                Spacer()
                if open {
                    Button(action: fold) { Text(words.line("coach.plan.fold_short")).font(.system(size: 13)).foregroundColor(Theme.dim) }
                        .buttonStyle(.plain)
                }
            }
            asked
            ApprovalDraft(model: model, card: card, replaced: replaced, grant: grant)
            // A sign-in that asks for more than the job, said above the buttons, in tafs cloud's words.
            if !replaced, let wider = card.widerWords { WiderLine(words: wider) }
            outcome
            if !replaced { answers }
        }
        // A request's buttons as wide as their words where the card is wide (design/card-on-a-computer).
        .requestButtonsFit()
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(stroke))
    }

    static func color(_ tone: ApprovalLines.Tone) -> Color {
        switch tone {
        case .ok: return Theme.ok
        case .dim: return Theme.dim
        case .no: return Theme.no
        case .amber: return Theme.amberText
        }
    }

    /// What it asks, in Coach's words (where the phone shows planque's), and the connection's line.
    @ViewBuilder private var asked: some View {
        if let title = card.title { Text(verbatim: title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink) }
        if let text = card.text {
            Text(verbatim: text).font(.system(size: 15)).foregroundColor(Theme.ink).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
        if let connection = ApprovalLines.connectionLine(card, grant: grant, words) {
            Label(connection, systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ok)
                .accessibilityIdentifier("approval.connection-done")
        } else if let grant {
            GrantWords(model: model, grant: grant, waits: card.answerState == nil && !replaced)
        }
    }

    /// Opened again once replaced, where to look; else why it didn't go through.
    @ViewBuilder private var outcome: some View {
        if replaced {
            Text(words.line("coach.newer_request_connection_below")).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
        } else if let failed = ApprovalLines.failedLine(card, state, words) {
            Text(verbatim: failed).font(.system(size: 14)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Decline, while it waits, and in Approve's place where to approve; a request planque refused
    /// says Coach has to change it instead.
    /// This card is a re-ask of Setup's reads, drawn as one below (`reaskDrawn`): the same test.
    private var isReask: Bool { model.reask(for: card) != nil && grant != nil && !replaced && card.answerState == nil }

    @ViewBuilder private var answers: some View {
        if ApprovalLines.requestRefused(state, grant: grant) {
            Text(words.line("coach.coach_mode_has_change_request")).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
        } else if state == .needsYou || state.isFailure {
            // Saying no grants nothing, so it's never signed: any Mac may, as the iPad's Decline, on a failed card already
            // answered too. Beside Approve where the phone is asked (`PhoneAskArea`, the card on a computer); above it otherwise.
            let declines = model.answering != card.key && ApprovalLines.declinable(card, state, replaced: replaced, grant: grant)
            let signsHere = model.cardStepOffered(card) && model.answering != card.key
            let besideApprove = signsHere || (!model.cardStepOffered(card) && !isReask && askPhone != nil)
            if model.answering == card.key {
                Text(words.line("coach.answering")).font(.system(size: 13)).foregroundColor(Theme.soft)
            } else if declines, !besideApprove {
                OutlineAction(title: words.line("coach.approval.decline")) { Task { await model.decline(card) } }
                    .disabled(model.answering != nil)
            }
            if signsHere {
                // The Card's step, on this Mac's security key (`SetupApproval`): its connection is made, and the Card is
                // what's left to approve. The connection's own approval stays the phone's. Approve first, Decline after it,
                // at its height.
                HStack(spacing: 10) {
                    Button(words.line("approval.approve")) { Task { await model.approveCard(card) } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.answering != nil || !internet.here)
                        .accessibilityIdentifier("approval.card-step.approve")
                    if declines {
                        Button(words.line("coach.approval.decline")) { Task { await model.decline(card) } }
                            .buttonStyle(OutlineButtonStyle(minHeight: 54))
                            .disabled(model.answering != nil)
                    }
                }
                offlineApprove
            } else if !isReask, let askPhone {
                // Approve, on a Mac that can't sign: the phone is asked, reads the grant or the taf's Card itself, and signs it
                // (3.1). The card waits; what planque or KIFF records shows once the chat is read again.
                PhoneAskArea(ask: model.grantPhoneAsks[card.key], asking: model.askingPhoneGrant == card.key,
                             what: words("approval.approve"), first: words.line("approval.approve"), send: askPhone, cancel: cancelAsk,
                             id: SetupApproval.connectionAlone(card) ? "approval.grant" : "approval.card", addPhone: addPhone,
                             decline: declines ? (words.line("coach.approval.decline"), { Task { await model.decline(card) } }) : nil,
                             busy: model.answering != nil || !internet.here)
                offlineApprove
            } else if !isReask, !canApprove, model.cardRead(card) != .read {
                // Not read yet: being read, then, a minute on or once a read failed, that it couldn't be read, with Try
                // again. Never "This device can't approve" of a card that isn't read (the card on a computer).
                CardReadingLine(model: model, card: card)
            } else if let key = ApprovalLines.approvePlaceKey(reask: isReask, canApprove: canApprove, onPhone: model.noAppOnPhone(card)) {
                // No Approve here. A re-ask can't be approved here and can be declined; any other card, on another device.
                Text(words.line(key)).font(.system(size: 12)).foregroundColor(Theme.soft)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("approval.approve-place")
                // The taf's Card, on a Mac with no phone to ask yet: adding this Mac with one is what makes it approvable.
                if !isReask, let addPhone, model.cardPhoneAskable(card) {
                    Button(action: addPhone) { Text(words.line("pair.view_only.add", ["device": words("device.mac")])) }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("approval.add-phone")
                }
            }
            if let why = model.notAnswered[card.key] {
                Text(words.line("coach.answer.failed_why", ["value": why])).font(.system(size: 12)).foregroundColor(Theme.no)
            }
        }
    }
}

/// The taf's Card as the approval would sign it, in KIFF's lines for the draft it names, as the
/// iPad's card draws it (SetupChatView.swift:1706-1745): under tafs cloud's words, dimmed, when the
/// Card is approved next; said while KIFF's draft is read, or why it couldn't be, with Try again;
/// or, with no draft and planque's grant read, tafs cloud's words for a Card approved next.
struct ApprovalDraft: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    let card: Thread.Card
    let replaced: Bool
    /// planque's grant for it: tafs cloud's words for a Card next are drawn only once it is read.
    let grant: AppConnections.Grant?

    var body: some View {
        let read = card.draft.flatMap { model.drafts[$0] }
        let draft = read?.draft
        return VStack(alignment: .leading, spacing: 8) {
            // tafs cloud's words for the Card signed now: above it and outside its box, read before Approve, on every approval
            // card it serves them on (a taf with no app's too), and whether or not its draft is read yet.
            if let said = ApprovalLines.cardNowWords(card) {
                Text(verbatim: said).font(.system(size: 13)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("approval.card-words")
            }
            Group {
                if let ask = model.reask(for: card), let grant, !replaced, card.answerState == nil {
                    // planque asks again for Setup's reads on a connection already made: its read Card as KIFF previews it,
                    // by kind, as the iPhone draws it. It's approved on the phone or the iPad with the approval key, so
                    // nothing here approves it or picks a kind (`onPhone`), and Approve's place says so (`answers`).
                    reaskDrawn(model.reaskDraft(for: card), grant: grant)
                        .task(id: ask.digest) { await model.loadReask(grant) }
                } else if let draft, ApprovalLines.drawsDraft(card, draft) {
                    drawn(draft)
                } else if let draft, draft.wordsMissing {
                    // A Card with terms and no KIFF lines would read as less than it allows: not drawn, and
                    // its Approve isn't offered (`cardStepOffered`).
                    Text(words.line("coach.card_draft_not_read", ["why": words("approval.card_words_missing")]))
                        .font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                } else if let id = card.draft, draft == nil, !replaced, card.answerState == nil {
                    // The Card isn't read yet: said, never a blank. KIFF's why, with Try again.
                    if case .failed(let why)? = read {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(words.line("coach.card_draft_not_read", ["why": why])).font(.system(size: 13)).foregroundColor(Theme.no)
                                .fixedSize(horizontal: false, vertical: true)
                            Button(words.line("common.try_again")) { Task { await model.read(draft: id) } }
                                .font(.system(size: 13, weight: .semibold))
                                .accessibilityIdentifier("approval.draft-try-again")
                        }
                    } else {
                        Text(words.line("coach.reading_kiff_words")).font(.system(size: 13)).foregroundColor(Theme.dim)
                    }
                } else if let next = ApprovalLines.cardNextWords(card, grant: grant) {
                    Text(verbatim: next).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("approval.card-next")
                }
            }
        }
    }

    /// The re-ask's read Card, or, before KIFF's preview is read, that it's being read or why it couldn't be.
    @ViewBuilder private func reaskDrawn(_ draft: AccountClient.Draft?, grant: AppConnections.Grant) -> some View {
        if let draft, draft.drawable {
            VStack(alignment: .leading, spacing: 6) {
                Eyebrow(text: draft.cardTitle(words))
                ForEach(Array(draft.lines().enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ToolKindsSection(rows: ToolKinds.rows(draft.cards ?? []), app: grant.vendor, onPhone: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
            .accessibilityIdentifier("approval.reask")
        } else if let draft, draft.wordsMissing {
            Text(words.line("coach.card_draft_not_read", ["why": words("approval.card_words_missing")]))
                .font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
        } else if case .failed(let why)? = model.reaskDrafts[grant.id] {
            VStack(alignment: .leading, spacing: 6) {
                Text(words.line("coach.card_draft_not_read", ["why": why])).font(.system(size: 13)).foregroundColor(Theme.no)
                    .fixedSize(horizontal: false, vertical: true)
                Button(words.line("common.try_again")) { Task { await model.loadReask(grant) } }
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityIdentifier("approval.reask-try-again")
            }
        } else {
            Text(words.line("coach.reading_kiff_words")).font(.system(size: 13)).foregroundColor(Theme.dim)
        }
    }

    private func drawn(_ draft: AccountClient.Draft) -> some View {
        let next = card.signs?.cardNext == true
        return VStack(alignment: .leading, spacing: 6) {
            if next, let said = card.signs?.words {
                Text(verbatim: said).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("approval.card-next")
            } else {
                Eyebrow(text: draft.cardTitle(words))
            }
            // With the person's picks, KIFF's preview of the draft: its "You said…" lines are what's drawn, and signed.
            let picksKey = CoachModel.kindPicksKey(draft.id, version: draft.version)
            let shown = model.kindPreviews[picksKey] ?? draft
            // KIFF's lines by category when what's signed carries them (design/card-lines-apple-mockup), else its Cards'
            // lines. Only `shown`'s: with picks, the preview is what's signed, never the un-picked draft's groups.
            if let mayDo = shown.mayDo, !mayDo.isEmpty {
                MayDoLinesView(lines: mayDo).opacity(next ? 0.6 : 1)
            } else {
                ForEach(Array(shown.lines().enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line).font(.system(size: 12, design: .monospaced)).foregroundColor(next ? Theme.dim : Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // What it may do, by kind, as KIFF classes each tool (design/coach-tool-kinds.md §2), as the iPad's.
            ToolKindsSection(rows: ToolKinds.rows(draft.cards ?? [], picks: model.kindPicks[picksKey] ?? [:],
                                                  preview: model.kindPreviews[picksKey]?.cards), app: grant?.vendor ?? "",
                             pick: { model.pickKinds($0, draft: draft) },
                             picks: model.kindPicks[picksKey] ?? [:])
            if let why = model.kindPickWhy[picksKey] {
                Text(verbatim: why).font(.system(size: 12)).foregroundColor(Theme.no)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("kinds.why")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
    }
}

/// The iPad's outlined button: 15 medium, at least 48 high, corner 14, its colour at 0.4.
/// A card this Mac hasn't read yet, in Approve's place (the card on a computer, as the iPhone's `cardNotRead`): "Reading the
/// request…", then, a minute after this Mac first drew it unread or once its read failed, that it couldn't be read, with Try
/// again, which reads its draft, or Coach's chat and its connections, once more, and starts the minute again. Redrawn every
/// five seconds.
struct CardReadingLine: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    let card: Thread.Card
    /// Try again under way: the card says it's being read, and its minute starts again.
    @State private var retrying = false

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 5)) { context in
            let read: ApprovalLines.CardRead = retrying ? .unread : model.cardRead(card)
            switch ApprovalLines.reading(card, read: read, since: model.readingSince(card), now: context.date) {
            case .notRead?:
                VStack(alignment: .leading, spacing: 8) {
                    Text(words.line("connect.approve_not_read", ["why": words.line("error.on_our_side")]))
                        .font(.system(size: 13)).foregroundColor(Theme.no)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(words.line("common.try_again")) {
                        Task {
                            retrying = true
                            await model.readAgain(card)
                            retrying = false
                        }
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .accessibilityIdentifier("approval.try-again")
                }
            case .reading?:
                Text(words.line("connect.reading_request")).font(.system(size: 13)).foregroundColor(Theme.dim)
            case nil:
                EmptyView()
            }
        }
        .accessibilityIdentifier("approval.reading")
    }
}

struct OutlineAction: View {
    let title: String
    var color: Color = Theme.ink
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title).font(.system(size: 15, weight: .medium)).foregroundColor(color)
                .frame(maxWidth: .infinity, minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(color.opacity(0.4)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// planque's own words for a connection's request, as the iPad's card shows them before Approve
/// (SetupChatView.swift:1693-1720): planque's text as sent, each tool's exact terms under Details, KIFF's
/// words for the connection's profile while the approval waits, and a warning when planque's digest isn't
/// the hash of what it sent. Read-only: this Mac approves no connection, the phone does, with these words.
struct GrantWords: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    let grant: AppConnections.Grant
    /// The approval still waits: KIFF's words for its profile are read and shown.
    let waits: Bool

    var body: some View {
        if let text = grant.text {
            Text(verbatim: text).font(.system(size: 15)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("approval.grant-text")
        }
        if let terms = grant.terms {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(terms.enumerated()), id: \.offset) { _, line in Text(verbatim: line) }
                }
                .font(.system(size: 11.5, design: .monospaced)).foregroundColor(Theme.dim).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            } label: {
                Text(words.line("common.details")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.blue)
            }
            .accessibilityIdentifier("approval.grant-terms")
        }
        if waits, grant.profile != nil {
            ProfileWordsView(words: model.shownWords(for: grant), failed: model.profileWordsFailed(for: grant).map { words($0) })
        }
        if grant.digestMatches == false {
            Text(words.line("connect.request_does_not_match_what")).font(.system(size: 13)).foregroundColor(Theme.no)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("approval.digest-mismatch")
        }
    }
}

/// KIFF's words for a connection's profile, as the iPad's `ProfileWordsView`: each line verbatim, in order, what KIFF
/// can't check in amber; while they're read, or why they couldn't be.
struct ProfileWordsView: View {
    @Environment(\.words) private var lines
    let words: ProfileWords?
    let failed: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(text: lines("coach.kiff_counts_way"))
            if let words {
                ForEach(Array(words.lines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line.text).font(.system(size: 13))
                        .foregroundColor(line.caution ? Theme.amberText : Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let failed {
                Text(verbatim: failed).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(lines("coach.reading_kiff_words_short")).font(.system(size: 13)).foregroundColor(Theme.dim)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
        .accessibilityIdentifier("approval.profile-words")
    }
}
