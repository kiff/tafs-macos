import Foundation

/// Seen on v0.1-34's signed file: KIFF answered the Card tab's band, and the tab went on drawing its Cards as before until it was left
/// and opened again, since it read the band through `pages`, which it doesn't observe. The band is the tab's own state now, set from
/// the model's published band, so its answer draws the tab again when it comes.
let tafCardBandRedrawMacTests: [Test] = [
    Test("the Card tab draws KIFF's band when its answer comes: the band is the tab's own state, set from the model's, and read from nowhere else") {
        let tab = try String(contentsOfFile: "Sources/App/taf/TafCardTab.swift", encoding: .utf8)
        try expect(tab.contains("@State private var band: TafPagesModel.State<CardBand> = .loading"), "the tab keeps the band itself")
        try expect(tab.contains(".onReceive(pages?.$band.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { band = $0 }"),
                   "set from the model's published band, each time it changes")
        try expect(tab.contains("guard case .loaded(let band) = band, band.cards > 0,") && tab.contains("guard case .loaded(let band) = band, band.unread != nil"),
                   "what's drawn reads the tab's own band")
        try expect(!tab.contains("pages?.band"), "and never the model's directly, which draws nothing again")
    },
]
