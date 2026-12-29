import SwiftUI

/// A taf's dial, as Setup's Starts when and Results go to read and change it: the iPad's
/// `loadKnob`, `adjustKnob`, `changeKnob`, `setResultPlaces`, `removeFollowUp` and `setPaused`
/// (`App/AppModel.swift:2372-2394, 2528-2562, 3215-3268`).
@MainActor
final class TafKnobModel: ObservableObject {
    /// The dial as tafs cloud last sent it; nil until it's read.
    @Published private(set) var knob: Knob?
    /// The dial's last change, its next version, until the owner switches to it.
    @Published private(set) var change: Knob.Change?
    /// What went wrong last, where the iPad says it in its error line. Any error set clears
    /// whose it was, as the iPad's `lastError`'s `didSet` (AppModel.swift:237-241): only `fail`
    /// marks the dial read's own.
    @Published var lastError: String? { didSet { errorFromKnob = false } }
    /// The error shown is the dial's own read's: a read that works clears it.
    private var errorFromKnob = false
    /// The taf as tafs cloud last answered a change to it (`PUT …/results`, pause or resume),
    /// as the iPad's `cloudTafs[agent] = updated`: drawn until Home's next read brings it.
    @Published private(set) var updated: CloudTaf?

    private let cloud: CloudClient
    let taf: String

    init(cloud: CloudClient, taf: String) {
        self.cloud = cloud
        self.taf = taf
    }

    /// Reads the dial; with a change waiting, that version's, else (installed or replaced
    /// meanwhile, 404) the dial as it is now.
    func load(words: Words) async {
        do {
            var read = try await cloud.knob(of: taf)
            if let pending = read.pending {
                do { read = try await cloud.knob(of: taf, version: pending.version) }
                catch let refusal as CloudRefusal where refusal.status == 404 {
                    // It was installed or replaced while reading: its current state.
                    read = try await cloud.knob(of: taf)
                }
            }
            knob = read
            if errorFromKnob { lastError = nil; errorFromKnob = false }
            // Its change is live now: nothing left to switch to.
            if let made = change, let live = read.version, live >= made.version { change = nil }
        } catch {
            fail(words("knob.dial_could_not_read", ["why": NeedsYouModel.why(error)]))
        }
    }

    /// The dial read's own error, as the iPad's `fail(_:from: .knob)`: the next read that works
    /// clears it, and no other.
    private func fail(_ said: String) {
        lastError = said
        errorFromKnob = true
    }

    /// Home was read again: its record of the taf is the newer one now.
    func homeRead() { updated = nil }

    /// Whether a stop's size can move that way: the newest draft known here allows a choice.
    func canMove(_ item: Knob.Item, _ direction: Int) -> Bool {
        guard let knob else { return false }
        return knob.acceptsChoices(waitingFor: change?.version) && item.size?.choice(moving: direction) != nil
    }

    /// A fixed size offered by tafs cloud, with every other setting as it is.
    @discardableResult
    func adjust(_ item: Knob.Item, _ direction: Int, manages: Bool, words: Words) async -> Bool {
        guard manages, let knob, knob.acceptsChoices(waitingFor: change?.version),
              let current = Knob.Ring.allCases.flatMap({ knob.items($0) }).first(where: { $0.id == item.id }),
              current == item, let choice = current.size?.choice(moving: direction) else { return false }
        guard await changeKnob({ $0 = choice.setting }, manages: manages, words: words) else { return false }
        await load(words: words)
        return true
    }

    /// Changes one thing of the dial: its live `setting` copied, changed, and sent whole
    /// (`PUT …/knob`). tafs cloud makes the next version; nothing runs from it until the owner
    /// switches to it.
    func changeKnob(_ edit: (inout Knob.Setting) -> Void, manages: Bool, words: Words) async -> Bool {
        guard manages, let setting = knob?.setting else { return false }
        var changed = setting
        edit(&changed)
        guard changed != setting else { return false }
        do {
            change = try await cloud.putKnob(of: taf, changed)
            return true
        } catch {
            lastError = words("knob.dial_did_not_change", ["why": NeedsYouModel.why(error)])
            return false
        }
    }

