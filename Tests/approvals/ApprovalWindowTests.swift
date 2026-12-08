import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t_01", subject: "u1", deviceID: "dev_9")
private let credential = Data([9, 9, 9])
private let up: UInt8 = 0x01, uv: UInt8 = 0x04

/// The security key's stand-in: kiff.dev's authenticator data, user present and verified, and what it was asked.
private final class WindowKey: PasskeyAuthenticator {
    var asked: [Data] = []
    func getAssertion(clientDataHash: Data, credentialID: Data, pin: SecurityKeyPIN?) async throws -> PasskeyAssertion {
        asked.append(clientDataHash)
        pin?.release()
        return PasskeyAssertion(authenticatorData: testSHA256(Data("kiff.dev".utf8)) + Data([up | uv, 0, 0, 0, 1]), signatureDER: Data("SIG".utf8))
    }
    func makeCredential(clientDataHash: Data, userID: Data, userName: String, pin: SecurityKeyPIN?) async throws -> PasskeyMade {
        throw PasskeyRefusal.off
    }
}

private func opener(_ transport: CannedTransport, _ key: WindowKey) -> WindowOpener {
    WindowOpener(transport: transport, session: session, approver: PasskeyApprover(authenticator: key, credentialID: credential, sha256: testSHA256))
}

private let opened = #"{"window":{"id":"win_abc","opened":"2026-12-08T22:00:00Z","expires":"2026-12-08T22:05:00Z","cap":"2026-12-08T22:30:00Z","open":true,"key":"device","words":"No prompt for 5 minutes."}}"#

