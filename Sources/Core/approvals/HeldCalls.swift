import Foundation

/// A call KIFF holds for the person's answer (Needs you), as KIFF sends it. Its words are
/// KIFF's and the taf's own, drawn as sent: the app never words a hold itself.
struct HeldCall: Decodable, Identifiable, Equatable {
    let id: String
    /// The agent whose call it is.
    let subject: String
    let action: String
    /// The call's tool, as KIFF names it for people.
    let title: String?
    /// Why it is held, in KIFF's words for people (`reason_text`). Nil when KIFF sent none, or only blank: such a hold is
    /// refused only (`partlyRead`), and its card draws `reasonLine`.
    let reasonText: String?
    /// What the call is on and why, in the taf's own words. Unsigned, possibly from a
    /// customer's text: drawn plain, and never used to decide anything.
    let tafAbout: String?
    let tafReason: String?
    /// The Card's next steps a refusal may name ("return first").
    let nextSteps: [String]
    /// Whether approving once can pass this call; true when KIFF doesn't say.
    let canApproveOnce: Bool
    /// Whether a computer may ask its phone to approve this call once, as KIFF says it (`askable`, `heldAskable`): the one
    /// rule, kept by KIFF alone. False when KIFF doesn't say. `askableReason` is KIFF's why when it isn't
    /// (`install`, `phone_only`, `not_approvable_once`, `expired`, `not_held`, `unchecked`).
    let askable: Bool
    let askableReason: String?
    let createdAt: Date
    let expiresAt: Date?
    /// The hold's accounting version: part of what is signed, so an answer counts only for
    /// the hold as it stood when the person saw it.
    let accountingVersion: Int?
    /// What the call moves, from KIFF's numbers: the first of its `parameters` that KIFF names
    /// a unit for (`parameter_units`), as the iPad reads it. Nil when KIFF names none: the
    /// app never guesses an amount's unit.
    let amount: TafCard.Amount?
    /// What a held money call moves, as KIFF read it (`moves`, cloud#736), as the iPhone's and Android's: drawn in KIFF's
    /// words in place of `amount`. Nil for any other class, an older KIFF, or a shape that doesn't read.
    let moves: Moves?
    struct Moves: Equatable { let read: Bool; let text: String? }
    /// What the call is on, as KIFF files it (`entity_id`).
    let entityID: String?
    /// Whether KIFF keeps the call's arguments: a gateway call, filed under its tool call's id.
    let hasArguments: Bool
    /// The call's arguments, one line each as Details draws them (`HeldArguments.lines`): every one
    /// in full, nested values below their name, read from KIFF's own bytes (`heldCalls`) so no number
    /// is rounded. Empty when KIFF sends none, or none that reads as an object.
    var argumentLines: [String] = []
    /// What a held `version_install` installs, from its own arguments: tafs cloud's id for the taf and the version. Nil for
    /// any other call, or one whose arguments don't name both. Whether it's Coach's is checked against Coach's agent.
    var install: Install?
    struct Install: Equatable { let taf: String; let n: Int }
    /// A held `version_install`, whatever its arguments: never approved from its card, even one whose arguments don't read
    /// (no taf, an `n` that isn't a whole number), since approving one says "installed" for a version that isn't live.
    var isInstall: Bool { action == "version_install" }
    /// KIFF's id for the call the hold is of (`proposal_id`): what the Record's line is matched by.
    let proposalID: String?
    /// What KIFF holds it as (`kind`): a Card unit request ("card_unit") isn't a held call.
    let kind: String?
    /// Why KIFF holds it, one outcome per Card it breaches (`breaches[].outcome`), as the iPad's
    /// `breachOutcomes`; nil when KIFF lists none.
    let breachOutcomes: [String]?
    /// KIFF's word on whether "Allow this from now on" is offered (`allowable`): true only when KIFF sends `true`. KIFF
    /// decides it by its one rule (a Card change that lets the call go on its own); this Mac keeps no copy of that rule.
    let kiffAllowable: Bool
    /// The held step fills a field in the owner's Chrome (its `browser` block carries `fill` or `sealed_fill`;
    /// "never an allowing answer without its release", the Chrome contract). Only the paired phone's own release
    /// opens a fill, and this Mac holds no approval key to make one: it offers no allowing answer for it, only the phone.
    let fillsInChrome: Bool
    /// A purchase the Card holds (Thune), as KIFF serves it on the hold (`purchase`): drawn as its own card, and every
    /// answer to it, a refusal too, signs its case's version and digest. Nil for any other call.
    let purchase: Purchase?
    /// The hold names a purchase this app can't read: it's never approved here. When its case still reads
    /// (`purchaseBinding`), it can be refused for that case; when it doesn't, nothing is signed for it at all.
    let purchaseUnreadable: Bool
    /// The case the hold's purchase binds, read on its own: what any answer to it signs, Refuse included.
    let purchaseBinding: Purchase.Binding?
    /// KIFF sent something the owner must see before saying yes, and it didn't read: its `summary`, `reason_text`, a
    /// `breaches` entry, its `amount_text`, a `details` line, its `mail`, or `details` itself when `arguments` came
    /// without them. Such a call is listed and can be refused, never approved or allowed from now on, as on every app.
    /// Only KIFF's own fields count: the taf's words (`taf_about`, `taf_reason`) never do. KIFF saying the arguments
    /// can't be shown (`arguments_unavailable`), or arguments this Mac can't write out (`withArguments`), count too. So
    /// does a hold with no `reason_text` (absent, null or blank): approving a hold whose why the owner can't read is never
    /// offered, on any app.
    var partlyRead: Bool

