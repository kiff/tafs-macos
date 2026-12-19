import AppKit
import Combine
import CryptoKit
import Foundation

/// Voice calls with a taf on the Mac (kiff/tafs docs/voice.md), as the iPhone's `VoiceCalls`. The app asks tafs cloud and
/// draws what it says: whether calls are on, consent A and its yes, the start and its refusals; the relay runs the call.
/// Consent A is asked only for words drawn whole, and a yes names the version and hash drawn. Every end, a withdrawn
/// consent and a sign-out hang up. A call starts with tafs cloud's id for the taf, never the KIFF agent the Mac keys a
/// taf by.
@MainActor
final class VoiceCalls: ObservableObject {
    /// tafs cloud's voice read: whether calls are on, consent A as given, and its words.
    @Published private(set) var read: VoiceConsentRead?
    /// Consent A asked for, for a taf's call (its tafs cloud id) or from Account.
    @Published private(set) var asking: Asking?
    @Published private(set) var busy = false
    /// tafs cloud's words for a refusal, or the app's own for the microphone; shown on the chat of the taf it's about
    /// (`errorTaf`, its tafs cloud id), or in Account when that's nil, never on another taf's chat.
    @Published private(set) var error: String?
    @Published private(set) var errorTaf: String?
    /// The call on screen: its taf's name and its state, until it's closed.
    @Published private(set) var call: Call?
    /// The latest call that ended, by its taf, counted: a chat of that taf reads its thread again and lands at its newest
    /// once for each (`CallLanding`).
    @Published private(set) var ended: CallLanding.Ended?
    /// The latest message the open call sent its taf, counted: that taf's chat reads its thread again for each, so the
    /// call's words and the run it starts show under the call bar as they come, as the iPhone's and Android's.
    @Published private(set) var sent: CallLanding.Ended?
    /// The call made small (the shared voice mockup's "During the call, made small"): the call bar over its taf's chat in
    /// place of the call's window, and the call goes on. False opens the window again.
    @Published private(set) var small = false
    /// Mute, from the call bar or the call's window: the microphone sends silence until Unmute, and the call goes on.
    @Published private(set) var muted = false
    /// When the call opened (its first state from the relay): the call bar's time counts from it.
    @Published private(set) var openedAt: Date?
    /// The outputs the call may play on and the one it plays on: the call screen's Audio, read again as they change.
    @Published private(set) var outputs = CallOutputs.none
    /// How many of this call's sends its chat was told about.
    private var sentTold = 0

    enum Asking: Equatable {
        case taf(cloudID: String, name: String)
        case account
    }

    struct Call: Equatable {
        let cloudID: String
        let name: String
        var state: VoiceCallState
    }

    /// Consent A's words are drawn only when they hash to the served SHA-256.
    static let sha256: (Data) -> Data = { Data(SHA256.hash(data: $0)) }

    private let cloud: () -> CloudClient
    private let dialer: @MainActor () -> VoiceDialer
    private let audio: @MainActor () -> VoiceAudio
    private let microphone: () async -> Bool
    private let language: () -> String
    private var session: VoiceSession?
    /// Which account's calls these are: a sign-out moves it on, so an answer that comes back after it (a start, a yes, a
    /// read) is dropped, never opened or kept for the next person.
    private var generation = 0
    /// Whether the app is in front: a start that lands while it isn't opens no microphone, so no call starts unseen. Set
    /// from the app's and the system's own notifications (`watch`), whatever screen is up. A call already open goes on
    /// while another app is in front (the iPhone's inactive), and ends when the app is hidden, its window minimized, the
    /// screens sleep or the session is locked or switched (the iPhone's background).
    private(set) var onScreen = true
    /// The screen is locked (`com.apple.screenIsLocked`, until `screenIsUnlocked`): nothing is on screen however the app
    /// stands behind the lock, so only the unlock, or the app becoming active after it, puts it back.
    private(set) var locked = false
    /// Whether this app is the active one, asked when the window, the screens or the session come back: they come back
    /// whatever app is in front, so they put the app on screen only if it's active.
    private let isActive: @MainActor () -> Bool
    private var watching: Set<AnyCancellable> = []
    /// The views up that draw consent A and the call (`VoiceSurfaces`), by the taf whose chat each is (tafs cloud's id;
    /// nil for Account). A start opens only while its own taf's chat is up, so leaving it, or moving to another taf's,
    /// before the start answers opens nothing; the call ends once no chat of its taf is up.
    private(set) var surfaces: [String?] = []

