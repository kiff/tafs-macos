import AppKit
import ImageIO

/// A picture decoded on this Mac only when its header declares a size the app means to hold, read without decoding:
/// a small file can declare a picture far too large to decode, and `NSImage(data:)` would try. Two kinds, as every
/// tafs app bounds them:
/// - a step's picture (planque's: a Chrome step, the run watch's frame): at most 4096 wide, 8000 tall and 16,777,216
///   pixels (64 MB at 4 bytes), the sizes the extension and planque keep;
/// - a delivered picture (an app's or the brand's logo, a file's thumbnail): at most 67,108,864 pixels, as Windows
///   and Linux take.
/// A header that doesn't read is no picture.
enum PictureBound {
    struct Bound: Equatable {
        let widest: Int?
        let tallest: Int?
        let mostPixels: Int
    }

    static let step = Bound(widest: 4096, tallest: 8000, mostPixels: 16_777_216)
    static let delivered = Bound(widest: nil, tallest: nil, mostPixels: 67_108_864)

    /// The width and height the header declares, or nil when ImageIO reads no header.
    static func declaredSize(_ data: Data) -> (width: Int, height: Int)? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options), CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        return (width, height)
    }

    /// True when the header reads, and declares no side past the bound's and no more pixels than it allows.
    static func fits(_ data: Data, _ bound: Bound) -> Bool {
        guard let size = declaredSize(data) else { return false }
        if let widest = bound.widest, size.width > widest { return false }
        if let tallest = bound.tallest, size.height > tallest { return false }
        let (pixels, overflow) = size.width.multipliedReportingOverflow(by: size.height)
        return !overflow && pixels <= bound.mostPixels
    }

    /// The decoded picture, or nil when it doesn't fit or doesn't decode: nothing is drawn, as for one that fails.
    static func image(_ data: Data, _ bound: Bound) -> NSImage? {
        fits(data, bound) ? NSImage(data: data) : nil
    }
}
