import Foundation

private let sessionAnswer = #"{"access_token":"tok","token_type":"Bearer","expires_in":60,"tenant":"t1","subject":"u1","device_id":"dev_1"}"#
private let pending = (400, #"{"error":"authorization_pending"}"#)

private let terms = (200, #"{"terms_version":"2026-11-20"}"#)

/// KIFF's sign-in sheet, answering with KIFF's redirect and a code for the state it was opened with.
@MainActor
private final class CodeSheet: KIFFSheet {
    func cancel() {}
    func open(_ url: URL, callbackScheme: String) async throws -> URL {
        let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
        return URL(string: "\(callbackScheme):/oauth?code=c_1&state=\(state)")!
    }
}

@MainActor
/// `ticked`: a first sign-in's welcome with its box ticked, the Terms answer first (`pair()` reads them where it claims).
private func model(_ answers: [(Int, String)], store: MemoryStore = MemoryStore(), ticked: Bool = false) throws -> (SignInModel, CannedTransport) {
    let transport = CannedTransport(ticked ? [terms] + answers : answers)
    let key = try DeviceKey.load(from: store, enclave: false)
    let model = SignInModel(client: KIFFClient(transport: transport), key: key, approval: .passkey, sessions: SessionStore(store: store),
                            deviceName: "A Mac", sleep: { _ in }, now: { Date(timeIntervalSince1970: 1_794_679_200) }, sheet: CodeSheet())
    Words.app = (try? Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))) ?? Words.app
    // The phone's half held still: ticking the box would show its code, and claim, by itself.
    model.show(.welcome)
    if ticked { model.tick.toggle() }
    return (model, transport)
}

/// A session the Mac's one way: the Terms read, the box ticked, then Continue (`signInInApp`).
@MainActor
private func continueIn(_ model: SignInModel) async {
    await model.readTerms()
    await model.toggleTick()
    await model.signInInApp(language: "en")
}

