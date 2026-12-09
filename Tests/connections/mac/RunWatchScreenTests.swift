import AppKit
import Foundation
import SwiftUI

/// Watch the run's sheet as the screenshots draw it, beside the iPhone's `RunWatchView`: a step's picture with planque's
/// words, the cover while the app isn't in front, and a payment page held. Example data only.
@MainActor
private func shot<V: View>(_ view: V, _ name: String, height: CGFloat = 560) throws {
    let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
    let drawn = view.background(Theme.background).environment(\.words, words).environment(\.layoutDirection, .leftToRight)
    guard let bitmap = Snapshot.bitmap(of: drawn, size: CGSize(width: 560, height: height)), let png = Snapshot.png(bitmap) else {
        throw Failure(description: "no PNG for \(name)")
    }
    let folder = URL(fileURLWithPath: "build/screenshots")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try png.write(to: folder.appendingPathComponent("watch-run-\(name).png"))
}

/// A small page-like JPEG: a pale page with a search box and three result rows.
@MainActor
private func page() -> Data {
    let size = NSSize(width: 480, height: 300)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor(calibratedWhite: 0.97, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
    NSColor(calibratedWhite: 0.85, alpha: 1).setFill(); NSRect(x: 30, y: 240, width: 420, height: 30).fill()
    for i in 0..<3 { NSColor(calibratedWhite: 0.9, alpha: 1).setFill(); NSRect(x: 30, y: 40 + CGFloat(i) * 60, width: 420, height: 44).fill() }
    image.unlockFocus()
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!
}

let runWatchScreenMacTests: [Test] = [
    Test("the screenshots: a step's picture with its words, the cover behind another app, and a payment page held", awaiting: { @MainActor in
        let start: (String) async throws -> URL = { _ in URL(string: "https://planque.kiff.dev/browser/watch/tok")! }
        let frame: (URL) async throws -> RunWatchFrame = { _ in .idle }
        let picture = RunWatchFrame.picture(page(), step: "Typed \"câble USB-C\" in Decathlon's search box", at: nil)
        try shot(RunWatchSheet(grant: "g1", start: start, frame: frame, phase: .watching(picture), active: true), "picture")
        try shot(RunWatchSheet(grant: "g1", start: start, frame: frame, phase: .watching(picture), active: false), "covered")
        try shot(RunWatchSheet(grant: "g1", start: start, frame: frame, phase: .watching(.held(why: "look_payment", step: nil)), active: true), "payment", height: 300)
        try expect(RunWatchSheet.showsPicture(active: true) && !RunWatchSheet.showsPicture(active: false), "the picture only while in front")
    }),
]
