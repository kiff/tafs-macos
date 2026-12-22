import AppKit
import ImageIO
import SwiftUI

// A photo in a chat is the picture itself, and opens large at a click (the photo page, as the iPad's `PhotoViews.swift`):
// one alone at a modest width, several two across, in Coach's chat and in a taf's. Opened, it's over the window, never a
// window of its own, with Zoom, Download, Share and Close always at the top right, and its name and when it was sent
// under it. Share hands the file itself to macOS's share menu, never a link (`sr-files`). A click outside and Escape
// close it, as Close does. A file that isn't a photo stays as it was, opened in Quick Look.

/// What the thread and the viewer decide about photos, apart from drawing them, as the iPad's `ChatPhotos`.
enum ChatPhotos {
    /// A file drawn as a picture: an image tafs cloud keeps, other than SVG, which no image decoder draws.
    static func isPhoto(_ mediaType: String) -> Bool {
        let type = mediaType.lowercased()
        return type.hasPrefix("image/") && !type.hasPrefix("image/svg")
    }

    /// The widest one photo alone is drawn, in points; several share the bubble's width, two across.
    static let aloneWidth: CGFloat = 220
    /// Two across for two photos or more; one alone.
    static func columns(_ count: Int) -> Int { count >= 2 ? 2 : 1 }

    /// "sent at 20:58" that day, in the account's zone and this Mac's clock; with its date on another day.
    static func sentWords(_ at: Date, now: Date = Date(), time: AccountTime, words: Words) -> String {
        let clock = time.shortTime(at, words: words)
        if time.calendar.isDate(at, inSameDayAs: now) { return words("attachment.sent_at", ["time": clock]) }
        var day = Date.FormatStyle(locale: AppDates.locale(words, region: Locale.current.regionCode)).day().month(.abbreviated)
        day.timeZone = time.zone
        return words("attachment.sent_on", ["date": at.formatted(day), "time": clock])
    }

    /// Zoom's three choices: to fit the window, at its own size, or twice that.
    enum Zoom: CaseIterable, Equatable {
        case fit, actual, double

        func words(_ words: Words) -> String {
            switch self {
            case .fit: return words("attachment.zoom_fit")
            case .actual: return words("attachment.zoom_actual")
            case .double: return (2.0).formatted(.percent)
            }
        }

        /// The scale over the fitted picture: its own pixels at `actual`, twice them at `double`, never below fitting.
        func scale(image: CGSize, fitted: CGSize, screenScale: CGFloat) -> CGFloat {
            guard self != .fit, fitted.width > 0 else { return 1 }
            let actual = image.width / screenScale / fitted.width
            return max(1, self == .actual ? actual : actual * 2)
        }
    }

    /// The most a pinch enlarges a fitted photo.
    static let mostScale: CGFloat = 8
    /// A pinch's scale, kept between fitting and `mostScale`.
    static func pinched(_ scale: CGFloat) -> CGFloat { min(max(scale, 1), mostScale) }

    /// What Zoom's button says at a scale: a choice's own words when it's at one, else the percent of the photo's own
    /// pixels, as the choices count, never of the fitted size.
    static func zoomWords(_ scale: CGFloat, image: CGSize, fitted: CGSize, screenScale: CGFloat, words: Words) -> String {
        for zoom in Zoom.allCases where abs(zoom.scale(image: image, fitted: fitted, screenScale: screenScale) - scale) < 0.01 {
            return zoom.words(words)
        }
        guard image.width > 0 else { return Zoom.fit.words(words) }
        return Double(scale * fitted.width * screenScale / image.width).formatted(.percent.precision(.fractionLength(0)))
    }

    /// The photo Remove takes from the tray: the one on screen, after any arrow, never the one opened first.
    static func removing(_ photos: [ViewedPhoto], shown index: Int) -> String? {
        photos.indices.contains(index) ? photos[index].id : nil
    }

