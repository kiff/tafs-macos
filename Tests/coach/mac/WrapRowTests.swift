import AppKit
import SwiftUI

/// The choices' rows, which wrap rather than squeeze.
let coachWrapTests: [Test] = [
    Test("a card's choices wrap onto a second row when the first is full, as on the iPad") {
        // Six cells of 120 in 300: two fit a row (with 8 between), so the third starts the next.
        let row = WrapRow(count: 6) { _ in Color.red.frame(width: 120, height: 20) }
            .frame(width: 300, alignment: .topLeading)
        guard let bitmap = Snapshot.bitmap(of: row.frame(width: 300, height: 120, alignment: .topLeading), size: CGSize(width: 300, height: 120))
        else { throw Failure(description: "no bitmap") }
        func red(_ x: Int, _ y: Int) -> Bool { Snapshot.hex(bitmap, x: x, y: y).map { $0 >> 16 > 0xC0 && $0 & 0xFF < 0x60 } ?? false }
        try expect(red(10, 10), "the first row")
        try expect(red(10, 38), "a second row, under the first")
        try expect(!red(270, 10), "nothing past the width on the first row")
    },
]

/// A chat's day headers and message times, as the iPad's `ChatTime`.
let coachChatDayTests: [Test] = [
    Test("a chat's day header reads Today, Yesterday, then the weekday and date, with the year only when it isn't this one") {
        let en = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let fr = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["fr"])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let now = ISO8601DateFormatter().date(from: "2026-12-14T20:00:00Z")!
        func day(_ iso: String, _ words: Words) -> String {
            ChatDay.heading(ISO8601DateFormatter().date(from: iso)!, words: words, now: now, calendar: calendar, region: "FR")
        }
        try expectEqual(day("2026-12-14T08:00:00Z", en), en.line("calendar.today"))
        try expectEqual(day("2026-12-13T08:00:00Z", en), en.line("chat.day.yesterday"))
        let older = day("2026-12-10T08:00:00Z", fr)
        try expect(older.contains("10") && older.contains("déc") && !older.contains("2026"), older)
        let lastYear = day("2025-12-10T08:00:00Z", en)
        try expect(lastYear.contains("2025") && lastYear.contains("Dec"), lastYear)
        let paris = TimeZone(identifier: "Europe/Paris")!
        let at = ISO8601DateFormatter().date(from: "2026-12-14T13:05:00Z")!
        try expectEqual(ChatDay.time(at, words: en, zone: paris, region: "FR", twentyFour: true), "14:05")
        try expectEqual(ChatDay.time(at, words: en, zone: paris, region: "US", twentyFour: false).replacingOccurrences(of: "\u{202F}", with: " "), "2:05 PM")
    },
    Test("an answer-by time names its day unless it's today in the account's zone, since a held call can wait up to 7 days") {
        let en = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let de = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["de"])
        let paris = TimeZone(identifier: "Europe/Paris")!
        let now = ISO8601DateFormatter().date(from: "2026-12-14T08:00:00Z")!
        func by(_ iso: String, _ words: Words) -> String {
            ChatDay.deadline(ISO8601DateFormatter().date(from: iso)!, words: words, zone: paris, now: now, region: "FR", twentyFour: true)
        }
        try expectEqual(by("2026-12-14T13:05:00Z", en), "14:05")
        try expectEqual(by("2026-12-14T22:30:00Z", en), "23:30")
        let twoDays = by("2026-12-16T13:05:00Z", en)
        try expect(twoDays.contains("16") && twoDays.contains("Dec") && twoDays.contains("14:05") && twoDays != "14:05" && !twoDays.contains("2026"), twoDays)
        let nextYear = by("2027-01-02T13:05:00Z", en)
        try expect(nextYear.contains("2027") && nextYear.contains("Jan") && nextYear.contains("14:05"), "another year names its year: " + nextYear)
        let pastMidnight = by("2026-12-14T23:30:00Z", en)
        try expect(pastMidnight.contains("15") && pastMidnight.contains("00:30"), "past midnight in Paris is tomorrow there: " + pastMidnight)
        let german = by("2026-12-16T13:05:00Z", de)
        try expect(german.contains("16") && german.contains("Dez") && german.contains("14:05"), german)
    },
]

/// The running list's rows are named only in the account's own words.
let coachHandlingTests: [Test] = [
    Test("a running list row is named by its door, a run by the plain word, a case with no door by nothing") {
        let en = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        func row(_ kind: Handling.Kind, door: String? = nil) -> Handling.Row {
            Handling.Row(item: "i", kind: kind, state: .working, line: "Working on it", since: nil, door: door)
        }
        try expectEqual(HandlingBlock.name(row(.caseItem, door: "Email"), words: en),
                        en.line("chat.handling.case_from", ["door": "Email"]))
        try expectEqual(HandlingBlock.name(row(.run), words: en), en.line("chat.handling.run"))
        try expect(HandlingBlock.name(row(.caseItem), words: en) == nil, "a case with no door is named by nothing")
    },
]
