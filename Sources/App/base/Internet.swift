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
