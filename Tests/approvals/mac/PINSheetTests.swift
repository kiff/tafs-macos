import AppKit
import Foundation
import SwiftUI

@MainActor
private func sheet(_ language: String = "en", purpose: SecurityKeySheetPurpose = .approve,
                   attempt: @escaping (SecurityKeyPIN) async throws -> Void = { _ in },
                   tries: Int? = 8, done: @escaping (Error?) -> Void = { _ in }) -> (PINSheetModel, NSSecureTextField) {
    let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: [language])
    let model = PINSheetModel(words: words, purpose: purpose, attempt: attempt, readTries: {
        guard let tries else { throw SecurityKeyFailure.noKey }
        return tries
    }, done: done)
    let field = NSSecureTextField()
    model.reader.field = field
    return (model, field)
}

let approvalsPINSheetMacTests: [Test] = [
    Test("the PIN is read from the secure field as UTF-8 bytes, and the field is emptied", awaiting: { @MainActor in
        let (model, field) = sheet()
        field.stringValue = "4821é"
        try expectEqual(model.reader.takeBytes(), Array("4821é".utf8))
        try expectEqual(field.stringValue.isEmpty, true)
        try expectEqual(model.reader.takeBytes(), [])
    }),
    Test("the PIN reaches the key once, as typed, then its buffer is cleared and freed", awaiting: { @MainActor in
        var handed: SecurityKeyPIN?
        var seen: [UInt8]?
        var finished: [String] = []
        let (model, field) = sheet(attempt: { pin in handed = pin; seen = pin.heldBytesForTests() }, done: { finished.append($0 == nil ? "approved" : "closed") })
        field.stringValue = "4821"
        await model.approve()
        try expectEqual(seen, Array("4821".utf8))
        try expectEqual(handed?.isHeld, false)
        try expectEqual(field.stringValue.isEmpty, true)
        try expectEqual(finished, ["approved"])
    }),
    Test("a wrong PIN says the tries left, empties the field, and the sheet stays open to try again", awaiting: { @MainActor in
        var finished = 0
        let (model, field) = sheet(attempt: { _ in throw SecurityKeyFailure.wrongPIN(triesLeft: 2) }, done: { _ in finished += 1 })
        field.stringValue = "1111"
        await model.approve()
        try expectEqual(model.message, "Wrong PIN. 2 tries left before the key locks.")
        try expectEqual(model.phase, .entering)
        try expectEqual(model.locked, false)
        try expectEqual(field.stringValue.isEmpty, true)
        try expectEqual(finished, 0)
    }),
    Test("a PIN too short is refused before the key is asked", awaiting: { @MainActor in
        var asked = 0
        let (model, field) = sheet(attempt: { _ in asked += 1 })
        field.stringValue = "12"
        await model.approve()
        try expectEqual(asked, 0)
        try expectEqual(model.message, "A security key's PIN has at least 4 characters.")
    }),
    Test("authenticator data without user verification says the key couldn't sign, never its decline", awaiting: { @MainActor in
        let (model, field) = sheet(attempt: { _ in throw PasskeyRefusal.notVerified })
        field.stringValue = "4821"
        await model.approve()
        try expect(model.message?.hasPrefix("The security key couldn't sign") == true, model.message ?? "")
    }),
    Test("a locked key closes the way: nothing more is asked", awaiting: { @MainActor in
        var asked = 0
        let (model, field) = sheet(attempt: { _ in asked += 1; throw SecurityKeyFailure.pinBlocked })
        field.stringValue = "4821"
        await model.approve()
        field.stringValue = "4821"
        await model.approve()
        try expectEqual(asked, 1)
        try expectEqual(model.locked, true)
    }),
    Test("Cancel closes the sheet once, with nothing approved", awaiting: { @MainActor in
        var heard: [Bool] = []
        let (model, field) = sheet(done: { heard.append($0 is CancellationError) })
        field.stringValue = "4821"
        model.cancel()
        model.cancel()
        try expectEqual(heard, [true])
        try expectEqual(field.stringValue.isEmpty, true)
    }),
    Test("the tries left are read before the PIN is asked; a key not plugged in says nothing yet", awaiting: { @MainActor in
        let (model, _) = sheet(tries: 3)
        await model.appeared()
        try expectEqual(model.triesLine, "3 tries left before the key locks.")
        let (none, _) = sheet(tries: nil)
        await none.appeared()
        try expectEqual(none.triesLine, nil)
        try expectEqual(none.message, nil)
    }),
    Test("the screenshots: the PIN sheet asking, in English and French, and waiting for the touch", awaiting: { @MainActor in
        let folder = URL(fileURLWithPath: "build/screenshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (asking, _) = sheet()
        asking.triesLine = SecurityKeyWords.triesLeft(8, words: Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"]))
        let (wrong, _) = sheet("fr")
        wrong.message = SecurityKeyWords.line(SecurityKeyFailure.wrongPIN(triesLeft: 2),
                                              words: Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["fr"]))
        let (touching, _) = sheet()
        touching.phase = .touching
        for (name, model, language) in [("pin-sheet-en", asking, "en"), ("pin-sheet-wrong-fr", wrong, "fr"), ("pin-sheet-touch-en", touching, "en")] {
            let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: [language])
            guard let bitmap = Snapshot.bitmap(of: PINSheet(model: model).environment(\.words, words), size: CGSize(width: 440, height: 320)),
                  let png = Snapshot.png(bitmap) else { throw Failure(description: "no PNG for \(name)") }
            try png.write(to: folder.appendingPathComponent(name + ".png"))
        }
    }),
    Test("an approval's sheet is the approval's, unless it's made for adding the key", awaiting: { @MainActor in
        let (approving, _) = sheet()
        try expectEqual(approving.purpose, .approve)
        let (adding, _) = sheet(purpose: .addKey)
        try expectEqual(adding.purpose, .addKey)
    }),
    Test("adding the key: until a key is plugged in, the sheet says so and asks no PIN; once one is, it does", awaiting: { @MainActor in
        var plugged = false, reads = 0, asked = 0
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let model = PINSheetModel(words: words, purpose: .addKey, attempt: { _ in asked += 1 }, readTries: {
            reads += 1
            if reads == 3 { plugged = true }
            guard plugged else { throw SecurityKeyFailure.noKey }
            return 8
        }, done: { _ in })
        let field = NSSecureTextField()
        model.reader.field = field
        try expectEqual(model.keyPlugged, false)
        try expectEqual(model.returnTakesAction, false)
        // Nothing reaches a key that isn't there, whatever was typed.
        field.stringValue = "4821"
        await model.approve()
        try expectEqual(asked, 0)
        // The sheet reads again until the key is plugged in, then the tries and the PIN.
        await model.appeared(every: 1_000_000)
        try expectEqual(reads, 3)
        try expectEqual(model.keyPlugged, true)
        try expectEqual(model.triesLine, SecurityKeyWords.triesLeft(8, words: words))
        // With a key plugged in, Return is Add key: a typed PIN and Return reach the key, never pair without it.
        try expectEqual(model.returnTakesAction, true)
        await model.approve()
        try expectEqual(asked, 1)
    }),
    Test("adding the key: a closed sheet stops waiting for a key; an approval's sheet never waits for one", awaiting: { @MainActor in
        var reads = 0
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let adding = PINSheetModel(words: words, purpose: .addKey, attempt: { _ in }, readTries: { reads += 1; throw SecurityKeyFailure.noKey }, done: { _ in })
        let waiting = Task { await adding.appeared(every: 1_000_000) }
        try await Task.sleep(nanoseconds: 20_000_000)
        adding.cancel()
        await waiting.value
        let seen = reads
        try expect(seen >= 1, "it read the key")
        try await Task.sleep(nanoseconds: 20_000_000)
        try expectEqual(reads, seen)
        var approvalReads = 0
        let approving = PINSheetModel(words: words, attempt: { _ in }, readTries: { approvalReads += 1; throw SecurityKeyFailure.noKey }, done: { _ in })
        try expectEqual(approving.keyPlugged, true)
        try expectEqual(approving.returnTakesAction, true)
        await approving.appeared(every: 1_000_000)
        try expectEqual(approvalReads, 1)
    }),
    Test("adding the key: what a key is, what happens without one, Use my phone and adding it later are the shared lines", awaiting: { @MainActor in
        try expectEqual(SecurityKeySheetPurpose.addKey.explainKeys, ["approval.security_key.add_what", "approval.security_key.add_skip"])
        try expectEqual(SecurityKeySheetPurpose.addKey.closeKey, "approval.security_key.use_phone")
        try expectEqual(SecurityKeySheetPurpose.addKey.laterKey, "approval.security_key.add_later")
        try expectEqual(SecurityKeySheetPurpose.approve.explainKeys, [])
        try expectEqual(SecurityKeySheetPurpose.approve.laterKey, nil)
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        for key in ["add_what", "add_skip", "use_phone", "add_plug_in", "add_not_password", "add_later"] {
            try expect(words("approval.security_key." + key) != "approval.security_key." + key, key + " is at the pin")
        }
        try expectEqual(words("approval.security_key.use_phone"), "Use my phone")
    }),
    Test("adding the key: Use my phone closes the sheet once, as closing it does, and the key is never asked", awaiting: { @MainActor in
        var asked = 0
        var heard: [Bool] = []
        let (model, field) = sheet(purpose: .addKey, attempt: { _ in asked += 1 }, done: { heard.append($0 is CancellationError) })
        field.stringValue = "4821"
        model.cancel()
        try expectEqual(heard, [true])
        try expectEqual(asked, 0)
        try expectEqual(field.stringValue.isEmpty, true)
    }),
    Test("the screenshots: the sheet adding the key, in English and French", awaiting: { @MainActor in
        let folder = URL(fileURLWithPath: "build/screenshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for language in ["en", "fr", "ar"] {
            let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: [language])
            // Before a key is plugged in, then with one.
            let (waiting, _) = sheet(language, purpose: .addKey, tries: nil)
            let (adding, _) = sheet(language, purpose: .addKey)
            await adding.appeared()
            for (model, name) in [(waiting, "pin-sheet-add-no-key-\(language)"), (adding, "pin-sheet-add-\(language)")] {
                guard let bitmap = Snapshot.bitmap(of: PINSheet(model: model).environment(\.words, words), size: CGSize(width: 440, height: 440)),
                      let png = Snapshot.png(bitmap) else { throw Failure(description: "no PNG for \(name)") }
                try png.write(to: folder.appendingPathComponent(name + ".png"))
            }
            // Closed, so the drawn sheet's wait for a key ends with the test.
            waiting.cancel()
        }
    }),
]
