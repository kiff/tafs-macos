import Foundation

// The shared sign-out flow (kiff/tafs contracts/flows/sign-out.json, at the pin), each case run through this Mac's own
// `SignOutFlow.run` with its real KIFF call (`AccountClient.signOut`, `POST /v1/auth/device/logout`) answered by the case.

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

/// KIFF never reached: what the transport throws when this Mac is offline.
private struct Offline: Transport {
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) { throw URLError(.notConnectedToInternet) }
    func exchange(_ request: HTTPRequest) async throws -> (status: Int, body: Data, etag: String?) { throw URLError(.notConnectedToInternet) }
}

let accountSignOutFlowTests: [Test] = [
    Test("contracts/flows/sign-out.json: each case signs this Mac out, or keeps it signed in, exactly as the shared file says", awaiting: { @MainActor in
        let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/flows/sign-out.json"))
        let flow = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        // A part of the file this runner doesn't read fails it, so a new case shape is read before it's passed. `about` and
        // `rule` are words for people; the cases are the rule.
        try expectEqual(Set(flow.keys), Set(["flow", "about", "rule", "cases"]))
        let cases = flow["cases"] as? [[String: Any]] ?? []
        try expect(cases.count >= 9, "the flow's cases")
        for c in cases {
            let id = c["id"] as? String ?? "?"
            try expect(Set(c.keys).isSubset(of: ["id", "found", "given", "kiff", "expect"]), "\(id): a case's parts \(c.keys.sorted())")
            let given = c["given"] as? [String: Any] ?? [:]
            let expected = c["expect"] as? [String: Any] ?? [:]
            try expect(Set(given.keys).isSubset(of: ["alerts", "anyway"]), "\(id): given \(given.keys.sorted())")
            try expect(Set(expected.keys).isSubset(of: ["signed_out", "kiff_asked", "says_why", "asks", "alerts_registered_again"]),
                       "\(id): expect \(expected.keys.sorted())")
            let alerts = given["alerts"] as? String ?? "?"
            try expect(["none", "taken_back", "not_taken_back"].contains(alerts), "\(id): alerts \(alerts)")
            // KIFF's answer: a status, "offline" (never reached), or absent (never asked). Anything else isn't read here.
            let status = c["kiff"] as? Int, offline = (c["kiff"] as? String) == "offline"
            try expect(c["kiff"] == nil || status != nil || offline, "\(id): kiff \(String(describing: c["kiff"]))")

            let canned = CannedTransport(status.map { [($0, $0 < 300 ? "{}" : #"{"error":"no"}"#)] } ?? [])
            let transport: Transport = offline ? Offline() : canned
            let account = AccountClient(transport: transport, session: session, language: "en", sign: nil)
            var asked = false, registeredAgain = false

            let outcome = await SignOutFlow.run(
                anyway: given["anyway"] as? Bool ?? false,
                takeBack: { alerts == "not_taken_back" ? "tafs cloud is down" : nil },
                endAtKIFF: { asked = true; try await account.signOut() },
                registerAgain: { if alerts != "none" { registeredAgain = true } },
                why: { "\($0)" })

            let signedOut = expected["signed_out"] as? Bool ?? false
            try expect((outcome == .signedOut) == signedOut, "\(id): signed out \(signedOut), got \(outcome)")
            try expect(asked == (expected["kiff_asked"] as? Bool ?? false), "\(id): KIFF asked \(asked)")
            if status != nil {
                try expect(canned.sent.map { "\($0.method) \($0.path)" } == ["POST /v1/auth/device/logout"], "\(id): the one sign-out call")
            }
            if expected["says_why"] as? Bool == true {
                guard case .stays(let why) = outcome, !why.isEmpty else { throw Failure(description: "\(id): says why it's still signed in") }
            }
            if let asks = expected["asks"] as? [String] {
                try expect(asks == ["try_again", "sign_out_anyway"], "\(id): asks \(asks)")
                guard case .asks = outcome else { throw Failure(description: "\(id): asks Try again or Sign out anyway") }
            }
            try expect(registeredAgain == (expected["alerts_registered_again"] as? Bool ?? false), "\(id): alerts registered again \(registeredAgain)")
        }
    }),
    Test("Clear the sample leaves it at once, asking no one, though the sample's own answers refuse every write", awaiting: { @MainActor in
        // The sample's answer to the sign-out, as a signed-in Mac in it would get it.
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        let (status, body) = Sample.answer(method: "POST", path: "/v1/auth/device/logout", words: words, now: Date())
        try expectEqual(status, 403)
        let account = AccountClient(transport: CannedTransport([(status, String(decoding: body, as: UTF8.self))]), session: session, language: "en", sign: nil)
        var asked = false, tookBack = false
        let outcome = await SignOutFlow.run(anyway: false, inSample: true,
                                            takeBack: { tookBack = true; return nil },
                                            endAtKIFF: { asked = true; try await account.signOut() },
                                            registerAgain: {}, why: { "\($0)" })
        try expectEqual(outcome, .signedOut)
        try expect(!asked && !tookBack, "nothing is asked of KIFF or tafs cloud in the sample")
        // Out of the sample, that same answer keeps the Mac signed in.
        let refused = await SignOutFlow.run(anyway: false, takeBack: { nil },
                                            endAtKIFF: { try await account.signOut() }, registerAgain: {}, why: { "\($0)" })
        guard case .stays = refused else { throw Failure(description: "a 403 out of the sample keeps the session") }
    }),
    Test("the sign-out screen goes through the shared flow: the session is forgotten only when KIFF ended it") {
        let text = try String(contentsOf: URL(fileURLWithPath: "Sources/App/shell/SignedInView.swift"), encoding: .utf8)
        try expect(text.contains("SignOutFlow.run("), "SignedInView signs out through SignOutFlow")
        try expect(text.contains("inSample: inSample,"), "the sample is left without asking KIFF")
        try expect(!text.contains("try? await account.signOut()"), "no sign-out whose answer is dropped")
    },
]
