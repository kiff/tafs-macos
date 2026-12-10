import AVFoundation
import SwiftUI

/// A run's result in the taf's chat (`RunResult`; on a desktop): the same card as the phones',
/// wider, a table's columns in full, and ▶. Every word is drawn as plain text (`Text(verbatim:)` through `Words.drawn`): no
/// link made, no markup, nothing the words name loaded. The only file it reads is the result's own `file`, downloaded through Files.
struct TafResultCard: View {
    @Environment(\.words) private var words
    let item: RunResult
    /// The result's file, downloaded through the account's Files (`GET /v1/files/{id}/download`), to where the person picks;
    /// nil draws its name without the button.
    var download: ((TafResult.File) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !item.from.isEmpty {
                Text(verbatim: words.served(item.from)).font(.system(size: 12)).foregroundColor(Theme.dim)
                    .frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 10) {
                if let result = item.result { card(result) } else { bare }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
            // The record's count, under the card and outside the taf's words: tafs cloud's line, drawn as it came.
            if let counted = item.counted {
                Text(verbatim: words.served(counted)).font(.system(size: 12)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("result.counted")
            }
        }
    }

    /// No result kept: the state's line, or the run's plain answer, cut with "…" when tafs cloud cut it.
    @ViewBuilder private var bare: some View {
        if let key = item.stateKey {
            Text(verbatim: words.line(key)).font(.system(size: 13)).foregroundColor(Theme.soft)
        }
        if let answer = item.answer {
            Text(verbatim: words.served(answer + (item.answerCut ? "…" : ""))).font(.system(size: 14)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
    }

    @ViewBuilder private func card(_ result: TafResult) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: Self.symbol(result.body)).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
                .accessibilityHidden(true)
            Text(verbatim: header(result)).font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.dim)
            Spacer(minLength: 8)
            if item.readsAloud { ReadAloudButton(item: item, result: result) }
        }
        Text(verbatim: words.served(result.title)).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
        if item.state == .working {
            Text(verbatim: words.line("result.reading")).font(.system(size: 13)).foregroundColor(Theme.dim)
        }
        switch result.body {
        case .summary(let text, let fields):
            if let text { said(text, size: 14) }
            if !fields.isEmpty {
                Divider()
                ForEach(Array(fields.enumerated()), id: \.offset) { _, field in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(verbatim: words.served(field.label)).font(.system(size: 13)).foregroundColor(Theme.dim)
                            .frame(minWidth: 90, alignment: .leading)
                        said(field.value, size: 13)
                    }
                }
            }
        case .list(let items):
            ForEach(Array(items.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: words.number(index + 1)).font(.system(size: 13).monospacedDigit()).foregroundColor(Theme.dim)
                        .frame(minWidth: 18, alignment: .trailing)
                    said(line, size: 13)
                }
            }
        case .table(let columns, let rows):
            // Every column in full, as a grid: it scrolls sideways only past the window's width.
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 6) {
                    row(columns, header: true)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, cells in row(cells, header: false) }
                }
            }
        case .file(_, let f):
            said(result.spoken.short, size: 13)
            HStack(spacing: 10) {
                Image(systemName: "doc").foregroundColor(Theme.dim).accessibilityHidden(true)
                Text(verbatim: words.served(f.name) + " · " + ByteCountFormatter.string(fromByteCount: Int64(f.size), countStyle: .file))
                    .font(.system(size: 13)).foregroundColor(Theme.soft)
                Spacer(minLength: 8)
                if let download { Button(words.line("files.download")) { download(f) } }
            }
        case .other:
            // A kind this Mac doesn't know: its title and short line, nothing lost.
            said(result.spoken.short, size: 13)
        }
    }

    private func header(_ result: TafResult) -> String {
        switch result.body {
        case .summary: return words.line("result.kind.summary").uppercased(with: Locale(identifier: words.language))
        case .list(let items): return words.line("result.kind.list").uppercased(with: Locale(identifier: words.language)) + " · " + words.count("result.items", items.count)
        case .table(_, let rows): return words.line("result.kind.table").uppercased(with: Locale(identifier: words.language)) + " · " + words.count("result.rows", rows.count)
        case .file: return words.line("result.kind.file").uppercased(with: Locale(identifier: words.language))
        case .other: return ""
        }
    }

    private func row(_ cells: [String], header: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                Text(verbatim: words.served(cell)).font(.system(size: 13, weight: header ? .semibold : .regular))
                    .foregroundColor(header ? Theme.dim : Theme.ink).frame(minWidth: 80, alignment: .leading)
            }
        }
    }

    private func said(_ text: String, size: CGFloat) -> some View {
        Text(verbatim: words.served(text)).font(.system(size: size)).foregroundColor(Theme.ink)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    static func symbol(_ body: TafResult.Body) -> String {
        switch body {
        case .summary: return "text.alignleft"
        case .list: return "list.number"
        case .table: return "tablecells"
        case .file: return "doc"
        case .other: return "square.stack"
        }
    }
}

/// ▶: reads the result's short line aloud with the system's speech, in the app's language, then offers Want more? when
/// there's more. Clicking again stops it. With no voice for the language, there's no button. Nothing read is acted on.
struct ReadAloudButton: View {
    @Environment(\.words) private var words
    @StateObject private var voice = ResultVoice()
    let item: RunResult
    let result: TafResult

    var body: some View {
        if ResultVoice.hasVoice(for: words.language) {
            HStack(spacing: 8) {
                if voice.offersMore, let more = result.spoken.more {
                    Button(words.line("result.want_more")) { voice.say([more], language: words.language) }
                }
                Button { voice.speaking ? voice.stop() : voice.say(item.readAloud(asFile: words("result.in_chat_as_file")), language: words.language, more: result.spoken.more != nil) } label: {
                    Label(words.line("result.read_aloud"), systemImage: voice.speaking ? "stop.fill" : "play.fill")
                }
            }
            .font(.system(size: 12))
            // ▶ can go away mid-speech (a run back to working): the speech stops with it, said here rather than left to
            // the voice's release.
            .onDisappear { voice.stop() }
        }
    }
}

/// The system's speech for one card: what it's saying now, and whether Want more? is offered after the short line.
@MainActor
final class ResultVoice: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false
    @Published private(set) var offersMore = false
    private let synthesizer = AVSpeechSynthesizer()
    private var left = 0
    private var more = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    static func hasVoice(for language: String) -> Bool { AVSpeechSynthesisVoice(language: language) != nil }

    func say(_ lines: [String], language: String, more: Bool = false) {
        stop()
        self.more = more
        offersMore = false
        left = lines.count
        speaking = !lines.isEmpty
        for line in lines {
            let utterance = AVSpeechUtterance(string: line)
            utterance.voice = AVSpeechSynthesisVoice(language: language)
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        speaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            left -= 1
            if left <= 0 {
                speaking = false
                offersMore = more
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in speaking = false }
    }
}