    /// The largest size an image fits in, its proportions kept.
    static func fitted(_ image: CGSize, in space: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0, space.width > 0, space.height > 0 else { return .zero }
        let scale = min(space.width / image.width, space.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }
}

/// One photo the viewer can show: one sent in the thread, read from its kept copy, or one waiting in the tray.
struct ViewedPhoto: Identifiable, Equatable {
    let id: String
    let name: String
    /// When it was sent; nil in the tray.
    let sentAt: Date?
    /// Its copy on this Mac: what Share and Download hand over. Nil until it's read.
    var file: URL?
    /// The tray's own bytes, before it's sent.
    var bytes: Data?
}

/// A photo decoded at the size it's drawn, off the main thread, its own size in pixels with it for Actual size.
struct DecodedPhoto: @unchecked Sendable {
    // Made once and never changed: safe to hand back from the decoding task.
    let image: NSImage
    let pixels: CGSize

    /// The longest side a tile is decoded at, in pixels.
    static let tile = 640
    /// The longest side an opened photo is decoded at.
    static let opened = 4096
    /// A photo declaring more pixels than this isn't decoded (a 48-megapixel camera's fit).
    static let mostPixels = 50_000_000

    static func read(_ photo: ViewedPhoto, longest: Int) async -> DecodedPhoto? {
        let file = photo.file, bytes = photo.bytes
        return await Task.detached(priority: .userInitiated) { () -> DecodedPhoto? in
            let options = [kCGImageSourceShouldCache: false] as CFDictionary
            let source: CGImageSource?
            if let bytes { source = CGImageSourceCreateWithData(bytes as CFData, options) }
            else if let file { source = CGImageSourceCreateWithURL(file as CFURL, options) }
            else { source = nil }
            guard let source, CGImageSourceGetCount(source) > 0,
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return nil }
            let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
            guard !overflow, pixels <= mostPixels else { return nil }
            let thumb = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                         kCGImageSourceCreateThumbnailWithTransform: true,
                         kCGImageSourceShouldCacheImmediately: true,
                         kCGImageSourceThumbnailMaxPixelSize: longest] as CFDictionary
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumb) else { return nil }
            return DecodedPhoto(image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)),
                                pixels: CGSize(width: width, height: height))
        }.value
    }
}

/// The photos the window shows over itself: set by a chat's photo or the tray, drawn once at the window's root.
@MainActor
final class PhotoViewing: ObservableObject {
    struct Shown {
        let photos: [ViewedPhoto]
        let index: Int
        /// The tray's Remove, given the id of the photo on screen; nil in the thread.
        let remove: ((String) -> Void)?
    }
    @Published var shown: Shown?

    func show(_ photos: [ViewedPhoto], at index: Int, remove: ((String) -> Void)? = nil) {
        shown = Shown(photos: photos, index: index, remove: remove)
    }

    /// A message's photos as they're read: one opened before the others were takes each copy as it comes.
    func refresh(_ photos: [ViewedPhoto]) {
        guard let now = shown, now.photos.map(\.id) == photos.map(\.id), now.photos != photos else { return }
        shown = Shown(photos: photos, index: now.index, remove: now.remove)
    }
}

private struct PhotoViewingKey: EnvironmentKey {
    static let defaultValue: PhotoViewing? = nil
}

extension EnvironmentValues {
    /// Where a chat's photo opens: the window's own layer. Nil outside a signed-in window, where a photo opens in Quick
    /// Look, as before.
    var photoViewing: PhotoViewing? {
        get { self[PhotoViewingKey.self] }
        set { self[PhotoViewingKey.self] = newValue }
    }
}

/// The photos sent with one message: the pictures, one alone or two across, each with its name under it. Each is read
/// as it's drawn, quietly: one that can't be read shows its icon, and only a click on it says why, and tries again.
struct MessagePhotos: View {
    @Environment(\.photoViewing) private var viewing
    @ObservedObject var model: CoachModel
    let files: [AttachmentRef]
    let sentAt: Date?
    @State private var copies: [String: URL] = [:]
    @State private var unread: Set<String> = []
    @State private var previewing: URL?

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: ChatPhotos.columns(files.count))
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                PhotoTile(name: file.name, file: copies[file.id], unread: unread.contains(file.id), open: { open(index) })
                    .task(id: file.id) {
                        guard copies[file.id] == nil else { return }
                        if let url = await model.openFile(file, quietly: true) { copies[file.id] = url }
                        else { unread.insert(file.id) }
                    }
            }
        }
        .frame(maxWidth: files.count == 1 ? ChatPhotos.aloneWidth : nil)
        .quickLookPreview($previewing)
        .onChange(of: copies) { now in
            viewing?.refresh(files.map { ViewedPhoto(id: $0.id, name: $0.name, sentAt: sentAt, file: now[$0.id]) })
        }
    }

    /// Opens a photo that was read; one that wasn't is read again, and its failure said, before it opens.
    private func open(_ index: Int) {
        let file = files[index]
        Task {
            if copies[file.id] == nil {
                guard let url = await model.openFile(file) else { return }
                copies[file.id] = url
                unread.remove(file.id)
            }
            let photos = files.map { ViewedPhoto(id: $0.id, name: $0.name, sentAt: sentAt, file: copies[$0.id]) }
            if let viewing { viewing.show(photos, at: index) } else { previewing = copies[file.id] }
        }
    }
}

