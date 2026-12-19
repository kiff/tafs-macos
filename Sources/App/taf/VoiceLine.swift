import AVFoundation
import Foundation
import os

/// URLSession's WebSocket, and only that, as the iPhone's: the platform's TLS as it is (no trust override or pinning of
/// our own), its own ephemeral session with no cache or cookies, `wss://` only, and no redirect followed. The ticket and
/// session go in the hello frame, never in the address or a header. A failure is logged as a fixed code, never the
/// response or the error's text.
@MainActor
final class URLSessionVoiceDialer: VoiceDialer {
    func dial(_ url: URL, listener: VoiceLineListener) -> VoiceLine {
        VoiceSocket(url: url, listener: listener)
    }
}

@MainActor
private final class VoiceSocket: NSObject, VoiceLine, URLSessionWebSocketDelegate {
    private static let log = Logger(subsystem: "dev.kiff.tafs", category: "voice")
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var receiving: Task<Void, Never>?
    private weak var listener: VoiceLineListener?
    private var gone = false
    /// When it was dialled and whether it opened, for the failure's line (numbers only).
    private let dialledAt = Date()
    private var didOpen = false

    init(url: URL, listener: VoiceLineListener) {
        self.listener = listener
        super.init()
        guard url.scheme?.lowercased() == "wss" else {
            Task { @MainActor [weak self] in self?.finish() }
            return
        }
        let config = URLSessionConfiguration.ephemeral
        // No request timeout of its own: on URLSession it's an idle limit for the whole task, so it would end an open call
        // after a quiet stretch. A socket that never opens is ended by the call's 30 s to open (`connectWithin`).
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        self.session = session
        let task = session.webSocketTask(with: url)
        self.task = task
        task.resume()
        receiving = Task { @MainActor [weak self] in
            while true {
                let message: URLSessionWebSocketTask.Message
                do {
                    message = try await task.receive()
                } catch {
                    // The status, whether it opened, and the ms since dialling: numbers only, as the iPhone's line.
                    let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
                    let opened = self?.didOpen ?? false
                    let after = Int((Date().timeIntervalSince(self?.dialledAt ?? Date())) * 1000)
                    Self.log.notice("voice_socket_failed status=\(status, privacy: .public) opened=\(opened, privacy: .public) after_ms=\(after, privacy: .public)")
                    self?.finish()
                    return
                }
                guard let self, !self.gone else { return }
                switch message {
                case .string(let text): self.listener?.lineText(text)
                case .data(let data): self.listener?.lineAudio(data)
                @unknown default: break
                }
            }
        }
    }

    func text(_ message: String, failed: (@MainActor @Sendable () -> Void)?) {
        task?.send(.string(message)) { error in
            guard error != nil, let failed else { return }
            Task { @MainActor in failed() }
        }
    }
    /// Frames handed to the socket, and sends it reported failed, for the `mic` message.
    private let sends = SendCounts()
    func audio(_ pcm: Data) {
        guard let task else { return }
        sends.sent()
        let sends = sends
        task.send(.data(pcm)) { error in if error != nil { sends.failed() } }
    }
    func sendCounts() -> (sent: Int, failed: Int) { sends.line }

    func close() {
        gone = true
        receiving?.cancel()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
    }

    private func finish() {
        guard !gone else { return }
        gone = true
        listener?.lineGone()
    }