    /// tafs' own places for its results (`PUT …/results`), live at once: the taf it answers is
    /// the one drawn, then the dial is read again, as the iPad's `setResultPlaces`.
    @discardableResult
    func setResultPlaces(_ places: [String], manages: Bool, words: Words) async -> Bool {
        guard manages, !places.isEmpty else { return false }
        do {
            updated = try await cloud.putResults(of: taf, places: places)
            await load(words: words)
            return true
        } catch {
            lastError = words("setup.results_not_changed", ["why": NeedsYouModel.why(error)])
            return false
        }
    }

    /// A follow-up the taf set itself, removed before it fires.
    func removeFollowUp(_ followUp: String, manages: Bool, words: Words) async {
        guard manages else { return }
        do { try await cloud.removeFollowUp(of: taf, followUp) }
        catch { lastError = words("knob.follow_up_not_removed", ["why": NeedsYouModel.why(error)]) }
        await load(words: words)
    }

    /// Pauses or resumes every start at tafs cloud, as the iPad's `setPaused`: the taf it answers
    /// is the one drawn. A 502 while pausing: its own schedule is paused, but a start may still
    /// come. The tafs are then read again, so the sidebar and the Overview say it too, where the
    /// iPad sets its own list's state.
    func setPaused(_ paused: Bool, words: Words, refreshed: () async -> Void) async {
        lastError = nil
        do {
            updated = try await cloud.setPaused(taf, paused)
            await refreshed()
        } catch let refusal as CloudRefusal where refusal.status == 502 && paused {
            lastError = words("setup.not_every_paused")
        } catch let refusal as CloudRefusal {
            lastError = refusal.why(words)
        } catch {
            lastError = words(paused ? "taf.schedule.not_paused" : "taf.schedule.not_resumed", ["why": NeedsYouModel.why(error)])
        }
    }
}

/// A panel as the iPad's `Panel`: 16 inside, on the panel colour, a continuous 18 corner with
/// its stroke.
private struct KnobPanel<Content: View>: View {
    var stroke: Color = Theme.line
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(stroke, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// A Setup screen in its own sheet: its title and Done, the dial's last error, then its panels.
private struct KnobSheet<Content: View>: View {
    @Environment(\.words) private var words
    let title: String
    @ObservedObject var model: TafKnobModel
    let close: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(words.line("common.done"), action: close).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let error = model.lastError {
                        Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    content
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .frame(width: 520, height: 600)
        .background(Theme.background)
    }
}

/// Setup › Starts when, as the iPad's `StartsWhenView` (`Views/TafSetupViews.swift:15-237`):
/// its schedule, the app events it listens to, its doors and the follow-ups it set itself, then
/// Change when it starts with Coach and Pause every start. Every line is tafs cloud's (`GET …/knob` `wakes`); a change makes its next
/// version. A change waiting to go live and approving an app event are signed: here, the line
/// for an approval made on another device.
struct StartsWhenView: View {
    @Environment(\.words) private var words
    @ObservedObject var model: TafKnobModel
    let taf: Home.Taf
    let manages: Bool
    /// The account's time zone, as KIFF says it.
    var timeZone: String? = nil
    /// Reads the tafs again after a pause or a resume.
    var refreshed: () async -> Void = {}
    /// The taf's doors, for whoever manages it, as the iPad's (`TafSetupViews.swift:35`); nil for
    /// anyone else.
    var doors: DoorsModel? = nil
    /// This person's sign-in email: their own key on a door reads "You".
    var myEmail: String? = nil
    /// Coach on this taf, a new conversation; nil draws no Change when it starts with Coach.
    var improveInCoach: (() -> Void)? = nil
    /// The taf's page, for Make it live; nil leaves it to the phone.
    var pages: TafPagesModel? = nil
    /// Connect apps and Coach, for a door's page's writers the taf couldn't help; nil draws neither button.
    var openConnect: (() -> Void)? = nil
    var askCoach: ((String) -> Void)? = nil
    let close: () -> Void
    @State private var busy = false

    var body: some View {
        KnobSheet(title: words.line("setup.starts_when"), model: model, close: close) {
            if let knob = model.knob {
                KnobPendingPanel(knob: knob, manages: manages, dial: model, pages: pages)
                schedule(knob)
                events(knob)
                if let doors { DoorsListPanel(taf: taf, doors: doors, myEmail: myEmail, openConnect: openConnect, askCoach: askCoach) }
                followUps(knob)
                changeWithCoach
                pause(knob)
            } else {
                Text(words.line("setup.reading_starts")).font(.system(size: 15)).foregroundColor(Theme.dim)
            }
        }
        .task { await model.load(words: words) }
    }

    // MARK: Its schedule

    @ViewBuilder private func schedule(_ knob: Knob) -> some View {
        let schedules = knob.wakes.filter { $0.kind == "schedule" }
        KnobPanel {
            Eyebrow(text: words.line("setup.schedule"))
            if schedules.isEmpty {
                Text(words.line(taf.unscheduled ? "setup.no_start" : "setup.no_schedule"))
                    .font(.system(size: 15)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(schedules) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: item.words.isEmpty ? item.label : item.words)
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if let size = item.size {
                        SizeStepper(label: size.choices.indices.contains(size.index) ? "\(size.label) · \(size.choices[size.index].label)" : size.label,
                                    canLower: manages && !busy && model.canMove(item, -1),
                                    canRaise: manages && !busy && model.canMove(item, 1),
                                    move: { adjust(item, $0) })
                    }
                }
            }
            // tafs cloud's record of the taf: its answer to a change, until Home's next read.
            let cloud = shown
            if let next = cloud.nextRun, !cloud.paused {
                Text(verbatim: words.drawn((cloud.nextRunWords ?? words("taf.next_run_at", ["time": AccountTime(timeZone).zonedShortTime(next)])) + " · " + (timeZone ?? "UTC")))
                    .font(.system(size: 13)).foregroundColor(Theme.dim)
            }
            if !schedules.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(words.line("setup.if_busy")).font(.system(size: 13)).foregroundColor(Theme.soft)
                    Picker(words.line("setup.if_still_working"), selection: Binding(
                        get: { knob.setting?.busy ?? "skip" },
                        set: { value in change { $0.busy = value } })) {
                        Text(words.line("setup.skip_it")).tag("skip")
                        Text(words.line("setup.run_after")).tag("latest")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .disabled(!manages || busy || knob.setting == nil)
                }
            }
        }
    }

