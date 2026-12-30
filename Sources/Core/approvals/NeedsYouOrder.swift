import Foundation

/// Where a part of Needs you stands in Home's answer: the name of its list (or `kiff_held` for KIFF's held calls), and its id there.
struct NeedsYouRef: Hashable, Decodable {
    let list: String
    let id: String
}

/// Needs you's one order, as tafs cloud makes it for every app (`needs_you_order` on Home, docs/api.md): each part that waits, by its
/// list and id, newest first by when it began to wait. The page draws its cards in that order and sorts nothing itself; tafs cloud
/// leaves the order out while a part couldn't be read, and the page then keeps its own order, as before (as Windows' `NeedsYouOrder`).
enum NeedsYouOrder {
    /// KIFF's held calls, as the order names them.
    static let kiffHeld = "kiff_held"

    /// One part of the order, read on its own: none where its list or its id doesn't read.
    private struct Lenient: Decodable {
        let ref: NeedsYouRef?
        init(from decoder: Decoder) throws {
            guard let r = try? NeedsYouRef(from: decoder) else { ref = nil; return }
            let list = r.list.trimmingCharacters(in: .whitespaces), id = r.id.trimmingCharacters(in: .whitespaces)
            ref = list.isEmpty || id.isEmpty ? nil : NeedsYouRef(list: list, id: id)
        }
    }

    /// Home's order, each part once by its list and id: nil where Home sends none or something of another shape, so the page keeps its
    /// own order; an entry that doesn't read is left out alone.
    static func read<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [NeedsYouRef]? {
        guard let all = (try? c.decodeIfPresent([Lenient].self, forKey: key)) ?? nil else { return nil }
        var seen = Set<NeedsYouRef>()
        return all.compactMap(\.ref).filter { seen.insert($0).inserted }
    }

    /// The page's cards in Home's order: first what the order never names and is KIFF's newest ("Did this happen?", a held call
    /// KIFF lists before the order names it), then each part the order names, in its place (a card standing for several parts, such
    /// as a taf's door row, at its first), then what the page draws that the order doesn't name, in the page's own order. With no
    /// order, the page's own order stands. Nothing drawn is dropped, and nothing is drawn twice.
    static func arrange<T>(_ order: [NeedsYouRef]?, _ drawn: [(refs: [NeedsYouRef], newest: Bool, item: T)]) -> [T] {
        guard let order else { return drawn.map(\.item) }
        var place: [NeedsYouRef: Int] = [:]
        for (i, r) in order.enumerated() where place[r] == nil { place[r] = i }
        func at(_ d: (refs: [NeedsYouRef], newest: Bool, item: T)) -> Int? { d.refs.compactMap { place[$0] }.min() }
        let first = drawn.filter { at($0) == nil && $0.newest }
        let placed = drawn.enumerated().compactMap { i, d in at(d).map { (at: $0, i: i, item: d.item) } }
            .sorted { ($0.at, $0.i) < ($1.at, $1.i) }.map(\.item)
        let rest = drawn.filter { at($0) == nil && !$0.newest }
        return first.map(\.item) + placed + rest.map(\.item)
    }
}
