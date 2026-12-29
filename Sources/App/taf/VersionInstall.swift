import SwiftUI

/// Installing a version, forward or back (`VersionSwitch`), from Versions' Install this version, Finish, Stop it and
/// install and Draft its Card again, and from the knob's Make it live, as the iPad's `prepareSwitch`, `useVersion` and
/// `VersionCardSheet`.
extension TafPagesModel {
    /// Whether this Mac installs versions: with KIFF's client and the security key (confirming a Card, and signing an
    /// install that has none), for someone who isn't view-only.
    var installsVersions: Bool { account != nil && confirmWithKey != nil && signWithKey != nil && !viewOnly }

    /// Begins switching to `v`, as the iPad's `prepareSwitch`: the switch, with the KIFF draft its Card waits for, if any.
    func prepareSwitch(_ v: TafVersions.Version, redraft: Bool = false, stopBlocking: Bool = false) async -> TafVersions.Switching? {
        guard installsVersions, !v.live, installing == nil else { return nil }
        versionError = nil
        blockedInstall = nil
        stoppedWords = nil
        let cloud = cloud, taf = taf
        switch await VersionSwitch.prepare(n: v.n, words: Words.app, begin: {
            try await cloud.beginSwitch(of: taf, version: v.n, redraft: redraft, stopBlocking: stopBlocking)
        }) {
        case .begun(let begun):
            switching = begun.switching
            stoppedWords = begun.stoppedWords
            staleCard = nil
            return begun.switching
        case .blocked(let words):
            blockedInstall = v.n
            versionError = words
        case .failed(let why):
            versionError = why
        }
        return nil
    }

    /// The Card the switch to `v` waits for, read by this Mac itself before anything is signed.
    func versionCard(_ v: TafVersions.Version) async throws -> AccountClient.Draft {
        guard let account, let id = switching.flatMap({ $0.n == v.n ? $0.draft : nil }) else { throw KIFFError.unreadable }
        if let changed = changedCard, changed.id == id { return changed }
        return try await account.draft(id: id)
    }

    /// Installs `v`, as the iPad's `useVersion`. `shownDraft` is the Card's version the owner read: changed since, nothing
    /// is signed. Answers `.read` when the version brings a Card no one was shown, for the caller to show it.
    @discardableResult
    func useVersion(_ v: TafVersions.Version, shownDraft: String? = nil) async -> VersionSwitch.Done? {
        guard let account, let confirmKey = confirmWithKey, let signKey = signWithKey, installsVersions, !v.live, installing == nil else { return nil }
        installing = v.n
        defer { installing = nil }
        versionError = nil
        changedCard = nil
        let cloud = cloud, taf = taf, name = tafName
        let done = await VersionSwitch.use(
            taf: taf, n: v.n, shownDraft: shownDraft, words: Words.app,
            begin: { try await cloud.beginSwitch(of: taf, version: v.n) },
            readDraft: { try await account.draft(id: $0) },
            sign: { try await signKey($0, VersionSwitch.prompt(n: v.n, taf: name, withCard: false, words: Words.app)) },
            tapConfirm: { [weak self] change in
                guard let self, await self.askTapInstall(n: v.n, change: change, note: v.note) else { throw CancellationError() }
            },
            confirm: { try await confirmKey($0, VersionSwitch.prompt(n: v.n, taf: name, withCard: true, words: Words.app)) },
            cancel: { _ = try? await cloud.cancelSwitch(of: taf) },
            makeLive: { try await cloud.makeLive(of: taf, version: v.n, assertion: $0) })
        await loadVersions()
        switch done {
        case .live:
            // Every install changes what the taf is (its Card, or when it runs): the tafs are read again, so the sidebar and
            // the Overview show its new next run and state at once, not only after a version that brought a Card.
            await refreshTafs?()
            // Coach's held install of this version, if any, is answered too, so it never stays in Needs you.
            await installedVersion?(taf, v.n)
        case .read, .closed:
            break
        case .changed(let draft):
            changedCard = draft
            versionError = Words.app("version.out_of_date_card")
        case .stale(let line):
            staleCard = v.n
            versionError = line
        case .failed(let line):
            versionError = line
        }
        return done
    }

    /// Install this version, Finish, Stop it and install, or Draft its Card again: the switch begins, and a version that
    /// brings a Card answers it, to be read first; one with none goes live after the owner confirms. Nil when nothing is
    /// left to read.
    func install(_ v: TafVersions.Version, redraft: Bool = false, stopBlocking: Bool = false) async -> TafVersions.Version? {
        guard let sw = await prepareSwitch(v, redraft: redraft, stopBlocking: stopBlocking) else { return nil }
        if sw.draft != nil { return v }
        return await useVersion(v) == .read ? v : nil
    }
}

