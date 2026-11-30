import AppKit
import Foundation
import SwiftUI

/// Connections v2 on the Mac, drawn from the design's fixture: the list with the detail beside it, and Remove access's
/// states, in English and Arabic (right to left, the sites isolated left to right). Example data only.
@MainActor
private func shot<V: View>(_ view: V, _ name: String, _ language: String, size: CGSize) throws {
    let words = try Words(language: language, folder: URL(fileURLWithPath: ".shared/app/strings"))
    let drawn = view.background(Theme.background).environment(\.words, words)
        .environment(\.layoutDirection, words.isRightToLeft ? .rightToLeft : .leftToRight)
    guard let bitmap = Snapshot.bitmap(of: drawn, size: size), let png = Snapshot.png(bitmap) else {
        throw Failure(description: "no PNG for \(name) in \(language)")
    }
    let folder = URL(fileURLWithPath: "build/screenshots")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try png.write(to: folder.appendingPathComponent("connections-v2-\(name)-\(language).png"))
}

let connectionGroupsMacTests: [Test] = [
    Test("the screenshots: connections v2's list, a block's detail beside it, and Remove access's states, in English and Arabic", awaiting: { @MainActor in
        let groups = try ConnectionGroups.decode(try Data(contentsOf: URL(fileURLWithPath: "Tests/connections/fixtures/connections-v2.json")))
        let ids = ConnectionGroups.blockIDs(groups)
        for language in ["en", "ar"] {
            try shot(ConnectionGroupsView(groups: groups, selected: .constant(nil)), "list", language, size: CGSize(width: 900, height: 560))
            try shot(ConnectionGroupsView(groups: groups, selected: .constant(ids[1])), "detail", language, size: CGSize(width: 900, height: 560))
            for (name, state) in [("removing", ConnectionGroups.Removal.removing), ("removed", .removed(leftovers: nil)),
                                  ("refused", .refused(words: "Access wasn't removed. Try again.")), ("checking", .checking),
                                  ("not-confirmed", .notConfirmed)] {
                try shot(ConnectionRemovalView(removeWords: "Shopping scout loses mediamarkt.de and otto.de in your Chrome test25.",
                                               state: state, retry: {}), "remove-" + name, language, size: CGSize(width: 420, height: 160))
            }
        }
    }),
]
