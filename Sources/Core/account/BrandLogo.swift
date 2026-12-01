import Foundation

/// The brand kit's logo (kiff/tafs docs/api.md, `POST /v1/brand/logo` and `GET /v1/brand/logo/{sha256}`): a PNG or a JPEG
/// sent as base64, which tafs cloud draws again as a PNG and names by its SHA-256. The Mac reads a logo only from the
/// path its signed hash makes, never from a `url` sent beside it, and keeps it only when its bytes hash to that value.
enum BrandLogo {
    /// tafs cloud's route for a logo: `/v1/brand/logo/` and its SHA-256 as 64 lowercase hex digits; nil for any other
    /// value, so nothing taken from an answer becomes a path.
    static func path(_ sha256: String) -> String? {
        isHash(sha256) ? "/v1/brand/logo/\(sha256)" : nil
    }

    /// Whether a value is a SHA-256 as tafs cloud writes one: 64 lowercase hex digits.
    static func isHash(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }

    /// Whether these bytes are the logo named by `sha256`.
    static func matches(_ data: Data, sha256 expected: String, sha256 hash: (Data) -> Data) -> Bool {
        hash(data).map { String(format: "%02x", $0) }.joined() == expected
    }
}

extension CloudClient {
    /// The logo named by `sha256`, read from its own path only, and kept only when its bytes hash to it; nil otherwise.
    func brandLogo(_ sha256: String, hash: (Data) -> Data) async throws -> Data? {
        guard let path = BrandLogo.path(sha256) else { return nil }
        let data = try await read(path)
        return BrandLogo.matches(data, sha256: sha256, sha256: hash) ? data : nil
    }

    /// Uploads a picked PNG or JPEG (`POST /v1/brand/logo`, as base64) and answers the SHA-256 tafs cloud gave the logo
    /// it drew again. A logo it refuses throws `CloudRefusal`, with its words (`brand_logo_*`); an answer without a
    /// hash in tafs cloud's form is unreadable, so nothing else becomes the kit's logo.
    func uploadBrandLogo(_ data: Data) async throws -> String {
        let answer = try await post("/v1/brand/logo", ["data": data.base64EncodedString()])
        guard let sha = (try? JCS.parse(answer))?["sha256"]?.string, BrandLogo.isHash(sha) else { throw KIFFError.unreadable }
        return sha
    }
}
