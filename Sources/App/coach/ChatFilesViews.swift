import AppKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

// Files a person attaches to a message, as the iPad's `AttachViews.swift`: the paperclip in the
// message bar, the tray above the box, and the files in the thread, opened full size.

/// The paperclip, as the iPad's `AttachButton` (AttachViews.swift:11-89): choose photos, or
/// choose a file. Each file goes up as soon as it's picked, and waits in the tray for the
/// message. With as many files as a message carries, it's off and says so.
struct AttachButton: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    /// The camera's sheet is open, for Take photo.
    @State private var takingPhoto = false

    var body: some View {
        let room = max(0, FilePrep.perMessage - model.files.count)
        Menu {
            // This Mac's camera, where it has one, as the iPad offers its camera. Refused to tafs, it says where to turn
            // it on, in the tray, as any file that can't go.
            if CameraSession.offered {
                Button {
                    if CameraSession.refused { Task { @MainActor in cameraOff() } } else { takingPhoto = true }
                } label: { Label(words.line("chat.file.take_photo"), systemImage: "camera") }
            }
            Button { choose(photos: true, room: room) } label: { Label(words.line("chat.file.choose_photos"), systemImage: "photo.on.rectangle") }
            Button { choose(photos: false, room: room) } label: { Label(words.line("chat.file.choose_file"), systemImage: "doc") }
        } label: {
            Image(systemName: "paperclip")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.panel))
                .overlay(Circle().stroke(Theme.line))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(room == 0)
        .accessibilityLabel(room == 0 ? words.count("chat.file.attach_full", FilePrep.perMessage) : words("chat.file.attach"))
        .sheet(isPresented: $takingPhoto) {
            CameraSheet(took: { data in Task { @MainActor in await addPhoto(data) } }, close: { takingPhoto = false },
                        refused: { Task { @MainActor in cameraOff() } })
                .environment(\.words, words)
        }
    }

    /// The camera is off for tafs: where to turn it on, in macOS 12's words and later ones', in the tray.
    @MainActor
    private func cameraOff() {
        model.refuseFile(FileProblem(message: words("chat.file.mac_camera_off")))
    }

    /// A photo taken here, made ready as a chosen one is and named "Photo", as the iPad's camera.
    @MainActor
    private func addPhoto(_ data: Data?) async {
        let say = Words.app
        guard let data else {
            model.refuseFile(FileProblem(message: say("attachment.photo_could_not_read")))
            return
        }
        do {
            await model.attach(try FilePrep.photo(data, name: say("attachment.photo"), say: say))
        } catch {
            model.refuseFile(error)
        }
    }

    /// The open panel: photos, or the kinds of file tafs takes, as many as the message has room
    /// for. Each is read, made ready and uploaded on its own.
    private func choose(photos: Bool, room: Int) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = photos ? [.image] : FilePrep.pickable
        panel.begin { response in
            guard response == .OK else { return }
            // One task a file, as the iPad's: each goes up on its own, not after the one before.
            // The fifth-file check in `attach` runs before its first wait, so the limit holds.
            for url in panel.urls.prefix(room) {
                Task { @MainActor in await add(url) }
            }
        }
    }

    @MainActor
    private func add(_ url: URL) async {
        let say = Words.app
        do {
            let file = try FilePrep.read(url, say: say)
            await model.attach(file)
        } catch {
            model.refuseFile(error)
        }
    }
}

/// The files waiting for the next message, above the box, as the iPad's `FileTray`
/// (AttachViews.swift:125-151): each with Remove, going up, ready, or saying why it can't go.
struct FileTray: View {
    @Environment(\.photoViewing) private var viewing
    @ObservedObject var model: CoachModel

