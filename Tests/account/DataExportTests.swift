import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "acme-1", subject: "u1", deviceID: "dev_1")

let accountDataExportTests: [Test] = [
    Test("A Download my data tap with no connection says it didn't reach the server, never that the data couldn't be prepared") {
        try expectEqual(DataExport.startFailedKey(URLError(.notConnectedToInternet)), "error.offline")
        try expectEqual(DataExport.startFailedKey(URLError(.cannotConnectToHost)), "error.offline")
        // A timeout or a connection lost midway may have reached tafs cloud: nil, so the state is read again first.
        try expect(DataExport.startFailedKey(URLError(.timedOut)) == nil)
        try expect(DataExport.startFailedKey(URLError(.networkConnectionLost)) == nil)
        try expectEqual(DataExport.startFailedKey(URLError(.badServerResponse)), "export.download_failed")
        try expectEqual(DataExport.startFailedKey(CocoaError(.fileReadUnknown)), "export.download_failed")
        // A refusal with no words of tafs cloud's: an expired session says it's signed out, a right not held says so.
        try expectEqual(DataExport.refusedKey(status: 401), "error.youre_signed_out")
        try expectEqual(DataExport.refusedKey(status: 403), "error.not_allowed")
        try expectEqual(DataExport.refusedKey(status: 410), "export.download_failed")
        try expectEqual(DataExport.refusedKey(status: 500), "export.download_failed")
    },
    Test("contracts/data-export.json: each answer tafs cloud gives reads as its status, a ready one with its size and its link") {
        let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/data-export.json"))
        let answers = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["answer"] as? [String: [String: Any]] ?? [:]
        try expectEqual(Set(answers.keys), ["off", "none", "preparing", "ready", "failed"])
        for (name, answer) in answers where answer["status"] as? Int == 200 {
            let body = try JSONSerialization.data(withJSONObject: answer["body"] ?? [:])
            try expectEqual(DataExport.read(body).status.rawValue, name)
        }
        let ready = DataExport.read(try JSONSerialization.data(withJSONObject: answers["ready"]?["body"] ?? [:]))
        try expectEqual(ready.size, 48_213_504)
        try expectEqual(ready.url, URL(string: "https://s3.example/t_acme/u_ana/exp_1"))
        // Off is a 404 with data_export_off: Download my data isn't shown, and Export my chats stays.
        try expectEqual(answers["off"]?["status"] as? Int, 404)
        try expectEqual((answers["off"]?["body"] as? [String: String])?["error"], "data_export_off")
    },
    Test("Download my data's state is read leniently, as the iPhone's: ready only with an https link, a size only as a whole number") {
        func read(_ json: String) -> DataExport { DataExport.read(Data(json.utf8)) }
        try expectEqual(read(#"{"status":"preparing","at":"2026-12-08T17:00:00Z"}"#), DataExport(status: .preparing, at: "2026-12-08T17:00:00Z"))
        try expectEqual(read(#"{"status":"ready","at":"a","size":12400000,"url":"https://exports.example/z.zip"}"#),
                        DataExport(status: .ready, at: "a", size: 12_400_000, url: URL(string: "https://exports.example/z.zip")))
        // Ready with no link, or a link that isn't https, reads failed: the person can start again.
        try expectEqual(read(#"{"status":"ready"}"#).status, .failed)
        try expectEqual(read(#"{"status":"ready","url":"http://exports.example/z.zip"}"#).status, .failed)
        try expectEqual(read(#"{"status":"ready","url":"https:///z.zip"}"#).status, .failed)
        // A user or a password in the link reads failed too, as tafs cloud, Linux and Windows refuse it.
        try expectEqual(read(#"{"status":"ready","url":"https://u@exports.example/z.zip"}"#).status, .failed)
        try expectEqual(read(#"{"status":"ready","url":"https://u:p@exports.example/z.zip"}"#).status, .failed)
        try expectEqual(read(#"{"status":"ready","url":"https://:p@exports.example/z.zip"}"#).status, .failed)
        // An empty user (`@` alone) is a user all the same: Foundation reads it as "", never nil, so the user check
        // refuses it, as it refuses `:p@`; the password check never decides on its own (no link has one without a user).
        try expectEqual(read(#"{"status":"ready","url":"https://@exports.example/z.zip"}"#).status, .failed)
        // A size that isn't a whole number is left out, never the whole answer.
        try expectEqual(read(#"{"status":"ready","size":true,"url":"https://e.example/z"}"#).size, nil)
        try expectEqual(read(#"{"status":"ready","size":"12","url":"https://e.example/z"}"#).status, .ready)
        // A size below zero is left out too, and the answer still reads ready.
        try expectEqual(read(#"{"status":"ready","size":-1,"url":"https://e.example/z"}"#).size, nil)
        try expectEqual(read(#"{"status":"ready","size":-1,"url":"https://e.example/z"}"#).status, .ready)
        try expectEqual(read(#"{"status":"ready","size":0,"url":"https://e.example/z"}"#).size, 0)
        // An unknown status, or no object at all, is none.
        try expectEqual(read(#"{"status":"later"}"#).status, DataExport.Status.none)
        try expectEqual(read("[]").status, DataExport.Status.none)
        try expectEqual(read("").status, DataExport.Status.none)
    },
    Test("Ready with no usable size reads Ready, never a dangling separator, as on Android, Linux and Windows") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(DataExport.readyLine(size: nil, words: words), "Ready")
        try expectEqual(DataExport.readyLine(size: "", words: words), "Ready")
        try expectEqual(DataExport.readyLine(size: "12.4 MB", words: words), "Ready · 12.4 MB")
    },
    Test("the zip is named for the day of the click, in the Mac's zone, else today") {
        let paris = TimeZone(identifier: "Europe/Paris")!
        try expectEqual(DataExport.fileName("2026-12-08T23:30:00Z", zone: paris), "tafs-data-2026-12-09.zip")
        try expectEqual(DataExport.fileName("2026-12-08T23:30:00Z", zone: TimeZone(identifier: "UTC")!), "tafs-data-2026-12-08.zip")
        let now = ISO8601DateFormatter().date(from: "2026-12-01T10:00:00Z")!
        try expectEqual(DataExport.fileName(nil, now: now, zone: paris), "tafs-data-2026-12-01.zip")
        try expectEqual(DataExport.fileName("not a time", now: now, zone: paris), "tafs-data-2026-12-01.zip")
        // tafs cloud's own form carries milliseconds: still the click's day (00:30 in Paris on the 14th), not the save's.
        try expectEqual(DataExport.fileName("2026-12-13T23:30:00.000Z", now: now, zone: paris), "tafs-data-2026-12-14.zip")
    },
    Test("a tafs cloud with it off (404) is nil, so Export my chats stays; another refusal is an error", awaiting: {
        let off = CloudClient(transport: CannedTransport([(404, #"{"error":"data_export_off"}"#), (404, #"{"error":"data_export_off"}"#)]), session: session)
        let got1 = try await off.dataExport()
        try expectEqual(got1, nil)
        let got2 = try await off.startDataExport(mine: "M", account: nil)
        try expectEqual(got2, nil)
        let down = CloudClient(transport: CannedTransport([(503, "")]), session: session)
        do { _ = try await down.dataExport(); throw Failure(description: "a 503 read as off") } catch KIFFError.refused(status: 503, code: _) {}
    }),
    Test("the read and the start go to /v1/me/data-export, the start with planque's proofs only when there are some", awaiting: {
        let transport = CannedTransport([(200, #"{"status":"none"}"#), (200, #"{"status":"preparing"}"#), (200, #"{"status":"preparing"}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        let got3 = try await cloud.dataExport()?.status
        try expectEqual(got3, DataExport.Status.none)
        let got4 = try await cloud.startDataExport(mine: "M", account: "A")?.status
        try expectEqual(got4, .preparing)
        _ = try await cloud.startDataExport(mine: nil, account: nil)
        let sent = transport.sent
        try expectEqual(sent.map(\.method), ["GET", "POST", "POST"])
        try expectEqual(Set(sent.map(\.path)), ["/v1/me/data-export"])
        try expectEqual(sent[0].headers["Authorization"], "Bearer tok")
        let signed = try JSONSerialization.jsonObject(with: sent[1].body) as? [String: Any]
        try expectEqual(signed?["planque_signatures"] as? [String: String], ["mine": "M", "account": "A"])
        // No proof at all: no signatures object, so planque's part is left out and the zip's README says so.
        let unsigned = try JSONSerialization.jsonObject(with: sent[2].body) as? [String: Any]
        try expect(unsigned?["planque_signatures"] == nil || unsigned?["planque_signatures"] is NSNull, "no signatures: \(String(decoding: sent[2].body, as: UTF8.self))")
        // KIFF's account part: `kiff_signature` only when there's one, never a null.
        try expect(signed?.keys.contains("kiff_signature") == false && unsigned?.keys.contains("kiff_signature") == false, "no kiff_signature")
        let kiffSent = CannedTransport([(200, #"{"status":"preparing"}"#)])
        _ = try await CloudClient(transport: kiffSent, session: session).startDataExport(mine: "M", account: "A", kiff: "t=1,v1=s")
        let withKIFF = try JSONSerialization.jsonObject(with: kiffSent.sent[0].body) as? [String: Any]
        try expectEqual(withKIFF?["kiff_signature"] as? String, "t=1,v1=s")
        // Only an admin's, with a signer; one that throws gives none.
        let sign: (HTTPRequest) throws -> String = { request in "\(request.method) \(request.path) \(request.body.count)" }
        try expectEqual(DataExport.kiffExportSignature(admin: true, sign: sign), "GET /v1/me/export 0")
        try expect(DataExport.kiffExportSignature(admin: false, sign: sign) == nil, "a member")
        try expect(DataExport.kiffExportSignature(admin: true, sign: nil) == nil, "no device key")
        try expect(DataExport.kiffExportSignature(admin: true, sign: { _ in throw KIFFError.unreadable }) == nil, "a key that refuses")
    }),
    Test("the export proofs sign planque's own reads: the person's own, and the account's only when asked", awaiting: {
        let planque = PlanqueClient()
        planque.deviceID = "dev_9"
        planque.tenant = "acme 1"
        var signed: [String] = []
        let mine = try await planque.exportProofs(account: false, signedBy: { signed.append($0); return "SIG" })
        try expectEqual(mine.account, nil)
        try expect(mine.mine.hasSuffix(",v1=SIG,d=dev_9"), mine.mine)
        try expectEqual(signed.count, 1)
        try expect(signed[0].contains("\nGET\n/v1/accounts/acme%201/export/mine\n"), signed[0])
        signed = []
        let both = try await planque.exportProofs(account: true, signedBy: { signed.append($0); return "SIG" })
        try expect(both.account != nil, "the account's proof")
        try expectEqual(signed.count, 2)
        try expect(signed[1].contains("\nGET\n/v1/accounts/acme%201/export\n"), signed[1])
        // No account: nothing is signed.
        let none = PlanqueClient()
        none.deviceID = "dev_9"
        var signs = 0
        do { _ = try await none.exportProofs(account: true, signedBy: { _ in signs += 1; return "" }); throw Failure(description: "signed") } catch PlanqueClient.PlanqueError.notSigning {}
        try expectEqual(signs, 0)
    }),
]