    /// The taf as tafs cloud last said it: a change's answer while it's the newer, else Home's,
    /// as the iPad reads `cloudTaf(for:)`.
    private var shown: (nextRun: Date?, nextRunWords: String?, paused: Bool) {
        if let updated = model.updated { return (updated.nextRun, updated.nextRunWords, updated.paused) }
        return (taf.nextRun, taf.nextRunWords, taf.paused)
    }

    // No `defer` in these tasks: Swift 5.7 reads a `defer` inside a view's `Task` as off the main actor
    // ("main actor-isolated property 'busy' can not be mutated from the main actor"). Neither call throws,
    // so `busy` is set back after it, as `setBuiltIn` does.
    private func adjust(_ item: Knob.Item, _ direction: Int) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            await model.adjust(item, direction, manages: manages, words: words)
            busy = false
        }
    }

    private func change(_ edit: @escaping (inout Knob.Setting) -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            if await model.changeKnob(edit, manages: manages, words: words) { await model.load(words: words) }
            busy = false
        }
    }

    // MARK: App events

    @ViewBuilder private func events(_ knob: Knob) -> some View {
        let events = knob.wakes.filter { $0.kind == "app_event" }
        if !events.isEmpty {
            KnobPanel {
                Eyebrow(text: words.line("setup.app_events"))
                ForEach(events) { item in
                    AppEventRow(item: item, stop: stopEvent(item), disabled: busy || knob.setting == nil)
                }
            }
        }
    }

    /// Stop on an app event that's listening, for whoever manages the taf.
    private func stopEvent(_ item: Knob.Item) -> (() -> Void)? {
        guard manages, let trigger = item.trigger else { return nil }
        return { change { $0.wakes.removeAll { $0 == trigger } } }
    }

    // MARK: Follow-ups

    @ViewBuilder private func followUps(_ knob: Knob) -> some View {
        let followUps = knob.wakes.filter { $0.kind == "follow_up" }
        if !followUps.isEmpty {
            KnobPanel {
                Eyebrow(text: words.line("setup.follow_ups"))
                ForEach(followUps) { item in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.words.isEmpty ? item.label : item.words)
                                .font(.system(size: 15)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            if let at = item.expires.flatMap(Self.date) {
                                Text(verbatim: AccountTime(timeZone).zonedShown(at, date: .abbreviated, time: .shortened, words: words)).font(.system(size: 12)).foregroundColor(Theme.dim)
                            }
                        }
                        Spacer()
                        if manages, let id = item.followUp {
                            Button(words.line("setup.remove")) {
                                busy = true
                                Task { await model.removeFollowUp(id, manages: manages, words: words); busy = false }
                            }
                            .buttonStyle(OutlineButtonStyle(color: Theme.no))
                            .fixedSize()
                            .disabled(busy)
                        }
                    }
                }
            }
        }
    }

    static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }


    /// Change when it starts with Coach, as the iPad's (`TafSetupViews.swift:37-40`): Coach on the
    /// taf, for someone who manages it and may use Coach. The sheet closes for Coach.
    @ViewBuilder private var changeWithCoach: some View {
        if manages, let improveInCoach {
            Button(words.line("setup.change_starts")) {
                close()
                improveInCoach()
            }
            .buttonStyle(OutlineButtonStyle())
        }
    }

    // MARK: Pause every start

    @ViewBuilder private func pause(_ knob: Knob) -> some View {
        if manages, knob.canPause {
            let paused = shown.paused
            HStack(spacing: 8) {
                Button(words.line(paused ? "setup.resume_every" : "setup.pause_every")) {
                    busy = true
                    Task {
                        await model.setPaused(!paused, words: words, refreshed: refreshed)
                        await model.load(words: words)
                        busy = false
                    }
                }
                .buttonStyle(OutlineButtonStyle(color: paused ? Theme.ok : Theme.no))
                .disabled(busy)
                // Pause every start's sheet, in tafs cloud's words, when it sends one (`pause_sheet`).
                if let sheet = knob.pauseSheet { InfoSheetButton(sheet: sheet) }
            }
        }
    }
}

