import AppKit
import Combine
import Foundation
import Network

/// Whether this Mac has the internet, for the one quiet line every chat shows without it (design/no-internet-mockup,
/// approved 23 December): "No internet. You can keep writing.", and "…go by themselves when it's back" while a message
/// waits. As Windows' `Internet.Here`. One watch for the app, started once; tests set `here` themselves.
@MainActor
final class Internet: ObservableObject {
    static let shared = Internet()

    /// The network's own word: a path that's satisfied. True until the first word comes, so nothing says "no internet"
    /// before anything was known.
    @Published private(set) var here = true

    /// Off in the tests, which set `here` with `set(_:)`.
    static var watches = true
    private var monitor: NWPathMonitor?

    /// Starts the watch, once; a second call does nothing.
    func watch() {
        guard Self.watches, monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let here = path.status == .satisfied
            Task { @MainActor in Internet.shared.set(here) }
        }
        monitor.start(queue: .global(qos: .utility))
        self.monitor = monitor
    }

    /// The network's word, or a test's.
    func set(_ here: Bool) {
        if self.here != here { self.here = here }
    }

    /// The line above a chat's box while there's no internet: what waits goes by itself, or writing goes on. Nil with the
    /// internet.
    nonisolated static func line(here: Bool, waiting: Int, words: Words) -> String? {
        guard !here else { return nil }
        return words.line(waiting > 0 ? "chat.offline.waiting" : "chat.offline.line")
    }
}

/// What waits for the internet anywhere in this window, Coach's chats and every taf's (`WaitingChat`), for the questions asked
/// before it would be lost: closing tafs, signing out, changing the language. What waits
/// is held in memory only, so any of the three ends it unsent; each asks once, its keep first.
@MainActor final class WaitingAnywhere {
    static let shared = WaitingAnywhere()
    private var counts: [ObjectIdentifier: Int] = [:]

    /// `owner`'s count of what waits now; 0 takes it out.
    func set(_ owner: AnyObject, count: Int) { counts[ObjectIdentifier(owner)] = count > 0 ? count : nil }

    var any: Bool { !counts.isEmpty }

    /// One of the three: what it says, how to keep what waits, and how to go on and lose it.
    enum Ask {
        case close, signOut, language

        var keys: (said: String, keep: String, anyway: String) {
            switch self {
            case .close: return ("chat.offline.close_waiting", "chat.offline.keep_open", "chat.offline.close_anyway")
            case .signOut: return ("chat.offline.signout_waiting", "chat.offline.stay_signed_in", "alert.sign_out_anyway")
            case .language: return ("chat.offline.language_waiting", "chat.offline.keep_language", "chat.offline.change_anyway")
            }
        }
    }
}

/// The app's own delegate, in every build: closing tafs with something waiting for the internet asks once, Keep open first.
@MainActor class TafsAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard WaitingAnywhere.shared.any else { return .terminateNow }
        let keys = WaitingAnywhere.Ask.close.keys
        let alert = NSAlert()
        alert.messageText = Words.app(keys.said)
        alert.addButton(withTitle: Words.app(keys.keep))
        alert.addButton(withTitle: Words.app(keys.anyway))
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}
