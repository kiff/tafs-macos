import AppKit
import SwiftUI

@MainActor
final class UsageModel: ObservableObject {
    enum Read<Value: Equatable>: Equatable {
        case loading
        case loaded(Value)
        case unread(why: String)
    }

    @Published private(set) var balance: Read<Usage.Balance> = .loading
    @Published private(set) var credits: Read<Usage.Credits> = .loading
    /// Whether the last period is shown, not this one.
    @Published private(set) var previous = false
    /// KIFF's side: the plan, its packs and members' requests, as the iPad's `usage`. A read
    /// that fails keeps what was read, and says why (`usageError`).
    @Published private(set) var usage: KIFFUsage?
    @Published private(set) var usageError: String?
    /// What kiff.dev sells this reader now (KIFF's `can_buy.web`); nil until read, or when the read failed: no web button.
    @Published private(set) var webSale: WebSale?
    /// Why the last request wasn't sent, withdrawn or declined, as the iPad's `planMessage`.
    @Published private(set) var planMessage: String?
    /// A raise is on its way: Raise the limit waits, and a second click asks nothing.
    @Published private(set) var raising = false
    /// The last raise went through and the balance hasn't been read since: only a read is offered, so a second click
    /// never raises it again for a balance the screen no longer shows (the iPad's `balanceStale`).
    @Published private(set) var balanceStale = false
    /// Why the last raise didn't go, in the app's words; nil once it did.
    @Published private(set) var raiseWhy: String?
    /// What KIFF lists for this account (`GET /v1/offering?channel=web`), for the plans' own screen (`PlansView`). A read
    /// that fails keeps the last one read, and says why (`offeringError`).
    @Published private(set) var offering: Offering?
    @Published private(set) var offeringError: String?

    private let cloud: CloudClient
    /// KIFF, for its usage and the requests; nil reads tafs cloud's halves alone.
    private let account: AccountClient?
    /// The person confirms before the device key signs a decline, as the iPad's
    /// `signer.sign(_:reason:)`: Touch ID, or the Mac's password. Throws when not confirmed.
    private let confirm: (String) async throws -> Void
    private var asked = 0
    /// The decline on its way: cancelled at sign-out, so none outlives its session.
    private var declining: Task<Void, Never>?
    /// This Mac approves nothing itself (KIFF's `view` or `phone`): a raise is the phone's (`RaiseOnPhone`).
    var viewOnly = false

    init(cloud: CloudClient, account: AccountClient? = nil,
         confirm: @escaping (String) async throws -> Void = NeedsYouModel.confirmOwner) {
        self.cloud = cloud
        self.account = account
        self.confirm = confirm
    }

    /// One taf's runs in the period shown, for its line's sheet, as the iPad's `TafCreditsView(taf:previous:)`.
    func runs(of taf: String) -> TafCreditsModel { TafCreditsModel(cloud: cloud, taf: taf, previous: previous) }

    /// Each half is read on its own: one that can't be read doesn't take the other away. Then
    /// KIFF's usage, as the iPad's `refreshUsage` (AppModel.swift:3344-3375).
    func load() async {
        do { balance = .loaded(try await cloud.balance()) } catch { balance = .unread(why: NeedsYouModel.why(error)) }
        await loadCredits()
        await loadUsage()
    }

    /// KIFF's usage: what's read replaces what was; a read that fails keeps it, and says why.
    private func loadUsage() async {
        guard let account else { return }
        do {
            let read = try await account.usage()
            usage = read
            usageError = nil
            // What kiff.dev sells, only where KIFF lists a store; whoever bills the plan, since packs are sold on kiff.dev
            // to an App Store subscriber too (KIFF's `can_buy.web` says what).
            webSale = read.store != nil ? try? await account.webSale() : nil
        } catch {
            usageError = Words.app("billing.plan_could_not_read_kiff", ["why": Self.plainWhy(error)])
        }
    }

    /// What kiff.dev sells this account, read when the plans' own screen opens (`PlansView`) and on its Read again: what's
    /// read replaces what was; a read that fails keeps it, and says why.
    func loadOffering() async {
        guard let account else { return }
        do {
            offering = try await account.offering()
            offeringError = nil
        } catch {
            offeringError = Words.app("billing.plans_could_not_read", ["why": Self.plainWhy(error)])
        }
    }

