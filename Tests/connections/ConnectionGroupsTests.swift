import Foundation

/// Connections v2 (the connections v2 design), on the design's fixture until tafs cloud's contract file lands.
private func fixture() throws -> Data { try Data(contentsOf: URL(fileURLWithPath: "Tests/connections/fixtures/connections-v2.json")) }

/// Whether decoding `data` is refused.
private func refused(_ data: Data) -> Bool { (try? ConnectionGroups.decode(data)) == nil }

let connectionGroupsTests: [Test] = [
    Test("connections v2: the list is drawn as sent, in the server's order, each browser's blocks and the apps' rows") {
        let groups = try ConnectionGroups.decode(try fixture())
        try expectEqual(groups.count, 3)
        guard case let .browser(way, _, name, _, title, blocks) = groups[0] else { throw Failure(description: "the first group is a browser") }
        try expectEqual(way, "chrome")
        try expectEqual(name, "test25")
        try expectEqual(title, "Your Chrome test25")
        try expectEqual(blocks[0].sites, ["mediamarkt.de", "otto.de"])
        try expectEqual(blocks[0].identityWords, "Your Chrome test25 · connected 28 Nov · last used today 23:52")
        guard case let .apps(rows) = groups[2] else { throw Failure(description: "the apps come last, as sent") }
        try expectEqual(rows.map(\.titleWords), ["Gmail"])
        try expectEqual(ConnectionGroups.blockIDs(groups).count, 4)
    },
    Test("connections v2: a group of a kind this app doesn't know, or a line without its words, means the list isn't drawn") {
        var top = try JSONSerialization.jsonObject(with: try fixture()) as? [String: Any] ?? [:]
        var groups = top["groups"] as? [[String: Any]] ?? []
        groups.append(["kind": "printer"])
        top["groups"] = groups
        try expect(refused(try JSONSerialization.data(withJSONObject: top)), "an unknown kind of group")
        var blank = try JSONSerialization.jsonObject(with: try fixture()) as? [String: Any] ?? [:]
        var bg = blank["groups"] as? [[String: Any]] ?? []
        var first = bg[0]
        var blocks = first["blocks"] as? [[String: Any]] ?? []
        blocks[0]["identity_words"] = ""
        first["blocks"] = blocks
        bg[0] = first
        blank["groups"] = bg
        try expect(refused(try JSONSerialization.data(withJSONObject: blank)), "a block without its identity words")
    },
    Test("connections v2: a block shows its first six sites in the server's order, then a count that opens the rest") {
        let groups = try ConnectionGroups.decode(try fixture())
        guard case let .browser(_, _, _, _, _, blocks) = groups[1] else { throw Failure(description: "the cloud browser") }
        let cut = ConnectionGroups.cut(blocks[0].sites, open: false)
        try expectEqual(cut.shown, ["sncf-connect.com", "amazon.fr", "thetrainline.com", "ouigo.com", "fnac.com", "darty.com"])
        try expectEqual(cut.more, 4)
        // The server put the site that needs the person first: it's never behind the cut.
        try expect(cut.shown.first == "sncf-connect.com", "the site that needs you is shown")
        try expectEqual(ConnectionGroups.cut(blocks[0].sites, open: true).more, 0)
        try expectEqual(ConnectionGroups.cut(["a.example"], open: false).shown, ["a.example"])
    },
    Test("connections v2: after a removal the detail moves to the next block, else the one before, else none") {
        let ids = ["a", "b", "c"]
        try expectEqual(ConnectionGroups.selection(afterRemoving: "b", before: ids, after: ["a", "c"]), "c")
        try expectEqual(ConnectionGroups.selection(afterRemoving: "c", before: ids, after: ["a", "b"]), "b")
        try expectEqual(ConnectionGroups.selection(afterRemoving: "a", before: ["a"], after: []), nil)
    },
    Test("connections v2: Remove access follows the server's answer, and no answer in 20 s is checked once, never removed twice") {
        try expectEqual(ConnectionGroups.removeDeadline, 20)
        try expectEqual(ConnectionGroups.next(.removed(leftovers: nil)), .removed(leftovers: nil))
        try expectEqual(ConnectionGroups.next(.removed(leftovers: "Gmail kept one tool")), .removed(leftovers: "Gmail kept one tool"))
        try expectEqual(ConnectionGroups.next(.refused(words: "Not removed: try again")), .refused(words: "Not removed: try again"))
        try expectEqual(ConnectionGroups.next(.unknown), .checking)
        try expectEqual(ConnectionGroups.next(nil), .checking)
        try expectEqual(ConnectionGroups.afterCheck(stillConnected: false), .removed(leftovers: nil))
        // Still connected after the one read: not confirmed yet (it may still be in flight), never "wasn't removed".
        try expectEqual(ConnectionGroups.afterCheck(stillConnected: true), .notConfirmed)
    },
    Test("connections v2 stays off until tafs cloud's contract carries the groups") {
        try expect(!ConnectionGroups.enabled, "behind its flag")
    },
]
