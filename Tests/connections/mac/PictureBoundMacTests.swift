import CoreGraphics
import Foundation
import ImageIO

/// A picture is decoded on this Mac only when its header declares a size the app holds (`PictureBound`), whatever
/// the file weighs: a step's picture at most 4096 wide, 8000 tall and 16,777,216 pixels, as every tafs app draws; a
/// delivered picture at most 67,108,864 pixels, as Windows and Linux.
private func jpeg(width: Int, height: Int) throws -> Data {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
          let image = context.makeImage() else { throw Failure(description: "no picture") }
    let out = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else {
        throw Failure(description: "no destination")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw Failure(description: "not written") }
    return out as Data
}

/// The same bytes with the frame header (SOF0 to SOF2) declaring another size: the small file a server could send.
private func declaring(_ data: Data, width: Int, height: Int) throws -> Data {
    var bytes = [UInt8](data)
    var i = 2
    while i + 9 < bytes.count {
        guard bytes[i] == 0xFF else { i += 1; continue }
        if (0xC0...0xC2).contains(bytes[i + 1]) {
            bytes[i + 5] = UInt8(height >> 8); bytes[i + 6] = UInt8(height & 0xFF)
            bytes[i + 7] = UInt8(width >> 8); bytes[i + 8] = UInt8(width & 0xFF)
            return Data(bytes)
        }
        i += 2 + (Int(bytes[i + 2]) << 8 | Int(bytes[i + 3]))
    }
    throw Failure(description: "no frame header in the made JPEG")
}

let pictureBoundMacTests: [Test] = [
    Test("a step's picture: 4096 wide, 8000 tall and 16,777,216 pixels, read from the header, not the file's size") {
        let small = try jpeg(width: 4, height: 3)
        try expectEqual(PictureBound.declaredSize(small).map { [$0.width, $0.height] }, [4, 3])
        try expect(PictureBound.image(small, PictureBound.step) != nil, "a real small picture is drawn")
        let atTheBound = try declaring(small, width: 4096, height: 4096)
        try expect(atTheBound.count == small.count, "the same small file")
        try expect(PictureBound.fits(atTheBound, PictureBound.step), "4096 by 4096 is exactly 16,777,216 pixels")
        try expect(PictureBound.fits(try declaring(small, width: 2000, height: 8000), PictureBound.step), "the tallest")
        for (width, height, why) in [(4097, 10, "one past the widest"), (10, 8001, "one past the tallest"),
                                     (30000, 1, "a strip past 4096 wide"), (4096, 8000, "both sides in, too many pixels"),
                                     (8192, 8192, "far too many")] {
            try expect(!PictureBound.fits(try declaring(small, width: width, height: height), PictureBound.step), why)
        }
        try expect(PictureBound.image(try declaring(small, width: 8192, height: 8192), PictureBound.step) == nil,
                   "never handed to NSImage")
    },
    Test("a delivered picture takes 67,108,864 pixels and no side limit; a header that doesn't read is no picture") {
        let small = try jpeg(width: 4, height: 3)
        try expect(PictureBound.fits(try declaring(small, width: 8192, height: 8192), PictureBound.delivered), "64 Mi pixels")
        try expect(PictureBound.fits(try declaring(small, width: 30000, height: 1), PictureBound.delivered), "no side limit")
        try expect(!PictureBound.fits(try declaring(small, width: 8193, height: 8192), PictureBound.delivered), "one column over")
        try expect(!PictureBound.fits(try declaring(small, width: 65000, height: 65000), PictureBound.delivered),
                   "a header ImageIO won't read")
        try expect(!PictureBound.fits(Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data(repeating: 1, count: 60), PictureBound.delivered),
                   "JPEG's start, no frame")
        try expect(PictureBound.image(Data(), PictureBound.delivered) == nil)
        try expect(PictureBound.image(Data("<html>".utf8), PictureBound.step) == nil)
    },
    Test("every picture the app draws from bytes goes through the bound, each with its kind") {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/App")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        try expect(files.count > 50, "the app's sources were read: \(files.count)")
        for file in files where file.lastPathComponent != "PictureBound.swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            try expect(!source.contains("NSImage(data:"), "\(file.lastPathComponent) decodes without the bound")
        }
        let uses: [(String, String)] = [("connections/RunWatchSheet.swift", "PictureBound.step"),
                                        ("record/ChromeShotSheet.swift", "PictureBound.step"),
                                        ("connections/AppLogoView.swift", "PictureBound.delivered"),
                                        ("account/BrandEditView.swift", "PictureBound.delivered"),
                                        ("coach/ChatFilesViews.swift", "PictureBound.delivered")]
        for (path, kind) in uses {
            let source = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            try expect(source.contains(kind), "\(path) uses \(kind)")
        }
    },
]
