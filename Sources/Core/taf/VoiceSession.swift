import Foundation

/// A call's open socket, as the session uses it: text and audio out, and closing.
@MainActor
protocol VoiceLine: AnyObject {
    /// Sends a text; `failed` is called on the main actor when the send fails.
    func text(_ message: String, failed: (@MainActor @Sendable () -> Void)?)
    func audio(_ pcm: Data)
    func close()
    /// Frames handed to the socket so far, and sends it reported failed.
    func sendCounts() -> (sent: Int, failed: Int)
}

extension VoiceLine {
    func sendCounts() -> (sent: Int, failed: Int) { (0, 0) }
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
    /// What the microphone heard and converted so far, and its input's channels and rate.
    func micCounts() -> VoiceRelay.MicCounts
    /// The outputs the call may play on, and the one it plays on (the call screen's Audio).
    func outputs() -> CallOutputs
    /// Plays the call on this output from now on; false when it can't, and the call stays where it was.
    func useOutput(_ id: UInt32) -> Bool
    /// Called when the outputs change during the call (one plugged in or gone), on the main actor.
    var outputsChanged: (() -> Void)? { get set }
}

extension VoiceAudio {
    func micCounts() -> VoiceRelay.MicCounts { VoiceRelay.MicCounts() }
    func outputs() -> CallOutputs { .none }
    func useOutput(_ id: UInt32) -> Bool { false }
    var outputsChanged: (() -> Void)? {
        get { nil }
        set {}
    }
}

/// A call's microphone, counted from the audio thread: buffers heard, converted or not, the wire bytes, the input's
/// channels and rate, and the loudest sample. Numbers only, never the sound.
final class VoiceMicCounts: @unchecked Sendable {
    private let lock = NSLock()
    private var heard = 0
    private var turned = 0
    private var bytes = 0
    private var missed = 0
    private var channels = 0
    private var rate = 0
    private var loudest = 0

    func input(channels: Int, rate: Double) {
        lock.lock(); defer { lock.unlock() }
        self.channels = channels
        self.rate = Int(rate)
    }

    /// One buffer the tap heard, and what it became: its wire bytes, or nil when the converter gave nothing.
    func buffer(_ converted: Data?) {
        let top = converted.map(Self.peak) ?? 0
        lock.lock(); defer { lock.unlock() }
        heard += 1
        if let converted { turned += 1; bytes += converted.count } else { missed += 1 }
        loudest = max(loudest, top)
    }

    /// The loudest 16-bit little-endian sample's magnitude in `pcm`.
    static func peak(_ pcm: Data) -> Int {
        pcm.withUnsafeBytes { raw in
            var top = 0
            for i in 0..<(raw.count / 2) {
                top = max(top, abs(Int(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)))))
            }
            return top
        }
    }

    /// Nothing heard to send: no buffer converted, or only exact silence. A microphone that's on hears its room, never
    /// exact zeros for seconds.
    var heardNothing: Bool {
        lock.lock(); defer { lock.unlock() }
        return turned == 0 || loudest == 0
    }

    /// The counts for the `mic` message, with voice processing on (1) or off (0).
    func counted(processed: Bool) -> VoiceRelay.MicCounts {
        lock.lock(); defer { lock.unlock() }
        return VoiceRelay.MicCounts(buffers: heard, converted: turned, failed: missed, bytes: bytes, channels: channels,
                                    rate: rate, processed: processed ? 1 : 0, peak: loudest)
    }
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
    /// Mute, from the call bar or the call window: the microphone's frames go as silence while it's on.
    private(set) var muted = false
    /// The `mic` message's timer, while the call is open; tests make it quicker.
    private var micTimer: Task<Void, Never>?
    var micEvery = VoiceRelay.micEvery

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

    /// Mutes or unmutes the microphone: silence frames while muted, and the relay told each time it changes, once the hello
    /// has gone. The relay reads its first frame as the hello and ends the call on anything else, so a mute made while the
    /// call connects is told right after the hello (`lineOpened`), never before it.
    func mute(_ on: Bool) {
        guard !over, muted != on else { return }
        muted = on
        if opened { line?.text(VoiceRelay.mute(on), failed: nil) }
    }

    /// The outputs the call may play on and the one it plays on; none once it's over.
    func outputs() -> CallOutputs { over ? .none : audio.outputs() }

    /// Plays the call on another output (the call screen's Audio); never once it's over.
    func useOutput(_ id: UInt32) -> Bool {
        guard !over else { return false }
        return audio.useOutput(id)
    }

    /// Told when the outputs change during the call, so the call screen's Audio reads them again.
    var outputsChanged: (() -> Void)? {
        get { audio.outputsChanged }
        set { audio.outputsChanged = newValue }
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
        if muted { line?.text(VoiceRelay.mute(true), failed: nil) }
        let mic = audio.startMic { [weak self] pcm in
            Task { @MainActor [weak self] in self?.recorded(pcm) }
        }
        if over {
            // Ended while the microphone was starting: it never stays on.
            audio.stop()
        } else if mic {
            countMic()
        } else {
            state.phase = .micRefused
            line?.text(VoiceRelay.hangup, failed: nil)
            end()
        }
    }

    /// The microphone's sound, in the socket's frames, while the call is open: silence of the same length while muted.
    func recorded(_ pcm: Data) {
        guard !over, opened else { return }
        let sent = muted ? Data(count: pcm.count) : pcm
        // `mic.peak` is what went to the relay, never what the microphone heard while muted (as Android's and the iPhone's).
        sentPeak = max(sentPeak, VoiceMicCounts.peak(sent))
        for frame in VoiceRelay.frames(sent) { line?.audio(frame) }
    }

    /// The loudest sample sent to the relay so far: zeros while muted, whatever the microphone heard.
    private var sentPeak = 0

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
    /// While the call is open, the microphone's and the socket's counts go to the relay every `micEvery` (`mic`).
    private func countMic() {
        micTimer = Task { @MainActor [weak self] in
            while true {
                guard let every = self?.micEvery else { return }
                try? await Task.sleep(nanoseconds: every)
                guard let self, !Task.isCancelled, !self.over else { return }
                self.line?.text(VoiceRelay.mic(self.counted()), failed: nil)
            }
        }
    }

    /// The microphone's counts with the socket's sends.
    func counted() -> VoiceRelay.MicCounts {
        var counts = audio.micCounts()
        counts.peak = sentPeak
        let sends = line?.sendCounts() ?? (sent: 0, failed: 0)
        counts.sent = sends.sent
        counts.sendFailed = sends.failed
        return counts
    }

    private func end() {
        guard !over else { return }
        over = true
        micTimer?.cancel()
        helloTimer?.cancel()
        redial?.cancel()
        audio.stop()
        line?.close()
        line = nil
        start = nil
        if !state.over { state.phase = .ended }
    }
}