let approvalsWindowTests: [Test] = [
    Test("a window's opening is exactly kiff.window.v1, when it ends (five minutes on) and the nonce: no session, device or taf") {
        let now = Date(timeIntervalSince1970: 1_796_767_200) // 2026-12-08T22:00:00Z
        try expectEqual(WindowOpener.expires(from: now), "2026-12-08T22:05:00Z")
        try expectEqual(String(decoding: WindowOpener.body(expires: "2026-12-08T22:05:00Z", nonce: "0123456789abcdef0123456789abcdef"), as: UTF8.self),
                        #"{"message":"kiff.window.v1","expires":"2026-12-08T22:05:00Z","nonce":"0123456789abcdef0123456789abcdef"}"#)
        let nonce = WindowOpener.nonce()
        try expectEqual(nonce.count, 32)
        try expect(nonce.allSatisfy { "0123456789abcdef".contains($0) }, "hex: \(nonce)")
        try expect(nonce != WindowOpener.nonce(), "fresh each time")
    },
    Test("opening one asks the security key once and POSTs the approved bytes to /v1/me/window with KIFF-Passkey-Assertion", awaiting: {
        let transport = CannedTransport([(201, opened)])
        let key = WindowKey()
        let window = try await opener(transport, key).open(now: Date(timeIntervalSince1970: 1_796_767_200), nonce: "0123456789abcdef0123456789abcdef", pin: nil)
        try expectEqual(window, ApprovalWindow(id: "win_abc", expires: "2026-12-08T22:05:00Z", open: true))
        try expectEqual(key.asked.count, 1)
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/me/window"])
        let sent = transport.sent[0]
        try expectEqual(String(decoding: sent.body, as: UTF8.self),
                        #"{"message":"kiff.window.v1","expires":"2026-12-08T22:05:00Z","nonce":"0123456789abcdef0123456789abcdef"}"#)
        try expect(sent.headers["KIFF-Passkey-Assertion"]?.hasPrefix("t=") == true, "the key's approval goes in its own header")
        try expectEqual(sent.headers["Planque-Device-Signature"], nil)
        try expectEqual(sent.headers["Authorization"], "Bearer tok")
    }),
    Test("KIFF's refusal is its own (a software-key Mac's security_key_each_request), and a window not open is unreadable", awaiting: {
        let refused = CannedTransport([(403, #"{"error":"security_key_each_request","detail":"this computer approves each request with its security key"}"#)])
        do {
            _ = try await opener(refused, WindowKey()).open(pin: nil)
            throw Failure(description: "opened")
        } catch let error as KIFFError {
            try expect(String(describing: error).contains("403") || String(describing: error).contains("security_key"), "\(error)")
        }
        let closed = CannedTransport([(201, #"{"window":{"id":"win_abc","expires":"2026-12-08T22:05:00Z","open":false}}"#)])
        do {
            _ = try await opener(closed, WindowKey()).open(pin: nil)
            throw Failure(description: "a closed window was taken")
        } catch KIFFError.unreadable {}
    }),
    Test("an enrolment runs in a window only with a minute left, by KIFF's expires: 30 s left mints nothing; one that doesn't read counts as none") {
        let now = Date(timeIntervalSince1970: 1_796_767_200) // 2026-12-08T22:00:00Z
        try expect(!ApprovalWindow(id: "win_a", expires: "2026-12-08T22:00:30Z", open: true).hasRoom(now: now), "30 s left")
        try expect(ApprovalWindow(id: "win_a", expires: "2026-12-08T22:01:00Z", open: true).hasRoom(now: now), "exactly a minute")
        try expect(ApprovalWindow(id: "win_a", expires: "2026-12-08T22:04:59.500Z", open: true).hasRoom(now: now), "fractional seconds read")
        try expect(!ApprovalWindow(id: "win_a", expires: "2026-12-08T21:59:00Z", open: true).hasRoom(now: now), "already ended")
        try expect(!ApprovalWindow(id: "win_a", expires: "soon", open: true).hasRoom(now: now), "unreadable")
        try expectEqual(ApprovalWindow.enrolRoom, 60)
    },
    Test("inside a window, planque's message is v2 with the window's id last, and the header names it (planque's MessageWindow, ParseHeader)") {
        try expectEqual(PlanqueClient.message(base: "https://planque.kiff.dev/", tenant: "t_01", method: "POST", uri: "/v1/accounts/t_01/enrolment",
                                              bodyHash: "ab", signedAt: "2026-12-08T22:00:00.000Z", window: "win_abc"),
                        ["planque.request.v2", "https://planque.kiff.dev", "t_01", "POST", "/v1/accounts/t_01/enrolment", "ab",
                         "2026-12-08T22:00:00.000Z", "win_abc"].joined(separator: "\n"))
        try expectEqual(PlanqueClient.message(base: "https://planque.kiff.dev", tenant: "t_01", method: "POST", uri: "/u", bodyHash: "ab", signedAt: "s"),
                        ["planque.request.v1", "https://planque.kiff.dev", "t_01", "POST", "/u", "ab", "s"].joined(separator: "\n"))
        try expectEqual(PlanqueClient.signatureHeader(signedAt: "s", signature: "SIG", device: "dev_9", window: "win_abc"), "t=s,v2=SIG,w=win_abc,d=dev_9")
        try expectEqual(PlanqueClient.signatureHeader(signedAt: "s", signature: "SIG", device: "dev_9"), "t=s,v1=SIG,d=dev_9")
    },
    Test("with a window held, Sign in again (routine) is signed v2 in it; reading the chromes (safe) stays v1", awaiting: {
        let transport = CannedTransport([(200, #"{"view":"https://planque.kiff.dev/v/abc"}"#), (200, #"{"chromes":[]}"#)])
        let planque = PlanqueClient()
        planque.tenant = "t_01"
        planque.deviceID = "dev_9"
        planque.transport = transport
        planque.window = "win_abc"
        var signed: [String] = []
        _ = try await planque.safe(.siteSignIn(grant: "g1"), signedBy: { signed.append($0); return "SIG" })
        _ = try await planque.safe(.chromes, signedBy: { signed.append($0); return "SIG" })
        try expect(signed[0].hasPrefix("planque.request.v2\n") && signed[0].hasSuffix("\nwin_abc"), signed[0])
        try expect(transport.sent[0].headers["Planque-Device-Signature"]?.contains(",v2=SIG,w=win_abc,") == true, "\(transport.sent[0].headers)")
        try expect(signed[1].hasPrefix("planque.request.v1\n"), signed[1])
        try expect(transport.sent[1].headers["Planque-Device-Signature"]?.contains(",v1=SIG,") == true, "\(transport.sent[1].headers)")
    }),
]