    /// Why it is held, as every app draws it: KIFF's own words (`reason_text`); else KIFF's outcome for the breach the
    /// reason is about (`reasonOutcome`), in the shared words (`card.outcome.*`), "Outside the Card" when none is named.
    /// Never KIFF's machine reason, and never the app's own figures worded.
    func reasonLine(_ words: Words) -> String? {
        reasonText.map(Self.oneLine) ?? Self.outcomeLine(reasonOutcome, words)
    }

    /// Why it is held on its card: KIFF's words with their line breaks kept (`reasonText` as drawn, `asDrawn`), else the
    /// outcome's shared words, as `reasonLine` (table B's `reason_lines`, kiff/tafs vectors/held-shown.json).
    func reasonCard(_ words: Words) -> String? {
        reasonText.map(Self.asDrawn) ?? Self.outcomeLine(reasonOutcome, words)
    }

    /// KIFF's words on one line, as lists draw them: direction marks dropped and every control or line separator (each
    /// line break, U+2028 and U+2029 too) a space; KIFF's own spaces as sent, none folded or trimmed (table B's `reason`,
    /// rows B1b, B1e, B1f, B1g; the iPhone's `KIFFMapping.visible`).
    static func oneLine(_ text: String) -> String {
        CallNames.visible(text.replacingOccurrences(of: "\u{2028}", with: " ").replacingOccurrences(of: "\u{2029}", with: " "))
    }

