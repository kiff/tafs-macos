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
        let cases = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["cases"] as? [[String: Any]] ?? []
        try expect(cases.count >= 9, "the flow's cases")
        for c in cases {
            let id = c["id"] as? String ?? "?"
            let given = c["given"] as? [String: Any] ?? [:]
            let expected = c["expect"] as? [String: Any] ?? [:]
            let alerts = given["alerts"] as? String ?? "none"

            let canned = CannedTransport(((c["kiff"] as? Int).map { [($0, $0 < 300 ? "{}" : #"{"error":"no"}"#)] }) ?? [])
            let transport: Transport = (c["kiff"] as? String) == "offline" ? Offline() : canned
            let account = AccountClient(transport: transport, session: session, language: "en", sign: nil)
            var asked = false, registeredAgain = false

            let outcome = await SignOutFlow.run(
                anyway: given["anyway"] as? Bool ?? false,
                takeBack: { alerts == "not_taken_back" ? "tafs cloud is down" : nil },
                endAtKIFF: { asked = true; try await account.signOut() },
                registerAgain: { if alerts != "none" { registeredAgain = true } },
                why: { "\($0)" })

            let signedOut = expected["signed_out"] as? Bool ?? false
            try expectEqual(outcome == .signedOut, signedOut)
            try expectEqual(asked, expected["kiff_asked"] as? Bool ?? false)
            if (c["kiff"] as? Int) != nil { try expectEqual(canned.sent.map { "\($0.method) \($0.path)" }, ["POST /v1/auth/device/logout"]) }
            if expected["says_why"] as? Bool == true {
                guard case .stays(let why) = outcome, !why.isEmpty else { throw Failure(description: "\(id): says why it's still signed in") }
            }
            if let asks = expected["asks"] as? [String] {
                try expectEqual(asks, ["try_again", "sign_out_anyway"])
                guard case .asks = outcome else { throw Failure(description: "\(id): asks Try again or Sign out anyway") }
            }
            try expectEqual(registeredAgain, expected["alerts_registered_again"] as? Bool ?? false)
            _ = id
        }
    }),
    Test("the sign-out screen goes through the shared flow: the session is forgotten only when KIFF ended it") {
        let text = try String(contentsOf: URL(fileURLWithPath: "Sources/App/shell/SignedInView.swift"), encoding: .utf8)
        try expect(text.contains("SignOutFlow.run("), "SignedInView signs out through SignOutFlow")
        try expect(!text.contains("try? await account.signOut()"), "no sign-out whose answer is dropped")
    },
]
