import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
private let homeJSON = #"{"tafs":[],"your_turns":[{"grant":"grt_1","hand":"hand_1","words":{"title":"Your turn on portal.example","open":"Open","not_now":"Not now"}}],"held_sends":[{"kind":"send_not_shown","grant":"grt_3","hand":"hand_3","words":{"title":"A send couldn't be shown","ok":"OK"}}]}"#

@MainActor
private func model() throws -> NeedsYouModel {
    let model = NeedsYouModel(account: AccountClient(transport: CannedTransport([]), session: session), route: .phoneOrPasskey, confirm: { _ in })
    model.show(try JSONDecoder().decode(Home.Page.self, from: Data(homeJSON.utf8)))
    return model
}

/// Your turn on the Mac's Needs you, as the iPhone's: Open opens planque's view only on planque's own origin, Not now and OK
/// decline it and the row goes, a step that no longer waits (410) leaves, and any other failure keeps it and says why.
let approvalsYourTurnMacTests: [Test] = [
    Test("Open opens planque's view for the step, and only on planque's own origin", awaiting: { @MainActor in
        let model = try model()
        var asked: [String] = []
        model.handView = { turn in
            asked.append(turn.hand)
            return try JSONDecoder().decode(SiteSignInView.self, from: Data(#"{"view":"https://planque.kiff.dev/v/once"}"#.utf8))
        }
        await model.openTurn(model.yourTurns[0])
        try expectEqual(asked, ["hand_1"])
        try expectEqual(model.signInView?.view.view.absoluteString, "https://planque.kiff.dev/v/once")
        try expect(model.answeringTurn == nil, "one at a time, and done")
        model.signInView = nil
        model.handView = { _ in try JSONDecoder().decode(SiteSignInView.self, from: Data(#"{"view":"https://evil.example/v/1"}"#.utf8)) }
        await model.openTurn(model.yourTurns[0])
        try expect(model.signInView == nil, "no sheet off planque's origin")
        try expect(model.signInProblem[NeedsYouModel.turnKey(model.yourTurns[0])] != nil, "it says so")
    }),
    Test("Not now and OK decline the step, signed, and the row goes", awaiting: { @MainActor in
        let model = try model()
        var declined: [String] = []
        model.handDecline = { declined.append($0.hand) }
        for turn in model.yourTurns { await model.declineTurn(turn) }
        try expectEqual(declined, ["hand_1", "hand_3"])
        try expect(model.yourTurns.isEmpty, "both rows gone")
    }),
    Test("a step that no longer waits (410) leaves; any other failure keeps it and says why", awaiting: { @MainActor in
        let model = try model()
        model.handView = { _ in throw PlanqueClient.PlanqueError.server(status: 410, message: "gone", words: nil) }
        await model.openTurn(model.yourTurns[0])
        try expectEqual(model.yourTurns.map(\.hand), ["hand_3"])
        model.handDecline = { _ in throw PlanqueClient.PlanqueError.server(status: 503, message: "unavailable", words: nil) }
        let left = model.yourTurns[0]
        await model.declineTurn(left)
        try expectEqual(model.yourTurns.map(\.hand), ["hand_3"])
        try expect(model.signInProblem[NeedsYouModel.turnKey(left)] != nil, "it says why")
    }),
]
