import Foundation

/// The person's kinds on a setup approval, sent with its confirm, as the iPhone's `KIFFClient.KindPicks`: each pick, by
/// action, and each previewed Card's digest of the lines it was shown (`kinds` and `kinds_said`, kiff/cloud k4 › the
/// setup's one approval). KIFF refuses a confirm whose digest is missing or stale (`read_again`).
struct KindPicks: Equatable {
    let kinds: [String: String]
    let kindsSaid: [String: String]

    /// A query value as KIFF's preview reads it: unreserved characters kept, the rest percent-encoded.
    static func escapedQuery(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s
    }
}

extension KeyAct {
    /// A draft's confirm with the person's kinds beside its version, in sorted keys, so what the key approves is what's
    /// sent. With no pick it's `confirmBody(version:asTrial:)`'s, exactly as before.
    static func confirmBody(version: String, kinds: KindPicks) -> Data {
        guard !kinds.kinds.isEmpty else { return confirmBody(version: version, asTrial: false) }
        struct Body: Encodable {
            let version: String
            let kinds: [String: String]
            let kindsSaid: [String: String]
            enum CodingKeys: String, CodingKey { case version, kinds, kindsSaid = "kinds_said" }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(Body(version: version, kinds: kinds.kinds, kindsSaid: kinds.kindsSaid))) ?? Data()
    }
}
