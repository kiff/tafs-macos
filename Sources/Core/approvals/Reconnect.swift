import Foundation

/// An app a taf uses whose sign-in ended, as Home lists it for Needs you (`reconnects` on `GET /v1/home?can=reconnect`):
/// the brief's urgent "Sign in again" with its own row, as the iPhone's and Android's. Every word is tafs cloud's; one that
/// doesn't read whole is left out, never the list with it.
struct Reconnect: Decodable, Equatable, Identifiable {
    /// The brief decision's own id (`connection:<taf>:<vendor>`).
    let id: String
    let tafID: String
    let tafName: String
    let vendor: String
    /// The Connect apps entry its sign-in starts from; nil when tafs cloud names none.
    let entry: String?
    /// This taf's own signed-out connection, the one Sign in again starts; nil when tafs cloud names none, and then no Sign
    /// in again is started (`SignInAgain.opens`).
    let grant: String?
    let title: String
    let line: String
    let signIn: String

    enum CodingKeys: String, CodingKey { case kind, id, taf, vendor, entry, grant, words }
    enum TafKeys: String, CodingKey { case id, name }
    enum WordKeys: String, CodingKey { case title, line, signIn = "sign_in" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(String.self, forKey: .kind) == "reconnect" else {
            throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "not a reconnect")
        }
        id = try Self.text(c, .id)
        let taf = try c.nestedContainer(keyedBy: TafKeys.self, forKey: .taf)
        tafID = try Self.text(taf, .id)
        tafName = try Self.text(taf, .name)
        vendor = try Self.text(c, .vendor)
        let raw = (try? c.decodeIfPresent(String.self, forKey: .entry)) ?? nil
        entry = raw.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let named = (try? c.decodeIfPresent(String.self, forKey: .grant)) ?? nil
        grant = named.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let w = try c.nestedContainer(keyedBy: WordKeys.self, forKey: .words)
        title = try Self.text(w, .title)
        line = try Self.text(w, .line)
        signIn = try Self.text(w, .signIn)
    }

    /// A line that's text and not blank, else the item doesn't read.
    private static func text<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> String {
        let s = try c.decode(String.self, forKey: key)
        guard !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "blank")
        }
        return s
    }

    /// Home's reconnects, each read on its own.
    /// Each once, by its id (the first served), so one connection is never two rows.
    static func listed<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [Reconnect] {
        var seen = Set<String>()
        return (((try? c.decodeIfPresent([LenientReconnect].self, forKey: key)) ?? nil) ?? []).compactMap(\.item)
            .filter { seen.insert($0.id).inserted }
    }
}

/// One of Home's reconnects, read without failing the list.
private struct LenientReconnect: Decodable {
    let item: Reconnect?
    init(from decoder: Decoder) throws { item = try? Reconnect(from: decoder) }
}
