import AppKit
import SwiftUI

/// A request's buttons on a computer (design/card-on-a-computer): as wide as their words on a wide card, the card's width on a
/// narrow one, as in the Coach panel.
/// Reads what the row's buttons are told, each time it changes.
private struct FitsProbe: View {
    @Environment(\.buttonsFitWords) private var fits
    let seen: (Bool) -> Void
    var body: some View {
        Color.clear.frame(width: 4, height: 4).onAppear { seen(fits) }.onChange(of: fits) { seen($0) }
    }
}

let approvalsRequestButtonsMacTests: [Test] = [
    Test("a card is wide from 560 points: below it a request's buttons keep the card's width") {
        try expect(ButtonWidth.fits(cardWidth: 900) && ButtonWidth.fits(cardWidth: 560), "wide cards fit their buttons to their words")
        try expect(!ButtonWidth.fits(cardWidth: 559) && !ButtonWidth.fits(cardWidth: 400), "the Coach panel's width keeps them as they were")
        try expectEqual(ButtonWidth.clear, 24)
        try expectEqual(ButtonWidth.approveAtLeast, 132)
    },
    Test("on a wide card Approve and Decline are as wide as their words, together at the start; on a narrow one, the card's width", awaiting: { @MainActor in
        func pair(_ fits: Bool) -> some View {
            HStack(spacing: 10) {
                Button("Approve") {}.buttonStyle(PrimaryButtonStyle())
                Button("Decline") {}.buttonStyle(OutlineButtonStyle(minHeight: 54))
            }
            .environment(\.buttonsFitWords, fits)
            .fixedSize(horizontal: fits, vertical: false)
        }
        let fitted = NSHostingView(rootView: pair(true)).fittingSize.width
        try expect(fitted >= 2 * 0 + 132 + 10 && fitted < 400, "two buttons as wide as their words: \(fitted)")
        let approveAlone = NSHostingView(rootView: Button("OK") {}.buttonStyle(PrimaryButtonStyle()).environment(\.buttonsFitWords, true).fixedSize()).fittingSize.width
        try expectEqual(approveAlone, ButtonWidth.approveAtLeast)
        let card = NSHostingView(rootView: pair(false).frame(width: 900))
        card.frame = NSRect(x: 0, y: 0, width: 900, height: 80)
        card.layoutSubtreeIfNeeded()
        try expectEqual(card.fittingSize.width, 900)
    }),
    Test("on a wide card a row of buttons alone, as the phone's ask has it, settles as wide as its words and stays so", awaiting: { @MainActor in
        var seen: [Bool] = []
        let row = HStack(spacing: 10) {
            Button("Approve") {}.buttonStyle(PrimaryButtonStyle())
            Button("Decline") {}.buttonStyle(OutlineButtonStyle(minHeight: 54))
            FitsProbe { seen.append($0) }
        }
        .requestButtonsFit()
        let host = NSHostingView(rootView: row.frame(width: 900, alignment: .leading))
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 120)
        for _ in 0..<8 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
        try expectEqual(seen.last, true)
        // Measured from its row, it undid itself each pass: fitted, then stretched, then fitted again.
        try expect(seen.count <= 2, "told once, then left alone: \(seen)")
    }),
]