/// One photo in the thread: the picture, rounded, its name under it. A click opens it; the pointer over it shows Share
/// and Download, and a right click gives Share, Download and Open. One that couldn't be read shows a photo's icon.
struct PhotoTile: View {
    @Environment(\.words) private var words
    let name: String
    let file: URL?
    var unread = false
    let open: () -> Void
    @State private var hovering = false
    @State private var shown: DecodedPhoto?
    @State private var undecoded = false
    @State private var anchor = PhotoShareAnchorBox()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: open) {
                ZStack {
                    Theme.line.opacity(0.4)
                    if let shown {
                        Image(nsImage: shown.image).resizable().scaledToFill()
                    } else if unread || undecoded {
                        Image(systemName: "photo").font(.system(size: 22, weight: .medium)).foregroundColor(Theme.dim)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .background(PhotoShareAnchor(box: anchor))
                .overlay(alignment: .topTrailing) {
                    if hovering, let file { PhotoActions(file: file, compact: true).padding(6) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words.line("chat.file.open", ["name": name]))
            .accessibilityIdentifier("chat-photo")
            .onHover { hovering = $0 }
            .contextMenu {
                if let file {
                    Button(words.line("files.share")) { PhotoActions.share(file, from: anchor) }
                    Button(words.line("files.download")) { PhotoActions.download(file) }
                }
                Button(words.line("common.open"), action: open)
            }
            Text(verbatim: name).font(.system(size: 11)).foregroundColor(Theme.dim).lineLimit(1)
        }
        .task(id: file) {
            guard let file else { return }
            shown = await DecodedPhoto.read(ViewedPhoto(id: file.path, name: name, sentAt: nil, file: file), longest: DecodedPhoto.tile)
            undecoded = shown == nil
        }
    }
}

/// Download and Share, side by side, each named: on a photo under the pointer, and in the opened photo's bar.
struct PhotoActions: View {
    @Environment(\.words) private var words
    let file: URL
    var compact = false
    @State private var anchor = PhotoShareAnchorBox()

    var body: some View {
        HStack(spacing: compact ? 4 : 8) {
            Button { Self.download(file) } label: { PhotoBarIcon(symbol: "square.and.arrow.down", compact: compact) }
                .buttonStyle(.plain)
                .accessibilityLabel(words.line("files.download"))
                .help(words.line("files.download"))
                .accessibilityIdentifier("photo-save")
            Button { Self.share(file, from: anchor) } label: {
                PhotoBarIcon(symbol: "square.and.arrow.up", compact: compact).background(PhotoShareAnchor(box: anchor))
            }
                .buttonStyle(.plain)
                .accessibilityLabel(words.line("files.share"))
                .help(words.line("files.share"))
                .accessibilityIdentifier("photo-share")
        }
    }

    /// Share: the photo's own file, in macOS's share menu at Share's place.
    static func share(_ file: URL, from anchor: PhotoShareAnchorBox) {
        guard let view = anchor.view else { return }
        NSSharingServicePicker(items: [file]).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    /// Download: where to, as the person picks, named as the photo is; then its bytes, written there whole, and a file
    /// already there is replaced only once they're written. A failure is said, and leaves what was there as it was.
    static func download(_ file: URL) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.lastPathComponent
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let to = panel.url else { return }
        if let why = save(file, to: to) {
            let alert = NSAlert()
            alert.messageText = why
            alert.runModal()
        }
    }

    /// Writes `file`'s bytes to `to` atomically; the words of a failure, or nil when it's there.
    static func save(_ file: URL, to: URL, words: Words = Words.app) -> String? {
        do {
            try Data(contentsOf: file).write(to: to, options: .atomic)
            return nil
        } catch {
            return words("export.device_not_saved", ["device": words("device.mac")])
        }
    }
}

/// Share's place, once its view is drawn.
final class PhotoShareAnchorBox {
    weak var view: NSView?
}

/// A view in Share's place, for macOS's share menu to open from.
struct PhotoShareAnchor: NSViewRepresentable {
    let box: PhotoShareAnchorBox
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        box.view = view
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) { box.view = nsView }
}