    init(cloud: @escaping () -> CloudClient, dialer: @escaping @MainActor () -> VoiceDialer = { URLSessionVoiceDialer() },
         audio: @escaping @MainActor () -> VoiceAudio = { MacVoiceAudio() },
         microphone: @escaping () async -> Bool = { await MacVoiceAudio.microphoneAllowed() },
         language: @escaping () -> String = { Locale.current.identifier.replacingOccurrences(of: "_", with: "-") },
         notifications: NotificationCenter = .default, workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         distributed: NotificationCenter = DistributedNotificationCenter.default(),
         isActive: @escaping @MainActor () -> Bool = { NSApp.isActive }) {
        self.cloud = cloud
        self.dialer = dialer
        self.audio = audio
        self.microphone = microphone
        self.language = language
        self.isActive = isActive
        watch(notifications, workspace: workspace, distributed: distributed)
    }

    /// Follows the app in and out of view. Another app in front takes it off screen. Hidden, minimized, the screens
    /// asleep, the screen locked or the session switched also end a call. Becoming active puts it back unless the screen
    /// is locked; a window back from the Dock, the screens awake, the session back or the unlock put it back only if it's
    /// the active app and the screen isn't locked.
    private func watch(_ notifications: NotificationCenter, workspace: NotificationCenter, distributed: NotificationCenter) {
        // Held weakly through a box, a constant: Swift 5.7 refuses a weak `self`, a var, read by a Task. The box is read on
        // the main actor.
        let me = WeakBox(self)
        func on(_ center: NotificationCenter, _ names: [Notification.Name], _ act: @escaping @MainActor (VoiceCalls) -> Void) {
            for name in names {
                center.publisher(for: name)
                    .sink { _ in Task { @MainActor in if let calls = me.object { act(calls) } } }
                    .store(in: &watching)
            }
        }
        on(notifications, [NSApplication.didResignActiveNotification]) { $0.onScreen = false }
        on(notifications, [NSApplication.didHideNotification, NSWindow.didMiniaturizeNotification]) { $0.gone() }
        on(workspace, [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification]) { $0.gone() }
        on(distributed, [Self.screenLocked]) { $0.locked = true; $0.gone() }
        on(notifications, [NSApplication.didBecomeActiveNotification]) { $0.onScreen = !$0.locked }
        on(notifications, [NSWindow.didDeminiaturizeNotification]) { $0.cameBack() }
        on(workspace, [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification]) { $0.cameBack() }
        on(distributed, [Self.screenUnlocked]) { $0.locked = false; $0.cameBack() }
    }

    /// The screen's lock and unlock, as the system announces them to every app.
    static let screenLocked = Notification.Name("com.apple.screenIsLocked")
    static let screenUnlocked = Notification.Name("com.apple.screenIsUnlocked")

    /// A window, the screens or the session back: on screen only for the active app, and never behind the lock.
    private func cameBack() { onScreen = !locked && isActive() }

    /// Out of view: nothing starts, and a call ends, as the iPhone's does in the background.
    private func gone() {
        onScreen = false
        hangUp()
        close()
    }

    /// Talk shows only where tafs cloud turned calls on, and consent A is given or can be drawn whole.
    var talkable: Bool { guard let read, read.on else { return false }; return read.given || read.drawable(sha256: Self.sha256) }

    /// Reads whether calls are on and consent A, as tafs cloud serves it in the person's language. A failed read keeps
    /// what was read before.
    func load() async {
        let gen = generation
        guard let read = try? await cloud().voiceConsent(), gen == generation else { return }
        self.read = read
    }

    /// Talk on a taf's chat: consent A first if it isn't given for the words in force, else the call. The microphone is
    /// asked for only on the way to a call, after the yes (as on the iPhone and Android): Not now asks for nothing.
    /// `cloudID` is tafs cloud's id for the taf; Coach's chat has no Talk.
    func talk(cloudID: String, name: String) async {
        guard !busy, call == nil, let read, read.on else { return }
        error = nil
        errorTaf = cloudID
        if read.given {
            await dial(cloudID: cloudID, name: name)
        } else if read.drawable(sha256: Self.sha256) {
            asking = .taf(cloudID: cloudID, name: name)
        }
    }

    /// The microphone, then the call: a refused microphone starts nothing and says how to allow it.
    private func dial(cloudID: String, name: String) async {
        let gen = generation
        let allowed = await microphone()
        guard gen == generation else { return }
        guard allowed else {
            error = Words.app("voice.call.mic_refused")
            return
        }
        await start(cloudID: cloudID, name: name)
    }

