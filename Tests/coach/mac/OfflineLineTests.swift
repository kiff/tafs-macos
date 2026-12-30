import Foundation

// The one quiet line above a chat's box with no internet (design/no-internet-mockup, approved 23 December), in the shared
// words: none with the internet; "You can keep writing" without it; "they go by themselves" while a message waits.

let coachOfflineLineMacTests: [Test] = [
    Test("no internet: one quiet line, and the words say what waits goes by itself; with the internet, none", awaiting: { @MainActor in
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(Internet.line(here: true, waiting: 0, words: words), nil)
        try expectEqual(Internet.line(here: true, waiting: 2, words: words), nil)
        try expectEqual(Internet.line(here: false, waiting: 0, words: words), "No internet. You can keep writing.")
        try expectEqual(Internet.line(here: false, waiting: 1, words: words), "No internet. Your messages go by themselves when it's back.")
        // The app's watch: what the network says is what the line reads, set once each way.
        Internet.shared.set(false)
        try expectEqual(Internet.shared.here, false)
        Internet.shared.set(true)
        try expectEqual(Internet.shared.here, true)
    }),
]
