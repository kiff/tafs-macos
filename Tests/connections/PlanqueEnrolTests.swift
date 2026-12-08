import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t_01", subject: "u1", deviceID: "dev_9")
private let deviceKey = Data([1, 2, 3])
private let route = "/v1/accounts/t_01/enrolment"
private let minted = #"{"id":"key_c","plaintext":"kiff_live_connector","roles":["connector"]}"#

/// A transport planque never answers: not reached.
private struct Unreached: Transport {
    struct Down: Error {}
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) { throw Down() }
}

/// planque and KIFF as stubs, each with its answers; what the device key signed is kept.
private final class Stubs {
    let planque: PlanqueClient
    let planqueSent: CannedTransport
    let kiff: CannedTransport
    let account: AccountClient
    var signed: [String] = []
    /// The account check, as the iPad's `gen != accountGeneration`: true once the session ended.
    var ended = false

    init(planque answers: [(Int, String)], kiff: [(Int, String)] = [], transport: Transport? = nil, endOnMint: Bool = false) {
        planqueSent = CannedTransport(answers)
        self.kiff = CannedTransport(kiff)
        let kiffSide: Transport = endOnMint ? EndOnMint(self.kiff) : self.kiff
        account = AccountClient(transport: kiffSide, session: session, sign: { _ in "t=x,v1=SIG" })
        planque = PlanqueClient(baseURL: "https://planque.test/")
        planque.tenant = "t_01"
        planque.deviceID = "dev_9"
        planque.transport = transport ?? planqueSent
        planque.bodyHash = { "hash(\(String(decoding: $0, as: UTF8.self)))" }
        planque.signer = { [unowned self] message in signed.append(message); return "SIG" }
        (kiffSide as? EndOnMint)?.onMint = { [unowned self] in ended = true }
    }

    func enrol() async -> PlanqueEnrolment.Stop? {
        await PlanqueEnrolment.enrol(planque: planque, account: account, deviceKey: deviceKey, ended: { [unowned self] in ended })
    }

    /// The connector keys handed to planque, one per enrolment sent: nil asks only.
    var keysHanded: [String?] {
        planqueSent.sent.map { (try? JSONSerialization.jsonObject(with: $0.body) as? [String: String])?["connector_key"] }
    }

    var mints: Int { kiff.sent.filter { $0.path == "/v1/keys" }.count }
}

/// KIFF, after whose mint the session ends: as a sign-out at that moment.
private final class EndOnMint: Transport, @unchecked Sendable {
    let inner: CannedTransport
    var onMint: () -> Void = {}
    init(_ inner: CannedTransport) { self.inner = inner }
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        let answer = try await inner.send(request)
        if request.path == "/v1/keys" { onMint() }
        return answer
    }
}

/// planque, which answers its first request and then throws the system's cancellation.
private final class CancelledAfterFirst: Transport, @unchecked Sendable {
    let inner: CannedTransport
    init(_ inner: CannedTransport) { self.inner = inner }
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        let answer = try await inner.send(request)
        if inner.sent.count > 1 { throw URLError(.cancelled) }
        return answer
    }
}