/// The Card a version brings, read before the security key confirms it, as the iPad's `VersionCardSheet`: each Card it
/// revises as it is now and as it will be, its new ones as one, and each it removes. Install this version confirms exactly
/// what this sheet shows; Cancel drops the switch, and the taf runs as it was.
struct VersionCardSheet: View {
    @Environment(\.words) private var words
    @ObservedObject var model: TafPagesModel
    let version: TafVersions.Version
    let close: () -> Void
    @State private var draft: AccountClient.Draft?
    @State private var unread: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(words.line("card.its_card")).font(Theme.display(22)).foregroundColor(Theme.ink)
                Spacer()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(verbatim: version.note.map { words("version.number_note", ["version": String(version.n), "note": $0]) }
                         ?? words("version.number", ["version": String(version.n)]))
                        .font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if let draft, draft.installable {
                        DraftCardsView(draft: draft)
                        Text(words.line(draft.retires?.isEmpty == false ? "version.card_note.removes" : "version.card_note.issues"))
                            .font(.system(size: 12)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                    } else if draft != nil || unread != nil {
                        Text(verbatim: unread ?? words.line("version.card_unreadable")).font(.system(size: 13)).foregroundColor(Theme.no)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    if let error = model.versionError {
                        Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack {
                // Not now: the switch it began is dropped, and the taf runs as it was.
                Button(words.line("common.cancel")) {
                    close()
                    Task { await model.cancelSwitch() }
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.installing == version.n ? words("version.installing") : words("version.install_this")) {
                    guard let shown = draft?.version else { return }
                    Task {
                        let done = await model.useVersion(version, shownDraft: shown)
                        switch done {
                        case .live?, .closed?: close()
                        // Changed since it was shown: read again, so the person reads what they'd approve.
                        case .changed(let changed)?: draft = changed
                        default: break
                        }
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .fixedSize()
                .disabled(draft?.installable != true || model.installing != nil)
            }
        }
        .padding(20)
        .frame(width: 520, height: 560)
        .background(Theme.background)
        .task {
            do {
                let read = try await model.versionCard(version)
                draft = read
                if read.wordsMissing { unread = words("version.card_not_read", ["why": words("approval.card_words_missing")]) }
            } catch {
                unread = words("version.card_not_read", ["why": NeedsYouModel.why(error)])
            }
        }
    }
}

/// The Cards a draft brings, as the owner reads them before the security key, as the iPad's `DraftCardsView`.
struct DraftCardsView: View {
    @Environment(\.words) private var words
    let draft: AccountClient.Draft

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // KIFF's lines by category when the draft carries them, as the approval card draws them: what goes away and
            // what stays as before are KIFF's to say. Its Cards' own lines only where it carries none.
            if let mayDo = draft.mayDo, !mayDo.isEmpty {
                panel { MayDoLinesView(lines: mayDo) }
            } else {
                cards
            }
        }
    }

    /// Each Card's own lines, new, changed or as it is. A Card the version takes away has no panel of its own: KIFF
    /// serves no draft that takes something away without a line that says it.
    private var cards: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(draft.shown().enumerated()), id: \.offset) { _, shown in
                switch shown {
                case .new(let lines):
                    panel {
                        Eyebrow(text: words.line("version.new_card"))
                        strong(lines)
                    }
                case .one(let now, let after, let unchanged):
                    panel {
                        if unchanged {
                            // Re-issued as it is: its terms once, not a now and after.
                            Eyebrow(text: words.line("version.unchanged"))
                            soft(after)
                        } else {
                            Eyebrow(text: words.line("version.changes_card"))
                            label(words("version.now"))
                            soft(now)
                            label(words("version.after"))
                            strong(after)
                        }
                    }
                }
            }
        }
    }

    private func panel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6, content: content)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
    }

    private func strong(_ lines: [String]) -> some View {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            Text(verbatim: line).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func soft(_ lines: [String]) -> some View {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            Text(verbatim: line).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A version a plain click installs (tafs cloud's `confirm: tap` for a change that widens nothing), as the iPad's
/// `TapInstall`: what it changes, then its note, with Install and Cancel. No key is asked.
struct TapInstall: Identifiable {
    let id = UUID()
    let n: Int
    let line: String
    let note: String?
    fileprivate let answer: (Bool) -> Void

    /// The alert's text: what it changes, then the version's note.
    var message: String {
        [line, note.map { Words.app("version.number_note", ["version": String(n), "note": $0]) }].compactMap { $0 }.joined(separator: "\n\n")
    }
}

extension TafPagesModel {
    /// Shows what a click-installed version changes and waits for Install (true) or Cancel (false), as the iPad's
    /// `askTapInstall`. A second ask answers the first with Cancel.
    func askTapInstall(n: Int, change: TafVersions.VersionChange, note: String?) async -> Bool {
        answerTapInstall(false)
        let note = note.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        return await withCheckedContinuation { continuation in
            var answered = false
            tapInstall = TapInstall(n: n, line: change.line(Words.app), note: note) { ok in
                guard !answered else { return }
                answered = true
                continuation.resume(returning: ok)
            }
        }
    }

    /// The owner's answer to the click install on screen; nothing when none is.
    func answerTapInstall(_ ok: Bool) {
        guard let prompt = tapInstall else { return }
        tapInstall = nil
        prompt.answer(ok)
    }
}

/// The Install prompt for a click-installed version, on any screen that installs versions: Install or Cancel, as the
/// iPad's alert.
struct TapInstallAlert: ViewModifier {
    @ObservedObject var model: TafPagesModel

    func body(content: Content) -> some View {
        content.alert(Words.app("version.install_title", ["version": String(model.tapInstall?.n ?? 0)]), isPresented: Binding(
            get: { model.tapInstall != nil },
            set: { if !$0 { model.answerTapInstall(false) } }
        )) {
            Button(Words.app("version.install")) { model.answerTapInstall(true) }
            Button(Words.app("common.cancel"), role: .cancel) { model.answerTapInstall(false) }
        } message: {
            Text(verbatim: model.tapInstall?.message ?? "")
        }
    }
}

/// A version installed from a Mac that asks its phone (no security key here), as tafs-windows' `TafSwitch.AskAsync`: the
/// switch asked of the phone, so the taf runs on until the yes; what came of it read from the versions; and a version that
/// changes what the taf may do then asks for its Card, KIFF's confirm of that very draft, a second yes. One button
/// hands a card a computer can't sign to the phone.
extension TafPagesModel {
    /// Whether this Mac asks its phone to install a version: a session that signs asks with its device key, no security key
    /// to install with here, and someone who isn't view-only. A Mac added with a phone is view-only in KIFF's word for what it
    /// approves itself (`Me.viewOnly`, approval mode `phone`), and asks that phone: `asksPhone` says so, or it would never ask.
    var asksPhoneForVersions: Bool { account?.sign != nil && !installsVersions && (!viewOnly || asksPhone) }

    /// Asks the phone to install version `n`: its switch, then its Card if it waits for one. Nothing is asked of a version
    /// that's live by now; one that already waits for its Card goes to its Card. The versions and the tafs are read after.
    func askPhoneToInstall(_ n: Int) async {
        guard asksPhoneForVersions, let account, versionAsker?.waits != true, installing == nil else { return }
        versionError = nil
        await loadVersions()
        var stage = VersionAsk.look(versions: versionList, switching: switching, n: n)
        if stage == .live { return }
        let taf = taf
        if stage == .neither {
            guard await askPhone(for: n, account, { VersionAsk.switchAsk(taf: taf, n: n) }) else { return }
            stage = await afterPhoneYes(n, untilCard: true)
        }
        if case .waitsForCard(let draft) = stage {
            // The Card as KIFF keeps it, read here, is the one asked for: a draft changed since isn't what the person read.
            guard let read = try? await account.draft(id: draft) else {
                versionError = Words.app("version.not_live", ["n": String(n), "why": Words.app("kiff.kiff_did_not_answer_expected")])
                return
            }
            guard await askPhone(for: n, account, { VersionAsk.cardAsk(draft: draft, version: read.version) }) else {
                // No yes to the Card: the switch is dropped, so the taf runs as it was.
                await cancelSwitch()
                return
            }
            stage = await afterPhoneYes(n, untilCard: false)
        }
        await refreshTafs?()
        if stage == .live { await installedVersion?(taf, n) }
    }

    /// Withdraws the version's open ask (Cancel): what the phone hadn't signed is never installed.
    func cancelVersionAsk() async {
        await versionAsker?.cancel()
    }

    /// One ask of the phone for version `n`, drawn through `versionAsk`; whether the phone signed it.
    private func askPhone(for n: Int, _ account: AccountClient, _ make: @escaping @MainActor () -> Ask?) async -> Bool {
        guard let calls = versionAskCalls.flatMap({ $0({ make() }) }) ?? PhoneAsk.Calls.session(account, ask: { make() }) else { return false }
        weak var made: PhoneAsk?
        let asker = PhoneAsk(calls: calls, still: { [weak self] in made != nil && self?.versionAsker === made },
                             changed: { [weak self] in
                                 guard let self, let made, self.versionAsker === made else { return }
                                 self.versionAsk = made.state
                                 self.askingVersion = made.sending
                             }, wait: versionAskWait)
        made = asker
        versionAsker = asker
        versionAskFor = n
        return await asker.ask() == .approved
    }

    /// The versions read after a yes until `n` is live, or, after the switch's yes, waits for its Card: the yes is counted
    /// before tafs cloud has installed anything. Read for long enough and neither, with no switch under way: it isn't live.
    private func afterPhoneYes(_ n: Int, untilCard: Bool) async -> VersionAsk.Look {
        for look in 1...VersionAsk.looks {
            await loadVersions()
            let now = VersionAsk.look(versions: versionList, switching: switching, n: n)
            if now == .live { return .live }
            if untilCard, case .waitsForCard = now { return now }
            if look < VersionAsk.looks {
                if let wait = versionLookWait { await wait() } else { try? await Task.sleep(nanoseconds: VersionAsk.lookEvery) }
            }
        }
        if switching == nil { versionError = Words.app("version.not_live", ["n": String(n), "why": ""]).trimmingCharacters(in: .whitespaces) }
        return .neither
    }
}
