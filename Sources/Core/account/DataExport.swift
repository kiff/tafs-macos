import Foundation

/// Download my data (kiff/tafs `docs/data.md`, `design/download-my-data-mockup`), as the iPhone's
/// `TafsCloud.DataExport`: one .zip of what tafs, KIFF and planque keep about the person, built by tafs cloud
/// after the click and kept 24 hours for them alone. `GET` reads its state; `POST` starts it.
struct DataExport: Equatable {
    enum Status: String { case none, preparing, ready, failed }
    var status: Status
    var at: String? = nil
    /// The zip's size in bytes, once ready.
    var size: Int? = nil
    /// A minute's link for this person's session alone, once ready: read again for each Save or Share.
    var url: URL? = nil

    /// The network failures where nothing was sent: no connection, no address, no way to the host. A timeout or a
    /// connection lost midway may come after tafs cloud has the start, so they aren't here.
    static let neverSent: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
                                                .dataNotAllowed, .internationalRoamingOff, .secureConnectionFailed]

    /// What a Download my data tap that didn't start says, when tafs cloud gave no words of its own: where nothing was sent,
    /// the shared offline line (nothing is being prepared or failed); a timeout or a connection lost midway, nil: the start
    /// may have reached tafs cloud, so the state is read again first; anything else, that the data couldn't be prepared.
    static func startFailedKey(_ error: Error) -> String? {
        guard let e = error as? URLError else { return "export.download_failed" }
        if neverSent.contains(e.code) { return "error.offline" }
        if e.code == .timedOut || e.code == .networkConnectionLost { return nil }
        return "export.download_failed"
    }

    /// What a refused start says when tafs cloud sent no words: a session it no longer takes (401) or a right the person
    /// hasn't (403) says so, plainly, in the person's language; anything else, that the data couldn't be prepared.
    /// What Save or Share says when the read at its click fails, as the iPhone's `exportTapWords`: a refusal's plain line
    /// for 401 and 403 (tafs cloud's own words come first, where sent); offline where nothing was sent; else on our side.
    static func tapFailedKey(_ error: Error) -> String {
        if case KIFFError.refused(status: let status, code: _) = error, status == 401 || status == 403 { return StepRefusal.plainKey(status: status) }
        if let refused = error as? CloudRefusal, refused.status == 401 || refused.status == 403 { return StepRefusal.plainKey(status: refused.status) }
        if let e = error as? URLError, neverSent.contains(e.code) { return "error.offline" }
        return "error.ours"
    }

    static func refusedKey(status: Int) -> String {
        status == 401 || status == 403 ? StepRefusal.plainKey(status: status) : "export.download_failed"
    }

    /// Read leniently: an unknown status is none, and ready counts only with an https link (else it reads failed, so the
    /// person can start again rather than wait on a link that won't come). A size that isn't a whole number, or is below
    /// zero, is left out, as Android's: the line then reads "Ready" with no size.
    static func read(_ data: Data) -> DataExport {
        struct Lenient: Decodable {
            let status: String?, at: String?, size: Int?, url: String?
            enum CodingKeys: String, CodingKey { case status, at, size, url }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil
                at = (try? c.decodeIfPresent(String.self, forKey: .at)) ?? nil
                size = (try? c.decodeIfPresent(Int.self, forKey: .size)) ?? nil
                url = (try? c.decodeIfPresent(String.self, forKey: .url)) ?? nil
            }
        }
        guard let o = try? JSONDecoder().decode(Lenient.self, from: data) else { return DataExport(status: .none) }
        let status = o.status.flatMap(Status.init(rawValue:)) ?? .none
        guard status == .ready else { return DataExport(status: status, at: o.at) }
        // https to a host, and no user or password in the link: tafs cloud refuses one too; nothing here sends one on.
        guard let s = o.url, let url = URL(string: s), url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
            return DataExport(status: .failed, at: o.at)
        }
        return DataExport(status: .ready, at: o.at, size: o.size.flatMap { $0 >= 0 ? $0 : nil }, url: url)
    }

    /// The ready line: "Ready · {size}" with the size as the Mac draws it, or, with no usable size, the same line with the
    /// size left out and its separator trimmed, so it reads "Ready" as on Android, Linux and Windows, never a dangling "·".
    static func readyLine(size: String?, words: Words) -> String {
        guard let size, !size.isEmpty else {
            return words.line("export.download_ready", ["size": ""]).trimmingCharacters(in: CharacterSet(charactersIn: " \u{00A0}\u{00B7}"))
        }
        return words.line("export.download_ready", ["size": size])
    }

    /// The zip's day for its name: the day of the click that made it (tafs cloud's `at`), else today, in the Mac's zone.
    static func day(_ at: String?, now: Date = Date(), zone: TimeZone = .current) -> String {
        // tafs cloud sends milliseconds (`2026-12-13T23:30:00.000Z`): read with fractions first, then without, as
        // `Account.swift` reads times. A default formatter takes no fraction, and the zip got the save's day.
        let fraction = ISO8601DateFormatter()
        fraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let when = at.flatMap { fraction.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) } ?? now
        return ISO8601DateFormatter.string(from: when, timeZone: zone, formatOptions: [.withFullDate])
    }

    /// The zip's file name, as the iPhone's and Android's.
    static func fileName(_ at: String?, now: Date = Date(), zone: TimeZone = .current) -> String {
        "tafs-data-\(day(at, now: now, zone: zone)).zip"
    }

    static let path = "/v1/me/data-export"

    /// KIFF's whole-account export, for an admin (`account.export`) only, as the iPhone's and Android's: this Mac's
    /// device-key signature over exactly `GET /v1/me/export` with an empty body (`kiff.request.v1`), as `t=…,v1=…`, with
    /// no Touch ID: exporting approves nothing, as planque's read proofs. tafs cloud passes it to KIFF as it came; this Mac
    /// never calls KIFF's export itself. A view-only session signs it too: KIFF takes a signed export from one on purpose
    /// (cloud#644), since exporting approves nothing, as it signs planque's read proofs. Nil for a member, a Mac with no
    /// device key, or a key that can't sign: KIFF's account part is then left out, and the zip's README says so.
    static let kiffExportPath = "/v1/me/export"
    static func kiffExportSignature(admin: Bool, sign: ((HTTPRequest) throws -> String)?) -> String? {
        guard admin, let sign else { return nil }
        return try? sign(HTTPRequest(method: "GET", path: kiffExportPath, headers: [:], body: Data()))
    }
}