/// − and + through the choices tafs cloud offers for a stop, its value between them, as the
/// iPad's `SizeStepper`.
struct SizeStepper: View {
    @Environment(\.words) private var words
    let label: String
    let canLower: Bool
    let canRaise: Bool
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 12) {
            // As wide as the iPad's: the outlined button fills its third of the row.
            Button { move(-1) } label: { Image(systemName: "minus").frame(width: 44, height: 36) }
                .buttonStyle(OutlineButtonStyle()).disabled(!canLower)
                .accessibilityLabel(words.line("common.less"))
            Text(verbatim: label).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity)
            Button { move(1) } label: { Image(systemName: "plus").frame(width: 44, height: 36) }
                .buttonStyle(OutlineButtonStyle()).disabled(!canRaise)
                .accessibilityLabel(words.line("common.more"))
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue(label)
    }
}

/// Setup › Results go to, as the iPad's `ResultsGoToView` (`Views/TafSetupViews.swift:300-467`):
/// tafs' own places, set at once (`PUT …/results`), then each place in a connected app, turned
/// through the dial's next version. At least one of tafs' own places stays on: tafs cloud takes
/// no change without one, so its last switch is disabled.
struct ResultsGoToView: View {
    @Environment(\.words) private var words
    @ObservedObject var model: TafKnobModel
    let taf: Home.Taf
    let manages: Bool
    /// The person's email, for Email me's line.
    var email: String? = nil
    /// Reads the tafs again after tafs' own places changed.
    var refreshed: () async -> Void = {}
    /// Coach on this taf, a new conversation; nil draws no Add a place from a connected app.
    var improveInCoach: (() -> Void)? = nil
    /// The taf's work, for its replies not sent (`NotSentPanel`); nil draws none.
    var pages: TafPagesModel? = nil
    let close: () -> Void
    @State private var busy = false

    private struct BuiltIn {
        let place: String
        let title: String
        let line: String
    }

    /// tafs' own places, in the same words as on Android.
    private var builtIns: [BuiltIn] {
        [BuiltIn(place: "door_reply", title: words.line("setup.place.reply_title"), line: words("setup.place.reply_words")),
         BuiltIn(place: "app", title: words.line("setup.place.app_title"), line: words("setup.place.app_words")),
         BuiltIn(place: "owner_email", title: words.line("setup.place.email_title"),
                 line: email.map { words("setup.place.email_words", ["email": $0]) } ?? words("setup.place.email_words_yours"))]
    }