    nonisolated func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        Task { @MainActor [weak self] in
            guard let self, !self.gone else { return }
            self.didOpen = true
            self.listener?.lineOpened()
        }
    }

    nonisolated func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                                didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        Task { @MainActor [weak self] in self?.finish() }
    }

    // The relay's address is the start's, as tafs cloud sent it: never followed anywhere else.
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                                newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// The Mac's microphone and speaker for a call: 16-bit PCM, mono, 24 kHz both ways, with the system's voice processing
/// (echo cancelling and noise suppression) on the input. Nothing is kept.
@MainActor
final class MacVoiceAudio: VoiceAudio {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    /// What the relay sends and takes: 16-bit integers, mono, 24 kHz, interleaved.
    private let wire = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: VoiceRelay.sampleRate, channels: 1, interleaved: true)!
    /// What the player plays: the same rate, as floats, which the mixer takes.
    private let playFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: VoiceRelay.sampleRate, channels: 1, interleaved: false)!
    private var running = false

    /// Whether the microphone may be used, asking the person the first time (System Settings › Privacy & Security ›
    /// Microphone keeps the answer).
    nonisolated static func microphoneAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    /// This call's microphone, counted, for the `mic` message.
    private var counts = VoiceMicCounts()
    /// The microphone's way into the engine's graph, muted: input that's part of no graph isn't pulled on every device
    /// with voice processing on, and its tap then hears nothing (the iPad's calls of the same build, as the iPhone's).
    private let sink = AVAudioMixerNode()
    private var onPCM: (@Sendable (Data) -> Void)?
    /// Whether the system's voice processing (echo cancelling, noise suppression) is on for this capture.
    private(set) var processed = true
    private var watch: Task<Void, Never>?
    /// How long the microphone may hear nothing at all before the capture starts again without voice processing.
    static let silentFor: UInt64 = 3_000_000_000

    func micCounts() -> VoiceRelay.MicCounts { counts.counted(processed: processed) }

    /// The output the person picked on the call screen's Audio; nil while the call plays on the system's default.
    private var picked: UInt32?
    /// Watching the system's outputs while the call runs, so Audio reads them again and a picked one that's gone (unplugged,
    /// switched off) gives way to the system's default.
    private var watching: AudioObjectPropertyListenerBlock?
    var outputsChanged: (() -> Void)?

    func outputs() -> CallOutputs {
        guard running, let unit = engine.outputNode.audioUnit else { return .none }
        return CallOutputs(all: MacOutputs.list(), current: MacOutputs.current(of: unit))
    }

    /// Plays the call on another output: the engine stops, its output unit is put on that device, and it starts again with
    /// the microphone as it was. Nothing in the system's settings changes. When the unit doesn't take it, the call goes on
    /// where it was.
    func useOutput(_ id: UInt32) -> Bool {
        guard running, let unit = engine.outputNode.audioUnit else { return false }
        let was = MacOutputs.current(of: unit)
        engine.stop()
        let taken = MacOutputs.use(id, on: unit)
        if !taken, let was { _ = MacOutputs.use(was, on: unit) }
        engine.prepare()
        do { try engine.start() } catch {
            // The new device took the unit but won't start: back to the one the call was on, so the call goes on there.
            // Only if that won't start either does the audio stop.
            guard taken, let was, MacOutputs.use(was, on: unit) else {
                stop()
                return false
            }
            engine.prepare()
            do { try engine.start() } catch {
                stop()
                return false
            }
            player.play()
            return false
        }
        player.play()
        if taken { picked = id }
        return taken
    }

    private func watchOutputs() {
        let me = WeakBox(self)
        watching = MacOutputs.watch {
            Task { @MainActor in me.object?.outputsMoved() }
        }
    }

    /// A check that a picked output is really gone, waiting `CallOutputs.goneFor` before a second read.
    private var confirming: Task<Void, Never>?

    /// The outputs changed: Audio reads them again. A picked one that reads as gone (a raw read, no per-device filter)
    /// is read again a moment later, and only if it's still gone does the call go to the system's default.
    private func outputsMoved() {
        guard running else { return }
        outputsChanged?()
        let first = MacOutputs.present()
        guard CallOutputs.gone(picked: picked, present: first) else { return }
        confirming?.cancel()
        let me = WeakBox(self)
        confirming = Task { @MainActor in
            try? await Task.sleep(nanoseconds: CallOutputs.goneFor)
            guard !Task.isCancelled, let audio = me.object, audio.running else { return }
            if let back = CallOutputs.fallback(picked: audio.picked, first: first, confirmed: MacOutputs.present(),
                                               systemDefault: MacOutputs.systemDefault()) {
                audio.picked = nil
                _ = audio.useOutput(back)
                audio.picked = nil
            }
            audio.outputsChanged?()
        }
    }

    func startMic(_ onPCM: @escaping @Sendable (Data) -> Void) -> Bool {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return false }
        do {
            self.onPCM = onPCM
            counts = VoiceMicCounts()
            processed = true
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: playFormat)
            guard capture(processed: true) else {
                stop()
                return false
            }
            running = true
            picked = nil
            engine.prepare()
            try engine.start()
            player.play()
            watchForNothing()
            watchOutputs()
            return true
        } catch {
            stop()
            return false
        }
    }

    /// Taps the microphone, with voice processing on or off: its format read after the switch, the input joined to the
    /// graph through the muted sink, and each buffer converted to the wire. Voice processing can hand the tap several
    /// channels; the processed voice is on the first, and a converter left to itself turns such a layout into silence,
    /// so the first channel is mapped to the mono wire, as the iPhone's.
    private func capture(processed: Bool) -> Bool {
        let input = engine.inputNode
        try? input.setVoiceProcessingEnabled(processed)
        let inFormat = input.outputFormat(forBus: 0)
        counts.input(channels: Int(inFormat.channelCount), rate: inFormat.sampleRate)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0, let converter = AVAudioConverter(from: inFormat, to: wire),
              let onPCM else { return false }
        if inFormat.channelCount > 1 { converter.channelMap = [0] }
        if sink.engine == nil { engine.attach(sink) }
        sink.outputVolume = 0
        engine.connect(input, to: sink, format: inFormat)
        engine.connect(sink, to: engine.mainMixerNode, format: nil)
        let box = ConverterBox(converter: converter, wire: wire)
        let counts = counts
        input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { buffer, _ in
            let data = box.convert(buffer)
            counts.buffer(data)
            if let data { onPCM(data) }
        }
        return true
    }

    /// A microphone that has heard nothing at all a few seconds in, with voice processing on, is captured again with it
    /// off. Without processing the voice may hear itself on the speakers; headphones avoid that.
    private func watchForNothing() {
        watch = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.silentFor)
            guard let self, !Task.isCancelled, self.running, self.processed, self.counts.heardNothing else { return }
            self.engine.inputNode.removeTap(onBus: 0)
            self.engine.stop()
            self.processed = false
            guard self.capture(processed: false) else { return self.stop() }
            // The output the person picked stays the call's when its capture starts again.
            if let picked = self.picked, let unit = self.engine.outputNode.audioUnit { _ = MacOutputs.use(picked, on: unit) }
            self.engine.prepare()
            do { try self.engine.start() } catch { return self.stop() }
            self.player.play()
        }
    }

    func play(_ pcm: Data) {
        guard running, let buffer = Self.floats(pcm, format: playFormat) else { return }
        player.scheduleBuffer(buffer, completionHandler: nil)
    }

    func flush() {
        guard running else { return }
        player.stop()
        player.play()
    }

    func stop() {
        watch?.cancel()
        watch = nil
        if let watching { MacOutputs.stopWatching(watching) }
        watching = nil
        confirming?.cancel()
        confirming = nil
        picked = nil
        if running { engine.inputNode.removeTap(onBus: 0) }
        running = false
        player.stop()
        if engine.isRunning { engine.stop() }
    }

    /// The relay's 16-bit little-endian samples as floats the player takes.
    nonisolated static func floats(_ pcm: Data, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let count = pcm.count / MemoryLayout<Int16>.size
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let out = buffer.floatChannelData else { return nil }
        pcm.withUnsafeBytes { raw in
            for i in 0..<count {
                let sample = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))
                out[0][i] = Float(sample) / 32768
            }
        }
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }
}

