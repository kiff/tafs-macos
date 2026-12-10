import Foundation

/// A call's open socket, as the session uses it: text and audio out, and closing.
@MainActor
protocol VoiceLine: AnyObject {
    /// Sends a text; `failed` is called on the main actor when the send fails.
    func text(_ message: String, failed: (@MainActor @Sendable () -> Void)?)
    func audio(_ pcm: Data)
    func close()
}

/// What the socket tells the session: open, a text message, an audio frame, or gone (closed or failed).
@MainActor
protocol VoiceLineListener: AnyObject {
    func lineOpened()
    func lineText(_ message: String)
    func lineAudio(_ pcm: Data)
    func lineGone()
}

/// Opens a call's socket at the relay's `wss://` address.
@MainActor
protocol VoiceDialer {
    func dial(_ url: URL, listener: VoiceLineListener) -> VoiceLine
}

/// The Mac's microphone and speaker for a call: 16-bit PCM, mono, at `VoiceRelay.sampleRate`.
@MainActor
protocol VoiceAudio: AnyObject {
    /// Starts recording and hands each recorded buffer on, from the audio thread; false when the microphone can't be
    /// used.
    func startMic(_ onPCM: @escaping @Sendable (Data) -> Void) -> Bool
    func play(_ pcm: Data)
    /// Stops playing now: what's queued is dropped.
    func flush()
    func stop()
}

/// One call, from the start's answer to its end, as the iPhone's (kiff/tafs docs/voice.md): the socket opens on the
/// relay's address, the hello goes first with the ticket and the session, then the microphone streams and the voice
/// plays. What the relay says is kept in `state` as it says it. A text the contract doesn't name ends the call; an audio
/// frame that isn't whole 16-bit PCM of at most 16 KB is dropped. Every end closes the socket, stops the microphone and
/// the speaker, and lets go of the ticket and session. It all runs on the main actor, so an end can never fall between
/// the open and the microphone.
@MainActor
final class VoiceSession: VoiceLineListener {
    private(set) var state: VoiceCallState { didSet { onChange?(state) } }
    var onChange: ((VoiceCallState) -> Void)?

    private var start: VoiceStart?
    private let dialer: VoiceDialer
    private let audio: VoiceAudio
    private var line: VoiceLine?
    private var helloTimer: Task<Void, Never>?
    private var opened = false
    /// The relay's address, for the one redial a socket that fails before it opens gets (a relay waking from zero).
    private var dialing: URL?
    private var redialed = false
    private var redial: Task<Void, Never>?
    private(set) var over = false

    init(start: VoiceStart, dialer: VoiceDialer, audio: VoiceAudio) {
        self.start = start
        self.dialer = dialer
        self.audio = audio
        self.state = .of(start)
    }

    /// Dials the relay; a start that isn't whole is never opened. A socket that hasn't opened within the connect limit
    /// ends the call; the hello's own 5 s count from the open, as the relay counts them.
    func open() {
        guard let call = start, call.openable, let url = URL(string: call.url) else { return end() }
        dialing = url
        helloTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(VoiceRelay.connectWithin * 1_000_000_000))
            guard let self, !Task.isCancelled, !self.opened else { return }
            self.end()
        }
        line = dialer.dial(url, listener: self)
    }

    /// The person's click: cancels a send in its window, or stops the run.
    func stop() {
        guard !over else { return }
        line?.text(VoiceRelay.stop, failed: nil)
    }

    /// The person's hang-up, or anything else on the Mac that ends the call (Account's switch, sign-out, closing).
    func hangUp() {
        guard !over else { return }
        line?.text(VoiceRelay.hangup, failed: nil)
        end()
    }

    func lineOpened() {
        guard let call = start, !over else { return }
        // A hello that doesn't go ends the call: the microphone never runs without it.
        line?.text(VoiceRelay.hello(call), failed: { [weak self] in self?.end() })
        guard !over else { return }
        opened = true
        helloTimer?.cancel()
        let mic = audio.startMic { [weak self] pcm in
            Task { @MainActor [weak self] in self?.recorded(pcm) }
        }
        if over {
            // Ended while the microphone was starting: it never stays on.
            audio.stop()
        } else if !mic {
            state.phase = .micRefused
            line?.text(VoiceRelay.hangup, failed: nil)
            end()
        }
    }

    /// The microphone's sound, in the socket's frames, while the call is open.
    func recorded(_ pcm: Data) {
        guard !over, opened else { return }
        for frame in VoiceRelay.frames(pcm) { line?.audio(frame) }
    }

    /// A text the contract doesn't name ends the call (the socket's terms): the app never acts on a message it can't
    /// read.
    func lineText(_ message: String) {
        guard !over else { return }
        guard let event = VoiceRelay.read(message) else { return end() }
        if event == .flush { audio.flush() }
        state = state.on(event)
        if case .ended = event { end() }
    }

    func lineAudio(_ pcm: Data) {
        guard !over, VoiceRelay.playable(pcm) else { return }
        audio.play(pcm)
    }

    /// The socket went. Before it ever opened, it's dialled once more within the same connect limit, so a relay waking
    /// from zero still takes the call, and the screen goes on saying it's connecting. After that, or once open, it ends.
    func lineGone() {
        guard !over else { return }
        if !opened, !redialed, let url = dialing {
            redialed = true
            line?.close()
            line = nil
            // One redial, a second after the failure, as Android's and the iPhone's: still inside the 30 s to open.
            redial = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: VoiceRelay.redialAfter)
                guard let self, !Task.isCancelled, !self.over else { return }
                self.line = self.dialer.dial(url, listener: self)
            }
            return
        }
        end()
    }

    /// Ends once: a call already ended, or refused the microphone, keeps that; anything else is ended here.
    private func end() {
        guard !over else { return }
        over = true
        helloTimer?.cancel()
        redial?.cancel()
        audio.stop()
        line?.close()
        line = nil
        start = nil
        if !state.over { state.phase = .ended }
    }
}