let planqueEnrolTests: [Test] = [
    Test("a kept enrolment mints no connector key: asked once with no key, signed with this device's id, as the iPad's", awaiting: {
        let stubs = Stubs(planque: [(200, #"{"tenant":"t_01","device":"ab12","kept":true}"#)], kiff: [(201, minted)])
        let stop = await stubs.enrol()
        try expectEqual(stop, nil)
        try expectEqual(stubs.mints, 0)
        try expectEqual(stubs.keysHanded, [nil])
        let sent = stubs.planqueSent.sent[0]
        try expectEqual(sent.method + " " + sent.path, "POST " + route)
        try expectEqual(String(decoding: sent.body, as: UTF8.self), #"{"device_key":"AQID"}"#)
        // planque's message for exactly the body sent: the base without its slash, the tenant, the
        // method, the path as sent, the body's hash and the time.
        guard let header = sent.headers["Planque-Device-Signature"], let at = header.split(separator: ",").first?.dropFirst(2) else {
            throw Failure(description: "unsigned")
        }
        try expectEqual(header, "t=\(at),v1=SIG,d=dev_9")
        try expectEqual(stubs.signed, [PlanqueClient.message(base: "https://planque.test/", tenant: "t_01", method: "POST", uri: route,
                                                             bodyHash: #"hash({"device_key":"AQID"})"#, signedAt: String(at))])
    }),
    Test("with no standing key (409 needs_key), one key is minted with a signed setup call and handed over", awaiting: {
        let stubs = Stubs(planque: [(409, #"{"error":"no connector key stands for this account","code":"needs_key"}"#),
                                    (201, #"{"tenant":"t_01","device":"ab12"}"#)], kiff: [(201, minted)])
        let stop = await stubs.enrol()
        try expectEqual(stop, nil)
        try expectEqual(stubs.mints, 1)
        try expectEqual(stubs.keysHanded, [nil, "kiff_live_connector"])
        let mint = stubs.kiff.sent[0]
        try expectEqual(mint.method + " " + mint.path, "POST /v1/keys")
        try expectEqual(String(decoding: mint.body, as: UTF8.self), #"{"label":"planque","roles":["connector"]}"#)
        try expectEqual(mint.headers["KIFF-Device-Signature"], "t=x,v1=SIG")
        // Both enrolments are signed.
        try expectEqual(stubs.signed.count, 2)
    }),
    Test("an enrolment answered 2xx without kept mints nothing, and says it isn't set up (Windows #63, Android)", awaiting: {
        let stubs = Stubs(planque: [(201, #"{"tenant":"t_01","device":"ab12"}"#), (201, #"{"tenant":"t_01","device":"ab12"}"#)],
                          kiff: [(201, minted)])
        let stop = await stubs.enrol()
        try expectEqual(stop, .notSetUp(why: .unreadable))
        try expectEqual(stubs.mints, 0)
        try expectEqual(stubs.keysHanded, [nil])
    }),
    Test("a key once minted is handed to planque even when the session ends right after the mint, then it ends", awaiting: {
        let stubs = Stubs(planque: [(409, #"{"error":"needs a key","code":"needs_key"}"#), (201, #"{"tenant":"t_01","device":"ab12","kept":true}"#)],
                          kiff: [(201, minted)], endOnMint: true)
        let stop = await stubs.enrol()
        try expectEqual(stubs.mints, 1)
        try expectEqual(stubs.keysHanded, [nil, "kiff_live_connector"])
        try expectEqual(stop, .ended)
    }),
    Test("planque not reached, a 400, a 5xx, a replayed signature or a changed enrolment mints nothing, and says why, never another device", awaiting: {
        let failures: [(String, (Int, String)?)] = [
            ("not reached", nil),
            ("400", (400, #"{"error":"bad request"}"#)),
            ("503", (503, #"{"error":"unavailable"}"#)),
            ("replayed", (409, #"{"error":"this signature was already used","code":"signature_replayed"}"#)),
            ("changed", (409, #"{"error":"the enrolment changed","code":"enrolment_changed","words":"Another device set this up just now."}"#)),
        ]
        for (name, answer) in failures {
            let stubs = answer.map { Stubs(planque: [$0], kiff: [(201, minted)]) } ?? Stubs(planque: [], kiff: [(201, minted)], transport: Unreached())
            let stop = await stubs.enrol()
            try expectEqual(stubs.mints, 0)
            guard case .notSetUp = stop else { throw Failure(description: "\(name): \(String(describing: stop))") }
        }
        let changed = await Stubs(planque: [(409, #"{"code":"enrolment_changed","words":"Another device set this up just now."}"#)]).enrol()
        try expectEqual(changed, .notSetUp(why: .planque(status: 409, words: "Another device set this up just now.")))
    }),
    Test("planque's 403 window_required (no approval window, which this Mac can't open) mints nothing and says to do it from the phone; any other 403 is planque's own", awaiting: {
        let stubs = Stubs(planque: [(403, #"{"error":"this needs the phone's approval key, or its device key inside an open approval window","code":"window_required"}"#)], kiff: [(201, minted)])
        let stop = await stubs.enrol()
        try expectEqual(stubs.mints, 0)
        try expectEqual(stop, .notSetUp(why: .fromPhone))
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(PlanqueEnrolment.Why.fromPhone.words(words), words("error.computer_do_on_phone"))
        try expect(words("error.computer_do_on_phone") != "error.computer_do_on_phone", "the sentence is in the shared words")
        try expect(PlanqueClient.refused(status: 403, code: "window_required", error: nil, words: nil) == .windowRequired, "403 window_required")
        try expect(PlanqueClient.refused(status: 403, code: "halted", error: "e", words: "w") == .server(status: 403, message: "e", words: "w"), "another 403 is planque's")
        try expect(PlanqueClient.refused(status: 409, code: "window_required", error: nil, words: nil) == .server(status: 409, message: "", words: nil), "only a 403")
    }),
    Test("an older planque's code-less 409 is another device's enrolment, first or second, and mints nothing the first time", awaiting: {
        let first = Stubs(planque: [(409, #"{"error":"another phone is enrolled"}"#)], kiff: [(201, minted)])
        let got1 = await first.enrol()
        try expectEqual(got1, .otherDevice)
        try expectEqual(first.mints, 0)
        let second = Stubs(planque: [(409, #"{"code":"needs_key"}"#), (409, #"{"error":"another phone is enrolled"}"#)], kiff: [(201, minted)])
        let got2 = await second.enrol()
        try expectEqual(got2, .otherDevice)
        // A coded 409 on the second says why.
        let coded = Stubs(planque: [(409, #"{"code":"needs_key"}"#), (409, #"{"code":"signature_replayed"}"#)], kiff: [(201, minted)])
        let got3 = await coded.enrol()
        try expectEqual(got3, .notSetUp(why: .planque(status: 409, words: nil)))
    }),
    Test("KIFF's 403 on the mint is admin only; another refusal says KIFF's plain line, and nothing is handed over", awaiting: {
        let admin = Stubs(planque: [(409, #"{"code":"needs_key"}"#)], kiff: [(403, #"{"error":"forbidden"}"#)])
        let got4 = await admin.enrol()
        try expectEqual(got4, .adminOnly)
        try expectEqual(admin.keysHanded, [nil])
        let down = Stubs(planque: [(409, #"{"code":"needs_key"}"#)], kiff: [(503, "")])
        let got5 = await down.enrol()
        try expectEqual(got5, .notSetUp(why: .kiff(status: 503)))
        let keyless = Stubs(planque: [(409, #"{"code":"needs_key"}"#)])
        let noKey = AccountClient(transport: keyless.kiff, session: session)
        let got6 = await PlanqueEnrolment.enrol(planque: keyless.planque, account: noKey, deviceKey: deviceKey, ended: { false })
        try expectEqual(got6, .notSetUp(why: .notSigning))
        try expectEqual(keyless.kiff.sent.count, 0)
    }),
    Test("no device id, or no signer, sends nothing to planque", awaiting: {
        let stubs = Stubs(planque: [(200, "{}")])
        stubs.planque.deviceID = nil
        let got7 = await stubs.enrol()
        try expectEqual(got7, .notSetUp(why: .noDevice))
        let unsigned = Stubs(planque: [(200, "{}")])
        unsigned.planque.signer = nil
        let got8 = await unsigned.enrol()
        try expectEqual(got8, .notSetUp(why: .notSigning))
        try expectEqual(stubs.planqueSent.sent.count + unsigned.planqueSent.sent.count, 0)
    }),
    Test("a session that ends during the first enrolment mints nothing and says nothing, as the iPad's accountGeneration", awaiting: {
        // Ended while planque answered needs_key: the iPad's check at :6290.
        let stubs = Stubs(planque: [(409, #"{"code":"needs_key"}"#), (201, "{}")], kiff: [(201, minted)])
        stubs.planque.signer = { [unowned stubs] _ in stubs.ended = true; return "SIG" }
        let got9 = await stubs.enrol()
        try expectEqual(got9, .ended)
        try expectEqual(stubs.mints, 0)
        // Ended while a kept enrolment answered (:6275), and on a refusal: first in the catch.
        let kept = Stubs(planque: [(200, #"{"tenant":"t_01","device":"ab12","kept":true}"#)])
        kept.planque.signer = { [unowned kept] _ in kept.ended = true; return "SIG" }
        let gotKept = await kept.enrol()
        try expectEqual(gotKept, .ended)
        let refused = Stubs(planque: [(503, #"{"error":"unavailable"}"#)])
        refused.planque.signer = { [unowned refused] _ in refused.ended = true; return "SIG" }
        let gotRefused = await refused.enrol()
        try expectEqual(gotRefused, .ended)
    }),
    Test("the system's cancellation of the hand-over is an ended session, never 'not set up'", awaiting: {
        let planqueSide = CannedTransport([(409, #"{"code":"needs_key"}"#), (201, "{}")])
        let stubs = Stubs(planque: [], kiff: [(201, minted)], transport: CancelledAfterFirst(planqueSide))
        let got = await stubs.enrol()
        try expectEqual(got, .ended)
        try expectEqual(stubs.mints, 1)
        try expectEqual(planqueSide.sent.count, 2)
    }),
    Test("each stop says the shared words, the why as the iPad's localizedDescription, never a code") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(PlanqueEnrolment.Stop.otherDevice.words(words), "Another device connects this account's apps for now. Connect them from that one.")
        try expectEqual(PlanqueEnrolment.Stop.adminOnly.words(words), "Only an admin of this KIFF account can connect apps.")
        try expectEqual(PlanqueEnrolment.Stop.notSetUp(why: .planque(status: 409, words: "Another device set this up just now.")).words(words),
                        "Connecting apps isn't set up. Another device set this up just now.")
        try expectEqual(PlanqueEnrolment.Stop.notSetUp(why: .planque(status: 503, words: nil)).words(words),
                        "Connecting apps isn't set up. " + words("error.down"))
        try expectEqual(PlanqueEnrolment.Stop.notSetUp(why: .kiff(status: 401)).words(words), "Connecting apps isn't set up. " + words("error.signed_out"))
        try expectEqual(PlanqueEnrolment.Stop.ended.words(words), nil)
    },
]
