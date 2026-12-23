import AppKit
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// A photo in a chat is the picture itself and opens large at a click, over the window (the photo page, as the iPad's
// PhotoTests): what's drawn, what the viewer says under it, how large, and that a photo is read once, quietly, and
// shared as the file itself.

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let before = #"{"working":false,"items":[{"type":"message","message":{"id":"m1","from":"taf","text":"What should your taf do?"}}]}"#
private let photoDeclared = #"{"attachment":{"id":"att_p","kind":"image","media_type":"image/jpeg","name":"kitchen.jpg","size":4},"upload":{"url":"https://storage.example/put/att_p","method":"PUT","headers":{"Content-Type":"image/jpeg"}}}"#
private let pdfDeclared = #"{"attachment":{"id":"att_d","kind":"pdf","media_type":"application/pdf","name":"Invoice.pdf","size":8},"upload":{"url":"https://storage.example/put/att_d","method":"PUT","headers":{"Content-Type":"application/pdf"}}}"#

/// Storage, stood in: it takes every file, and gives back a JPEG's first bytes.
private final class PhotoStorage: FileStore, @unchecked Sendable {
    var gets = 0
    func put(_ data: Data, to upload: AttachmentUpload) async throws {}
    func get(_ url: URL) async throws -> Data { gets += 1; return Data([0xFF, 0xD8, 0xFF, 0xD9]) }
}

@MainActor
private func chat(_ answers: [(Int, String)], storage: PhotoStorage = PhotoStorage()) async -> (CoachModel, CannedTransport, PhotoStorage) {
    let transport = CannedTransport([(200, setupAnswer), (200, noChats), (200, before)] + answers)
    let chat = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in }, store: storage)
    await chat.load()
    return (chat, transport, storage)
}

