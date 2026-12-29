import Foundation

/// The Card tab's band, as KIFF serves it (`GET /v1/me/agents/{agent}/card-lines?include=use`): every sentence is KIFF's, and
/// one it didn't send is none.
let coachCardBandTests: [Test] = [
    Test("a taf where nothing asks reads KIFF's two sentences, its lines with their headings, and no limit") {
        let json = #"{"agent":"rae","cards":1,"category_lines":[{"group":"goes_ahead","group_words":"Goes ahead","category":"read","words":"Lists the emails you got yesterday"}],"asks_none":"Nothing asks you first, unless it runs far more than usual in a day.","only_reads":"In its apps it only reads: it sends, changes and pays nothing there."}"#
        let band = try JSONDecoder().decode(CardBand.self, from: Data(json.utf8))
        try expectEqual(band.asksNone, "Nothing asks you first, unless it runs far more than usual in a day.")
        try expectEqual(band.onlyReads, "In its apps it only reads: it sends, changes and pays nothing there.")
        try expectEqual(band.groups.first?.1.first?.groupWords, "Goes ahead")
        try expect(band.limits.isEmpty && band.unread == nil && !band.linesUnread, "nothing more")
    },
    Test("a limit says what's left in KIFF's words, of what it is, and draws a bar only beside those words") {
        let json = #"{"cards":1,"category_lines":[{"group":"asks_first","category":"money","words":"A refund over €204"}],"limits":[{"limit":40800,"used":13000,"remaining":27800,"status":"ok","left_words":"€278 of €408 left today","of_words":"Refunds, up to €204 each, by itself","card":"c1"},{"limit":10000,"remaining":9988,"status":"ok","origin":"guard"},{"limit":3,"remaining":2,"status":"per_item","left_words":"x"},{"limit":"x"}]}"#
        let band = try JSONDecoder().decode(CardBand.self, from: Data(json.utf8))
        try expectEqual(band.limits.count, 4)
        try expectEqual(band.limits.first?.leftWords, "€278 of €408 left today")
        try expectEqual(band.limits.first?.ofWords, "Refunds, up to €204 each, by itself")
        try expect(abs((band.limits.first?.share ?? 0) - 27800.0 / 40800.0) < 0.0001, "the meter as what's left over the most")
        try expect(band.limits[1].leftWords == nil && band.limits[1].share == nil, "KIFF's own ceiling: no words, no bar")
        try expect(band.limits[2].share == nil, "one kept for each item has no single rest: no meter")
        try expect(band.limits[3].leftWords == nil && band.limits[3].share == nil && band.limits[3].most == nil, "a figure that doesn't read shows nothing")
        try expect(band.asksNone == nil && band.onlyReads == nil, "nothing said where KIFF said nothing")
    },
    Test("lines KIFF couldn't draw say why in its words; lines this app can't all read are unread, never fewer; no Card is none") {
        let why = try JSONDecoder().decode(CardBand.self, from: Data(#"{"cards":2,"unread":"not_read","unread_words":"KIFF couldn't read its Cards just now."}"#.utf8))
        try expectEqual(why.unread, "not_read")
        try expectEqual(why.unreadWords, "KIFF couldn't read its Cards just now.")
        let odd = try JSONDecoder().decode(CardBand.self, from: Data(#"{"cards":1,"category_lines":[{"group":"goes_ahead","category":"read","words":"Reads"},{"group":"elsewhere","category":"x","words":"y"}],"asks_none":"Nothing asks you first."}"#.utf8))
        try expect(odd.linesUnread, "one line that doesn't read and none is drawn")
        let none = try JSONDecoder().decode(CardBand.self, from: Data(#"{"agent":"rae","cards":0}"#.utf8))
        try expect(none.cards == 0 && !none.linesUnread && none.lines.isEmpty, "a taf with no Card in force")
        let blank = try JSONDecoder().decode(CardBand.self, from: Data(#"{"cards":1,"category_lines":[],"asks_none":"  ","only_reads":""}"#.utf8))
        try expect(blank.asksNone == nil && blank.onlyReads == nil, "a blank sentence is none")
    },
]
