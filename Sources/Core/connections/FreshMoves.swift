import Foundation

/// One connection a fresh sign-in brings back, as planque serves it (`fresh_moves` on a grant): its id, and its taf's name
/// ("" for none). Read leniently: an entry with no id is no connection, and a list with one never fails its grant.
struct FreshMove: Decodable, Equatable {
    var id = ""
    var taf = ""
    enum CodingKeys: String, CodingKey { case id, taf }
    init(id: String, taf: String) { self.id = id; self.taf = taf }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = ((try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil) ?? ""
        taf = ((try? c.decodeIfPresent(String.self, forKey: .taf)) ?? nil) ?? ""
    }
}

/// The hash a fresh sign-in's yes names (`with_sha256`) of the list of connections it brings back, as the phones work it
/// out: SHA-256, lower-case hex, of each connection's id, a tab, its taf's name and a line break, in the list's order, as
/// UTF-8. planque works the same out of the list it would move, and refuses a yes over another (`fresh_list_changed`); the
/// shared cases are `vectors/fresh-moves.json`.
enum FreshMoves {
    /// Core has no hash of its own: the app hands it in (`sha256`), as for a commerce approval's words.
    static func sha256(_ moves: [FreshMove], sha256: (Data) -> Data) -> String {
        let text = moves.map { $0.id + "\t" + $0.taf + "\n" }.joined()
        return sha256(Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