extension CloudClient {
    /// The person's download as tafs cloud keeps it; nil where it's off (404 `data_export_off`, or a tafs cloud from
    /// before it), so the Mac keeps Export my chats.
    func dataExport() async throws -> DataExport? {
        do {
            return DataExport.read(try await read(DataExport.path))
        } catch KIFFError.refused(status: 404, code: _) {
            return nil
        }
    }

    /// Starts it, or answers the one already preparing. `mine` and `account` are this Mac's device-key proofs for
    /// planque's own export reads (`account` only for an admin); without `mine`, planque's part is left out and the
    /// zip's README says so. `kiff` is this Mac's signature over KIFF's whole-account export, for an admin only
    /// (`DataExport.kiffExportSignature`), sent as `kiff_signature`; left out when there's none.
    func startDataExport(mine: String?, account: String?, kiff: String? = nil) async throws -> DataExport? {
        struct Signatures: Encodable { let mine: String?; let account: String? }
        struct Start: Encodable { let planque_signatures: Signatures?; let kiff_signature: String? }
        let signatures = mine == nil && account == nil ? nil : Signatures(mine: mine, account: account)
        do {
            return DataExport.read(try await post(DataExport.path, body: Start(planque_signatures: signatures, kiff_signature: kiff)))
        } catch let refusal as CloudRefusal where refusal.status == 404 {
            return nil
        }
    }
}

extension PlanqueClient {
    /// Download my data's proofs for planque's own export reads, signed by the device key, which tafs cloud passes on
    /// once, as the iPhone's `exportProofs`: the person's own (`export/mine`), and the account's (`export`) only for an
    /// admin (KIFF's `account.export`).
    func exportProofs(account: Bool, signedBy sign: (String) throws -> String) async throws -> (mine: String, account: String?) {
        guard let tenant else { throw PlanqueError.notSigning }
        let base = "/v1/accounts/\(CloudClient.escaped(tenant))/export"
        let mine = try await readProof(base + "/mine", signedBy: sign)
        return (mine, account ? try await readProof(base, signedBy: sign) : nil)
    }
}
