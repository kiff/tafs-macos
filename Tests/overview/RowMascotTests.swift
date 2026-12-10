import Foundation

// A taf's row in the tafs list draws the mascot's still for its state (design/voice-f-mockup, "Home, ten tafs"), as the
// iPhone's, Android's and Windows' rows: Working while it runs, Needs you while it waits, else Idle.

/// contracts/home.json's first taf, with `state` set: a taf as tafs cloud serves it.
private func taf(_ state: String) throws -> Home.Taf {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/home.json"))) as? [String: Any]
    guard var first = ((root?["answer"] as? [String: Any])?["tafs"] as? [[String: Any]])?.first else {
        throw Failure(description: "contracts/home.json has no taf")
    }
    first["state"] = state
    return try JSONDecoder().decode(Home.Taf.self, from: JSONSerialization.data(withJSONObject: first))
}

let rowMascotTests: [Test] = [
    Test("a taf's row draws Working while it runs, Needs you while it waits, else Idle") {
        try expectEqual(try taf("working").rowFace, "working")
        try expectEqual(try taf("waiting").rowFace, "needs-you")
        for state in ["idle", "paused", "stopped", "", "something new"] {
            try expectEqual(try taf(state).rowFace, "idle")
        }
    },

    Test("each face names a picture the app bundles: mascot-idle, mascot-working and mascot-needs-you") {
        let faces = Set(try ["working", "waiting", "idle"].map { try taf($0).rowFace })
        try expectEqual(faces, ["working", "needs-you", "idle"])
        let build = try String(contentsOfFile: "scripts/build.sh", encoding: .utf8)
        guard let loop = build.split(separator: "\n").first(where: { $0.hasPrefix("for face in ") }) else {
            throw Failure(description: "build.sh has no loop over the row's faces")
        }
        try expectEqual(Set(loop.dropFirst("for face in ".count).split(separator: ";")[0].split(separator: " ").map(String.init)), faces)
        try expect(build.contains("mascot-$face.png"), "build.sh copies each face's picture")
    },

    Test("the row's still is bare, as the validated frame: no tile, rim or line, and only the sidebar's row draws it") {
        let components = try String(contentsOfFile: "Sources/App/base/Components.swift", encoding: .utf8)
        guard let start = components.range(of: "struct TafRowMascot: View {") else { throw Failure(description: "TafRowMascot") }
        let view = String(components[start.upperBound...].prefix(900))
        for decoration in [".background(", ".clipShape(", ".stroke(", ".overlay("] {
            try expect(!view.contains(decoration), "the row's still is bare: no \(decoration)")
        }
        let shell = try String(contentsOfFile: "Sources/App/shell/ShellView.swift", encoding: .utf8)
        try expect(shell.contains("TafRowMascot(taf: taf, size: 34)"), "the sidebar's Your tafs row")
        for other in ["Sources/App/approvals/NeedsYou.swift", "Sources/App/taf/TafView.swift", "Sources/App/brief/DecisionCard.swift"] {
            try expect(!(try String(contentsOfFile: other, encoding: .utf8)).contains("TafRowMascot"), "\(other) keeps the initial")
        }
    },
]