    /// The packs a member may ask for, as the iPad's `offeredPacks` (AppModel.swift:3556-3558):
    /// the First month pack first, only while tafs cloud says it can be bought.
    var offeredPacks: [KIFFUsage.Store.Pack] {
        var firstMonth = false
        if case .loaded(let balance) = balance { firstMonth = balance.firstMonthReady }
        return usage?.store?.offered(firstMonth: firstMonth) ?? []
    }

    /// Asks the account's admins, with a reason: for a raise of the spend limit, or for a pack,
    /// as the iPad's `askAdmin(raise:pack:reason:)` (AppModel.swift:3581-3593).
    func askAdmin(raise: Bool, pack: KIFFUsage.Store.Pack? = nil, reason: String) async -> Bool {
        planMessage = nil
        guard let account else { return false }
        do {
            _ = try await account.askAdmin(raise: raise, pack: raise ? nil : pack?.id,
                                           reason: reason.trimmingCharacters(in: .whitespacesAndNewlines))
            await load()
            return true
        } catch {
            planMessage = Words.app("billing.request.not_sent", ["why": Self.plainWhy(error)])
            return false
        }
    }

    /// A purchase was opened on kiff.dev: when the window comes back, the plan is read again (`cameBack`).
    private(set) var awaitingWeb = false

    /// kiff.dev's page for a plan or a credit pack (`WebCheckout.upgradeURL`), in the app's language; nil for anything the
    /// Mac never asks. Opening it marks the plan to be read again when the app comes back.
    func upgradeURL(_ item: WebCheckout) -> URL? {
        planMessage = nil
        guard let account, let url = item.upgradeURL(language: account.language) else { return nil }
        awaitingWeb = true
        return url
    }

    /// The app came back to the front: after a purchase opened on kiff.dev, the plan and the credits are read again, so
    /// what was bought shows here. Nothing is read otherwise.
    func cameBack() async {
        guard awaitingWeb else { return }
        awaitingWeb = false
        await load()
    }

    /// Takes back this person's request, as the iPad's `withdrawRequest` (AppModel.swift:3596-3605).
    func withdrawRequest(_ request: PackRequest) async {
        planMessage = nil
        guard let account else { return }
        do {
            _ = try await account.withdrawRequest(request.id)
        } catch {
            planMessage = Words.app("billing.request.not_withdrawn", ["why": Self.plainWhy(error)])
        }
        await load()
    }

    /// Starts a decline that sign-out can stop (`cancelAnswers`); `done` hears whether it went.
    func startDecline(_ request: PackRequest, note: String, done: @escaping (Bool) -> Void) {
        guard declining == nil else { return }
        declining = Task { [weak self] in
            let went = await self?.declineRequest(request, note: note) ?? false
            self?.declining = nil
            if !Task.isCancelled { done(went) }
        }
    }

    /// Stops the decline on its way: the session is ending, as the iPad's `accountGeneration`.
    func cancelAnswers() {
        declining?.cancel()
        declining = nil
    }