    private static let builtInPlaces: Set<String> = ["door_reply", "app", "owner_email"]
    static let builtInOrder = ["door_reply", "app", "owner_email"]

    /// tafs' own places on, as the live taf has them: its `results` as tafs cloud last sent
    /// them, never a waiting version's, which goes live only with Make it live. Without them,
    /// the dial's when it shows the live version; nil when they aren't known.
    static func liveBuiltIns(_ live: [JSONValue]?, knob: Knob?) -> [String]? {
        if let live {
            let on = Set(live.compactMap(Knob.Setting.place(of:)))
            return builtInOrder.filter(on.contains)
        }
        guard let knob, knob.pending == nil else { return nil }
        return builtInOrder.filter { p in knob.results.first { $0.place == p }?.on ?? knob.setting?.sends(to: p) ?? false }
    }

    /// What `PUT …/results` is sent when one of tafs' places is switched: the live ones with
    /// that one changed, nothing else; nil when it would leave none.
    static func places(_ live: [String], switching place: String, on: Bool) -> [String]? {
        var places = live.filter { $0 != place }
        if on { places.append(place) }
        let sent = builtInOrder.filter(places.contains)
        return sent.isEmpty ? nil : sent
    }

    /// A place's other choice: on to off, off to on, as tafs cloud offers it.
    static func toggled(_ item: Knob.Item) -> Knob.Item.Size.Choice? {
        guard let size = item.size, size.choices.count == 2, size.choices.indices.contains(size.index) else { return nil }
        return size.choices[1 - size.index]
    }

    var body: some View {
        KnobSheet(title: words.line("setup.results_go_to"), model: model, close: close) {
            if let knob = model.knob {
                let actions = knob.results.filter { !Self.builtInPlaces.contains($0.place ?? "") }
                // The live taf's places: a change's answer while it's the newer, else Home's.
                let live = Self.liveBuiltIns(model.updated != nil ? model.updated?.results : taf.results, knob: knob)
                Text(words.line("setup.at_least_one")).font(.system(size: 13)).foregroundColor(Theme.dim)
                KnobPendingPanel(knob: knob, manages: manages, dial: model, pages: pages)
                KnobPanel {
                    Eyebrow(text: words.line("setup.from_tafs"))
                    ForEach(builtIns, id: \.place) { b in
                        let on = live?.contains(b.place) ?? false
                        placeRow(title: b.title, line: b.line, on: on,
                                 disabled: !manages || busy || live == nil || (on && (live?.count ?? 0) <= 1)) { setBuiltIn(live, b.place, $0) }
                    }
                }
                KnobPanel {
                    Eyebrow(text: words.line("setup.in_apps"))
                    ForEach(actions) { item in
                        placeRow(title: item.label, line: item.words, on: item.on,
                                 disabled: !manages || busy || Self.toggled(item) == nil) { _ in
                            if let choice = Self.toggled(item) { change { $0 = choice.setting } }
                        }
                    }
                    addPlace
                }
                // Replies given up on after their tries, as the iPad's `notSent` (TafSetupViews.swift:438-475).
                if let pages { NotSentPanel(model: pages, manages: manages) }
            } else {
                Text(words.line("setup.reading_results")).font(.system(size: 15)).foregroundColor(Theme.dim)
            }
        }
        .task { await model.load(words: words) }
    }

    /// Add a place from a connected app…, as the iPad's (`TafSetupViews.swift:370-376`): Coach on
    /// the taf, for someone who manages it and may use Coach. The sheet closes for Coach.
    @ViewBuilder private var addPlace: some View {
        if manages, let improveInCoach {
            Button(words.line("setup.add_place")) {
                close()
                improveInCoach()
            }
            .buttonStyle(.plain)
            .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.amberText)
        }
    }

    @ViewBuilder private func placeRow(title: String, line: String, on: Bool, disabled: Bool, set: @escaping (Bool) -> Void) -> some View {
        let toggle = Toggle(isOn: Binding(get: { on }, set: set)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                if !line.isEmpty {
                    Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // A switch that is on and can't be turned off stays green, as the iPad's tinted switch:
        // macOS draws a disabled switch grey, so it is drawn as one here.
        if on && disabled {
            toggle.toggleStyle(LockedOnSwitchStyle()).disabled(true)
        } else {
            toggle.toggleStyle(.switch).tint(Theme.ok).disabled(disabled)
        }
    }

    /// tafs' own places change at once, from the live taf's; the last one on can't be turned off.
    private func setBuiltIn(_ live: [String]?, _ place: String, _ on: Bool) {
        guard let live, let places = Self.places(live, switching: place, on: on) else { return }
        busy = true
        Task {
            await model.setResultPlaces(places, manages: manages, words: words)
            busy = false
        }
    }

    private func change(_ edit: @escaping (inout Knob.Setting) -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            if await model.changeKnob(edit, manages: manages, words: words) { await model.load(words: words) }
            busy = false
        }
    }
}

