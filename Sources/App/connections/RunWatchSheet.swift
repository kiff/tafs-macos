import AppKit
import SwiftUI

/// A taf's run in planque's hosted browser, as it goes, as the iPhone's `RunWatchView` (Coach step 4b): the page its
/// latest step ended on, refreshed while the sheet is open, with the step under it in planque's words. View only: nothing
/// here acts on the page. Every password, card and code field and every other site's frame is covered, a page that takes
/// a payment is never shown, and nothing is kept, here or at planque.
///
/// Nothing of the page leaves this sheet either: its window is kept out of screenshots, recordings and screen sharing
/// (`NSWindow.sharingType = .none`) while it's open, and the picture is covered while the app isn't in front, so the
/// Mac's own window previews never hold the person's page.
struct RunWatchSheet: View {
    @Environment(\.words) private var words
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let grant: String
    let start: (String) async throws -> URL
    let frame: (URL) async throws -> RunWatchFrame

    enum Phase: Equatable {
        case starting
        case watching(RunWatchFrame?)
        case ended
        case failed(String)
    }

    @State private var phase: Phase = .starting
    /// Bumped by Watch again, which restarts the poll with a new link.
    @State private var round = 0

    /// How often the sheet asks for the latest picture.
    static let every: UInt64 = 1_500_000_000
    /// Polls that may fail in a row before the sheet says so.
    static let failuresShown = 3

    /// Whether the watched page's picture is drawn: only while the app is in front. Else a plain cover takes its place.
    static func showsPicture(active: Bool) -> Bool { active }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(verbatim: words("watch_run.title")).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
                Spacer()
                Button(words("common.done")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            content
            Text(verbatim: words("watch_run.covered")).font(.system(size: 12.5)).foregroundColor(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 560)
        .frame(minHeight: 360, alignment: .top)
        .background(NoCapture())
        .task(id: round) { await watch() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .starting, .watching(nil):
            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
        case .watching(.picture(let jpeg, let step, let at)?):
            if !Self.showsPicture(active: scenePhase == .active) {
                RoundedRectangle(cornerRadius: 6).fill(Theme.panel)
                    .frame(maxWidth: .infinity, minHeight: 200)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line))
                    .accessibilityHidden(true)
                    .accessibilityIdentifier("watch_run.covered")
            } else if let image = NSImage(data: jpeg) {
                Image(nsImage: image)
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line))
                    .accessibilityLabel(Text(verbatim: step))
                    .accessibilityIdentifier("watch_run.picture")
            }
            stepLine(step, at: at)
        case .watching(.held(let why, let step)?):
            Text(verbatim: words(why == "look_payment" ? "watch_run.payment" : "watch_run.held"))
                .font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("watch_run.held")
            if let step { stepLine(step, at: nil) }
        case .watching(.idle?):
            Text(verbatim: words("watch_run.idle")).font(.system(size: 14)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("watch_run.idle")
        case .ended, .watching(.ended?):
            Text(verbatim: words("watch_run.ended")).font(.system(size: 14)).foregroundColor(Theme.soft)
            Button(words("watch_run.again")) { round += 1 }.accessibilityIdentifier("watch_run.again")
        case .failed(let why):
            Text(verbatim: why).font(.system(size: 14)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
            Button(words("common.try_again")) { round += 1 }
        }
    }

    private func stepLine(_ step: String, at: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if !step.isEmpty {
                Text(verbatim: step).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("watch_run.step")
            }
            if let at { Text(at, style: .time).font(.system(size: 12)).foregroundColor(Theme.dim) }
        }
    }

    /// Asks planque for a link, then polls it while the sheet is open: until it ends, or fails `failuresShown` times in a
    /// row. A failed poll in between keeps the last picture.
    private func watch() async {
        phase = .starting
        let link: URL
        do {
            link = try await start(grant)
        } catch {
            phase = .failed(await NeedsYouModel.why(error))
            return
        }
        phase = .watching(nil)
        var failures = 0
        while !Task.isCancelled {
            do {
                let next = try await frame(link)
                failures = 0
                if next == .ended {
                    phase = .ended
                    return
                }
                phase = .watching(next)
            } catch {
                if Task.isCancelled { return }
                failures += 1
                if failures >= Self.failuresShown {
                    phase = .failed(await NeedsYouModel.why(error))
                    return
                }
            }
            try? await Task.sleep(nanoseconds: Self.every)
        }
    }
}

/// Keeps the window that shows it out of screenshots, recordings and screen sharing while it's on screen, and gives the
/// window its sharing back when it goes.
private struct NoCapture: NSViewRepresentable {
    final class Marker: NSView {
        private var before: NSWindow.SharingType?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            before = window.sharingType
            window.sharingType = .none
        }
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil, let window, let before { window.sharingType = before }
            super.viewWillMove(toWindow: newWindow)
        }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}