    /// Declines a member's request, with a note, as the iPad's `declineRequest`
    /// (AppModel.swift:3672-3696): the admin's answer, confirmed with Touch ID or the Mac's
    /// password, then signed by the device key. A prompt closed or failed sends nothing: closed, it
    /// says "Cancelled. Nothing changed." (`approval.cancelled`), as every app does where nothing
    /// is pending after; failed, "Not sent: it wasn't confirmed." A decline whose session ended
    /// while the prompt was up sends nothing and says nothing, and one that ended while it went
    /// says nothing (`gen == accountGeneration`, :3681 and :3689).
    func declineRequest(_ request: PackRequest, note: String) async -> Bool {
        planMessage = nil
        guard let account else { return false }
        guard account.sign != nil else {
            planMessage = Words.app("sign_in.again_to_sign")
            return false
        }
        do { try await confirm(Words.app("billing.request.decline_prompt")) } catch {
            guard !Task.isCancelled else { return false }
            planMessage = NeedsYouModel.closed(error) ? Words.app("approval.cancelled") : Words.app("common.not_sent_unconfirmed")
            return false
        }
        guard !Task.isCancelled else { return false }
        do {
            _ = try await account.declineRequest(request.id, note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            guard !Task.isCancelled else { return false }
            planMessage = Words.app("billing.request.not_declined", ["why": Self.plainWhy(error)])
            await load()
            return false
        }
        guard !Task.isCancelled else { return false }
        await load()
        return true
    }

    /// Raises the spend limit one step, as the iPad's `raiseLimit`: for someone who manages billing, from the limit tafs
    /// cloud's balance offers (`raise.from_cents`). The owner confirms first, **every time** (Touch ID or the Mac's
    /// password, never cached): no request is built and nothing is signed before it. Then KIFF's `PUT`, signed by the
    /// device key, and the balance read again. A raise from a limit that moved meanwhile reads the balance again and
    /// says so; one at the ceiling says to contact KIFF.
    func raiseLimit(managesBilling: Bool) async {
        raiseWhy = nil
        guard managesBilling, let account, case .loaded(let balance) = balance, let raise = balance.raise, raise.drawn else {
            raiseWhy = Words.app("card.limit_can_not_raised_right")
            return
        }
        guard !balanceStale else {
            raiseWhy = Words.app("card.limit_raised_read_balance_again")
            return
        }
        guard !raising else { return }
        // On a Mac that approves nothing itself, where it's done, before any confirm: KIFF would refuse it.
        if let phone = RaiseOnPhone.line(viewOnly: viewOnly) {
            raiseWhy = Words.app(phone.key, ["place": Words.app(phone.placeKey)])
            return
        }
        guard account.sign != nil else {
            raiseWhy = Words.app("sign_in.again_to_sign")
            return
        }
        raising = true
        defer { raising = false }
        // The prompt names the new limit, tafs cloud's own words for this raise.
        do { try await confirm(Words.app("usage.raise_limit.prompt") + ": " + raise.words) } catch {
            guard !Task.isCancelled else { return }
            raiseWhy = NeedsYouModel.closed(error) ? nil : Words.app("common.not_sent_unconfirmed")
            return
        }
        guard !Task.isCancelled else { return }
        do {
            try await account.raiseLimit(from: raise.fromCents)
        } catch KIFFError.refused(_, let code) where code == "limit_changed" {
            await load()
            raiseWhy = Words.app("usage.limit_changed")
            return
        } catch KIFFError.refused(_, let code) where code == "limit_ceiling" {
            raiseWhy = Words.app("usage.limit_ceiling")
            return
        } catch KIFFError.refused(_, let code) where RaiseOnPhone.line(viewOnly: false, refused: code) != nil {
            let phone = RaiseOnPhone.line(viewOnly: false, refused: code)!
            raiseWhy = Words.app(phone.key, ["place": Words.app(phone.placeKey)])
            return
        } catch {
            raiseWhy = Words.app("usage.raise_limit.not_raised", ["why": Self.plainWhy(error)])
            return
        }
        // It went through. Until the balance is read again, only a read is offered.
        balanceStale = true
        await readAfterRaise()
    }

    /// tafs cloud offers a raise now (`balance.raise`), with the limit now drawn.
    var offersRaise: Bool {
        if case .loaded(let balance) = balance { return balance.raise?.drawn == true }
        return false
    }

    /// Reads the balance again after a raise, as the iPad's Read again: once read, Raise the limit is offered again.
    func readAfterRaise() async {
        await load()
        if case .loaded = balance { balanceStale = false }
    }

    /// Why KIFF didn't take a request or a read, in the app's plain words, never KIFF's code, as
    /// the iPad's `KIFFError.errorDescription` (KIFFClient.swift:34-36) and `PlainError.words`:
    /// a 401 is signed out; any other refusal is its status's line (`StepRefusal.plainKey`).
    static func plainWhy(_ error: Error) -> String {
        switch error {
        case KIFFError.refused(401, _): return Words.app("error.signed_out")
        case KIFFError.refused(let status, _): return Words.app(StepRefusal.plainKey(status: status))
        case KIFFError.unreadable: return Words.app("error.ours")
        default: return error.localizedDescription
        }
    }

    func show(previous: Bool) async {
        guard previous != self.previous else { return }
        self.previous = previous
        credits = .loading
        await loadCredits()
    }

    private func loadCredits() async {
        asked += 1
        let mine = asked
        do {
            let read = try await cloud.credits(previous: previous)
            if mine == asked { credits = .loaded(read) }
        } catch {
            if mine == asked { credits = .unread(why: NeedsYouModel.why(error)) }
        }
    }
}

/// Plan & usage: the balance and the period's credits, in tafs cloud's words, then members'
/// requests to the account's admins, as the iPad's. Nothing is bought from this screen.
struct UsageView: View {
    @Environment(\.words) private var words
    @ObservedObject var model: UsageModel
    /// Whether this person manages billing (KIFF's `billing.manage`): they answer members'
    /// requests; anyone else asks an admin.
    var managesBilling = true
    /// A taf's name by its tafs cloud id, while it's listed: its line opens its runs only then, as
    /// the iPad's opens only for a taf (a removed taf's line doesn't).
    var tafName: (String) -> String? = { _ in nil }
    @State private var asking = false
    @State private var showingPlans = false
    @State private var declining: PackRequest?
    /// A taf's runs, opened from its line.
    @State private var runs: OpenRuns?

