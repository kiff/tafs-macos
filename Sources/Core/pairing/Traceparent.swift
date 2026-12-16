/// The W3C `traceparent` header each request to our own hosts carries, so one request reads as one trace across tafs
/// cloud, kiff/agents, KIFF and planque: `00-<trace>-<span>-01`, the trace 32 lowercase hex and the span 16, neither all
/// zeros. A fresh one per request, from the system's random. It's a label and never an authority: nothing authorizes,
/// deduplicates or looks anything up by it. It goes only to our own hosts (the builders allow no other), never in a URL,
/// and the app never logs it. `tracestate` and `baggage` are never sent.
enum Traceparent {
    static let header = "traceparent"

    /// A new header value.
    static func make() -> String {
        var random = SystemRandomNumberGenerator()
        return make(using: &random)
    }

    /// A new header value from `random`; an all-zero id is drawn again.
    static func make<R: RandomNumberGenerator>(using random: inout R) -> String {
        "00-\(id(bytes: 16, &random))-\(id(bytes: 8, &random))-01"
    }

    /// Whether `value` is a `traceparent` in the shape this app sends.
    static func isWellFormed(_ value: String) -> Bool {
        let parts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "00", parts[3] == "01" else { return false }
        return isID(parts[1], length: 32) && isID(parts[2], length: 16)
    }

    private static func isID(_ s: Substring, length: Int) -> Bool {
        s.count == length && s.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) } && s.contains { $0 != "0" }
    }

    private static func id<R: RandomNumberGenerator>(bytes: Int, _ random: inout R) -> String {
        while true {
            let drawn = (0..<bytes).map { _ in UInt8.random(in: 0...255, using: &random) }
            guard drawn.contains(where: { $0 != 0 }) else { continue }
            return drawn.map { byte in
                let hex = String(byte, radix: 16)
                return hex.count == 1 ? "0" + hex : hex
            }.joined()
        }
    }
}
