import Foundation

/// A planque client for one routine call: its tenant, device and transport.
private func routineClient(_ transport: CannedTransport) -> PlanqueClient {
    let planque = PlanqueClient()
    planque.tenant = "acme-1"
    planque.deviceID = "dev_9"
    planque.transport = transport
    return planque
}

/// A window id as KIFF makes them: `win_` and 26 base32 characters.
private let window = "win_abcdefghijklmnopqrstuvwxyz"

let routineSigningTests: [Test] = [
    Test("planque's routine routes are Sign in again and Watch the run, its `s.signed` ones; the other five are its `signedSafe` ones") {
        try expectEqual([PlanqueClient.Safe.siteSignIn(grant: "g"), .startWatch(grant: "g")].map(\.routine), [true, true])
        try expectEqual([PlanqueClient.Safe.chromes, .unpairChrome("c"), .chromeShots(operation: "o"), .chromeShot(step: "s"),
                         .deleteTrigger(grant: "g", trigger: "t")].map(\.routine), [false, false, false, false, false])
    },
    Test("how this Mac signs a routine route: its approval key; a window its security key opens, with a device key in hardware; else on the phone") {
        try expectEqual(RoutineWay.of(approvalMode: "key", keyStore: "enclave", hasApprovalKey: true, hasSecurityKey: true), .approvalKey)
        try expectEqual(RoutineWay.of(approvalMode: "passkey", keyStore: "enclave", hasApprovalKey: false, hasSecurityKey: true), .window)
        // KIFF opens no window for a software key's security key (`security_key_each_request`), and planque can't take
        // a security key's assertion as a signature: such a Mac sends nothing.
        try expectEqual(RoutineWay.of(approvalMode: "passkey", keyStore: "software", hasApprovalKey: false, hasSecurityKey: true), .onPhone)
        try expectEqual(RoutineWay.of(approvalMode: "view", keyStore: "enclave", hasApprovalKey: false, hasSecurityKey: true), .onPhone)
        try expectEqual(RoutineWay.of(approvalMode: nil, keyStore: "enclave", hasApprovalKey: true, hasSecurityKey: true), .onPhone)
        try expectEqual(RoutineWay.of(approvalMode: "key", keyStore: "enclave", hasApprovalKey: false, hasSecurityKey: true), .onPhone)
        try expectEqual(RoutineWay.of(approvalMode: "passkey", keyStore: nil, hasApprovalKey: false, hasSecurityKey: true), .onPhone)
        // No security key on its route here: no window opens.
        try expectEqual(RoutineWay.of(approvalMode: "passkey", keyStore: "enclave", hasApprovalKey: false, hasSecurityKey: false), .onPhone)
    },
    Test("the approval key signs a routine route as planque's `v1`, once, over planque.request.v1, and the device key signs nothing", awaiting: {
        let transport = CannedTransport([(200, #"{"view":"https://planque.kiff.dev/v/abc"}"#)])
        var signed: [String] = []
        _ = try await routineClient(transport).routine(.siteSignIn(grant: "g 1"), by: .approvalKey({ signed.append($0); return "SIG" }))
        try expectEqual(signed.count, 1)
        try expect(signed[0].hasPrefix("planque.request.v1\n"), "v1: \(signed[0])")
        let header = transport.sent[0].headers["Planque-Device-Signature"] ?? ""
        try expect(header.contains(",v1=SIG,") && header.hasSuffix(",d=dev_9") && !header.contains("w="), header)
    }),
    Test("inside a window, a routine route carries `v2` and `w=`, over planque.request.v2 with the window's id last", awaiting: {
        let transport = CannedTransport([(200, #"{"url":"https://planque.kiff.dev/browser/watch/t"}"#)])
        var signed: [String] = []
        _ = try await routineClient(transport).routine(.startWatch(grant: "g"), by: .window(id: window, sign: { signed.append($0); return "SIG" }))
        try expectEqual(signed.count, 1)
        let lines = signed[0].split(separator: "\n", omittingEmptySubsequences: false)
        try expectEqual(lines.first.map(String.init), "planque.request.v2")
        try expectEqual(lines.last.map(String.init), window)
        try expectEqual(lines.count, 8)
        let header = transport.sent[0].headers["Planque-Device-Signature"] ?? ""
        try expect(header.contains(",v2=SIG,w=\(window),d=dev_9"), header)
    }),
    Test("a window that isn't KIFF's shape signs nothing and sends nothing", awaiting: {
        let transport = CannedTransport([])
        for bad in ["", "win_short", "abc_abcdefghijklmnopqrstuvwxyz", "win_ABCDEFGHIJKLMNOPQRSTUVWXYZ", "win_abcdefghijklmnopqrstuvwx1z"] {
            var signed = 0
            do {
                _ = try await routineClient(transport).routine(.siteSignIn(grant: "g"), by: .window(id: bad, sign: { _ in signed += 1; return "SIG" }))
                try expect(false, "sent with \(bad)")
            } catch PlanqueClient.PlanqueError.windowRequired {}
            try expectEqual(signed, 0)
        }
        try expect(transport.sent.isEmpty, "nothing sent")
    }),
    Test("the plant: a routine route through the device key's `safe`, with no window, is refused here: nothing is signed or sent", awaiting: {
        let transport = CannedTransport([])
        for route in [PlanqueClient.Safe.siteSignIn(grant: "g"), .startWatch(grant: "g")] {
            var signed = 0
            do {
                _ = try await routineClient(transport).safe(route, signedBy: { _ in signed += 1; return "SIG" })
                try expect(false, "sent \(route) with the device key alone")
            } catch PlanqueClient.PlanqueError.windowRequired {}
            try expectEqual(signed, 0)
        }
        try expect(transport.sent.isEmpty, "nothing sent")
    }),
    Test("the safe routes still go with the device key alone, as before", awaiting: {
        let transport = CannedTransport([(200, "[]")])
        _ = try await routineClient(transport).safe(.chromes, signedBy: { _ in "SIG" })
        let header = transport.sent[0].headers["Planque-Device-Signature"] ?? ""
        try expect(header.contains(",v1=SIG,") && !header.contains("w="), header)
    }),
    Test("KIFF's window opening, on the security key: POST /v1/me/window with kiff.window.v1, this device, a nonce and an end, in sorted keys; its answer's id read only in KIFF's shape") {
        let act = KeyAct.openWindow(device: "dev_9", nonce: "n0nce-0123456789ab", expires: "2026-12-15T19:40:00Z")
        try expectEqual(act.method, "POST")
        try expectEqual(act.path, "/v1/me/window")
        try expectEqual(String(decoding: act.body, as: UTF8.self),
                        #"{"device":"dev_9","expires":"2026-12-15T19:40:00Z","message":"kiff.window.v1","nonce":"n0nce-0123456789ab"}"#)
        try expectEqual(KeyAct.openWindow(device: nil, nonce: "n0nce-0123456789ab", expires: "x").body.count > 0, true)
        try expect(!String(decoding: KeyAct.openWindow(device: nil, nonce: "n", expires: "x").body, as: UTF8.self).contains("device"), "no device named")
        try expectEqual(KeyAct.openedWindow(Data(#"{"window":{"id":"\#(window)","expires":"x"}}"#.utf8)), window)
        try expectEqual(KeyAct.openedWindow(Data(#"{"window":{"id":"win_BAD"}}"#.utf8)), nil)
        try expectEqual(KeyAct.openedWindow(Data(#"{"id":"\#(window)"}"#.utf8)), nil)
    },
    Test("on the phone: nothing is opened, signed or sent, and the person is sent to the phone", awaiting: {
        let transport = CannedTransport([])
        var asked = 0
        do {
            _ = try await RoutineCall.run(.siteSignIn(grant: "g"), way: .onPhone, planque: routineClient(transport),
                                          approvalKey: { _ in asked += 1; return "A" }, openWindow: { asked += 1; return window },
                                          deviceKey: { _ in asked += 1; return "D" })
            try expect(false, "sent")
        } catch is ApproveOnPhone {}
        try expectEqual(asked, 0)
        try expect(transport.sent.isEmpty, "nothing sent")
    }),
    Test("the approval key's way signs with it alone; refused, it never tries the device key", awaiting: {
        let transport = CannedTransport([(403, #"{"error":"no","code":"window_required"}"#)])
        var approval = 0, device = 0
        do {
            _ = try await RoutineCall.run(.startWatch(grant: "g"), way: .approvalKey, planque: routineClient(transport),
                                          approvalKey: { _ in approval += 1; return "A" }, openWindow: { window },
                                          deviceKey: { _ in device += 1; return "D" })
            try expect(false, "taken")
        } catch is ApproveOnPhone {}
        try expectEqual([approval, device], [1, 0])
        try expectEqual(transport.sent.count, 1)
        // No approval key in hand: the phone's, with nothing sent.
        let none = CannedTransport([])
        do {
            _ = try await RoutineCall.run(.startWatch(grant: "g"), way: .approvalKey, planque: routineClient(none),
                                          approvalKey: nil, openWindow: { window }, deviceKey: { _ in device += 1; return "D" })
            try expect(false, "sent")
        } catch is ApproveOnPhone {}
        try expectEqual(device, 0)
        try expect(none.sent.isEmpty, "nothing sent")
    }),
    Test("the window's way: the id KIFF opened is the one `w=` signs; a window that closed before planque read it sends the person to the phone, and nothing is sent again", awaiting: {
        let open = CannedTransport([(200, "{}")])
        var opened = 0
        _ = try await RoutineCall.run(.siteSignIn(grant: "g"), way: .window, planque: routineClient(open),
                                      approvalKey: nil, openWindow: { opened += 1; return window }, deviceKey: { _ in "D" })
        try expectEqual(opened, 1)
        try expect((open.sent[0].headers["Planque-Device-Signature"] ?? "").contains(",v2=D,w=\(window),"), "the opened window")
        // The plant: the window closed in between. planque refuses; nothing goes again, with or without a window.
        let closed = CannedTransport([(403, #"{"error":"the approval window this was signed in isn't open","code":"window_required"}"#)])
        var signed = 0
        do {
            _ = try await RoutineCall.run(.siteSignIn(grant: "g"), way: .window, planque: routineClient(closed),
                                          approvalKey: nil, openWindow: { window }, deviceKey: { _ in signed += 1; return "D" })
            try expect(false, "taken")
        } catch is ApproveOnPhone {}
        try expectEqual(signed, 1)
        try expectEqual(closed.sent.count, 1)
    }),
    Test("a window KIFF didn't open (its sheet closed, or KIFF refused) sends nothing to planque", awaiting: {
        let transport = CannedTransport([])
        struct Refused: Error {}
        var signed = 0
        do {
            _ = try await RoutineCall.run(.startWatch(grant: "g"), way: .window, planque: routineClient(transport),
                                          approvalKey: nil, openWindow: { throw Refused() }, deviceKey: { _ in signed += 1; return "D" })
            try expect(false, "sent")
        } catch is Refused {}
        try expectEqual(signed, 0)
        try expect(transport.sent.isEmpty, "nothing sent")
    }),
    Test("the enrolment, in the window the security key opened: planque.request.v2 with the window's id, `v2` and `w=`", awaiting: {
        let transport = CannedTransport([(200, #"{"tenant":"acme-1","device":"fp","kept":true}"#)])
        let planque = routineClient(transport)
        var signed: [String] = []
        planque.signer = { signed.append($0); return "SIG" }
        planque.bodyHash = { _ in PlanqueClient.emptyObjectHash }
        planque.window = window
        _ = try await planque.enrol(deviceKey: Data([1]), connectorKey: nil)
        try expectEqual(signed.first?.split(separator: "\n").first.map(String.init), "planque.request.v2")
        try expectEqual(signed.first?.split(separator: "\n").last.map(String.init), window)
        try expect((transport.sent[0].headers["Planque-Device-Signature"] ?? "").contains(",v2=SIG,w=\(window),d=dev_9"), "v2 in the window")
    }),
    Test("planque's `403 window_required` on the enrolment is the phone's: nothing else is tried, and the step says so") {
        try expectEqual(PlanqueEnrolment.Why(PlanqueClient.PlanqueError.windowRequired), .fromPhone)
        try expectEqual(PlanqueEnrolment.Why(ApproveOnPhone()), .fromPhone)
        let words = Words.load(folder: URL(fileURLWithPath: ".shared/app/strings"), preferred: ["en"])
        try expectEqual(PlanqueEnrolment.Why.fromPhone.words(words), words("approval.device_can_not_approve_approve"))
    },
    Test("the enrolment's refusal for want of a window throws `windowRequired`; another 403 stays planque's own", awaiting: {
        for (body, required) in [(#"{"error":"no","code":"window_required"}"#, true), (#"{"error":"no","code":"not_allowed"}"#, false)] {
            let planque = routineClient(CannedTransport([(403, body)]))
            planque.signer = { _ in "SIG" }
            planque.bodyHash = { _ in PlanqueClient.emptyObjectHash }
            do {
                _ = try await planque.enrol(deviceKey: Data([1]), connectorKey: nil)
                try expect(false, "taken")
            } catch PlanqueClient.PlanqueError.windowRequired {
                try expect(required, "only window_required")
            } catch PlanqueClient.PlanqueError.server(403, _, _) {
                try expect(!required, "planque's own")
            }
        }
    }),
    Test("an enrolment runs in a window only with a minute left: a mint is never handed over by a window about to end") {
        let now = Date(timeIntervalSince1970: 1_000_000)
        try expect(RoutineWay.enrols(windowEnds: now.addingTimeInterval(300), now: now), "five minutes")
        try expect(RoutineWay.enrols(windowEnds: now.addingTimeInterval(60), now: now), "a minute")
        try expect(!RoutineWay.enrols(windowEnds: now.addingTimeInterval(59), now: now), "under a minute")
        try expect(!RoutineWay.enrols(windowEnds: nil, now: now), "no end read")
        let ends = KeyAct.openedWindowEnds(Data(#"{"window":{"id":"x","expires":"2026-12-15T21:30:00Z"}}"#.utf8))
        try expectEqual(ends.map { KIFFMessage.time($0) }, "2026-12-15T21:30:00Z")
        try expect(KeyAct.openedWindowEnds(Data(#"{"window":{"expires":"2026-12-15T21:30:00.250Z"}}"#.utf8)) != nil, "with a fraction")
        try expect(KeyAct.openedWindowEnds(Data(#"{"window":{}}"#.utf8)) == nil, "none")
    },
]
