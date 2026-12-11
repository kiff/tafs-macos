import AppKit
import ImageIO

/// A picture decoded on this Mac only when its header declares a size the app means to hold, read without decoding:
/// a small file can declare a picture far too large to decode, and `NSImage(data:)` would try. Two kinds, as every
/// tafs app bounds them:
/// - a step's picture (planque's: a Chrome step, the run watch's frame): at most 4096 wide, 8000 tall and 16,777,216
///   pixels (64 MB at 4 bytes), the sizes the extension and planque keep;
/// - a delivered picture (an app's or the brand's logo, a file's thumbnail): at most 67,108,864 pixels, as Windows
///   and Linux take.
/// A header that doesn't read is no picture. A file can hold several images (TIFF pages, an icon's sizes): every one
/// must fit, and only the first is ever decoded, so a small first image can't carry a large one past the bound.
enum PictureBound {
    struct Bound: Equatable {
        let widest: Int?
        let tallest: Int?
        let mostPixels: Int
    }

    static let step = Bound(widest: 4096, tallest: 8000, mostPixels: 16_777_216)
    static let delivered = Bound(widest: nil, tallest: nil, mostPixels: 67_108_864)

    /// The most images one file may hold: an icon has a handful of sizes; more is no picture the app draws.
    static let mostImages = 64
    private static let options = [kCGImageSourceShouldCache: false] as CFDictionary

    /// The width and height the first image's header declares, or nil when ImageIO reads no header.
    static func declaredSize(_ data: Data) -> (width: Int, height: Int)? { declaredSizes(data)?.first }

    /// Every image's declared width and height, or nil when any header doesn't read, there's none, or there are more
    /// than `mostImages`.
    static func declaredSizes(_ data: Data) -> [(width: Int, height: Int)]? {
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0, count <= mostImages else { return nil }
        var sizes: [(width: Int, height: Int)] = []
        for index in 0..<count {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0 else { return nil }
            sizes.append((width, height))
        }
        return sizes
    }

    /// True when every image's header reads, and none declares a side past the bound's or more pixels than it allows.
    static func fits(_ data: Data, _ bound: Bound) -> Bool {
        guard let sizes = declaredSizes(data) else { return false }
        return sizes.allSatisfy { size in
            if let widest = bound.widest, size.width > widest { return false }
            if let tallest = bound.tallest, size.height > tallest { return false }
            let (pixels, overflow) = size.width.multipliedReportingOverflow(by: size.height)
            return !overflow && pixels <= bound.mostPixels
        }
    }

    /// The picture, decoded, or nil when the file doesn't fit or doesn't decode: nothing is drawn, as for one that fails.
    /// A file of one image is decoded as AppKit does (a photo keeps its orientation); of several, only the first becomes
    /// the `NSImage`, so AppKit never picks another of the file's to draw.
    static func image(_ data: Data, _ bound: Bound) -> NSImage? {
        guard fits(data, bound), let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        if CGImageSourceGetCount(source) == 1 { return NSImage(data: data) }
        guard let first = CGImageSourceCreateImageAtIndex(source, 0, options) else { return nil }
        return NSImage(cgImage: first, size: NSSize(width: first.width, height: first.height))
    }
}
