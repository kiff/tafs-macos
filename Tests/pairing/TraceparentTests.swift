import Foundation

/// A generator that answers a fixed list, then repeats its last value.
private struct Fixed: RandomNumberGenerator {
    var values: [UInt64]
    mutating func next() -> UInt64 { values.count > 1 ? values.removeFirst() : values[0] }
}

let pairingTraceparentTests: [Test] = [
    Test("a traceparent is 00, a 32-hex trace, a 16-hex span and 01, fresh each time") {
        let a = Traceparent.make(), b = Traceparent.make()
        try expect(Traceparent.isWellFormed(a), a)
        try expect(a != b, "two requests share a trace")
        let parts = a.split(separator: "-")
        try expectEqual(parts.map(\.count), [2, 32, 16, 2])
        try expect(a == a.lowercased(), "uppercase hex")
    },
    Test("an all-zero id is never sent: it's drawn again") {
        var zerosFirst = Fixed(values: Array(repeating: 0, count: 16) + [0xab])
        let value = Traceparent.make(using: &zerosFirst)
        try expect(Traceparent.isWellFormed(value), value)
        try expect(!value.contains("-" + String(repeating: "0", count: 32) + "-"), value)
    },
    Test("only the W3C shape this app sends reads as well formed") {
        let good = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
        try expect(Traceparent.isWellFormed(good))
        for bad in [
            "01-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01",
            "00-00000000000000000000000000000000-00f067aa0ba902b7-01",
            "00-4bf92f3577b34da6a3ce929d0e0e4736-0000000000000000-01",
            "00-4BF92F3577B34DA6A3CE929D0E0E4736-00f067aa0ba902b7-01",
            "00-4bf92f3577b34da6a3ce929d0e0e473-00f067aa0ba902b7-01",
            "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7",
            "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01-x",
        ] { try expect(!Traceparent.isWellFormed(bad), bad) }
    },
]