/// One app event the taf starts on: its words, and whether it listens. A view of its own, since Swift 5.7
/// couldn't type-check the whole row inside `StartsWhenView.events` in reasonable time.
struct AppEventRow: View {
    @Environment(\.words) private var words
    let item: Knob.Item
    /// Stop, when the person manages the taf.
    let stop: (() -> Void)?
    let disabled: Bool
    /// Whether a waiting approval's filters and "approve it on another device" are drawn: only for someone who manages the
    /// taf, as the iPad's card draws its buttons. A viewer sees the stop and its words.
    var asksHere = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: item.label).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
            if !item.words.isEmpty {
                Text(verbatim: item.words).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            if item.approval?.state == "needed", item.ok == "approve" {
                if asksHere { waiting }
            } else if item.approval?.state == "approved" || item.on {
                listening
            }
        }
    }

    /// A waiting approval's filters, then the line for an approval made on another device.
    @ViewBuilder private var waiting: some View {
                // What the iPad's `AppEventApprovalSheet` shows before it signs: the server's whole filters, as sent.
                // Approving signs planque's trigger for the grant, a route this Mac never signs (`PlanqueRoutesTests`):
                // here, the filters to read, then the line for an approval made on another device.
                if let filters = Knob.filtersText(item.approval) {
                    Text(words.line("knob.listen_only_events_matching_filters")).font(.system(size: 13)).foregroundColor(Theme.ink)
                    Text(verbatim: filters).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.ink)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.raised))
                        .accessibilityIdentifier("event.filters")
                }
                Text(words.line("approval.device_can_not_approve_approve")).font(.system(size: 13)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
    }

    private var listening: some View {
        HStack {
            Label(words.line("setup.listening"), systemImage: "dot.radiowaves.left.and.right")
                .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ok)
            Spacer()
            if let stop {
                Button(words.line("setup.stop"), action: stop)
                    .buttonStyle(OutlineButtonStyle(color: Theme.no))
                    .fixedSize()
                    .disabled(disabled)
            }
        }
    }
}

/// A change to the dial waits as its next version, as the iPad's `KnobPendingPanel`
/// (`Views/TafSetupViews.swift:469-512`): its words, and where the iPad has Make it live, which
/// begins the version switch and is signed, the line for an approval made on another device.
struct KnobPendingPanel: View {
    @Environment(\.words) private var words
    let knob: Knob
    let manages: Bool
    /// The dial, read again after.
    var dial: TafKnobModel? = nil
    /// The taf's page, which installs versions; nil, or one that can't, says to approve on the phone.
    var pages: TafPagesModel? = nil
    @State private var busy = false
    /// The version whose Card the owner reads before the security key.
    @State private var reading: TafVersions.Version?