/// One of the opened photo's buttons: a dark rounded square with its symbol.
struct PhotoBarIcon: View {
    let symbol: String
    var compact = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: compact ? 12 : 15, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: compact ? 26 : 36, height: compact ? 26 : 36)
            .background(Color.black.opacity(0.62))
            .clipShape(RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// The window's photo layer: the viewer over everything when a photo is opened, nothing otherwise.
struct PhotoLayer: View {
    @ObservedObject var viewing: PhotoViewing
    var timeZone: String? = nil

    var body: some View {
        if let shown = viewing.shown {
            PhotoViewer(photos: shown.photos, index: shown.index, remove: shown.remove, timeZone: timeZone) { viewing.shown = nil }
                .transition(.opacity)
        }
    }
}

/// A photo opened large, over the window: Zoom, Download, Share and Close always at the top right, its name and when it
/// was sent under it, arrows and the arrow keys to the conversation's other photos. A click outside, Escape and Close
/// close it. Zoomed in, it scrolls to every edge, and a pinch keeps the size it reached. In the tray it has Close and
/// Remove, and neither Share nor Download: it isn't sent yet.
struct PhotoViewer: View {
    @Environment(\.words) private var words
    let photos: [ViewedPhoto]
    @State var index: Int
    var remove: ((String) -> Void)? = nil
    var timeZone: String? = nil
    let close: () -> Void
    @State private var scale: CGFloat = 1
    /// A pinch while the fingers are down, over `scale`; it's kept in `scale` when they lift.
    @GestureState private var pinching: CGFloat = 1
    @State private var decoded: [String: DecodedPhoto] = [:]
    @State private var undecoded: Set<String> = []
    @State private var area: CGSize = .zero

    private var photo: ViewedPhoto? { photos.indices.contains(index) ? photos[index] : nil }
    private var screenScale: CGFloat { NSScreen.main?.backingScaleFactor ?? 2 }

    var body: some View {
        ZStack {
            // Outside the photo, the window blurred and dimmed behind it: a click there closes it.
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(0.55)
            }
                .contentShape(Rectangle())
                .onTapGesture { close() }
                .accessibilityHidden(true)
            VStack(spacing: 12) {
                Spacer(minLength: 60)
                if let photo, let shown = decoded[photo.id] {
                    GeometryReader { space in
                        picture(photo, shown, in: space.size)
                            .onAppear { area = space.size }
                            .onChange(of: space.size) { area = $0 }
                    }
                    // On what holds both the fitted picture and the scrolling one, so a pinch that crosses from one to
                    // the other goes on, and ends.
                    .simultaneousGesture(MagnificationGesture()
                        .updating($pinching) { value, pinch, _ in pinch = value }
                        .onEnded { value in scale = ChatPhotos.pinched(scale * value) })
                } else if let photo, undecoded.contains(photo.id) {
                    Image(systemName: "photo").font(.system(size: 44, weight: .medium)).foregroundColor(.white.opacity(0.8))
                        .frame(maxHeight: .infinity)
                } else {
                    ProgressView().frame(maxHeight: .infinity)
                }
                if let photo {
                    let when = photo.sentAt.map { ChatPhotos.sentWords($0, time: AccountTime(timeZone), words: words) }
                    Text(verbatim: [photo.name, when].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 13)).foregroundColor(.white.opacity(0.9)).lineLimit(1).padding(.horizontal, 24)
                }
                Spacer(minLength: 24)
            }
            if photos.count > 1 { arrows }
        }
        .overlay(alignment: .topTrailing) { bar.padding(14) }
        .onChange(of: index) { _ in scale = 1 }
        // Keyed on the photo, its copy with it: one still being read is decoded once its copy comes, never marked for good.
        .task(id: photo) {
            guard let photo, decoded[photo.id] == nil, photo.file != nil || photo.bytes != nil else { return }
            if let read = await DecodedPhoto.read(photo, longest: DecodedPhoto.opened) { decoded[photo.id] = read }
            else { undecoded.insert(photo.id) }
        }
    }

    /// The picture at its scale: fitted and centred, or larger in a view that scrolls to each of its edges.
    @ViewBuilder
    private func picture(_ photo: ViewedPhoto, _ shown: DecodedPhoto, in space: CGSize) -> some View {
        let fitted = ChatPhotos.fitted(shown.pixels, in: space)
        let now = ChatPhotos.pinched(scale * pinching)
        let drawn = CGSize(width: fitted.width * now, height: fitted.height * now)
        let image = Image(nsImage: shown.image).resizable().scaledToFit()
            .frame(width: drawn.width, height: drawn.height)
            .clipShape(RoundedRectangle(cornerRadius: now > 1 ? 0 : 14, style: .continuous))
            .accessibilityLabel(photo.name)
            .accessibilityIdentifier("photo-opened")
        if now > 1 {
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                image.frame(minWidth: space.width, minHeight: space.height)
            }
            .frame(width: space.width, height: space.height)
        } else {
            image.frame(width: space.width, height: space.height)
        }
    }

    private var bar: some View {
        HStack(spacing: 8) {
            if let photo, let shown = decoded[photo.id] {
                Menu {
                    ForEach(ChatPhotos.Zoom.allCases, id: \.self) { z in
                        Button(z.words(words)) {
                            scale = z.scale(image: shown.pixels, fitted: ChatPhotos.fitted(shown.pixels, in: area), screenScale: screenScale)
                        }
                    }
                } label: {
                    Text(verbatim: ChatPhotos.zoomWords(scale, image: shown.pixels, fitted: ChatPhotos.fitted(shown.pixels, in: area),
                                                        screenScale: screenScale, words: words))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .padding(.horizontal, 10).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.62)))
                .colorScheme(.dark)
                .accessibilityLabel(words.line("attachment.zoom"))
                .help(words.line("attachment.zoom"))
                .accessibilityIdentifier("photo-zoom")
            }
            if let remove {
                Button {
                    if let id = ChatPhotos.removing(photos, shown: index) { remove(id) }
                    close()
                } label: { PhotoBarIcon(symbol: "trash") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(words.line("chat.file.remove", ["name": photo?.name ?? ""]))
                    .help(words.line("chat.file.remove", ["name": photo?.name ?? ""]))
                    .accessibilityIdentifier("photo-remove")
            } else if let file = photo?.file {
                PhotoActions(file: file)
            }
            Button(action: close) { PhotoBarIcon(symbol: "xmark") }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(words.line("common.close"))
                .help(words.line("common.close"))
                .accessibilityIdentifier("photo-close")
        }
    }

    private var arrows: some View {
        HStack {
            Button { step(-1) } label: { PhotoBarIcon(symbol: "chevron.backward").clipShape(Circle()) }
                .buttonStyle(.plain).disabled(index == 0)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .accessibilityLabel(words.line("attachment.previous_photo"))
                .help(words.line("attachment.previous_photo"))
                .accessibilityIdentifier("photo-previous")
            Spacer()
            Button { step(1) } label: { PhotoBarIcon(symbol: "chevron.forward").clipShape(Circle()) }
                .buttonStyle(.plain).disabled(index == photos.count - 1)
                .keyboardShortcut(.rightArrow, modifiers: [])
                .accessibilityLabel(words.line("attachment.next_photo"))
                .help(words.line("attachment.next_photo"))
                .accessibilityIdentifier("photo-next")
        }
        .padding(.horizontal, 14)
    }

    private func step(_ by: Int) {
        let next = index + by
        if photos.indices.contains(next) { index = next }
    }
}
