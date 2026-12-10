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
    /// Whether the app is in front: a start that lands while it isn't (another app active, or the app hidden) opens no
    /// microphone, so no call starts unseen. Set from the app's own notifications (`watch`), whatever screen is up; a
    /// call already open goes on while another app is in front, and ends when the app is hidden (`VoiceCallScreen`).
    private(set) var onScreen = true
    private var watching: Set<AnyCancellable> = []
    /// How many views that draw consent A and the call (`VoiceSurfaces`) are up. A start opens only while one is, so
    /// leaving a taf's chat before its start answers opens nothing; the last one going ends a call it drew.
    private(set) var surfaces = 0

    init(cloud: @escaping () -> CloudClient, dialer: @escaping @MainActor () -> VoiceDialer = { URLSessionVoiceDialer() },
         audio: @escaping @MainActor () -> VoiceAudio = { MacVoiceAudio() },
         microphone: @escaping () async -> Bool = { await MacVoiceAudio.microphoneAllowed() },
         language: @escaping () -> String = { Locale.current.identifier.replacingOccurrences(of: "_", with: "-") },
         notifications: NotificationCenter = .default) {
        self.cloud = cloud
        self.dialer = dialer
        self.audio = audio
        self.microphone = microphone
        self.language = language
        watch(notifications)
    }

    /// Follows the app in and out of the front: resigning active or hiding takes it off screen, becoming active puts it
    /// back.
    private func watch(_ notifications: NotificationCenter) {
        let away: [Notification.Name] = [NSApplication.didResignActiveNotification, NSApplication.didHideNotification]
        for name in away {
            notifications.publisher(for: name)
                .sink { [weak self] _ in Task { @MainActor [weak self] in self?.onScreen = false } }
                .store(in: &watching)
        }
        notifications.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.onScreen = true } }
            .store(in: &watching)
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

    /// Talk on a taf's chat: the microphone first, then consent A if it isn't given for the words in force, else the
    /// call. `cloudID` is tafs cloud's id for the taf; Coach's chat has no Talk.
    func talk(cloudID: String, name: String) async {
        guard !busy, call == nil, let read, read.on else { return }
        error = nil
        errorTaf = cloudID
        let gen = generation
        let allowed = await microphone()
        guard gen == generation else { return }
        guard allowed else {
            error = Words.app("voice.call.mic_refused")
            return
        }
        if read.given {
            await start(cloudID: cloudID, name: name)
        } else if read.drawable(sha256: Self.sha256) {
            asking = .taf(cloudID: cloudID, name: name)
        }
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
            if now.given, case .taf(let cloudID, let name)? = asked { await start(cloudID: cloudID, name: name) }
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
    func hangUp() { session?.hangUp() }

    /// The call's window closes once the call is over.
    func close() {
        guard let call, call.state.over else { return }
        session = nil
        self.call = nil
    }

    /// A view that draws consent A and the call is up.
    func surfaceShown() { surfaces += 1 }

    /// A view that drew them went: with none left, the call hangs up and nothing is asked, since nothing would show it.
    func surfaceGone() {
        surfaces = max(0, surfaces - 1)
        guard surfaces == 0 else { return }
        asking = nil
        hangUp()
        close()
    }

    /// Clears a refusal shown on the chat.
    func clearError() { error = nil; errorTaf = nil }

    /// Signed out, or another account: hang up, and nothing of the account stays.
    func signedOut() {
        generation += 1
        session?.hangUp()
        session = nil
        read = nil
        asking = nil
        busy = false
        error = nil
        errorTaf = nil
        call = nil
    }

    private func start(cloudID: String, name: String) async {
        guard !cloudID.isEmpty else { return }
        busy = true
        error = nil
        errorTaf = cloudID
        let gen = generation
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
        // Left the chat, or the app, while the start was on its way: nothing is opened, so no microphone runs unseen.
        guard onScreen, surfaces > 0, started.openable else { return }
        let session = VoiceSession(start: started, dialer: dialer(), audio: audio())
        self.session = session
        call = Call(cloudID: cloudID, name: name, state: session.state)
        session.onChange = { [weak self] state in
            guard let self, self.call?.cloudID == cloudID else { return }
            self.call?.state = state
        }
        session.open()
    }
}