    /// KIFF's words as the card draws them: direction marks dropped, a CR LF, a lone CR or a Unicode line or paragraph
    /// separator (U+2028, U+2029) one line break, any other control a space, KIFF's spaces as sent (table B's
    /// `reason_lines`, rows B1f, B1g; the iPhone's `KIFFMapping.visibleLines`).
    static func asDrawn(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).map { CallNames.visible(String($0)) }.joined(separator: "\n")
    }

    /// Words that show nothing once drawn: blank, or only direction marks, controls, line separators and the characters
    /// that draw nothing (`DoorCase.hidden`: U+00AD, U+180E, U+200B–U+200D, U+2060–U+2064, U+FEFF, U+206A–U+206F, tags,
    /// the iPhone's `TafsCloud.Handling.hidden`), and B2i's (`DoorCase.drawsNothingAlone`). They are no words (table B's B2
    /// rows, B2g, B2i). One of those inside real words is drawn as sent (B1h).
    static func showsNothing(_ text: String) -> Bool {
        oneLine(text).unicodeScalars.allSatisfy { DoorCase.hidden($0.value) || DoorCase.drawsNothingAlone($0.value) || $0.properties.isWhitespace }
    }

    /// Whether KIFF's side lets it be approved once, before what this device can sign: KIFF says it can
    /// (`can_approve_once`), and everything KIFF sent read, its reason too (table B's `approve_once`).
    var approvableOnce: Bool { canApproveOnce && !partlyRead }

    /// The breach the reason is about, as the iPad's `KIFFMapping.reasonBreach` and Windows': a hold that can't be approved
    /// once is over a total, so its first breach that isn't one action's; else its first.
    var reasonOutcome: String? {
        let all = breachOutcomes ?? []
        if !canApproveOnce, let total = all.first(where: { $0 != "per_action_exceeded" }) { return total }
        return all.first
    }

    /// KIFF's outcome in the shared words, as the iPad's `KIFFMapping.outcomeText` and Windows': over one action, over a
    /// total, not one of the Card's resources, else (none named, or no breach at all) outside the Card. A held call always
    /// says why.
    static func outcomeLine(_ outcome: String?, _ words: Words) -> String? {
        switch outcome {
        case "per_action_exceeded": return words("card.outcome.over_one_action")
        case "limit_reached": return words("card.outcome.over_total")
        case "resource_not_on_card": return words("card.outcome.not_a_resource")
        default: return words("card.outcome.outside")
        }
    }

    /// The held list with each call's arguments set apart (an object left empty in their place, so `hasArguments` reads
    /// the same): the decoder reads numbers through `Double` and refuses the whole list for one it can't hold (`1e400`),
    /// so a taf's argument could otherwise empty Needs you. The arguments are read by `withArguments` instead. An answer
    /// that isn't JSON is passed on as it is, for the decoder to refuse.
    static func argumentsApart(_ body: Data) -> Data {
        guard case .object(var top)? = HeldArguments.parse(body), case .list(let sent)? = top["exceptions"] else { return body }
        top["exceptions"] = .list(sent.map { one in
            guard case .object(var fields) = one else { return one }
            if let arguments = fields["arguments"], arguments != .null { fields["arguments"] = .object([:]) }
            // An amount the decoder can't hold as a whole number (`1e400`, `12.5`) would refuse the whole list: it's set
            // apart as text, so only that call reads as partly read (`partlyRead`), never the others.
            if case .object(let parameters)? = fields["parameters"],
               parameters.values.contains(where: { if case .number(let n) = $0 { return Int64(n) == nil } else { return false } }) {
                fields["parameters"] = .text("unreadable")
            }
            return .object(fields)
        })
        return Data(HeldArguments.json(.object(top)).utf8)
    }

    /// Each call's Details lines, from the same answer's bytes read as sent (`HeldArguments.parse`): the
    /// decoder reads numbers as `Double`, which would show digits the taf never sent.
    /// Read call by call, a call that didn't read (nil) keeps its place, so each Details stays its own call's, and is
    /// then left out.
    static func withArguments(_ calls: [HeldCall?], from body: Data) -> [HeldCall] {
        // Arguments sent that this Mac can't write out would leave the card with no Details: such a call can only be
        // refused, whether the list can't be matched back or its arguments aren't an object.
        func unshown(_ call: HeldCall) -> HeldCall {
            var call = call
            if call.hasArguments { call.partlyRead = true }
            return call
        }
        guard case .object(let top)? = HeldArguments.parse(body), case .list(let sent)? = top["exceptions"],
              sent.count == calls.count else { return calls.compactMap { $0 }.map(unshown) }
        return zip(calls, sent).compactMap { call, one in
            guard var call else { return nil }
            if case .object(let fields) = one, case .object(let arguments)? = fields["arguments"] {
                call.argumentLines = HeldArguments.lines(arguments)
                if call.action == "version_install", case .text(let taf)? = arguments["taf"], !taf.isEmpty,
                   case .number(let raw)? = arguments["n"], let n = Int(raw), n > 0 {
                    call.install = Install(taf: taf, n: n)
                }
            } else {
                call = unshown(call)
            }
            return call
        }
    }

    /// Coach's held install of version `n` of the taf tafs cloud knows as `taf`, among `calls`: matched on KIFF's own record
    /// of the held call (its `taf` and `n`, exactly, never a name or Coach's words), Coach's own call only (held for
    /// `coach`, its KIFF agent), and one read whole. Nil without Coach's agent: nothing is answered on a guess.
    static func coachInstall(in calls: [HeldCall], coach: String?, taf: String, n: Int) -> HeldCall? {
        guard let coach, !coach.isEmpty else { return nil }
        return calls.first { $0.subject == coach && $0.install == Install(taf: taf, n: n) && !$0.partlyRead }
    }

    /// The calls KIFF holds, by proposal id (else the hold's own id), as the iPad reads them for the
    /// Record's "no longer waiting" (`AppModel.isWaiting`, AppModel.swift:706-712, 2664): a Card unit
    /// request is left out.
    static func heldProposals(_ calls: [HeldCall]) -> Set<String> {
        Set(calls.filter { $0.kind != "card_unit" }.map { $0.proposalID ?? $0.id })
    }

    /// The call's name for people, as the iPad's `proposed.summary` (`KIFFMapping.held`,
    /// KIFFMapping.swift:283-285): `CallNames.says`, then what it's on for a call without
    /// arguments. A gateway call is filed under its tool call's id, which says nothing.
    var summary: String {
        let name = CallNames.says(action, title: title)
        guard !hasArguments, let entityID, !entityID.isEmpty else { return name }
        return "\(name) \(entityID)"
    }

    enum CodingKeys: String, CodingKey {
        case id, subject, action, title, reasonText = "reason_text", tafAbout = "taf_about", tafReason = "taf_reason"
        case nextSteps = "next_steps", canApproveOnce = "can_approve_once", createdAt = "created_at"
        case askable, askableReason = "askable_reason"
        case expiresAt = "expires_at", accountingVersion = "accounting_version"
        case parameters, parameterUnits = "parameter_units"
        case entityID = "entity_id", arguments
        case proposalID = "proposal_id", kind, breaches, browser, purchase
        case summary, amountText = "amount_text", details, mail, argumentsUnavailable = "arguments_unavailable"
        case moves, allowable
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        subject = try c.decode(String.self, forKey: .subject)
        action = try c.decode(String.self, forKey: .action)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
        accountingVersion = try c.decodeIfPresent(Int.self, forKey: .accountingVersion)
        // Words that aren't text are left out, never the hold. Words with nothing to show once drawn (blank, or only direction
        // marks and control characters, which `CallNames.visible` takes out) are none too, as on the iPhone: a reason the
        // person can't read is no reason, so the hold stays Refuse only.
        func text(_ key: CodingKeys) -> String? {
            guard let value = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil else { return nil }
            return HeldCall.showsNothing(value) ? nil : value
        }
        title = text(.title)
        reasonText = text(.reasonText)
        tafAbout = text(.tafAbout)
        tafReason = text(.tafReason)
        nextSteps = ((try? c.decodeIfPresent([String].self, forKey: .nextSteps)) ?? nil) ?? []
        canApproveOnce = ((try? c.decodeIfPresent(Bool.self, forKey: .canApproveOnce)) ?? nil) ?? true
        askable = ((try? c.decodeIfPresent(Bool.self, forKey: .askable)) ?? nil) ?? false
        askableReason = (try? c.decodeIfPresent(String.self, forKey: .askableReason)) ?? nil
        entityID = (try? c.decodeIfPresent(String.self, forKey: .entityID)) ?? nil
        hasArguments = c.contains(.arguments) && !((try? c.decodeNil(forKey: .arguments)) ?? true)
        proposalID = (try? c.decodeIfPresent(String.self, forKey: .proposalID)) ?? nil
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil
        struct Breach: Decodable { let outcome: String }
        breachOutcomes = ((try? c.decodeIfPresent([Breach].self, forKey: .breaches)) ?? nil)?.map(\.outcome)
        kiffAllowable = ((try? c.decodeIfPresent(Bool.self, forKey: .allowable)) ?? nil) == true
        // Any value but null counts, so a fill this app can't read is still never allowed here.
        struct Browser: Decodable {
            let fills: Bool
            enum CodingKeys: String, CodingKey { case fill, sealedFill = "sealed_fill" }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                func given(_ key: CodingKeys) -> Bool { c.contains(key) && !((try? c.decodeNil(forKey: key)) ?? false) }
                fills = given(.fill) || given(.sealedFill)
            }
        }
        if c.contains(.browser), !((try? c.decodeNil(forKey: .browser)) ?? false) {
            // A browser block that doesn't read as an object can't be checked: taken as a fill, never allowed here.
            fillsInChrome = (try? c.decode(Browser.self, forKey: .browser))?.fills ?? true
        } else {
            fillsInChrome = false
        }
        // What the owner must see before saying yes, sent but not read: the call can only be refused.
        func sent(_ key: CodingKeys) -> Bool { c.contains(key) && !((try? c.decodeNil(forKey: key)) ?? false) }
        func unread<T: Decodable>(_ key: CodingKeys, as type: T.Type) -> Bool { sent(key) && (try? c.decode(T.self, forKey: key)) == nil }
        // The amount's parts: a value that isn't a whole number, or a unit without its scale, would leave the card with no
        // amount, so it's refused only.
        struct AmountUnit: Decodable { let unit: String; let scale: Int }
        // No reason KIFF's words give (none sent, null or blank) is refuse only too, the same as one read only in part.
        partlyRead = reasonText == nil || unread(.summary, as: String.self) || unread(.reasonText, as: String.self)
            || (sent(.breaches) && breachOutcomes == nil) || unread(.amountText, as: String.self)
            || unread(.details, as: [String].self) || unread(.mail, as: [String: JSONValue].self)
            || (hasArguments && !sent(.details))
            || unread(.parameters, as: [String: Int64].self) || unread(.parameterUnits, as: [String: AmountUnit].self)
            // Sent and not plainly `false` (a true, or a value that isn't a Boolean): fail closed, as Windows does.
            || (sent(.argumentsUnavailable) && (try? c.decode(Bool.self, forKey: .argumentsUnavailable)) != false)
        if c.contains(.purchase), !((try? c.decodeNil(forKey: .purchase)) ?? false) {
            purchase = try? c.decode(Purchase.self, forKey: .purchase)
            purchaseBinding = purchase?.binding ?? (try? c.decode(Purchase.Binding.self, forKey: .purchase))
            purchaseUnreadable = purchase == nil
        } else {
            purchase = nil
            purchaseBinding = nil
            purchaseUnreadable = false
        }
        struct Unit: Decodable { let unit: String; let scale: Int }
        let parameters = ((try? c.decodeIfPresent([String: Int64].self, forKey: .parameters)) ?? nil) ?? [:]
        let units = ((try? c.decodeIfPresent([String: Unit].self, forKey: .parameterUnits)) ?? nil) ?? [:]
        let byName = Dictionary(units.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        if let named = parameters.sorted(by: { $0.key < $1.key }).first(where: { byName[$0.key.lowercased()] != nil }),
           let unit = byName[named.key.lowercased()] {
            amount = TafCard.Amount(minor: named.value, unit: unit.unit, scale: unit.scale)
        } else {
            amount = nil
        }
        // KIFF's own `moves`, read strictly: `read: true` only with a whole, non-negative `minor` and `scale`, a three-letter
        // upper-case `currency` and non-blank `text`; `read: false` as is. Failing closed: a `moves` sent in any other shape
        // is "couldn't read", never the figure worked out from `parameters`, and never fails the hold. JSON null is none.
        struct RawMoves: Decodable {
            let read: Bool; let minor: Int64?; let scale: Int?; let currency: String?; let text: String?
        }
        if let raw = (try? c.decodeIfPresent(RawMoves.self, forKey: .moves)) ?? nil {
            if !raw.read {
                moves = Moves(read: false, text: nil)
            } else if let minor = raw.minor, minor >= 0, let scale = raw.scale, scale >= 0,
                      let currency = raw.currency, currency.count == 3, currency.allSatisfy({ ("A"..."Z").contains($0) }),
                      let text = raw.text.map({ CallNames.shownText($0) }), !text.isEmpty {
                moves = Moves(read: true, text: text)
            } else {
                moves = Moves(read: false, text: nil)
            }
        } else if sent(.moves) {
            moves = Moves(read: false, text: nil)
        } else {
            moves = nil
        }
    }
}

