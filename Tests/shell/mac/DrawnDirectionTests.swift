import AppKit
import SwiftUI

// A line drawn in a right-to-left window, as the Mac draws it (`Words.drawn`, docs/languages.md): SwiftUI's `Text` lays a
// paragraph out by its first strong letter, so these read where the ink of one part of the line lands.

/// Where a red part of [text] is drawn in a 400×60 window running right to left: the middle of its red columns, from 0
/// (the left edge) to 1 (the right edge); nil when nothing red is drawn.
@MainActor
private func redAt(_ text: Text) throws -> Double? {
    let size = CGSize(width: 400, height: 60)
    let host = NSHostingView(rootView: text.font(.system(size: 30)).foregroundColor(.black)
        .frame(width: size.width, height: size.height).background(Color.white)
        .environment(\.layoutDirection, .rightToLeft))
    host.frame = CGRect(origin: .zero, size: size)
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.contentView = nil; window.close() }
    for _ in 0..<5 {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
        throw Failure(description: "no bitmap")
    }
    bitmap.size = size
    host.cacheDisplay(in: host.bounds, to: bitmap)
    var red: [Int] = []
    for x in 0..<bitmap.pixelsWide {
        for y in 0..<bitmap.pixelsHigh {
            if let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.redComponent > 0.6, c.greenComponent < 0.4, c.blueComponent < 0.4 {
                red.append(x)
                break
            }
        }
    }
    guard let first = red.first, let last = red.last else { return nil }
    return Double(first + last) / 2 / size.width
}

let drawnDirectionMacTests: [Test] = [
    Test("an Arabic line that starts with a figure and \"taf\" reads right to left when drawn: the figure lands at the right", awaiting: { @MainActor in
        let line = Words.drawn("1 taf يعمل.", rightToLeft: true)
        // The mark the drawing adds, then the "1" in red, then the rest of the line as drawn.
        let mark = String(line.prefix { $0 == "\u{200F}" })
        try expectEqual(mark, "\u{200F}")
        let drawn = Text(mark) + Text("1").foregroundColor(.red) + Text(" taf يعمل.")
        let at = try redAt(drawn).unwrap("the figure is drawn")
        try expect(at > 0.5, "the figure is at the right, where an Arabic sentence starts (at \(at))")
        // Without the mark, SwiftUI lays the same line out left to right: the figure lands at the left.
        let bare = try redAt(Text("1").foregroundColor(.red) + Text(" taf يعمل.")).unwrap("the figure is drawn")
        try expect(bare < at, "the unmarked line is turned around (\(bare) against \(at))")
    }),
    Test("an English line in an Arabic window (\"Who's in?\") keeps its own direction when drawn: its \"?\" lands at its right end", awaiting: { @MainActor in
        let line = Words.drawn("Who's in?", rightToLeft: true)
        try expectEqual(line, "Who's in?")
        let at = try redAt(Text("Who's in").foregroundColor(.black) + Text("?").foregroundColor(.red)).unwrap("the ? is drawn")
        let word = try redAt(Text("Who").foregroundColor(.red) + Text("'s in?")).unwrap("the first word is drawn")
        try expect(at > word, "the ? comes after the words, at the right (? at \(at), \"Who\" at \(word))")
    }),
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