    /// A taf's line opened: its runs' model and its name for the sheet's head.
    struct OpenRuns: Identifiable {
        let model: TafCreditsModel
        let name: String
        var id: String { model.taf }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // The screen's name sits small and centred at the top, as on the iPad.
                Text(words.line("usage.title")).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
                    .frame(maxWidth: .infinity).padding(.top, 18).padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                panel(stroke: balanceStroke) { balance }
                // Why the last request didn't go, as the iPad's `planMessage` panel.
                if let message = model.planMessage {
                    panel { Text(verbatim: message).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true) }
                }
                if let u = model.usage {
                    // In the iPad's order: who bills, then asking an admin, then members' requests.
                    billingPanel(u)
                    plansPanel(u)
                    askPanel(u)
                    requestsPanel(u)
                }
                panel {
                    Eyebrow(text: words.line("usage.credits"))
                    periods
                    creditsTotal
                }
                creditsRows
                // KIFF's read failed: requests wait on it, said once.
                if model.usage == nil, let why = model.usageError {
                    panel { Text(verbatim: why).font(.system(size: 14)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .padding(.horizontal, Look.inset)
            .padding(.bottom, Look.inset)
            .pageColumn(.reading)
        }
        .background(Theme.background)
        .task { await model.load() }
        // Back from kiff.dev's page: the plan is read again, so a purchase shows here (`UsageModel.cameBack`).
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.cameBack() }
        }
        .sheet(isPresented: $asking) {
            AskAdminView(model: model, raise: model.usage.flatMap(Self.asks)).environment(\.words, words)
        }
        .sheet(item: $declining) { DeclineRequestView(model: model, request: $0).environment(\.words, words) }
        .sheet(isPresented: $showingPlans) {
            PlansView(model: model) { showingPlans = false }.environment(\.words, words)
        }
        .sheet(item: $runs) { open in
            TafCreditsView(model: open.model, name: open.name) { runs = nil }.environment(\.words, words)
        }
    }