    /// Account's switch turned on: consent A asked there, with no call after it.
    func askFromAccount() {
        guard !busy, let read, read.on, !read.given, read.drawable(sha256: Self.sha256) else { return }
        error = nil
        errorTaf = nil
        asking = .account
    }

    /// Allow: the yes names the version and hash of the words drawn. A taf asked for is called once consent A is given.
    func allow() async {
        guard !busy, let read, read.drawable(sha256: Self.sha256) else { return }
        let words = read.words
        let asked = asking
        busy = true
        error = nil
        if case .taf(let cloudID, _)? = asked { errorTaf = cloudID } else { errorTaf = nil }
        let gen = generation
        do {
            let now = try await cloud().giveVoiceConsent(version: words.version, sha256: words.sha256)
            guard gen == generation else { return }
            self.read = now
            asking = nil
            busy = false
            if now.given, case .taf(let cloudID, let name)? = asked { await dial(cloudID: cloudID, name: name) }
        } catch let refused as CloudRefusal {
            guard gen == generation else { return }
            busy = false
            // Words that changed since come back to be read again, never a yes to words not drawn.
            if refused.code == VoiceRefusal.consentChanged { await load() }
            error = refused.why(Words.app)
        } catch {
            guard gen == generation else { return }
            busy = false
            self.error = error.localizedDescription
        }
    }

    /// Not now: the sheet goes, nothing is sent.
    func notNow() {
        asking = nil
        error = nil
    }

    /// Account's switch off: consent A withdrawn at tafs cloud, which ends an open call; this Mac hangs up too.
    func withdraw() async {
        guard !busy else { return }
        hangUp()
        busy = true
        error = nil
        errorTaf = nil
        let gen = generation
        do {
            let now = try await cloud().withdrawVoiceConsent()
            guard gen == generation else { return }
            read = now
        } catch let refused as CloudRefusal {
            guard gen == generation else { return }
            error = refused.why(Words.app)
        } catch {
            guard gen == generation else { return }
            self.error = error.localizedDescription
        }
        busy = false
    }

    /// The person's click during a call: cancels a send in its window, or stops the run.
    func stop() { session?.stop() }

    /// The person's hang-up, or leaving the call.
    func hangUp() {
        // The call is taken first: the relay's hang-up ends it at once, and a call that ends by itself drops its id.
        let call = startedCall
        startedCall = nil
        hungUp = true
        session?.hangUp()
        endOnCloud(call)
    }

    /// The call this Mac's start opened (`VoiceStart.call`), until End names it to tafs cloud.
    private var startedCall: String?
    /// The last End on its way: the next start waits for it, so tafs cloud never sees the new call while the old one holds.
    private var ending: Task<Void, Never>?

    /// End on tafs cloud too, for the call this Mac opened, once (docs/voice.md › The end, as the phones').
    private func endOnCloud(_ call: String?) {
        guard let call else { return }
        let cloud = self.cloud
        ending = Task { _ = try? await cloud().endVoice(call: call) }
    }

    /// The person hung up this call: its end closes the window with no line, since they chose it.
    private var hungUp = false

    /// Every change of the call on screen, from its session. A call that ended without the person hanging up (the relay
    /// ended it, the line went, the microphone was refused) closes its window by itself and says why on its taf's chat,
    /// as the iPhone's: the person is back in the chat, with Talk to click again, never left on a dead call.
    func changed(_ state: VoiceCallState, cloudID: String) {
        guard call?.cloudID == cloudID else { return }
        let wasOver = call?.state.over == true
        call?.state = state
        if openedAt == nil, state.phase == .open { openedAt = Date() }
        // The speakers are up once the call opens: Audio reads them then, and again as they change.
        if state.over { outputs = .none } else if outputs == .none { readOutputs() }
        if !state.over, state.sent.count > sentTold {
            sentTold = state.sent.count
            sent = CallLanding.Ended(cloudID: cloudID, count: (sent?.count ?? 0) + 1)
        }
        guard state.over, !wasOver else { return }
        // Ended by itself (the relay, the line, the microphone): no End follows for it, as on the iPhone.
        if !hungUp { startedCall = nil }
        ended = CallLanding.Ended(cloudID: cloudID, count: (ended?.count ?? 0) + 1)
        if !hungUp {
            error = state.stateWords(Words.app)
            errorTaf = cloudID
        }
        close()
    }

    /// The call's window closes once the call is over.
    func close() {
        guard let call, call.state.over else { return }
        session = nil
        self.call = nil
        hungUp = false
        cleared()
    }

