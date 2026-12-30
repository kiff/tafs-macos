import Foundation

/// The list of Coach's chats says "none" only of a list read whole; while it reads, that; not read, why, with Try again.
let coachChatsReadTests: [Test] = [
    Test("an empty list of Coach's chats says none only once read whole, loading while it reads, and why with Try again when it couldn't be read") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let read = ChatsRead.emptyWords(.read, words: words)
        try expectEqual(read.text, words("coach.chats.none"))
        try expect(!read.retry, "a list read whole has nothing to try again")
        let reading = ChatsRead.emptyWords(.reading, words: words)
        try expectEqual(reading.text, words("common.loading"))
        try expect(reading.text != words("coach.chats.none"), "reading is never none")
        let failed = ChatsRead.emptyWords(.failed("The network connection was lost."), words: words)
        try expect(failed.text.contains("The network connection was lost."), "it says why")
        try expect(failed.text != words("coach.chats.none") && failed.retry, "never none, and Try again")
        // The sheet draws by the state, and the model sets it from the read itself: Coach read first, then the list.
        let sheet = try String(contentsOfFile: "Sources/App/coach/CoachChatsSheet.swift")
        try expect(sheet.contains("let said = ChatsRead.emptyWords(model.chatsRead, words: words)"), "the sheet's empty words go by the read")
        try expect(!sheet.contains("Text(words.line(\"coach.chats.none\"))"), "no bare none in the sheet")
        let model = try String(contentsOfFile: "Sources/App/coach/CoachView.swift")
        try expect(model.contains("if case .loaded = state {} else { await load() }"), "Coach is read before its list")
        try expect(model.contains("chatsRead = .failed(error.localizedDescription)"), "a failed read says why")
    },
]
