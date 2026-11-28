import AppKit
import SwiftUI

/// The taf's app sheet for a connection no version uses (tafs docs/api.md, "A connection no version uses"): tafs cloud's
/// line and its Disconnect, for someone who manages the taf; nothing of it for anyone else.
let tafUnusedConnectionMacTests: [Test] = [
    Test("the screenshot: a connection no version uses, with tafs cloud's line and Disconnect, light and dark", awaiting: { @MainActor in
        let json = #"{"id":"g_old","name":"Qonto","status_words":"Connected · Used by no version","unused":{"words":"No version of Unpaid Qonto invoices uses this connection.","remove":"Disconnect","confirm":{"title":"Disconnect Qonto from Unpaid Qonto invoices?","body":"The taf keeps working: no version uses it."}}}"#
        let app = try JSONDecoder().decode(TafSetup.Connection.self, from: Data(json.utf8))
        let node = TafSetup.Node(app: app, others: [])
        try FileManager.default.createDirectory(at: URL(fileURLWithPath: "build/screenshots"), withIntermediateDirectories: true)
        for dark in [false, true] {
            let view = ConnectedAppSheet(node: node, close: {}, openActivity: { _ in }, disconnectUnused: { _, _ in nil })
                .environment(\.words, Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"]))
            guard let bitmap = Snapshot.bitmap(of: view, size: CGSize(width: 480, height: 440), dark: dark), let png = Snapshot.png(bitmap) else { throw Failure(description: "no PNG") }
            try png.write(to: URL(fileURLWithPath: "build/screenshots/taf-connection-unused-en\(dark ? "-dark" : "").png"))
        }
    }),
]
