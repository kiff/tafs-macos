import AppKit
import SwiftUI

// A run's result card on the Mac (`TafResultCard`), drawn from every result in the shared vector, in English and Arabic.

private func served() throws -> [TafResult] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/taf-result.json"))
    let cases = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["cases"] as? [[String: Any]] ?? []
    return try cases.compactMap { $0["served"] as? [String: Any] }.map {
        try JSONDecoder().decode(TafResult.self, from: JSONSerialization.data(withJSONObject: $0))
    }
}

@MainActor
private func cardPNG(_ item: RunResult, _ words: Words) throws -> Data {
    let view = TafResultCard(item: item, download: { _ in }).frame(width: 640).environment(\.words, words)
        .environment(\.layoutDirection, words.isRightToLeft ? .rightToLeft : .leftToRight)
    let size = CGSize(width: 640, height: ceil(NSHostingView(rootView: view).fittingSize.height))
    guard size.height > 40, let bitmap = Snapshot.bitmap(of: view, size: size), let png = Snapshot.png(bitmap) else {
        throw Failure(description: "\(words.language) \(item.id): nothing drawn")
    }
    return png
}

let tafResultMacTests: [Test] = [
    Test("every result in the shared vector draws as its card, in English and in Arabic; a working run says it's reading", awaiting: { @MainActor in
        let strings = URL(fileURLWithPath: ".shared/app/strings")
        for language in ["en", "ar"] {
            let words = Words.load(folder: strings, preferred: [language])
            for (i, result) in try served().enumerated() {
                let done = RunResult(id: "result.r\(i)", at: "2026-12-07T09:00:00Z", run: "r\(i)", from: "Its schedule", state: .done, result: result)
                var working = done
                working.state = .working
                try expect(try cardPNG(done, words) != cardPNG(working, words), "\(language) \(result.title): working draws its reading line")
            }
            for state in [RunResult.State.working, .waiting, .stopped] {
                _ = try cardPNG(RunResult(id: "result.s", at: "", run: "s", from: "Run now", state: state), words)
            }
            _ = try cardPNG(RunResult(id: "result.a", at: "", run: "a", from: "Run now", state: .done, answer: "A plain answer.", answerCut: true), words)
        }
    }),
    Test("the card draws every word as plain text: no link, no markup read, no URL opened") {
        let text = try String(contentsOf: URL(fileURLWithPath: "Sources/App/taf/TafResultCard.swift"), encoding: .utf8)
        for banned in ["Link(", "openURL", "AttributedString(", "markdown", "NSWorkspace", "AsyncImage", "Text(result", "Text(item", "Text(line", "Text(cell"] {
            try expect(!text.contains(banned), "TafResultCard: \(banned)")
        }
    },
]