/// The person's answer to a held call, as KIFF names it.
enum Answer: String {
    case approveOnce = "approve-once"
    case reject
    case changeCard = "change-card"

    /// Whether the answer gives the taf authority it didn't have. Only a refusal doesn't.
    var grants: Bool { self != .reject }
}

extension KIFFMessage {
    /// What is signed to answer a held call: `kiff.answer.v1`, one field per line. An absent
    /// next step or note is an empty line. A held purchase adds one more line, its case's
    /// `purchase:<case_id>:<version>:<digest>` (tafs's `contracts/purchase.json`, `answer`).
    static func answer(tenant: String, callID: String, answer: Answer, nextStep: String?, noteHash: String = "",
                       accountingVersion: Int, signedAt: String, purchase: Purchase.Binding? = nil) -> String {
        (["kiff.answer.v1", tenant, callID, answer.rawValue, nextStep ?? "", noteHash, String(accountingVersion), signedAt]
            + (purchase.map { [$0.signedLine] } ?? []))
            .joined(separator: "\n")
    }
}

/// How an answer that grants authority is signed on this computer.
enum ApprovalRoute: Equatable {
    /// By this Mac's approval key, behind Touch ID.
    case touchID
    /// On the phone, or by a passkey: this Mac has no approval key.
    case phoneOrPasskey
    /// By the person's USB security key, registered through this Mac's pairing, sent as
    /// `KIFF-Passkey-Assertion` (`PasskeyApprover`): macOS 12's route, as these Macs have no Touch ID.
    /// Given by `ApprovalRoute.of(_:securityKey:)` for a passkey session whose security key goes with this Mac.
    case passkey