    /// Who bills the plan, in one line, as the iPad's `billingPanel` (UsageView.swift:121-153):
    /// Apple's with Manage. After a move from Solo to Company, while Solo still renews with
    /// Apple, a line says so with Cancel Solo. Both open the Apple account's subscriptions in the
    /// App Store, as the iPad's `manageSubscriptions`; the app never points anywhere else to buy.
    /// The plans: one row, Choose a plan, or Change plan on a plan, that opens them on their own screen (`PlansView`), the
    /// only one that draws them, for whoever manages billing alone. Anyone else gets this screen's own lines: who bills the
    /// plan, and Ask an admin. This screen is the account's plan and usage.
    @ViewBuilder private func plansPanel(_ u: KIFFUsage) -> some View {
        if managesBilling, let store = u.store, !store.tiers.isEmpty || !(model.offering?.plans.isEmpty ?? true) {
            let onAPlan = model.offering?.plans.contains(where: \.current) ?? store.tiers.contains(where: \.current)
            panel {
                Button { showingPlans = true } label: {
                    HStack {
                        Text(words.line(onAPlan ? "usage.change_plan" : "usage.choose_plan"))
                            .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.system(size: 13)).foregroundColor(Theme.soft)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .accessibilityIdentifier("usage.plans")
        }
    }

    /// "Get {name} on kiff.dev": kiff.dev's page for it, opened in the browser (`WebCheckout.upgradeURL`).
    private func onWeb(_ name: String, _ item: WebCheckout, id: String) -> some View {
        Button(words.line("billing.tier_on_web", ["plan": name])) {
            if let url = model.upgradeURL(item) { NSWorkspace.shared.open(url) }
        }
        .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func billingPanel(_ u: KIFFUsage) -> some View {
        if let line = u.billingLine {
            panel {
                HStack {
                    Text(words.line(line)).font(.system(size: 15)).foregroundColor(Theme.ink)
                    Spacer()
                    if u.managedByApple {
                        Button(words.line("usage.manage")) { NSWorkspace.shared.open(KIFFUsage.appleSubscriptions) }
                            .buttonStyle(.plain).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.amberText)
                    }
                }
                if let until = u.soloStillRenews {
                    HStack(alignment: .firstTextBaseline) {
                        Text(words.line("usage.company_billed_kiff_solo_bought", ["time": AppDates.formatter(words, date: .long).string(from: until)]))
                            .font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(words.line("usage.cancel_solo")) { NSWorkspace.shared.open(KIFFUsage.appleSubscriptions) }
                            .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
                    }
                }
            }
        }
    }

    /// For someone who doesn't manage billing, on a plan where they can ask, as the iPad's
    /// `askPanel` (UsageView.swift:57-80): their request waiting, with Withdraw; else the last
    /// answer, and Ask an admin.
    @ViewBuilder private func askPanel(_ u: KIFFUsage) -> some View {
        if !managesBilling {
            if let mine = Self.waiting(u, managesBilling: false) {
                panel {
                    Eyebrow(text: words.line("usage.requests.waiting"))
                    Text(words.line("usage.admin_answers", ["detail": Self.askedLine(mine, words: words)])).font(.system(size: 15)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(words.line("usage.requests.withdraw")) { Task { await model.withdrawRequest(mine) } }.buttonStyle(OutlineButtonStyle())
                }
            } else {
                if let answer = Self.lastAnswer(u, managesBilling: false, words: words) {
                    panel { Text(verbatim: answer).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true) }
                }
                if Self.asks(u) != nil {
                    if balanceWaiting {
                        Button(words.line("usage.requests.ask_admin")) { asking = true }.buttonStyle(PrimaryButtonStyle())
                    } else {
                        Button(words.line("usage.requests.ask_admin")) { asking = true }.buttonStyle(OutlineButtonStyle())
                    }
                }
            }
        }
    }

    /// Members' requests waiting for an answer, for someone who manages billing, as the iPad's
    /// `requestsPanel` (UsageView.swift:83-117): each one's line and reason, with Decline. A raise
    /// is answered on the iPad by raising the limit and a pack by buying it: both are signed with
    /// the approval key or bought in the App Store, so neither is on this Mac yet.
    @ViewBuilder private func requestsPanel(_ u: KIFFUsage) -> some View {
        let open = Self.openRequests(u, managesBilling: managesBilling)
        if !open.isEmpty {
            panel(stroke: Theme.amber.opacity(0.5)) {
                Eyebrow(text: words.line("usage.requests.title"), color: Theme.amber)
                ForEach(open) { r in requestRow(r, in: u) }
            }
        }
    }

    /// One member's request: its line and reason, for a raise the limit now (or that it can't be raised here), and the buttons.
    @ViewBuilder private func requestRow(_ r: PackRequest, in u: KIFFUsage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: Self.requestLine(r, in: u, words: words)).font(.system(size: 15)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !r.reason.isEmpty {
                Text(verbatim: r.reason).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            if r.kind == "raise", let line = raiseRequestLine {
                Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                // A member's raise request is answered by raising: one raise answers every open one, only
                // where tafs cloud offers it, as the iPad's `answerRaise`.
                if r.kind == "raise", model.offersRaise, !model.balanceStale {
                    Button(words.line("usage.raise_limit_button")) { Task { await model.raiseLimit(managesBilling: managesBilling) } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(model.raising)
                }
                Button(words.line("usage.requests.decline")) { declining = r }.buttonStyle(OutlineButtonStyle())
            }
        }
    }

    /// Beside a member's raise request: the limit now, or, when it can't be drawn, that it can't be raised here (as Android).
    private var raiseRequestLine: String? {
        guard !model.balanceStale, case .loaded(let balance) = model.balance, let raise = balance.raise else { return nil }
        return raise.fromLine(words) ?? words("card.limit_can_not_raised_right")
    }

    private var balanceWaiting: Bool {
        if case .loaded(let balance) = model.balance { return balance.waiting }
        return false
    }

    /// A panel as the iPad's: radius 18, continuous.
    private func panel<Content: View>(stroke: Color = Theme.line, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(stroke))
    }

    /// The balance's edge, by its tone as on the iPad: red while the tafs wait, amber with a
    /// warning, else the plain line.
    private var balanceStroke: Color {
        guard case .loaded(let balance) = model.balance else { return Theme.line }
        if balance.waiting { return Theme.no.opacity(0.5) }
        if balance.warning != nil { return Theme.amber.opacity(0.5) }
        return Theme.line
    }

    /// Raise the limit, as the iPad's: for whoever manages billing, where tafs cloud offers it, by its words; after a
    /// raise, until the balance is read again, only Read it again. Each click confirms first (Touch ID or the password).
    @ViewBuilder private func raiseRow(_ balance: Usage.Balance) -> some View {
        if model.balanceStale {
            Text(words.line("usage.raised_unread")).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Button(words.line("usage.read_again")) { Task { await model.readAfterRaise() } }
                .buttonStyle(OutlineButtonStyle())
                .accessibilityIdentifier("balance-read-again")
        } else if managesBilling, let raise = balance.raise, !raise.drawn {
            // The limit now can't be drawn (no currency, or one ISO gives no digits): no Raise, as Windows and Linux,
            // since the raise signs a `from_cents` the owner wouldn't see.
            Text(words.line("card.limit_can_not_raised_right")).font(.system(size: 13)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
        } else if managesBilling, let raise = balance.raise {
            // The limit now, before the click, beside the offer's words for the new one, as the iPad's: from the signed
            // `from_cents` in the account's currency.
            if let from = raise.fromLine(words) {
                Text(verbatim: from).font(.system(size: 13)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            Button { Task { await model.raiseLimit(managesBilling: managesBilling) } } label: {
                Label(model.raising ? words("usage.raising") : raise.words, systemImage: "lock.fill")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.raising)
            .accessibilityIdentifier("raise-limit")
        }
        if let why = model.raiseWhy {
            Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var balance: some View {
        switch model.balance {
        case .loading:
            reading
        case .unread(let why):
            Text(words.line("usage.balance_not_read", ["why": why])).font(.system(size: 14)).foregroundColor(Theme.no)
        case .loaded(let balance):
            Text(verbatim: balance.words).font(.system(size: 17, weight: .semibold)).foregroundColor(balance.waiting ? Theme.no : Theme.ink)
            if let meter = balance.meter {
                Meter(fraction: Double(meter) / 100, color: balance.state == "ok" ? Theme.ok : Theme.amber)
                    .accessibilityElement()
                    .accessibilityLabel(words.line("usage.label"))
                    .accessibilityValue(words.number(meter) + " %")
            }
            if let detail = balance.detail { Text(verbatim: detail).font(.system(size: 14)).foregroundColor(Theme.soft) }
            raiseRow(balance)
            if let warning = balance.warning {
                // Its colour is its tone: red while the tafs wait, else amber.
                Text(verbatim: warning).font(.system(size: 14, weight: .semibold)).foregroundColor(balance.waiting ? Theme.no : Theme.amberText)
            }
            // No plan line here: the iPad draws `plan_line` only on Account's Plan card, and under
            // the headline it said the headline again.
            // Where to buy on a computer, for whoever manages billing (the iPad's buying is the App Store's): Solo and
            // credits in the tafs app on the phone, Company on kiff.dev (`Usage.teamCheckout`), as every desktop says it.
            // Only what tafs cloud's `buy` offers (`Usage.whereToBuy`): nothing under a company's agreement.
            let buying = Usage.whereToBuy(balance, plan: model.usage?.plan)
            if managesBilling, buying.phone {
                Divider().padding(.vertical, 2)
                // What credits buy, before where to buy them, as the iPad's Add credits says it (kiff/tafs#2177).
                Text(words.line(Usage.creditsBuyKey)).font(.system(size: 14)).foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("usage.credits_buy")
                Text(words.line("billing.buy_on_phone")).font(.system(size: 14)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("usage.buy_on_phone")
                // The credit packs on kiff.dev too, exactly those KIFF says kiff.dev sells this reader (`can_buy.web.packs`).
                ForEach(model.usage?.packsOnWeb(model.webSale) ?? []) { pack in
                    onWeb(pack.name, .pack(pack.id), id: "usage.pack_on_web.\(pack.id)")
                }
                if buying.team {
                    Link(words.line("billing.team_on_web"), destination: Usage.teamCheckout)
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
                        .accessibilityIdentifier("usage.team_on_web")
                }
            }
        }
    }

    /// Last period and This period, as the iPad's two-part switch.
    private var periods: some View {
        HStack(spacing: 0) {
            period(words("usage.last_period"), previous: true)
            period(words("usage.this_period"), previous: false)
        }
        .padding(2)
        .background(Capsule().fill(Theme.raised))
    }

    private func period(_ title: String, previous: Bool) -> some View {
        let selected = model.previous == previous
        return Button { Task { await model.show(previous: previous) } } label: {
            Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular)).foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(Capsule().fill(selected ? Theme.panel : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var creditsTotal: some View {
        switch model.credits {
        case .loading:
            reading
        case .unread(let why):
            Text(words.line("usage.credits_not_read", ["why": why])).font(.system(size: 14)).foregroundColor(Theme.no)
        case .loaded(let credits):
            Text(verbatim: credits.words).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
        }
    }

    /// A taf's line: tafs cloud's words, then its pace once its runs cover a week.
    @ViewBuilder private func creditsLine(_ row: Usage.Credits.Row) -> some View {
        Text(verbatim: row.words).font(.system(size: 15)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
        if let pace = row.pace { Text(verbatim: pace).font(.system(size: 12)).foregroundColor(Theme.soft) }
    }

    /// Each taf's line as its own panel, then Coach's use past what's included in a panel of its
    /// own (it is counted), then what wasn't counted, then tafs cloud's note.
    @ViewBuilder private var creditsRows: some View {
        if case .loaded(let credits) = model.credits {
            ForEach(credits.rows) { row in
                // A listed taf's line opens its runs in the period shown, as the iPad's
                // (CreditsViews.swift:64-73); the line for tafs removed since doesn't.
                if let taf = row.taf, let name = tafName(taf) {
                    Button { runs = OpenRuns(model: model.runs(of: taf), name: name) } label: {
                        panel {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 4) { creditsLine(row) }
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("usage.credits.taf.\(taf)")
                } else {
                    panel { creditsLine(row) }
                }
            }
            if let coach = credits.coach {
                panel { Text(verbatim: coach).font(.system(size: 15)).foregroundColor(Theme.ink) }
            }
            if credits.notCounted != nil || !credits.notCountedLines.isEmpty {
                panel {
                    if let not = credits.notCounted { Text(verbatim: not).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink) }
                    ForEach(Array(credits.notCountedLines.enumerated()), id: \.offset) { _, line in Text(verbatim: line).font(.system(size: 14)).foregroundColor(Theme.soft) }
                }
            }
            if let note = credits.note { Text(verbatim: note).font(.system(size: 13)).foregroundColor(Theme.soft).padding(.leading, 4) }
        }
    }

    private var reading: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(words.line("usage.reading")).font(.system(size: 14)).foregroundColor(Theme.soft)
        }
    }
}
