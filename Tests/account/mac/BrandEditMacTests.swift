import CryptoKit
import Foundation

/// Account › Brand's form and sign sheet, through `BrandModel`: the form starts from the kit as signed, a check this Mac
/// can't rebuild says tafs cloud's `check_unread` and opens nothing, and signing is one act on the key under tafs cloud's
/// prompt, after which the kit is read again. SHA-256 is CryptoKit's, as the app's.
private func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

private func answer(_ file: String) throws -> Data {
    try JCS.canonical(try JCS.parse(try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/\(file)")))["answer"] ?? .null)
}

private func pinnedCheck() throws -> BrandCheck {
    let vector = try JCS.parse(try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/brand-kit-v2-check.json")))
    guard let check = BrandCheck.read(try JCS.canonical(vector["answer"]?["answer"] ?? .null), sha256: sha256) else {
        throw Failure(description: "the pinned check isn't read")
    }
    return check
}

let accountBrandEditMacTests: [Test] = [
    Test("Change opens the form on the kit as signed, its named links in their slots; Cancel closes it with nothing sent", awaiting: { @MainActor in
        let kit = try answer("brand-kit-v2.json")
        var checks = 0
        let model = BrandModel(read: { try BrandKit.read(kit, sha256: sha256) }, check: { _ in checks += 1; throw KIFFError.unreadable })
        await model.load()
        model.edit()
        try expectEqual(model.draft?.name, "Acme support")
        try expectEqual(model.draft?.value, try JCS.parse(kit)["kit"]?["signed_form"])
        model.cancel()
        try expectEqual(model.draft, nil)
        try expectEqual(checks, 0)
    }),
    Test("a kit signed in the earlier form opens the form with its own lines, and its links' slots empty to fill again", awaiting: { @MainActor in
        let kit = try answer("brand-kit.json")
        let model = BrandModel(read: { try BrandKit.read(kit, sha256: sha256) })
        await model.load()
        try expectEqual(model.brand?.kit?.shape, 1)
        try expect(model.brand?.words.reshape != nil, "tafs cloud's line to sign it again")
        model.edit()
        try expectEqual(model.draft?.name, "Acme support")
        try expectEqual(model.draft?.website, "")
        try expectEqual(model.draft?.otherURL, "")
    }),
    Test("a check this Mac can't rebuild says tafs cloud's check_unread and opens no sign sheet; a refused field says tafs cloud's words", awaiting: { @MainActor in
        let kit = try answer("brand-kit.json")
        let refusal = try JCS.canonical(try JCS.parse(try answer("brand-kit-refused.json"))["field"] ?? .null)
        var refuse = false
        let model = BrandModel(read: { try BrandKit.read(kit, sha256: sha256) }, check: { _ in
            if refuse { throw CloudRefusal(status: 400, body: refusal) }
            throw KIFFError.unreadable
        })
        await model.load()
        model.edit()
        await model.checkDraft()
        try expectEqual(model.check, nil)
        try expectEqual(model.problem, model.brand?.words.checkUnread)
        try expect(model.problem?.contains("nothing was signed") == true, "check_unread, in tafs cloud's words")
        refuse = true
        await model.checkDraft()
        try expectEqual(model.check, nil)
        try expect(model.problem?.contains("too close") == true, "the refusal's words, as sent")
    }),
    Test("signing is one act on the key, .signBrand of the check under tafs cloud's prompt; then the kit is read again and the form closes", awaiting: { @MainActor in
        let kit = try answer("brand-kit.json")
        let check = try pinnedCheck()
        var reads = 0
        let model = BrandModel(read: { reads += 1; return try BrandKit.read(kit, sha256: sha256) }, check: { _ in check })
        var acts: [(KeyAct, String)] = []
        model.approveWithKey = { act, title in acts.append((act, title)); return Data() }
        await model.load()
        model.edit()
        await model.checkDraft()
        try expectEqual(model.check, check)
        let signed = await model.sign()
        try expect(signed, "signed")
        try expectEqual(acts.map(\.0), [KeyAct.signBrand(check)])
        try expectEqual(acts.map(\.1), [check.prompt])
        try expectEqual(model.check, nil)
        try expectEqual(model.draft, nil)
        try expectEqual(reads, 2)
    }),
    Test("the key's sheet closed sends nothing more and says nothing; Approve on your phone says to approve elsewhere, a Mac with no key says to add one", awaiting: { @MainActor in
        let kit = try answer("brand-kit.json")
        let check = try pinnedCheck()
        let model = BrandModel(read: { try BrandKit.read(kit, sha256: sha256) }, check: { _ in check })
        await model.load()
        model.edit()
        await model.checkDraft()
        model.approveWithKey = { _, _ in throw CancellationError() }
        let signed1 = await model.sign()
        try expectEqual(signed1, false)
        try expectEqual(model.problem, nil)
        try expectEqual(model.check, check)
        model.approveWithKey = { _, _ in throw ApproveOnPhone() }
        let signed2 = await model.sign()
        try expectEqual(signed2, false)
        try expectEqual(model.problem, Words.app("approval.device_can_not_approve_approve"))
        // A Mac with no security key signs nothing: it says to add one.
        model.approveWithKey = nil
        let signed3 = await model.sign()
        try expectEqual(signed3, false)
        try expectEqual(model.problem, Words.app("approval.security_key.add_title"))
    }),
    Test("a picked logo becomes the draft's by tafs cloud's hash; Approve waits for a logo drawn from verified bytes", awaiting: { @MainActor in
        let kit = try answer("brand-kit.json")
        let sha = String(repeating: "0f", count: 32)
        let model = BrandModel(read: { try BrandKit.read(kit, sha256: sha256) }, upload: { _ in sha })
        await model.load()
        model.edit()
        await model.uploadLogo(Data([0x89, 0x50]))
        try expectEqual(model.draft?.logoSHA256, sha)
        let check = try pinnedCheck()
        try expect(BrandSignSheet.approvable(check, logoVerified: false, busy: false), "a kit with no logo needs none")
        try expect(!BrandSignSheet.approvable(check, logoVerified: true, busy: true), "not while one is under way")
        var withLogo = check.fields
        withLogo.logoSHA256 = sha
        let logoCheck = BrandCheck(fields: withLogo, jcs: check.jcs, kitSHA256: check.kitSHA256, hostsASCII: check.hostsASCII, prompt: check.prompt)
        try expect(!BrandSignSheet.approvable(logoCheck, logoVerified: false, busy: false), "a logo not yet verified")
        try expect(BrandSignSheet.approvable(logoCheck, logoVerified: true, busy: false), "a logo drawn from verified bytes")
    }),
]