    /// Account, under Your account's sign-in: where this Mac's approvals are signed. Only the security key's
    /// route signs them here ("Your answers are signed on this {device}."); every other Mac
    /// approves on the phone ("Your approvals are signed on your phone."), as a computer that only
    /// views.
    var howItWorksKey: String {
        self == .passkey ? "sign_in.every_action_taf_takes_goes" : "sign_in.every_action_taf_takes_goes_view"
    }

    static func of(_ means: ApprovalMeans) -> ApprovalRoute {
        switch means {
        case .key: return .touchID
        case .passkey: return .phoneOrPasskey
        }
    }
}

extension AccountClient {
    /// The calls waiting for the person's answer. Each is read on its own, as the iPad's `heldRead`: one of a shape this
    /// Mac doesn't read is left out, never the others, so Needs you never loses every call KIFF holds to one. Only a body
    /// that isn't KIFF's list throws.
    func heldCalls() async throws -> [HeldCall] { try await heldCallsRead().calls }

    /// The calls waiting for the person's answer, and how many of KIFF's held calls didn't read, which Needs you says
    /// (`needs_you.held_unread`): a call left out is never silent.
    func heldCallsRead() async throws -> (calls: [HeldCall], unread: Int) {
        try heldRead(try await send("GET", "/v1/me/card-exceptions?status=held"))
    }