let pairingModelTests: [Test] = [
    Test("a new session and a sign-out each leave no exported chats on this Mac", awaiting: { @MainActor in
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("export-signin-\(UUID().uuidString)", isDirectory: true)
        let (model, _) = try model([terms, (200, sessionAnswer)])
        model.exportFolder = folder
        _ = try ChatsExport.write((json: Data("{}".utf8), text: "chats"), in: folder)
        await continueIn(model)
        try expectEqual(model.session?.tenant, "t1")
        try expectEqual(FileManager.default.fileExists(atPath: folder.path), false)
        _ = try ChatsExport.write((json: Data("{}".utf8), text: "chats"), in: folder)
        model.signedOut()
        try expectEqual(FileManager.default.fileExists(atPath: folder.path), false)
    }),
    Test("a new session and a sign-out each take away tafs's alerts, shown and waiting: the last account's never stay", awaiting: { @MainActor in
        final class Count { var removed = 0 }
        let count = Count()
        let (model, _) = try model([terms, (200, sessionAnswer)])
        model.exportFolder = FileManager.default.temporaryDirectory.appendingPathComponent("export-alerts-\(UUID().uuidString)", isDirectory: true)
        model.removeAlerts = { count.removed += 1 }
        await continueIn(model)
        try expectEqual(model.session?.tenant, "t1")
        try expect(count.removed == 1, "a new session shows only its own")
        model.signedOut()
        try expect(count.removed == 2, "and a sign-out leaves none")
    }),
    Test("a read KIFF refuses with 401 forgets the session once, and sign-in opens; a newer session stays", awaiting: { @MainActor in
        let store = MemoryStore()
        let (signIn, _) = try model([terms, (200, sessionAnswer)], store: store)
        await continueIn(signIn)
        guard let session = signIn.session else { throw Failure(description: "no session") }
        let watch = signIn.sessionWatch(session)
        try expect(signIn.sessionWatch(session) === watch, "one watch for the session, however often the window is made")
        // The window's reads, through the watch: KIFF refuses the stored sign-in.
        let reads = WatchedTransport(inner: CannedTransport([(401, #"{"error":"unauthorized"}"#), (401, "{}")]), watch: watch)
        let header = ["Authorization": "Bearer \(session.accessToken)"]
        _ = try await reads.send(HTTPRequest(method: "GET", path: "/v1/me", headers: header))
        _ = try await reads.send(HTTPRequest(method: "GET", path: "/v1/home", headers: header))
        for _ in 0..<50 where signIn.session != nil { await Task.yield() }
        try expect(signIn.session == nil, "signed out")
        try expect(SessionStore(store: store).load() == nil, "and forgotten in the store")
        try expectEqual(signIn.step, .welcome)

        // A refusal for a session this Mac has since replaced changes nothing.
        let (other, _) = try model([terms, (200, sessionAnswer)])
        await continueIn(other)
        other.sessionRefused("an older token")
        try expect(other.session != nil)
    }),
    Test("pairing shows this Mac's keys and check code, and claims with a proof by the device key", awaiting: { @MainActor in
        let store = MemoryStore()
        let key = try DeviceKey.load(from: store, enclave: false)
        let (model, transport) = try model([pending, (200, sessionAnswer)], store: store, ticked: true)
        var shown: SignInModel.Code?
        let watching = model.$step.sink { if case .pairing(let code) = $0 { shown = code } }
        await model.pair()
        watching.cancel()
        guard let shown else { throw Failure(description: "no code was shown") }
        let payload = try JSONDecoder().decode(PairingPayload.self, from: Data(shown.text.utf8))
        try expectEqual(payload.pub, Encoding.base64URL(key.publicKeyDER))
        try expectEqual(payload.approvalPub, nil)
        try expectEqual(payload.kind, .passkey)
        try expectEqual(payload.keyStore, "software")
        try expect(shown.text.contains(#""key_store":"software""#), shown.text)
        try expectEqual(payload.name, "A Mac")
        try expectEqual(payload.exp, "2026-11-14T18:05:00Z")
        try expectEqual(shown.check, Signing.checkCode(deviceKey: key.publicKeyDER, approvalKey: nil))
        let claim = try JSONDecoder().decode([String: String].self, from: transport.sent.filter { $0.path == "/v1/pair/claim" }[1].body)
        try expectEqual(claim["nonce"], payload.nonce)
        try expectEqual(claim["pub"], payload.pub)
        let message = KIFFMessage.pairClaim(nonce: payload.nonce, keyHash: Signing.sha256Hex(key.publicKeyDER))
        try expect(Signing.verifies(claim["proof"] ?? "", over: message, publicKeyDER: key.publicKeyDER), "the proof verifies")
        try expectEqual(model.session?.deviceID, "dev_1")
    }),
    Test("a pairing code that runs out says so, and a refused proof is a failure, with no session either way", awaiting: { @MainActor in
        let (expired, _) = try model([(400, #"{"error":"expired_token"}"#)], ticked: true)
        await expired.pair()
        try expectEqual(expired.step, .codeExpired)
        let (refused, _) = try model([(403, #"{"error":"invalid_proof"}"#)], ticked: true)
        await refused.pair()
        try expectEqual(refused.step, .failed(why: "invalidProof"))
        try expectEqual(expired.session ?? refused.session, nil)
    }),
    Test("each pairing code has a new nonce", awaiting: { @MainActor in
        let (model, transport) = try model([(400, #"{"error":"expired_token"}"#), (400, #"{"error":"expired_token"}"#)], ticked: true)
        await model.pair()
        await model.pair()
        let nonces = try transport.sent.filter { $0.path == "/v1/pair/claim" }.map { try JSONDecoder().decode([String: String].self, from: $0.body)["nonce"] }
        try expectEqual(nonces.count, 2)
        try expect(nonces[0] != nonces[1], "two nonces")
    }),
    Test("a first sign-in claims only with the welcome's ticked version: no tick, no claim", awaiting: { @MainActor in
        let (model, transport) = try model([terms])
        await model.pair()
        try expectEqual(transport.sent.count, 0)
        try expect(model.problem != nil, "the welcome says signing in didn't work")
        try expectEqual(model.session, nil)
    }),
    Test("a first pairing reads the Terms itself when the welcome couldn't, and claims with that version", awaiting: { @MainActor in
        // As with a security key held: the phone's Continue reaches the claim without the welcome's own read.
        let (model, transport) = try model([pending, (200, sessionAnswer)], ticked: true)
        await model.pair()
        try expectEqual(transport.sent.first?.path, "/v1/auth/app/terms")
        guard let claim = transport.sent.last(where: { $0.path == "/v1/pair/claim" }) else { throw Failure(description: "no claim") }
        try expectEqual(try JSONDecoder().decode([String: String].self, from: claim.body)["terms_version"], "2026-11-20")
        try expectEqual(model.session?.deviceID, "dev_1")
    }),
    Test("a box unticked while the Terms are read ends the pairing: no code and no claim", awaiting: { @MainActor in
        let inner = CannedTransport([pending, (200, sessionAnswer)])
        let held = HeldTerms(inner)
        let store = MemoryStore()
        let model = SignInModel(client: KIFFClient(transport: held), key: try DeviceKey.load(from: store, enclave: false), approval: .passkey,
                                sessions: SessionStore(store: store), deviceName: "A Mac", sleep: { _ in },
                                now: { Date(timeIntervalSince1970: 1_794_679_200) }, sheet: CodeSheet())
        model.show(.welcome)
        model.tick.toggle()
        let pairing = Task { await model.pair() }
        for _ in 0..<1000 where !held.asked { await Task.yield() }
        try expect(held.asked, "the Terms were asked for")
        await model.toggleTick()
        held.letGo()
        await pairing.value
        try expectEqual(inner.sent.filter { $0.path == "/v1/pair/claim" }.count, 0)
        if case .pairing = model.step { throw Failure(description: "a code was shown after the box was unticked") }
        try expectEqual(model.session, nil)
    }),
    Test("a session KIFF gives after the box was unticked isn't kept, and is ended at KIFF", awaiting: { @MainActor in
        final class Ended { var tokens: [String] = [] }
        let ended = Ended()
        let inner = CannedTransport([terms])
        let held = HeldTerms(inner, path: "/v1/auth/app/token", answer: sessionAnswer)
        let store = MemoryStore()
        let model = SignInModel(client: KIFFClient(transport: held), key: try DeviceKey.load(from: store, enclave: false), approval: .passkey,
                                sessions: SessionStore(store: store), deviceName: "A Mac", sleep: { _ in },
                                now: { Date(timeIntervalSince1970: 1_794_679_200) }, sheet: CodeSheet(),
                                endSession: { session, _ in ended.tokens.append(session.accessToken) })
        model.show(.welcome)
        await model.readTerms()
        model.tick.toggle()
        let signing = Task { await model.signInInApp(language: "en") }
        for _ in 0..<1000 where !held.asked { await Task.yield() }
        try expect(held.asked, "the code was traded")
        await model.toggleTick()
        held.letGo()
        await signing.value
        try expectEqual(model.session, nil)
        try expectEqual(SessionStore(store: store).load(), nil)
        try expectEqual(ended.tokens, ["tok"])
    }),
    Test("a session kept from the last launch is there at the next, and signing out forgets it", awaiting: { @MainActor in
        let store = MemoryStore()
        let (first, _) = try model([terms, (200, sessionAnswer)], store: store)
        await continueIn(first)
        let (second, _) = try model([], store: store)
        try expectEqual(second.session?.accessToken, "tok")
        second.signedOut()
        try expectEqual(second.session, nil)
        try expectEqual(SessionStore(store: store).load(), nil)
    }),
]

private let viewOnly = Session(accessToken: "old", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_view")

/// A Mac that is already signed in, view-only, with its device key and session kept.
@MainActor
private func signedIn(_ answers: [(Int, String)]) throws -> (SignInModel, CannedTransport, MemoryStore, SigningKey, () -> [(String, Data)]) {
    let store = MemoryStore()
    let oldKey = try DeviceKey.load(from: store, enclave: false)
    try SessionStore(store: store).save(viewOnly)
    let transport = CannedTransport(answers)
    var ended: [(String, Data)] = []
    let model = SignInModel(client: KIFFClient(transport: transport), key: oldKey, approval: .passkey, sessions: SessionStore(store: store),
                            deviceName: "A Mac", sleep: { _ in }, now: { Date(timeIntervalSince1970: 1_794_679_200) },
                            enclave: false, endSession: { session, key in ended.append((session.accessToken, key.publicKeyDER)) })
    return (model, transport, store, oldKey, { ended })
}

let pairingFreshKeyTests: [Test] = [
    Test("a signed-in Mac pairs with a new device key, never the one KIFF already has", awaiting: { @MainActor in
        let (model, transport, store, oldKey, ended) = try signedIn([pending, (200, sessionAnswer)])
        var shown: SignInModel.Code?
        let watching = model.$step.sink { if case .pairing(let code) = $0 { shown = code } }
        await model.pair()
        watching.cancel()
        guard let shown else { throw Failure(description: "no code was shown") }
        let payload = try JSONDecoder().decode(PairingPayload.self, from: Data(shown.text.utf8))
        try expect(payload.pub != Encoding.base64URL(oldKey.publicKeyDER), "the code carries a new key")
        try expectEqual(payload.pub, Encoding.base64URL(model.key.publicKeyDER))
        // The claim's proof is the new key's, and the new key is now the device key kept.
        let claim = try JSONDecoder().decode([String: String].self, from: transport.sent[1].body)
        let message = KIFFMessage.pairClaim(nonce: payload.nonce, keyHash: Signing.sha256Hex(model.key.publicKeyDER))
        try expect(Signing.verifies(claim["proof"] ?? "", over: message, publicKeyDER: model.key.publicKeyDER), "the new key's proof")
        try expectEqual(try DeviceKey.load(from: store, enclave: false).publicKeyDER, model.key.publicKeyDER)
        try expectEqual(store.load(DeviceKey.nextAccount), nil)
        // The new session is kept; the old one is ended with the old key, once, afterwards.
        try expectEqual(model.session?.accessToken, "tok")
        try expectEqual(SessionStore(store: store).load()?.accessToken, "tok")
        try expectEqual(ended().count, 1)
        try expectEqual(ended()[0].0, "old")
        try expectEqual(ended()[0].1, oldKey.publicKeyDER)
    }),
    Test("a session that ends while a signed-in Mac's pairing waits ends that pairing: nothing kept from its claim", awaiting: { @MainActor in
        let store = MemoryStore()
        let oldKey = try DeviceKey.load(from: store, enclave: false)
        try SessionStore(store: store).save(viewOnly)
        let held = HeldTerms(CannedTransport([]), path: "/v1/pair/claim", answer: sessionAnswer)
        var ended: [String] = []
        let model = SignInModel(client: KIFFClient(transport: held), key: oldKey, approval: .passkey, sessions: SessionStore(store: store),
                                deviceName: "A Mac", sleep: { _ in }, now: { Date(timeIntervalSince1970: 1_794_679_200) },
                                enclave: false, endSession: { session, _ in ended.append(session.accessToken) })
        let pairing = Task { await model.pair() }
        for _ in 0..<1000 where !held.asked { await Task.yield() }
        try expect(held.asked, "the claim was sent")
        model.signedOut()
        held.letGo()
        await pairing.value
        try expectEqual(model.session, nil)
        try expectEqual(SessionStore(store: store).load(), nil)
        try expectEqual(ended, ["tok"])
        try expectEqual(store.load(DeviceKey.nextAccount), nil)
    }),
    Test("if the pairing doesn't happen, the old session and its key stay, and nothing is signed out", awaiting: { @MainActor in
        for answer in [(400, #"{"error":"expired_token"}"#), (403, #"{"error":"invalid_proof"}"#), (500, "")] {
            let (model, _, store, oldKey, ended) = try signedIn([answer])
            await model.pair()
            try expectEqual(ended().count, 0)
            try expectEqual(model.session, viewOnly)
            try expectEqual(SessionStore(store: store).load(), viewOnly)
            try expectEqual(model.key.publicKeyDER, oldKey.publicKeyDER)
            try expectEqual(try DeviceKey.load(from: store, enclave: false).publicKeyDER, oldKey.publicKeyDER)
            try expectEqual(store.load(DeviceKey.nextAccount), nil)
        }
    }),
    Test("a cancelled pairing leaves the old session, forgets the new key, and signs nothing out", awaiting: { @MainActor in
        let (model, _, store, oldKey, ended) = try signedIn([pending, (200, sessionAnswer)])
        let watching = model.$step.sink { if case .pairing = $0 { model.cancel() } }
        await model.pair()
        watching.cancel()
        try expectEqual(ended().count, 0)
        try expectEqual(model.session, viewOnly)
        try expectEqual(model.key.publicKeyDER, oldKey.publicKeyDER)
        try expectEqual(store.load(DeviceKey.nextAccount), nil)
    }),
    Test("a Mac with no session still pairs with its own device key", awaiting: { @MainActor in
        let store = MemoryStore()
        let key = try DeviceKey.load(from: store, enclave: false)
        let (model, _) = try model([(200, sessionAnswer)], store: store)
        await model.pair()
        try expectEqual(model.key.publicKeyDER, key.publicKeyDER)
        try expectEqual(store.load(DeviceKey.nextAccount), nil)
    }),
]

/// One request held until the test lets it go, then answered as KIFF does: the Terms read by default. Every other
/// request goes to `inner`.
private final class HeldTerms: Transport, @unchecked Sendable {
    let inner: CannedTransport
    private let path: String
    private let answer: String
    private var waiting: CheckedContinuation<Void, Never>?
    private(set) var asked = false
    init(_ inner: CannedTransport, path: String = "/v1/auth/app/terms", answer: String = #"{"terms_version":"2026-11-20"}"#) {
        self.inner = inner
        self.path = path
        self.answer = answer
    }

    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        if request.path == path {
            await withCheckedContinuation { (go: CheckedContinuation<Void, Never>) in
                waiting = go
                asked = true
            }
            return (200, Data(answer.utf8))
        }
        return try await inner.send(request)
    }

    func letGo() {
        waiting?.resume()
        waiting = nil
    }
}
