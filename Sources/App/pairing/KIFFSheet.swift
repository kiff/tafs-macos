import AppKit
import AuthenticationServices

/// Where KIFF's sign-in page opens for the in-app sign-in (`AppSignIn`): the address to open, and the address KIFF
/// sent back on the app's own scheme. A test stands in for it.
@MainActor
protocol KIFFSheet {
    func open(_ url: URL, callbackScheme: String) async throws -> URL
    /// Ends the sheet open now, if one is: its `open` then throws `AppSignIn.Failure.closed`, as if the person closed it.
    func cancel()
}

extension KIFFSheet {
    func cancel() {}
}

/// The system's own sign-in sheet (`ASWebAuthenticationSession`, macOS 10.15 and later), as the iPad's
/// `VendorSignIn.kiffSheet()`: a private browser session, so no earlier sign-in or cookie comes in and every authorize
/// goes through KIFF's form. The sheet catches `dev.kiff.tafs:` itself: nothing is registered with macOS for it, so no
/// other app can be handed KIFF's code. Closing it is `AppSignIn.Failure.closed`, which says nothing.
@MainActor
final class SystemKIFFSheet: NSObject, KIFFSheet, ASWebAuthenticationPresentationContextProviding {
    /// The sheet open now, kept until it ends: the system lets go of one nobody holds.
    private var current: ASWebAuthenticationSession?
    /// The open sheet's waiting `open`, resumed once: by the system's answer, or by `cancel`, whichever comes first.
    private var waiting: CheckedContinuation<URL, Error>?
    /// Counts each `open` and each `cancel`: a sheet's answer counts only while it's still the latest, so a cancelled
    /// sheet's late answer never ends the next one's wait, nor lets go of the next sheet.
    private var opened = 0
    /// The window the sheet opens over, read as it opens (on the main actor), for the system's ask, which comes
    /// on the main thread but outside the actor.
    private let anchor = AnchorBox()

    private final class AnchorBox: @unchecked Sendable {
        var window = NSWindow?.none
    }

    /// The one host whose pages this sheet opens: KIFF's sign-in by default, or tafs cloud's for WhatsApp's signup
    /// (`WhatsAppSignup`, made with `CloudClient.base`'s host). Any other address is refused before anything opens.
    private let host: String

    init(host: String = "api.kiff.dev") {
        self.host = host
        super.init()
    }

    func open(_ url: URL, callbackScheme: String) async throws -> URL {
        // Only the one host's own page, over HTTPS.
        guard url.scheme == "https", url.host == host else { throw AppSignIn.Failure.refused("not_kiff") }
        anchor.window = NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
        opened += 1
        let mine = opened
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { back, error in
                // The sheet has ended: this one holds it no longer (the system calls back on the main thread).
                DispatchQueue.main.async {
                    guard mine == self.opened else { return }
                    self.current = nil
                    if let back {
                        self.answer(.success(back))
                    } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                        self.answer(.failure(AppSignIn.Failure.closed))
                    } else {
                        self.answer(.failure(error ?? AppSignIn.Failure.refused("no_answer")))
                    }
                }
            }
            session.prefersEphemeralWebBrowserSession = true
            session.presentationContextProvider = self
            current = session
            if !session.start() {
                current = nil
                answer(.failure(AppSignIn.Failure.refused("sheet_not_started")))
            }
        }
    }

    /// Cancel while it waits: the sheet is closed, and `open` throws `closed`, never waiting on for an answer. The system
    /// doesn't always answer by itself: a page that opened in the browser and was closed there sends nothing back.
    func cancel() {
        opened += 1
        current?.cancel()
        current = nil
        answer(.failure(AppSignIn.Failure.closed))
    }

    /// The waiting `open`'s one answer: a later one (the system's, after a cancel) finds none to resume.
    private func answer(_ result: Result<URL, Error>) {
        guard let waiting else { return }
        self.waiting = nil
        waiting.resume(with: result)
    }

    /// The sheet opens over the app's window, as it was when the sheet was asked for.
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // Set before the sheet starts, so the system never asks before it's there.
        anchor.window!
    }
}
