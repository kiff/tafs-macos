import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let words = (try? Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))) ?? Words(language: "en", lines: [:])

private func cloud(_ answers: [(Int, String)]) -> (CloudClient, CannedTransport) {
    let transport = CannedTransport(answers)
    return (CloudClient(transport: transport, session: session), transport)
}

/// What tafs cloud answers a declared file, as `POST /v1/tafs/{id}/attachments` does.
let attachAnswer = #"{"attachment":{"id":"att_1","kind":"pdf","media_type":"application/pdf","name":"Invoice.pdf","size":1200},"upload":{"url":"https://storage.example/put/att_1","method":"PUT","headers":{"Content-Type":"application/pdf"}}}"#
let attachedRef = AttachmentRef(id: "att_1", kind: "pdf", mediaType: "application/pdf", name: "Invoice.pdf", size: 1200)

private func json(_ data: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:] }

let coachFileTests: [Test] = [
    Test("a file someone sent is only ever previewed, never opened by the system: nothing in a chat's files or Files hands one to NSWorkspace (sources)") {
        // A `.command` or an app sent in a chat must never run from a click: Quick Look draws it, nothing opens it.
        // The one NSWorkspace call under coach/ and files/ is the microphone's way to System Settings.
        let manager = FileManager.default
        var scanned = 0
        for folder in ["Sources/App/coach", "Sources/App/files"] {
            for name in try manager.contentsOfDirectory(atPath: folder) where name.hasSuffix(".swift") {
                let source = try String(contentsOf: URL(fileURLWithPath: "\(folder)/\(name)"), encoding: .utf8)
                scanned += 1
                guard source.contains("NSWorkspace") else { continue }
                try expectEqual(name, "MicButton.swift")
                let uses = source.components(separatedBy: "NSWorkspace").count - 1
                try expectEqual(uses, 1)
                try expect(source.contains("NSWorkspace.shared.open(url)") && source.contains("x-apple.systempreferences:"),
                           "only System Settings' privacy pane")
            }
        }
        try expect(scanned > 5, "the folders were read")
    },
    Test("a file over its kind's limit is refused, saying which, and a kind tafs doesn't take can't be attached, as the iPad's FilePrep") {
        try FilePrep.check(name: "a.pdf", size: 25 << 20, mediaType: "application/pdf", say: words)
        do {
            try FilePrep.check(name: "notes.txt", size: (2 << 20) + 1, mediaType: "text/plain", say: words)
            throw Failure(description: "taken")
        } catch let problem as FileProblem {
            try expectEqual(problem.message, "notes.txt is 2.0 MB; the most is 2.0 MB.")
        }
        do {
            try FilePrep.check(name: "song.mp3", size: 10, mediaType: "audio/mpeg", say: words)
            throw Failure(description: "taken")
        } catch let problem as FileProblem {
            try expectEqual(problem.message, "song.mp3 can't be attached.")
        }
        try expectEqual(FilePrep.limits["image/jpeg"], 10 << 20)
        try expectEqual(FilePrep.limits["application/pdf"], 25 << 20)
        try expectEqual(FilePrep.perMessage, 5)
        try expectEqual(FilePrep.megabytes(1_572_864), "1.5 MB")
    },
    Test("a photo is named after its file as a JPEG, else Photo; each kind has the iPad's symbol") {
        try expectEqual(FilePrep.photoName("Receipt.HEIC", photo: "Photo"), "Receipt.jpg")
        try expectEqual(FilePrep.photoName("", photo: "Photo"), "Photo.jpg")
        try expectEqual(FilePrep.symbol("image/png"), "photo")
        try expectEqual(FilePrep.symbol("application/pdf"), "doc.richtext")
        try expectEqual(FilePrep.symbol("text/csv"), "tablecells")
        try expectEqual(FilePrep.symbol("text/plain"), "doc.text")
    },
    Test("declaring a file posts its type, name, size and hash to the taf's attachments, and reads where to upload it", awaiting: {
        let (client, transport) = cloud([(201, attachAnswer)])
        let (ref, upload) = try await client.attach("taf 1", mediaType: "application/pdf", name: "Invoice.pdf", size: 1200, sha256: "abc")
        try expectEqual(ref, attachedRef)
        try expectEqual(upload, AttachmentUpload(url: URL(string: "https://storage.example/put/att_1")!, method: "PUT", headers: ["Content-Type": "application/pdf"]))
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "POST /v1/tafs/taf%201/attachments")
        let body = json(transport.sent[0].body)
        try expectEqual(body["media_type"] as? String, "application/pdf")
        try expectEqual(body["name"] as? String, "Invoice.pdf")
        try expectEqual(body["size"] as? Int, 1200)
        try expectEqual(body["sha256"] as? String, "abc")
        try expectEqual(transport.sent[0].headers["Authorization"], "Bearer tok")
    }),
    Test("a file tafs cloud refuses says its words, and an answer that doesn't read is unreadable", awaiting: {
        let (client, _) = cloud([(413, #"{"error":"Invoice.pdf is 30.0 MB; the most is 25.0 MB."}"#), (201, #"{"attachment":{}}"#)])
        do {
            _ = try await client.attach("t", mediaType: "application/pdf", name: "Invoice.pdf", size: 31_457_280, sha256: "abc")
            throw Failure(description: "taken")
        } catch let refusal as CloudRefusal {
            try expectEqual(refusal.status, 413)
            try expectEqual(refusal.why(words), "Invoice.pdf is 30.0 MB; the most is 25.0 MB.")
        }
        do {
            _ = try await client.attach("t", mediaType: "application/pdf", name: "a.pdf", size: 1, sha256: "abc")
            throw Failure(description: "read")
        } catch let error as KIFFError {
            try expectEqual(error, .unreadable)
        }
    }),
    Test("a file is opened from where tafs cloud says, by its id, escaped", awaiting: {
        let (client, transport) = cloud([(200, #"{"url":"https://storage.example/get/att_1"}"#)])
        let url = try await client.attachmentURL("taf-1", file: "att/1")
        try expectEqual(url, URL(string: "https://storage.example/get/att_1"))
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/tafs/taf-1/attachments/att%2F1")
    }),
    Test("a message carries its files by id, and with files it may have no words; without files, none is left out", awaiting: {
        let (client, transport) = cloud([(200, sentAnswer), (200, sentAnswer)])
        _ = try await client.send("  ", to: "taf-coach", files: [attachedRef])
        let body = json(transport.sent[0].body)
        try expectEqual(body["text"] as? String, "")
        try expectEqual(body["attachments"] as? [String], ["att_1"])
        _ = try await client.send("Hi", to: "taf-coach")
        try expectEqual(json(transport.sent[1].body)["attachments"] == nil, true)
        try expectEqual(Outgoing.text(" ", files: [attachedRef]), "")
        try expectEqual(Outgoing.text(" ", files: []), nil)
        try expectEqual(Outgoing.text(String(repeating: "a", count: 2001), files: [attachedRef]), nil)
        let stream = client.streamRequest("", to: "taf-coach", files: [attachedRef])
        try expectEqual(stream.map { json($0.body)["attachments"] as? [String] } ?? nil, ["att_1"])
    }),
    Test("a message's files are read whole from the thread, as the iPad's: one that doesn't read leaves none") {
        let page = #"""
        {"items":[
         {"type":"message","message":{"id":"m1","from":"owner","text":"","attachments":[{"id":"att_1","kind":"pdf","media_type":"application/pdf","name":"Invoice.pdf","size":1200}]}},
         {"type":"message","message":{"id":"m2","from":"owner","text":"Hi","attachments":[{"id":"att_2"}]}},
         {"type":"message","message":{"id":"m3","from":"taf","text":"Read."}}
        ]}
        """#
        let read = try JSONDecoder().decode(Thread.Page.self, from: Data(page.utf8))
        let messages = read.items.compactMap { item -> Thread.Message? in if case .message(let m, _) = item { return m } else { return nil } }
        try expectEqual(messages.map(\.attachments), [[attachedRef], [], []])
    },
    Test("a call's turns read as their own senders, said and voice, never the person's typed words or the taf's; an unknown sender is left out") {
        let page = #"""
        {"items":[
         {"type":"message","message":{"id":"m1","from":"owner","text":"Hello!","spoken":true}},
         {"type":"message","message":{"id":"m2","from":"voice","text":"Hi, I'm Rae.","spoken":true}},
         {"type":"message","message":{"id":"m3","from":"taf","text":"Done."}},
         {"type":"message","message":{"id":"m4","from":"someone_new","text":"?"}},
         {"type":"message","message":{"id":"m5","from":"owner","text":"Typed.","spoken":false}}
        ]}
        """#
        let read = try JSONDecoder().decode(Thread.Page.self, from: Data(page.utf8))
        let messages = read.items.compactMap { item -> Thread.Message? in if case .message(let m, _) = item { return m } else { return nil } }
        try expectEqual(messages.map(\.id), ["m1", "m2", "m3", "m5"])
        try expectEqual(messages.map(\.from), ["said", "voice", "taf", "owner"])
        try expectEqual(messages.map(\.spoken), [true, true, false, false])
        try expectEqual(messages.map(\.fromPerson), [false, false, false, true])
        try expect(!AnswerReport.can(messages[1]), "the voice's words are never reported as the taf's answer")
        try expect(messages[1].runLines.above == nil && messages[1].refusedLines == nil, "nor carry a run's lines")
        try expectEqual(Thread.Message.senders, ["owner", "taf", "voice"])
    },
    Test("a message of files alone is the one sent only with the same files: an earlier one with others isn't taken for it") {
        let page = #"""
        {"items":[{"type":"message","message":{"id":"m1","from":"owner","text":"","at":"2026-11-14T18:00:10Z","attachments":[{"id":"att_0","kind":"pdf","media_type":"application/pdf","name":"Old.pdf","size":10}]}}]}
        """#
        let read = try JSONDecoder().decode(Thread.Page.self, from: Data(page.utf8))
        let sentAt = Date(timeIntervalSince1970: 1_794_679_200)
        try expectEqual(read.hasPersonsLast("", since: sentAt, files: ["att_1"]), false)
        try expectEqual(read.hasPersonsLast("", since: sentAt, files: ["att_0"]), true)
    },
    Test("the files for the next message: only ready ones go, failed ones stay, and a message that didn't go puts them back first") {
        var files = ChatFiles()
        let a = PendingFile(id: UUID(), name: "a.pdf", mediaType: "application/pdf", thumbnail: nil, state: .ready(attachedRef))
        let b = PendingFile(id: UUID(), name: "b.pdf", mediaType: "application/pdf", thumbnail: nil, state: .failed("No."))
        let c = PendingFile(id: UUID(), name: "c.pdf", mediaType: "application/pdf", thumbnail: nil, state: .uploading)
        files.add(a)
        files.add(b)
        files.add(c)
        // A file still going up holds Send; ready files hold it while the chat works.
        try expectEqual(files.holdsSend(working: false), true)
        files.set(c.id, .failed("Gone."))
        // A file that didn't go up holds Send too, until it's up or taken out (the owner, on 1.3.7: a photo left out).
        try expectEqual(files.holdsSend(working: false), true)
        try expectEqual(files.holdsSend(working: true), true)
        let taken = files.take()
        try expectEqual(taken.map(\.name), ["a.pdf"])
        try expectEqual(files.files.map(\.name), ["b.pdf", "c.pdf"])
        files.putBack(taken)
        try expectEqual(files.files.map(\.name), ["a.pdf", "b.pdf", "c.pdf"])
        files.remove(b.id)
        try expectEqual(files.count, 2)
    },
    Test("improving a taf, the files wait for the next message and hold nothing; Send's words say what holds it, as the iPad's") {
        var files = ChatFiles()
        try expectEqual(files.heldBy(improving: true), false)
        try expectEqual(files.sendKey(working: false, improving: false), "common.send")
        try expectEqual(files.sendKey(working: true, improving: false), "coach.send_when_answer_done")
        let up = PendingFile(id: UUID(), name: "a.pdf", mediaType: "application/pdf", thumbnail: nil, state: .uploading)
        files.add(up)
        try expectEqual(files.sendKey(working: false, improving: false), "chat.send_once_files_up")
        try expectEqual(files.sendKey(working: true, improving: false), "chat.send_once_files_up")
        // An improvement holds the files back: they hold nothing, and the words go alone.
        try expectEqual(files.heldBy(improving: true), true)
        try expectEqual(files.heldBy(improving: false), false)
        try expectEqual(files.sendKey(working: false, improving: true), "common.send")
        try expectEqual(files.sendKey(working: true, improving: true), "coach.send_when_answer_done")
    },
    Test("a file that didn't go up keeps its bytes and holds Send until it's up or taken out; up, its bytes go") {
        var files = ChatFiles()
        let bytes = Data("hello".utf8)
        let a = PendingFile(id: UUID(), name: "a.jpg", mediaType: "image/jpeg", thumbnail: nil, state: .uploading, data: bytes)
        files.add(a)
        files.settle(a.id, .failed("No connection. Try again."), offline: true)
        try expect(files.failed, "it didn't go up")
        try expect(files.holdsSend(working: false), "a file that didn't go up holds Send")
        try expectEqual(files.failedWhy, "No connection. Try again.")
        try expectEqual(files.files.first?.waitsForNetwork, true)
        try expectEqual(files.files.first?.data, bytes)
        // Tried again: going up, with its bytes, and no longer waiting for the network.
        let again = files.retrying(a.id)
        try expectEqual(again?.data, bytes)
        try expectEqual(files.files.first?.state, .uploading)
        try expectEqual(files.files.first?.waitsForNetwork, false)
        files.settle(a.id, .ready(attachedRef), offline: false)
        try expectEqual(files.files.first?.data, nil)
        try expect(!files.holdsSend(working: false), "up, Send goes")
        try expect(files.retrying(a.id) == nil, "a file that's up isn't tried again")
        let b = PendingFile(id: UUID(), name: "b.pdf", mediaType: "application/pdf", thumbnail: nil, state: .uploading, data: bytes)
        files.add(b)
        files.settle(b.id, .failed("No."), offline: false)
        try expect(files.holdsSend(working: false), "another that didn't go up holds it again")
        files.remove(b.id)
        try expect(!files.holdsSend(working: false), "taken out, the message goes without it: the person's choice")
    },
]
