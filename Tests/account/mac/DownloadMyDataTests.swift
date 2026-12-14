import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "acme-1", subject: "u1", deviceID: "dev_1")
private let ready = #"{"status":"ready","at":"2026-12-08T17:00:00Z","size":12400000,"url":"https://exports.example/z.zip"}"#

@MainActor
private func make(_ answers: [(Int, String)], proofs: ((Bool) async -> (mine: String, account: String?)?)? = nil) -> (DataExportModel, CannedTransport, URL) {
    let transport = CannedTransport(answers)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("data-export-\(UUID().uuidString)", isDirectory: true)
    let model = DataExportModel(cloud: CloudClient(transport: transport, session: session), proofs: proofs ?? { _ in ("M", nil) }, folder: folder)
    return (model, transport, folder)
}

/// A zip in a temporary file, as `URLSession.download` leaves one, with the status given.
private func downloaded(_ status: Int, _ link: URL) throws -> (URL, URLResponse) {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID().uuidString)")
    try Data("PK zip".utf8).write(to: temp)
    return (temp, HTTPURLResponse(url: link, statusCode: status, httpVersion: nil, headerFields: nil)!)
}

private func unwrapped<T>(_ value: T?) throws -> T {
    guard let value else { throw KIFFError.unreadable }
    return value
}