    /// Makes the call small (the chevron at the top of the call's window), or opens the window again (a click on the bar).
    /// A call that's over is never made small: its window closes.
    func makeSmall(_ on: Bool) {
        guard let call, !call.state.over else { return }
        small = on
    }

    /// Mute or Unmute, from the call bar or the call's window.
    func mute(_ on: Bool) {
        guard let call, !call.state.over else { return }
        session?.mute(on)
        muted = on
    }

    /// Reads the call's outputs again (the call screen's Audio, as it shows and before its list opens).
    func readOutputs() {
        outputs = (call?.state.over ?? true) ? .none : (session?.outputs() ?? .none)
    }

    /// Plays the call on another output, from the call screen's Audio; the button follows the output the call is on.
    func useOutput(_ id: UInt32) {
        guard let call, !call.state.over else { return }
        _ = session?.useOutput(id)
        readOutputs()
    }

    /// A call's bar state, gone with the call.
    private func cleared() {
        small = false
        muted = false
        outputs = .none
        openedAt = nil
        sentTold = 0
    }

    /// A view that draws consent A and the call is up: a taf's chat (tafs cloud's id for the taf), or Account (nil).
    func surfaceShown(taf: String?) { surfaces.append(taf) }

    /// A view that drew them went. Once no chat of the call's taf is up, the call hangs up; with none up at all, nothing
    /// is asked either, since nothing would show it.
    func surfaceGone(taf: String?) {
        if let i = surfaces.firstIndex(where: { $0 == taf }) { surfaces.remove(at: i) }
        if let call, !surfaces.contains(call.cloudID) {
            hangUp()
            close()
        }
        if surfaces.isEmpty { asking = nil }
    }

    /// Signed out, or another account: hang up, and nothing of the account stays.
    func signedOut() {
        generation += 1
        session?.hangUp()
        // The next session is another account's: no End goes out under it for this one, whose relay hang-up ends it.
        startedCall = nil
        session = nil
        read = nil
        asking = nil
        busy = false
        error = nil
        errorTaf = nil
        call = nil
        cleared()
    }

    private func start(cloudID: String, name: String) async {
        guard !cloudID.isEmpty else { return }
        busy = true
        error = nil
        errorTaf = cloudID
        let gen = generation
        // The last End first: tafs cloud holds one call per account. Signed out meanwhile, nothing is started (as the iPhone).
        await ending?.value
        guard gen == generation else { busy = false; return }
        let started: VoiceStart
        do {
            started = try await cloud().startVoice(cloudID: cloudID, lang: language())
        } catch let refused as CloudRefusal {
            guard gen == generation else { return }
            busy = false
            if refused.code == VoiceRefusal.consentA {
                // Consent A no longer in force: read it again, and ask for it before any call.
                await load()
                if read?.drawable(sha256: Self.sha256) == true { asking = .taf(cloudID: cloudID, name: name) }
            }
            // tafs cloud's `line`, in the app's language (docs/voice.md).
            error = refused.why(Words.app)
            return
        } catch {
            guard gen == generation else { return }
            busy = false
            self.error = error.localizedDescription
            return
        }
        // Signed out, or another account, while the start was on its way: its call is never opened.
        guard gen == generation else { return }
        busy = false
        // Left the chat, moved to another taf's, or left the app while the start was on its way: nothing is opened, so no
        // microphone runs unseen or over another taf's chat.
        guard onScreen, surfaces.contains(cloudID), started.openable else { return }
        let session = VoiceSession(start: started, dialer: dialer(), audio: audio())
        self.session = session
        startedCall = started.call.isEmpty ? nil : started.call
        call = Call(cloudID: cloudID, name: name, state: session.state)
        hungUp = false
        cleared()
        session.onChange = { [weak self] state in self?.changed(state, cloudID: cloudID) }
        session.outputsChanged = { [weak self] in self?.readOutputs() }
        session.open()
    }
}

/// When a taf's chat lands after a call: once for each call with its taf that ended, read from `VoiceCalls.ended`, which
/// gives its latest value again whenever the chat subscribes.
enum CallLanding {
    struct Ended: Equatable {
        let cloudID: String
        let count: Int
    }

    /// Whether the chat of the taf behind `cloudID`, which last landed for `landed`, lands for `ended`.
    static func lands(_ ended: Ended?, chat cloudID: String?, landed: Int?) -> Bool {
        guard let ended, let cloudID, ended.cloudID == cloudID else { return false }
        return ended.count != landed
    }
}