/// The microphone's converter, used only on the audio thread's tap, one buffer at a time.
private final class ConverterBox: @unchecked Sendable {
    let converter: AVAudioConverter
    let wire: AVAudioFormat
    init(converter: AVAudioConverter, wire: AVAudioFormat) { self.converter = converter; self.wire = wire }

    /// The microphone's sound as the wire takes it: 16-bit integers, mono, 24 kHz.
    func convert(_ buffer: AVAudioPCMBuffer) -> Data? {
        // An empty buffer is nothing heard: never fed, so the resampler's held tail doesn't pass as sound.
        guard buffer.frameLength > 0 else { return nil }
        let ratio = wire.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if fed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            fed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, out.frameLength > 0, let samples = out.int16ChannelData else { return nil }
        return Data(bytes: samples[0], count: Int(out.frameLength) * MemoryLayout<Int16>.size)
    }
}

/// A socket's audio sends, counted from URLSession's own callbacks (any thread).
private final class SendCounts: @unchecked Sendable {
    private let lock = NSLock()
    private var out = 0
    private var bad = 0
    func sent() { lock.lock(); out += 1; lock.unlock() }
    func failed() { lock.lock(); bad += 1; lock.unlock() }
    var line: (sent: Int, failed: Int) { lock.lock(); defer { lock.unlock() }; return (out, bad) }
}
