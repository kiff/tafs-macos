import Foundation

/// An approval window, opened with this Mac's own security key (kiff/tafs#494; KIFF's `handlers/approval_window.go`), as the
/// iPhone opens one with its approval key: inside it, planque's routine calls (the enrolment, Sign in again) are signed by
/// the device key with the window's id (`planque.request.v2`), so planque takes them while `PLANQUE_COMPUTER_WINDOW_REQUIRED`
/// is on. KIFF opens one only for a session that approves with this computer's own passkey, not synced, and never for a
/// software-key computer (`security_key_each_request`): such a Mac does these from the phone
/// (`error.computer_do_on_phone`).
struct ApprovalWindow: Decodable, Equatable {
    /// KIFF's id for it (`win_…`): what planque's v2 signature names.
    let id: String
    /// When it ends (RFC 3339), at most five minutes from its opening.
    let expires: String
    /// Whether KIFF says it's open now.
    let open: Bool

    /// The least a window must have left before an enrolment runs in it: the enrolment may mint a connector key and hand
    /// it to planque, and a window that ends between the two leaves the key live in KIFF, which no device can revoke.
    static let enrolRoom: TimeInterval = 60

    /// Whether the window still has `room` seconds at `now`, by KIFF's own `expires`. An `expires` that doesn't read
    /// counts as none.
    func hasRoom(_ room: TimeInterval = ApprovalWindow.enrolRoom, now: Date = Date()) -> Bool {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        var ends = f.date(from: expires)
        if ends == nil {
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            ends = f.date(from: expires)
        }
        guard let ends else { return false }
        return ends.timeIntervalSince(now) >= room
    }
}

/// Opens an approval window with the security key: one fresh assertion over the exact `kiff.window.v1` opening, sent as
/// `POST /v1/me/window` with `KIFF-Passkey-Assertion`.
struct WindowOpener {
    static let path = "/v1/me/window"
    static let message = "kiff.window.v1"
    /// How long a window is asked for: KIFF's own cap, five minutes.
    static let seconds: TimeInterval = 300

    let transport: Transport
    let session: Session
    let approver: PasskeyApprover
    var language = "en"

    /// The opening's exact bytes: the `kiff.window.v1` message, when it ends and a fresh nonce. KIFF takes the session and
    /// the device from the signed-in session, so they're left out (`auth.OpenWindow`); no taf is named, so the window
    /// confirms no Card. A nonce is 16 to 128 characters.
    static func body(expires: String, nonce: String) -> Data {
        Data(#"{"message":"\#(message)","expires":"\#(expires)","nonce":"\#(nonce)"}"#.utf8)
    }

    /// When a window opened at `now` is asked to end, in RFC 3339 (whole seconds, UTC).
    static func expires(from now: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: now.addingTimeInterval(seconds))
    }

    /// A fresh nonce: 32 hex characters from the system's secure generator.
    static func nonce() -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &g)) }.joined()
    }

    /// Opens one: the security key is asked once (its PIN, then a touch). KIFF's refusal is its own (`KIFFError`), so a
    /// software-key Mac's `security_key_each_request` says why.
    func open(now: Date = Date(), nonce: String = WindowOpener.nonce(), pin: SecurityKeyPIN?) async throws -> ApprovalWindow {
        let body = Self.body(expires: Self.expires(from: now), nonce: nonce)
        let assertion = try await approver.approve(tenant: session.tenant, method: "POST", path: Self.path, body: body, pin: pin)
        let request = HTTPRequest(method: "POST", path: Self.path, headers: [
            "Authorization": "Bearer \(session.accessToken)", "Accept": "application/json", "Content-Type": "application/json",
            "Accept-Language": language, "User-Agent": "tafs-macos", Passkeys.headerName: assertion,
        ], body: body)
        let (status, answer) = try await transport.send(request)
        guard (200..<300).contains(status) else { throw KIFFError(status: status, body: answer) }
        struct Read: Decodable { let window: ApprovalWindow? }
        guard let window = (try? AccountClient.decoder.decode(Read.self, from: answer))?.window, window.open else {
            throw KIFFError.unreadable
        }
        return window
    }
}
