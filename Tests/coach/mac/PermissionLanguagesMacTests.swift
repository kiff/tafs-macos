import Foundation

// The system's permission prompts in every language the app declares, written by the build (scripts/infoplist-strings.py
// through build.sh). A Mac-only test: the app is only built on a Mac, where python3 runs the writer.

let coachPermissionLanguagesMacTests: [Test] = [
    Test("the system asks for the microphone, speech and the camera in every language the app declares, in their own words") {
        let plist = try Data(contentsOf: URL(fileURLWithPath: "App/Info.plist"))
        guard let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
              let languages = info["CFBundleLocalizations"] as? [String] else { throw Failure(description: "no CFBundleLocalizations") }
        // The build writes each language's InfoPlist.strings with the same script.
        let build = try String(contentsOf: URL(fileURLWithPath: "scripts/build.sh"), encoding: .utf8)
        try expect(build.contains(#"python3 scripts/infoplist-strings.py "$APP/Contents/Resources""#), "build.sh writes them")
        let out = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("infoplist-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        run.arguments = ["python3", "scripts/infoplist-strings.py", out.path]
        try run.run()
        run.waitUntilExit()
        try expectEqual(run.terminationStatus, 0)
        let keys = ["NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"]
        var english: [String: String] = [:]
        for language in languages {
            let file = out.appendingPathComponent("\(language).lproj/InfoPlist.strings")
            guard let read = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: String] else {
                throw Failure(description: "\(language): no InfoPlist.strings")
            }
            try expectEqual(Set(read.keys), Set(keys))
            for key in keys { try expect(!(read[key] ?? "").isEmpty, "\(language) \(key)") }
            if language == "en" { english = read }
        }
        // English is the Info.plist's own, word for word.
        for key in keys { try expectEqual(english[key], info[key] as? String) }
        let french = try PropertyListSerialization.propertyList(from: Data(contentsOf: out.appendingPathComponent("fr.lproj/InfoPlist.strings")),
                                                                format: nil) as? [String: String]
        try expect(french?["NSMicrophoneUsageDescription"] != english["NSMicrophoneUsageDescription"], "French is French")
    },
]