    var body: some View {
        if !model.files.isEmpty || model.fileNotice != nil {
            VStack(alignment: .leading, spacing: 6) {
                if !model.files.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.files.files) { file in
                                // One that didn't go up and kept its bytes can go again at a click.
                                FileChip(name: file.name, mediaType: file.mediaType, thumbnail: file.thumbnail, state: file.state,
                                         retry: file.data == nil ? nil : { Task { await model.retryFile(file.id) } },
                                         open: file.preview == nil || viewing == nil ? nil : { openTray(file.id) }) {
                                    model.removeFile(file.id)
                                }
                            }
                        }
                        .padding(.horizontal, 2).padding(.vertical, 2)
                    }
                }
                if let notice = model.fileNotice {
                    Text(verbatim: notice).font(.system(size: 13)).foregroundColor(Theme.no)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 12).padding(.top, 8)
        }
    }

    /// A photo not sent yet, opened large with Close and Remove; Remove takes the one on screen (`ChatPhotos.removing`).
    private func openTray(_ id: UUID) {
        let photos = model.files.files.filter { $0.preview != nil }
        let shown = photos.map { ViewedPhoto(id: $0.id.uuidString, name: $0.name, sentAt: nil, bytes: $0.preview) }
        viewing?.show(shown, at: photos.firstIndex { $0.id == id } ?? 0, remove: { id in
            // From the tray it waits in, whichever conversation is shown when Remove is pressed.
            if let photo = UUID(uuidString: id) { model.removePicked(photo) }
        })
    }
}

/// One file in the tray, as the iPad's `FileChip` (AttachViews.swift:154-193).
struct FileChip: View {
    @Environment(\.words) private var words
    let name: String
    let mediaType: String
    let thumbnail: Data?
    let state: PendingFile.State
    /// Tries a file that didn't go up again; nil where it can't be.
    var retry: (() -> Void)? = nil
    /// Opens a photo large before it's sent; nil for any other file.
    var open: (() -> Void)? = nil
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let open {
                Button(action: open) { FileIcon(mediaType: mediaType, thumbnail: thumbnail) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(words.line("chat.file.open", ["name": name]))
                    .accessibilityIdentifier("tray-photo")
            } else {
                FileIcon(mediaType: mediaType, thumbnail: thumbnail)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(1)
                status
            }
            .frame(maxWidth: 180, alignment: .leading)
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Theme.dim)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words.line("chat.file.remove", ["name": name]))
        }
        .padding(.leading, 6).padding(.trailing, 2).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var status: some View {
        switch state {
        case .uploading:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text(words.line("chat.file.uploading")).font(.system(size: 12)).foregroundColor(Theme.dim)
            }
        case .ready:
            Text(words.line("chat.file.ready")).font(.system(size: 12)).foregroundColor(Theme.dim)
        case .failed(let why):
            // Whole, at any size: the reason is short words of ours or tafs cloud's, never cut.
            Text(verbatim: why).font(.system(size: 12)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
            if let retry {
                Button(action: retry) {
                    Text(words.line("common.try_again")).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.ink)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("file-try-again")
            }
        }
    }
}

/// A file's picture: a photo's thumbnail, else a symbol for its kind, as the iPad's `FileIcon`.
struct FileIcon: View {
    let mediaType: String
    var thumbnail: Data? = nil

    var body: some View {
        Group {
            if let thumbnail, let image = PictureBound.image(thumbnail, PictureBound.delivered) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: FilePrep.symbol(mediaType))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(Theme.ink)
                    .frame(width: 36, height: 36)
                    .background(Theme.line.opacity(0.4))
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// The files sent with a message, in the thread, as the iPad's `MessageFiles`
/// (AttachViews.swift:229-266): each opens full size in place, in Quick Look, as the iPad's.
struct MessageFiles: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    let files: [AttachmentRef]
    /// When the message was sent, under an opened photo.
    var sentAt: Date? = nil
    @State private var opening: String?
    /// The file shown in Quick Look, over the app.
    @State private var previewing: URL?

    var body: some View {
        let photos = files.filter { ChatPhotos.isPhoto($0.mediaType) }
        VStack(alignment: .trailing, spacing: 6) {
            // Its photos as pictures (`MessagePhotos`), then any other file by its icon and name.
            if !photos.isEmpty { MessagePhotos(model: model, files: photos, sentAt: sentAt) }
            ForEach(files.filter { !ChatPhotos.isPhoto($0.mediaType) }) { file in
                Button {
                    guard opening == nil else { return }
                    opening = file.id
                    Task {
                        if let url = await model.openFile(file) { previewing = url }
                        opening = nil
                    }
                } label: {
                    HStack(spacing: 8) {
                        FileIcon(mediaType: file.mediaType)
                        Text(verbatim: file.name).font(.system(size: 14, weight: .medium)).foregroundColor(Theme.ink).lineLimit(1)
                        if opening == file.id { ProgressView().controlSize(.small) }
                    }
                    .padding(6).padding(.trailing, 6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(words.line("chat.file.open", ["name": file.name]))
            }
        }
        .quickLookPreview($previewing)
    }
}