    /// KIFF's held list, and how many of its calls didn't read (`unread`), so a call left out can be counted.
    func heldRead(_ body: Data) throws -> (calls: [HeldCall], unread: Int) {
        struct One: Decodable {
            let call: HeldCall?
            init(from decoder: Decoder) throws { call = try? HeldCall(from: decoder) }
        }
        struct Answer: Decodable { let exceptions: [One] }
        let answer: Answer = try read(HeldCall.argumentsApart(body))
        let calls = HeldCall.withArguments(answer.exceptions.map(\.call), from: body)
        return (calls, answer.exceptions.count - calls.count)
    }

    /// Refuses a held call, signed by the device key over the hold as the person saw it.
    /// A refusal takes authority away, so it needs no approval key: any signed-in Mac may
    /// refuse. `nextStep` must be one of the call's own next steps. `confirm` runs just before
    /// the key signs, as the iPad's `signer.sign(_:reason:)` asks for the owner there: when it
    /// throws, nothing is signed or sent, and its error comes back as `Unconfirmed`.
    func refuse(_ call: HeldCall, nextStep: String? = nil, at date: Date = Date(),
                confirm: () async throws -> Void = {}) async throws {
        guard let signMessage else { throw KIFFError.refused(status: 0, code: "no_device_key") }
        guard let version = call.accountingVersion else { throw KIFFError.refused(status: 0, code: "no_accounting_version") }
        // A purchase is refused for its case, even when its words don't read; with no case that reads, nothing is signed.
        guard !call.purchaseUnreadable || call.purchaseBinding != nil else { throw KIFFError.refused(status: 0, code: "purchase_unreadable") }
        if let nextStep, !call.nextSteps.contains(nextStep) { throw KIFFError.refused(status: 0, code: "not_a_next_step") }
        do { try await confirm() } catch { throw Unconfirmed(error: error) }
        let signedAt = KIFFMessage.time(date)
        let message = KIFFMessage.answer(tenant: session.tenant, callID: call.id, answer: .reject, nextStep: nextStep,
                                         accountingVersion: version, signedAt: signedAt, purchase: call.purchaseBinding)
        struct Signature: Encodable { let signed_at: String; let value: String }
        struct Body: Encodable { let next_step: String?; let signature: Signature }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let body = try encoder.encode(Body(next_step: nextStep, signature: Signature(signed_at: signedAt, value: try signMessage(message))))
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        let id = call.id.addingPercentEncoding(withAllowedCharacters: allowed) ?? call.id
        _ = try await send("POST", "/v1/me/card-exceptions/\(id)/reject", body: body)
    }
}

/// The owner didn't confirm an answer before the device key signed it: nothing was signed or
/// sent. `error` is the prompt's own, to tell a closed prompt from a failed one.
struct Unconfirmed: Error {
    let error: Error
}