private var words: Words { Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"]) }

let accountDownloadMyDataTests: [Test] = [
    Test("off at tafs cloud (404), the row isn't offered and Export my chats stays; on, it is", awaiting: { @MainActor in
        let (off, _, _) = make([(404, #"{"error":"data_export_off"}"#)])
        await off.load()
        try expectEqual(off.on, false)
        try expectEqual(off.state, nil)
        let (on, _, _) = make([(200, #"{"status":"none"}"#)])
        await on.load()
        try expectEqual(on.on, true)
        try expectEqual(on.state?.status, DataExport.Status.none)
        // A failed read keeps what was shown.
        let (kept, _, _) = make([(200, #"{"status":"preparing"}"#), (503, "")])
        await kept.load()
        await kept.load()
        try expectEqual(kept.state?.status, .preparing)
    }),
    Test("the click sends planque's proofs, the account's only for whom KIFF lets export the account", awaiting: { @MainActor in
        var asked: [Bool] = []
        let (model, transport, _) = make([(200, #"{"status":"preparing"}"#), (200, #"{"status":"preparing"}"#)], proofs: { account in
            asked.append(account)
            return ("M", account ? "A" : nil)
        })
        await model.start(words: words)
        model.exportsAccount = { true }
        await model.start(words: words)
        try expectEqual(asked, [false, true])
        try expectEqual(model.state?.status, .preparing)
        let bodies = transport.sent.map { (try? JSONSerialization.jsonObject(with: $0.body)) as? [String: Any] }
        try expectEqual(bodies[0]?["planque_signatures"] as? [String: String], ["mine": "M"])
        try expectEqual(bodies[1]?["planque_signatures"] as? [String: String], ["mine": "M", "account": "A"])
    }),
    Test("an admin's click signs KIFF's whole-account export with this Mac's device key; a member, view-only or keyless one doesn't", awaiting: { @MainActor in
        let key = SoftwareKey(key: .init())
        let sign: (HTTPRequest) throws -> String = { request in
            try Signing.header(key: key, tenant: "acme-1", method: request.method, path: request.path, body: request.body)
        }
        let preparing = (200, #"{"status":"preparing"}"#)
        let (model, transport, _) = make([preparing, preparing, preparing, preparing])
        model.exportsAccount = { true }
        model.viewOnly = { false }
        model.signRequest = sign
        await model.start(words: words)
        let body = { (i: Int) in (try? JSONSerialization.jsonObject(with: transport.sent[i].body)) as? [String: Any] }
        let header = try unwrapped(body(0)?["kiff_signature"] as? String)
        let parts = header.split(separator: ",", maxSplits: 1).map(String.init)
        try expect(parts.count == 2 && parts[0].hasPrefix("t=") && parts[1].hasPrefix("v1="), header)
        let message = KIFFMessage.request(tenant: "acme-1", method: "GET", path: "/v1/me/export", bodyHash: Signing.sha256Hex(Data()),
                                          signedAt: String(parts[0].dropFirst(2)))
        try expect(Signing.verifies(String(parts[1].dropFirst(3)), over: message, publicKeyDER: key.publicKeyDER),
                   "the device key over exactly GET /v1/me/export, empty body")
        // A member, a view-only session, a Mac with no device key: none, and no key in the body at all.
        model.exportsAccount = { false }
        await model.start(words: words)
        model.exportsAccount = { true }
        model.viewOnly = { true }
        await model.start(words: words)
        model.viewOnly = { false }
        model.signRequest = nil
        await model.start(words: words)
        for i in 1...3 { try expect(body(i)?.keys.contains("kiff_signature") == false, "click \(i): no kiff_signature") }
        try expect(!transport.sent.contains { $0.path.hasPrefix("/v1/me/export") }, "this Mac never calls KIFF's export")
        // The signed-in window gives the model KIFF's read of who may, and the session's own signer.
        let view = try String(contentsOfFile: "Sources/App/shell/SignedInView.swift", encoding: .utf8)
        try expect(view.contains("dataExport.viewOnly = { [accountModel] in accountModel.me?.viewOnly ?? true }"), "view-only from KIFF's read")
        try expect(view.contains("dataExport.signRequest = account.sign"), "the session's device-key signer")
    }),
    Test("signed out elsewhere while it's preparing: the refused read says so under the row and the reads stop, as the iPhone's; a read that only failed keeps reading", awaiting: { @MainActor in
        let (model, transport, _) = make([(200, #"{"status":"preparing"}"#), (503, ""), (401, #"{"error":"KIFF did not accept this sign-in"}"#),
                                          (200, #"{"status":"preparing"}"#)])
        model.pollEvery = 1_000_000
        await model.load()
        // Bounded: a follow that didn't stop would read on, so it's cancelled after 5 s and fails here.
        let follow = Task { @MainActor in await model.follow(words: words) }
        let bound = Task { try? await Task.sleep(nanoseconds: 5_000_000_000); follow.cancel() }
        await follow.value
        bound.cancel()
        try expectEqual(model.why, "You're signed out. Sign in again.")
        try expectEqual(model.state?.status, .preparing)
        try expect(transport.sent.count == 3, "the 503 kept reading, the 401 stopped it: \(transport.sent.count) reads")
    }),

    Test("Save whose read at the click fails fetches no earlier link: a refusal says signed out, no answer says on our side, offline says offline", awaiting: { @MainActor in
        let (model, _, folder) = make([(200, ready), (401, #"{"error":"KIFF did not accept this sign-in"}"#), (503, "")])
        var asked: [URL] = []
        model.download = { url in asked.append(url); return try downloaded(200, url) }
        await model.load()
        try expectEqual(model.state?.url?.absoluteString, "https://exports.example/z.zip")
        let place = folder.appendingPathComponent("z.zip")
        let refusedSaved = await model.fetch(to: place, words: words)
        try expect(!refusedSaved, "refused at the click")
        try expectEqual(model.why, "You're signed out. Sign in again.")
        let failedSaved = await model.fetch(to: place, words: words)
        try expect(!failedSaved, "no answer at the click")
        try expectEqual(model.why, words("error.ours"))
        try expect(asked.isEmpty, "the earlier read's link is never fetched")
        try expectEqual(words.line(DataExport.tapFailedKey(URLError(.notConnectedToInternet))), words.line("error.offline"))
    }),

    Test("a good read after a refused one clears only the refusal's line", awaiting: { @MainActor in
        let (model, _, _) = make([(200, #"{"status":"preparing"}"#), (403, #"{"error":"no"}"#), (200, #"{"status":"preparing"}"#),
                                  (200, #"{"status":"preparing"}"#), (200, #"{"status":"ready","at":"2026-12-08T17:00:00Z","size":2,"url":"https://exports.example/z.zip"}"#)])
        model.pollEvery = 1_000_000
        await model.load()
        await model.follow(words: words)
        try expect(model.why != nil, "the 403 says why and stops")
        await model.follow(words: words)
        try expect(model.why == nil, "the next good read clears it")
    }),

    Test("a refused start says tafs cloud's words, else the row's own", awaiting: { @MainActor in
        let (model, _, _) = make([(429, #"{"error":"busy","words":"One download at a time."}"#), (500, ""),
                                  (401, #"{"error":"KIFF did not accept this sign-in"}"#)])
        await model.start(words: words)
        try expectEqual(model.why, "One download at a time.")
        await model.start(words: words)
        try expectEqual(model.why, "Your data couldn't be prepared.")
        // An expired session, with no words of tafs cloud's: signed out, never tafs cloud's English reason.
        await model.start(words: words)
        try expectEqual(model.why, "You're signed out. Sign in again.")
        try expectEqual(model.starting, false)
    }),
    Test("a start with no connection says it didn't reach the server; a timeout reads the state again: preparing shows, else offline", awaiting: { @MainActor in
        let (model, transport, _) = make([(URLError.notConnectedToInternet.rawValue, "")])
        await model.start(words: words)
        try expectEqual(model.why, "It didn't reach the server. Try again once you're online.")
        try expect(transport.sent.count == 1, "no connection: nothing read again")
        // A timeout that reached tafs cloud: the state read again is preparing, and nothing is said.
        transport.answers = [(URLError.timedOut.rawValue, ""), (200, #"{"status":"preparing","at":"2026-12-08T17:00:00Z"}"#)]
        await model.start(words: words)
        try expect(model.why == nil, "preparing: nothing said")
        try expectEqual(model.state?.status, .preparing)
        // A connection lost midway that never started it: the state read again isn't preparing, so it says offline.
        let (other, again, _) = make([(URLError.networkConnectionLost.rawValue, ""), (200, #"{"status":"none"}"#)])
        await other.start(words: words)
        try expectEqual(other.why, "It didn't reach the server. Try again once you're online.")
        try expect(again.sent.count == 2, "the start, then the state")
    }),
    Test("Save reads a fresh link, then puts the zip where the person picked, with nothing left in a temporary file", awaiting: { @MainActor in
        let (model, transport, folder) = make([(200, ready)])
        var fetched: [URL] = []
        var temps: [URL] = []
        model.download = { link in fetched.append(link); let got = try downloaded(200, link); temps.append(got.0); return got }
        let place = folder.appendingPathComponent("picked/tafs-data.zip")
        let saved = await model.fetch(to: place, words: words)
        try expectEqual(saved, true)
        try expectEqual(transport.sent.map(\.method), ["GET"])
        try expectEqual(fetched, [URL(string: "https://exports.example/z.zip")!])
        try expectEqual(try Data(contentsOf: place), Data("PK zip".utf8))
        try expectEqual(temps.map { FileManager.default.fileExists(atPath: $0.path) }, [false])
        try expect(model.why == nil, "preparing: nothing said")
        try? FileManager.default.removeItem(at: folder)
    }),
    Test("a download that isn't the zip (not 200), or no link, keeps nothing and says why: it stopped, never 'couldn't be prepared'", awaiting: { @MainActor in
        let (model, _, folder) = make([(200, ready), (200, #"{"status":"ready"}"#)])
        var temps: [URL] = []
        model.download = { link in let got = try downloaded(302, link); temps.append(got.0); return got }
        let place = folder.appendingPathComponent("tafs-data.zip")
        let got1 = await model.fetch(to: place, words: words)
        try expectEqual(got1, false)
        try expectEqual(FileManager.default.fileExists(atPath: place.path), false)
        try expectEqual(temps.map { FileManager.default.fileExists(atPath: $0.path) }, [false])
        try expectEqual(model.why, "Your data didn't download. Check your connection and try again.")
        // Ready with no link reads failed: no download is tried.
        let got2 = await model.fetch(to: place, words: words)
        try expectEqual(got2, false)
        try expectEqual(temps.count, 1)
        try? FileManager.default.removeItem(at: folder)
    }),
    Test("Share puts the zip, named for the day, in the session's folder and opens the share menu for it", awaiting: { @MainActor in
        let (model, _, folder) = make([(200, ready)])
        model.download = { try downloaded(200, $0) }
        await model.share(words: words)
        let name = DataExport.fileName("2026-12-08T17:00:00Z")
        try expectEqual(model.sharing, [folder.appendingPathComponent(name)])
        try expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path), "the zip waits for the menu")
        // The session ends: the zip goes, and nothing shows for the next person.
        model.end()
        try expectEqual(FileManager.default.fileExists(atPath: folder.path), false)
        try expectEqual(model.sharing, nil)
        try expectEqual(model.on, false)
    }),
    Test("a session that ended while the zip came keeps nothing and starts nothing", awaiting: { @MainActor in
        let (model, transport, folder) = make([(200, ready), (200, #"{"status":"preparing"}"#)])
        model.download = { link in
            await MainActor.run { model.end() }
            return try downloaded(200, link)
        }
        let place = folder.appendingPathComponent("tafs-data.zip")
        let got3 = await model.fetch(to: place, words: words)
        try expectEqual(got3, false)
        try expectEqual(FileManager.default.fileExists(atPath: place.path), false)
        try expect(model.why == nil, "preparing: nothing said")
        // Ended: the click starts nothing, and no read goes out.
        await model.start(words: words)
        await model.load()
        try expectEqual(transport.sent.count, 1)
        try expectEqual(model.state, nil)
    }),
    Test("the size reads as the system writes a file's, and is empty when tafs cloud didn't say") {
        try expectEqual(DownloadMyDataRow.size(nil), "")
        try expect(!DownloadMyDataRow.size(12_400_000).isEmpty, "a size")
    },
    Test("a download with no connection says it stopped; one that's no longer kept says so, and nothing is downloaded", awaiting: { @MainActor in
        let (model, _, folder) = make([(200, ready), (200, #"{"status":"none"}"#)])
        model.download = { _ in throw URLError(.notConnectedToInternet) }
        let place = folder.appendingPathComponent("tafs-data.zip")
        let stopped = await model.fetch(to: place, words: words)
        try expectEqual(stopped, false)
        try expectEqual(model.why, "Your data didn't download. Check your connection and try again.")
        // Gone at the click (24 hours passed): no longer kept, and no download tried.
        var tried = false
        model.download = { link in tried = true; return try downloaded(200, link) }
        let gone = await model.fetch(to: place, words: words)
        try expectEqual(gone, false)
        try expectEqual(model.why, "This download is no longer kept. Start a new one from Download my data.")
        try expectEqual(tried, false)
        try? FileManager.default.removeItem(at: folder)
    }),
    Test("a place that can't be written: the zip isn't left in its temporary file, and the row says why", awaiting: { @MainActor in
        let (model, _, folder) = make([(200, ready)])
        var temps: [URL] = []
        model.download = { link in let got = try downloaded(200, link); temps.append(got.0); return got }
        // A plain file where the folder should be: making the folder throws, before the zip is moved.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let blocked = folder.appendingPathComponent("not-a-folder")
        try Data("x".utf8).write(to: blocked)
        let saved = await model.fetch(to: blocked.appendingPathComponent("z.zip"), words: words)
        try expectEqual(saved, false)
        try expectEqual(temps.count, 1)
        try expect(!FileManager.default.fileExists(atPath: temps[0].path), "the temporary zip is deleted")
        try expectEqual(model.why, "Your data wasn't saved: this Mac couldn't save the file. Free up some space or choose another place, then try again.")
        try? FileManager.default.removeItem(at: folder)
    }),
    Test("the zip's session follows no redirect: its delegate is NoRedirects, and NoRedirects answers none") {
        try expect(DataExportModel.session.delegate is NoRedirects, "the session's delegate")
        let from = URL(string: "https://exports.example/z.zip")!
        let response = HTTPURLResponse(url: from, statusCode: 302, httpVersion: nil, headerFields: ["Location": "https://elsewhere.example/z.zip"])!
        var answered: URLRequest?? = .none
        let task = URLSession(configuration: .ephemeral).dataTask(with: from)
        NoRedirects().urlSession(DataExportModel.session, task: task, willPerformHTTPRedirection: response,
                                 newRequest: URLRequest(url: URL(string: "https://elsewhere.example/z.zip")!)) { answered = .some($0) }
        task.cancel()
        try expect(answered != nil, "the delegate answered")
        try expectEqual(answered!, nil)
    },
]
