import Foundation

let coachChatFollowTests: [Test] = [
    Test("at the end, what arrives is followed and no ↓ shows") {
        var f = ChatFollow()
        f.scrolled(foot: 600, height: 600)
        try expect(!f.showsJump, "the end shows")
        try expect(f.arrived(), "followed")
        try expect(!f.unseen, "nothing unseen")
    },
    Test("read back up, nothing moves: the ↓ shows, with its dot once something arrives below") {
        var f = ChatFollow()
        f.scrolled(foot: 1400, height: 600)
        try expect(f.showsJump && !f.unseen, "the ↓, no dot yet")
        try expect(!f.arrived(), "not followed: nothing moves under the reader")
        try expect(f.unseen, "the dot: something new below")
    },
    Test("the ↓ takes them to the latest; scrolling back to the end does too, and clears the dot") {
        var f = ChatFollow()
        f.scrolled(foot: 1400, height: 600)
        _ = f.arrived()
        f.jumped()
        try expect(!f.showsJump && !f.unseen, "at the latest")
        f.scrolled(foot: 1400, height: 600)
        _ = f.arrived()
        f.scrolled(foot: 610, height: 600)
        try expect(!f.showsJump && !f.unseen, "a line's rounding still counts as the end")
    },
    Test("a card followed in that grows a moment later is followed again; read back up long after, it isn't") {
        let now = Date(timeIntervalSince1970: 1_000)
        var f = ChatFollow()
        f.scrolled(foot: 600, height: 600)
        try expect(f.arrived(at: now), "the card followed in")
        // Its connection read, Approve under it: the end now 17 points under the box.
        f.scrolled(foot: 640, height: 600)
        try expect(f.grew(at: now.addingTimeInterval(1)), "its growth followed, Approve brought into reach")
        try expect(!f.showsJump, "at the end again")
        f.scrolled(foot: 1400, height: 600)
        try expect(!f.grew(at: now.addingTimeInterval(30)), "read back up long after: nothing moves under the reader")
        try expect(f.showsJump, "the ↓ stays")
    },
    Test("read back up within the two seconds, a card's growth isn't followed; following to the end is no reading back") {
        let now = Date(timeIntervalSince1970: 1_000)
        var f = ChatFollow()
        f.scrolled(foot: 600, height: 600)
        f.moved(top: 0)
        try expect(f.arrived(at: now), "the card followed in")
        f.moved(top: -300) // the view followed it to the end: the top went up
        f.moved(top: -100) // the person scrolled up to read back: the top came down
        f.scrolled(foot: 840, height: 600)
        try expect(!f.grew(at: now.addingTimeInterval(1)), "nothing moves under the reader")
        try expect(f.showsJump, "the ↓ shows")
    },
    Test("before the view has a height, nothing changes") {
        var f = ChatFollow()
        f.scrolled(foot: 5000, height: 0)
        try expect(!f.showsJump, "unchanged")
    },
]