/// A JPEG `width` × `height`, one colour.
private func jpeg(width: Int, height: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(red: 0.9, green: 0.5, blue: 0.2, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

/// The id, or a failure that says there was none.
private func expectNotNilID(_ id: UUID?) throws -> UUID {
    try expect(id != nil, "a file is in the tray")
    return id ?? UUID()
}

private func source(_ path: String) throws -> String {
    try String(contentsOfFile: path, encoding: .utf8)
}

let photoMacTests: [Test] = [
    Test("a photo is drawn as a picture, one alone or two across, and any other file, SVG too, as before") {
        try expect(ChatPhotos.isPhoto("image/jpeg"), "a JPEG")
        try expect(ChatPhotos.isPhoto("IMAGE/PNG"), "whatever its case")
        try expect(!ChatPhotos.isPhoto("application/pdf"), "a PDF keeps its icon and name")
        try expect(!ChatPhotos.isPhoto("image/svg+xml"), "no image decoder draws an SVG")
        try expectEqual(ChatPhotos.columns(1), 1)
        try expectEqual(ChatPhotos.columns(2), 2)
        try expectEqual(ChatPhotos.columns(5), 2)
    },
    Test("under an opened photo, when it was sent: its time that day, its date and time on another", awaiting: { @MainActor in
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let time = AccountTime("UTC")
        let now = Date(timeIntervalSince1970: 1_794_679_200)
        let earlier = now.addingTimeInterval(-60)
        try expectEqual(ChatPhotos.sentWords(earlier, now: now, time: time, words: words),
                        words("attachment.sent_at", ["time": time.shortTime(earlier, words: words)]))
        let days = now.addingTimeInterval(-3 * 86_400)
        let said = ChatPhotos.sentWords(days, now: now, time: time, words: words)
        try expect(said.hasPrefix("sent "), "\(said)")
        try expect(said != words("attachment.sent_at", ["time": time.shortTime(days, words: words)]), "another day says its date: \(said)")
    }),
    Test("zoom is fit, its own size or twice it, a pinch keeps its size between fitting and eight times, never smaller") {
        let fitted = CGSize(width: 400, height: 300)
        try expectEqual(ChatPhotos.Zoom.fit.scale(image: CGSize(width: 4000, height: 3000), fitted: fitted, screenScale: 2), 1)
        try expectEqual(ChatPhotos.Zoom.actual.scale(image: CGSize(width: 4000, height: 3000), fitted: fitted, screenScale: 2), 5)
        try expectEqual(ChatPhotos.Zoom.double.scale(image: CGSize(width: 4000, height: 3000), fitted: fitted, screenScale: 2), 10)
        try expectEqual(ChatPhotos.Zoom.actual.scale(image: CGSize(width: 200, height: 150), fitted: fitted, screenScale: 2), 1)
        try expectEqual(ChatPhotos.pinched(0.4), 1)
        try expectEqual(ChatPhotos.pinched(3), 3)
        try expectEqual(ChatPhotos.pinched(40), ChatPhotos.mostScale)
        try expectEqual(ChatPhotos.fitted(CGSize(width: 4000, height: 3000), in: CGSize(width: 800, height: 800)), CGSize(width: 800, height: 600))
    },
    Test("Zoom's button says the choice it's at, else the percent of the photo's own pixels; a pinch hangs on what holds both") {
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let photo = CGSize(width: 3000, height: 2000)
        let fitted = CGSize(width: 390, height: 260)
        for zoom in ChatPhotos.Zoom.allCases {
            let at = zoom.scale(image: photo, fitted: fitted, screenScale: 3)
            try expectEqual(ChatPhotos.zoomWords(at, image: photo, fitted: fitted, screenScale: 3, words: words), zoom.words(words))
        }
        try expectEqual(ChatPhotos.zoomWords(1.5, image: photo, fitted: fitted, screenScale: 3, words: words),
                        (1.5 * 390 * 3 / 3000).formatted(.percent.precision(.fractionLength(0))))
        let viewer = try source("Sources/App/coach/PhotoViews.swift")
        try expect(viewer.contains(".updating($pinching) { value, pinch, _ in pinch = value }"), "the pinch hangs on what holds both, and ends")
        try expect(!viewer.contains(".gesture(pinch)") && !viewer.contains("simultaneousGesture(pinch)"), "never on one branch")
    },
    Test("Download over a file that's there keeps it until the photo is written, and a failure says so and keeps it") {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("photo-download-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let mine = dir.appendingPathComponent("kitchen.jpg")
        try Data("the person's own".utf8).write(to: mine)
        let gone = dir.appendingPathComponent("cleared-at-sign-out.jpg")
        let why = PhotoActions.save(gone, to: mine)
        try expect(why != nil, "a copy that can't be read is said")
        try expectEqual(try Data(contentsOf: mine), Data("the person's own".utf8))
        let photo = dir.appendingPathComponent("photo.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: photo)
        try expectEqual(PhotoActions.save(photo, to: mine), nil)
        try expectEqual(try Data(contentsOf: mine), Data([0xFF, 0xD8, 0xFF, 0xD9]))
        let source = try source("Sources/App/coach/PhotoViews.swift")
        try expect(!source.contains("removeItem(at: to)"), "never deleted before the copy is made")
    },
    Test("a photo opened before its message's others were read takes each as it comes", awaiting: { @MainActor in
        let viewing = PhotoViewing()
        let unread = [ViewedPhoto(id: "a", name: "a.jpg", sentAt: nil, file: URL(fileURLWithPath: "/tmp/a.jpg")),
                      ViewedPhoto(id: "b", name: "b.jpg", sentAt: nil, file: nil)]
        viewing.show(unread, at: 0)
        var read = unread
        read[1].file = URL(fileURLWithPath: "/tmp/b.jpg")
        viewing.refresh(read)
        try expectEqual(viewing.shown?.photos, read)
        try expectEqual(viewing.shown?.index, 0)
        viewing.refresh([ViewedPhoto(id: "c", name: "c.jpg", sentAt: nil)])
        try expectEqual(viewing.shown?.photos, read)
        let viewer = try source("Sources/App/coach/PhotoViews.swift")
        try expect(viewer.contains(".task(id: photo) {"), "the viewer decodes a photo once its copy comes")
    }),
    Test("Remove takes the photo on screen: two in the tray, the first opened, the arrow, Remove: the second goes") {
        let photos = [ViewedPhoto(id: "first", name: "a.jpg", sentAt: nil, bytes: Data([1])),
                      ViewedPhoto(id: "second", name: "b.jpg", sentAt: nil, bytes: Data([2]))]
        try expectEqual(ChatPhotos.removing(photos, shown: 1), "second")
        try expectEqual(ChatPhotos.removing(photos, shown: 0), "first")
        try expectEqual(ChatPhotos.removing(photos, shown: 2), nil)
        let viewer = try source("Sources/App/coach/PhotoViews.swift")
        try expect(viewer.contains("if let id = ChatPhotos.removing(photos, shown: index) { remove(id) }"), "Remove reads the shown index")
        let tray = try source("Sources/App/coach/ChatFilesViews.swift")
        try expect(tray.contains("remove: { id in"), "the tray removes the id it's given")
    },
    Test("a photo picked keeps its picture in the tray, to open large before it's sent, and a PDF doesn't", awaiting: { @MainActor in
        let (photoChat, _, _) = await chat([(201, photoDeclared)])
        let bytes = Data([0xFF, 0xD8, 0xFF, 0xD9])
        await photoChat.attach(PreparedFile(name: "kitchen.jpg", mediaType: "image/jpeg", data: bytes, thumbnail: nil))
        try expectEqual(photoChat.files.files.first?.preview, bytes)
        let (pdfChat, _, _) = await chat([(201, pdfDeclared)])
        await pdfChat.attach(PreparedFile(name: "Invoice.pdf", mediaType: "application/pdf", data: Data("%PDF-1.4".utf8), thumbnail: nil))
        try expectEqual(pdfChat.files.files.first?.preview, nil)
        photoChat.signedOut()
        pdfChat.signedOut()
    }),
    Test("Remove takes a tray photo from the conversation it was opened from, even when another is shown now", awaiting: { @MainActor in
        let (photoChat, _, _) = await chat([(201, photoDeclared), (200, before)])
        await photoChat.attach(PreparedFile(name: "kitchen.jpg", mediaType: "image/jpeg", data: Data([0xFF, 0xD8, 0xFF, 0xD9]), thumbnail: nil))
        let picked = try expectNotNilID(photoChat.files.files.first?.id)
        let from = photoChat.boxKey
        await photoChat.open(chat: "s2")
        try expect(photoChat.boxKey != from, "another conversation is shown")
        // Wherever its tray is now, by the key it had or the one it moved to, it's found by its id.
        try expect(photoChat.trays.values.contains { $0.files.contains { $0.id == picked } }, "the photo still waits in a tray")
        photoChat.removePicked(picked)
        try expectEqual(photoChat.trays.values.flatMap { $0.files.map(\.id) }.contains(picked), false)
        photoChat.signedOut()
        let tray = try source("Sources/App/coach/ChatFilesViews.swift")
        try expect(tray.contains("if let photo = UUID(uuidString: id) { model.removePicked(photo) }"), "the viewer's Remove finds its tray")
    }),
    Test("a photo the thread can't read says nothing until it's clicked, which says why", awaiting: { @MainActor in
        let (opener, _, _) = await chat([(503, #"{"error":"unavailable"}"#), (503, #"{"error":"unavailable"}"#)])
        let ref = AttachmentRef(id: "att_q", kind: "image", mediaType: "image/jpeg", name: "away.jpg", size: 4)
        let drawn = await opener.openFile(ref, quietly: true)
        try expectEqual(drawn, nil)
        try expectEqual(opener.fileNotice, nil)
        let clicked = await opener.openFile(ref)
        try expectEqual(clicked, nil)
        try expect(opener.fileNotice != nil, "a click says why")
        opener.signedOut()
    }),
    Test("a photo is read only over https, whatever address tafs cloud answers", awaiting: { @MainActor in
        let storage = PhotoStorage()
        let (opener, _, _) = await chat([(200, #"{"url":"http://storage.example/get/att_h"}"#)], storage: storage)
        let ref = AttachmentRef(id: "att_h", kind: "image", mediaType: "image/jpeg", name: "plain.jpg", size: 4)
        let url = await opener.openFile(ref, quietly: true)
        try expectEqual(url, nil)
        try expectEqual(storage.gets, 0)
        opener.signedOut()
    }),
    Test("a photo the thread drew is read once: opening, sharing and downloading use that copy", awaiting: { @MainActor in
        let storage = PhotoStorage()
        let (opener, transport, _) = await chat([(200, #"{"url":"https://storage.example/get/att_o"}"#)], storage: storage)
        let ref = AttachmentRef(id: "att_o", kind: "image", mediaType: "image/jpeg", name: "once.jpg", size: 4)
        let first = await opener.openFile(ref, quietly: true)
        let sent = transport.sent.count
        let second = await opener.openFile(ref)
        try expectEqual(second, first)
        try expectEqual(transport.sent.count, sent)
        try expectEqual(storage.gets, 1)
        try expectEqual(first.map { $0.path.hasPrefix(CoachModel.openedFiles.path) }, true)
        // Under this account's own folder: another account's copy on this Mac is never what opens here.
        try expectEqual(first.map { $0.path.hasPrefix((CoachModel.accountFiles("t1")?.path ?? "-") + "/") }, true)
        try expect(CoachModel.accountFiles("t1") != CoachModel.accountFiles("t2"), "two accounts, two folders")
        opener.signedOut()
        try expectEqual(first.map { FileManager.default.fileExists(atPath: $0.path) }, false)
    }),
    Test("a photo is decoded at the size it's drawn, off the main thread, and keeps its own size for Actual size", awaiting: {
        let photo = ViewedPhoto(id: "p", name: "wide.jpg", sentAt: nil, bytes: jpeg(width: 3000, height: 1500))
        let tile = await DecodedPhoto.read(photo, longest: DecodedPhoto.tile)
        try expectEqual(tile?.pixels, CGSize(width: 3000, height: 1500))
        let drawn = tile.map { max($0.image.size.width, $0.image.size.height) } ?? 0
        try expect(drawn > 0 && drawn <= CGFloat(DecodedPhoto.tile), "a tile never holds the whole picture: \(drawn)")
        let none = await DecodedPhoto.read(ViewedPhoto(id: "x", name: "x", sentAt: nil, bytes: Data("not a photo".utf8)), longest: 64)
        try expect(none == nil, "what doesn't decode draws nothing")
    }),
    Test("the opened photo has its four buttons, each named; Share hands the file itself; a click outside and Escape close it") {
        let photos = try source("Sources/App/coach/PhotoViews.swift")
        for id in ["photo-zoom", "photo-save", "photo-share", "photo-close", "photo-remove", "photo-previous", "photo-next"] {
            try expect(photos.contains("accessibilityIdentifier(\"\(id)\")"), "\(id) is drawn")
        }
        try expect(photos.contains(".keyboardShortcut(.cancelAction)"), "Escape closes it, as Close does")
        try expect(photos.contains(".onTapGesture { close() }"), "a click outside closes it")
        try expect(photos.contains("NSSharingServicePicker(items: [file])"), "Share hands over the file on this Mac")
        try expect(!photos.contains("NSSharingServicePicker(items: [URL(string"), "never a link to it")
        try expect(!photos.contains(".scaleEffect("), "zoomed in, it scrolls: no scale effect whose corners can't be reached")
        let tray = photos.components(separatedBy: "if let remove {").last?.components(separatedBy: "} else if let file").first ?? ""
        try expect(!tray.isEmpty && !tray.contains("PhotoActions"), "a photo not sent yet has no Share or Download")
        for key in ["attachment.zoom", "files.share", "common.close", "files.download", "attachment.previous_photo", "attachment.next_photo"] {
            try expect(photos.contains("\"\(key)\""), "\(key) names a button")
        }
    },
    Test("the window draws the photo layer over everything, and both chats draw a message's photos as pictures") {
        let window = try source("Sources/App/shell/SignedInView.swift")
        try expect(window.contains(".overlay { PhotoLayer(viewing: photoViewing, timeZone: accountModel.me?.timeZone) }"))
        try expect(window.contains(".environment(\\.photoViewing, photoViewing)"))
        let files = try source("Sources/App/coach/ChatFilesViews.swift")
        try expect(files.contains("if !photos.isEmpty { MessagePhotos(model: model, files: photos, sentAt: sentAt) }"))
        try expect(files.contains("ForEach(files.filter { !ChatPhotos.isPhoto($0.mediaType) })"), "other files as before")
        let thread = try source("Sources/App/coach/PhotoViews.swift")
        try expect(thread.contains("await model.openFile(file, quietly: true)"), "the thread reads quietly")
    },
]
