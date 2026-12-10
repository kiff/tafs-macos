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
    func audio(_ pcm: Data) { task?.send(.data(pcm)) { _ in } }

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

    func startMic(_ onPCM: @escaping @Sendable (Data) -> Void) -> Bool {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return false }
        do {
            let input = engine.inputNode
            try? input.setVoiceProcessingEnabled(true)
            let inFormat = input.outputFormat(forBus: 0)
            guard inFormat.sampleRate > 0, let converter = AVAudioConverter(from: inFormat, to: wire) else {
                stop()
                return false
            }
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: playFormat)
            let box = ConverterBox(converter: converter, wire: wire)
            input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { buffer, _ in
                if let data = box.convert(buffer) { onPCM(data) }
            }
            running = true
            engine.prepare()
            try engine.start()
            player.play()
            return true
        } catch {
            stop()
            return false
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