    var body: some View {
        if let pending = knob.pending, manages {
            KnobPanel(stroke: Theme.amber.opacity(0.45)) {
                Text(words.line("knob.not_live", ["version": String(pending.version)])).font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundColor(Theme.amberText)
                ForEach(Array((knob.draft?.words ?? []).enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                }
                if let pages, pages.installsVersions {
                    // Make it live, as the iPad's: the version's switch, its Card read first when it brings one.
                    Button(busy ? words("common.confirming") : words("version.install_this")) { makeLive(pending.version, pages) }
                        .buttonStyle(PrimaryButtonStyle())
                        .fixedSize()
                        .disabled(busy || pages.installing != nil)
                        .accessibilityIdentifier("setup.makeLive")
                    if let error = pages.versionError {
                        Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                    }
                } else if let pages, pages.asksPhoneForVersions {
                    // Approve on my phone, on a Mac with no security key: the version's switch, then its Card, asked of the
                    // phone (the owner's one button for a card a computer can't sign).
                    VersionPhoneAsk(pages: pages, n: pending.version)
                } else {
                    Text(words.line("approval.device_can_not_approve_approve")).font(.system(size: 13)).foregroundColor(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .sheet(item: $reading) { v in
                if let pages {
                    VersionCardSheet(model: pages, version: v, close: {
                        reading = nil
                        Task { await dial?.load(words: words) }
                    }).environment(\.words, words)
                }
            }
            // Make it live on a version a plain click installs: what it changes, Install or Cancel, and no key.
            .background { if let pages { Color.clear.modifier(TapInstallAlert(model: pages)) } }
        }
    }

    /// As the iPad's `confirm`: the versions and the dial read again, and only if this is still the version waiting does
    /// its switch begin. The dial is read again after.
    private func makeLive(_ n: Int, _ pages: TafPagesModel) {
        guard !busy else { return }
        busy = true
        Task {
            await pages.loadVersions()
            await dial?.load(words: words)
            // Read on the main actor first: Swift 5.7 (macOS 12's) refuses these reads inside the condition.
            let pending = await dial?.knob?.pending?.version
            let listed = await pages.versionList?.first(where: { $0.n == n })
            if dial == nil || pending == n, let version = listed {
                if let read = await pages.install(version) { reading = read }
                await dial?.load(words: words)
            }
            busy = false
        }
    }
}

/// A switch that is on and can't be changed, as the iPad's disabled switch tinted green
/// (`TafSetupViews.swift:403-414`): the place's words, and a green switch at the end, dimmed.
struct LockedOnSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Capsule().fill(Theme.ok)
                .frame(width: 38, height: 22)
                .overlay(Circle().fill(Color.white).padding(2), alignment: .trailing)
                .opacity(0.6)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isSelected)
    }
}

/// Results go to's replies not sent, as the iPad's `notSent` (TafSetupViews.swift:438-475): the
/// taf's requests whose reply was given up on after its tries (a delivery tafs cloud marks
/// `send_again`), each in tafs cloud's words, with Send again for whoever manages the taf, once
/// more through the same place as the work's own (`TafPagesModel.sendAgain`). A failed read of the
/// work, or a Send again that failed, is said here too. Nothing given up on, nothing drawn.
struct NotSentPanel: View {
    @Environment(\.words) private var words
    @ObservedObject var model: TafPagesModel
    let manages: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let failure = model.workFailure {
                Text(verbatim: failure.line(words)).font(.system(size: 13)).foregroundColor(Theme.no)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("results.workError")
            }
            let unsent = model.work?.unsent ?? []
            if !unsent.isEmpty {
                KnobPanel(stroke: Theme.amber.opacity(0.45)) {
                    Eyebrow(text: words.line("setup.not_sent"), color: Theme.amber)
                    ForEach(unsent) { request in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: request.line).font(.system(size: 14)).foregroundColor(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if manages, let delivery = request.deliveries.first(where: \.sendAgain) {
                                let sending = model.sendingAgain.contains(request.id)
                                Button(words.line(sending ? "work.sending_again" : "setup.send_again")) {
                                    Task { await model.sendAgain(run: request.id, place: delivery.sendPlace) }
                                }
                                .buttonStyle(OutlineButtonStyle())
                                .fixedSize()
                                .disabled(sending)
                            }
                        }
                    }
                }
                .accessibilityIdentifier("results.notSent")
            }
        }
        .task { await model.loadWork() }
    }
}

/// A version's Approve handed to the phone (`TafPagesModel.askPhoneToInstall`): the ask drawn as every phone ask is
/// (`PhoneAskArea`), and tafs cloud's word under it when the version didn't go live.
struct VersionPhoneAsk: View {
    @Environment(\.words) private var words
    @ObservedObject var pages: TafPagesModel
    let n: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PhoneAskArea(ask: pages.versionAskFor == n ? pages.versionAsk : nil, asking: pages.askingVersion && pages.versionAskFor == n,
                         what: words("approval.approve"), first: words.line("approval.approve"),
                         send: { await pages.askPhoneToInstall(n) }, cancel: { await pages.cancelVersionAsk() },
                         id: "version.phone", busy: pages.installing != nil)
            if let error = pages.versionError {
                Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
