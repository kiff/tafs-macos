import Foundation

/// What came of a taf's job the last time it ran, as Home's own answer carries it (`last_result {session, at, status, line, error}`,
/// kiff/tafs#4215): its report's first line, or why it stopped, in the reader's language. With it the Overview asks for no taf's runs
/// one by one. Each way it can end says its own thing: not run, a line, why it stopped, or only when it ran.
enum HomeLastResult: Equatable {
    /// tafs cloud says its job hasn't run yet (`null`): never the same as saying nothing.
    case notRun
    /// The last run: its report's first line, else why it stopped, else only when it started.
    case ran(at: Date?, line: String?, error: String?)

    private struct Raw: Decodable {
        let at: Date?; let line: String?; let error: String?
        enum CodingKeys: String, CodingKey { case at, line, error }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            at = (try? c.decodeIfPresent(Date.self, forKey: .at)) ?? nil
            line = (try? c.decodeIfPresent(String.self, forKey: .line)) ?? nil
            error = (try? c.decodeIfPresent(String.self, forKey: .error)) ?? nil
        }
    }

    /// A taf's, from its row of Home: nil where Home doesn't carry it, or carries something this app can't read, so the Overview
    /// reads its runs as before; never "Nothing yet" for an answer that didn't come.
    static func read<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> HomeLastResult? {
        guard c.contains(key) else { return nil }
        if (try? c.decodeNil(forKey: key)) == true { return .notRun }
        guard let raw = (try? c.decodeIfPresent(Raw.self, forKey: key)) ?? nil else { return nil }
        func shown(_ s: String?) -> String? {
            guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, !HeldCall.showsNothing(t) else { return nil }
            return t
        }
        return .ran(at: raw.at, line: shown(raw.line), error: shown(raw.error))
    }

    /// The Overview's Last result: what it said, else why it stopped, else when it ran; "Nothing yet" only where tafs cloud says it
    /// hasn't run, and "–" for a run that says nothing at all.
    func words(_ words: Words, time: (Date) -> String) -> String {
        switch self {
        case .notRun: return words("overview.nothing_yet")
        case .ran(_, let line?, _): return line
        case .ran(_, nil, let error?): return error
        case .ran(let at?, nil, nil): return words("people.last_ran", ["time": time(at)])
        case .ran(nil, nil, nil): return "–"
        }
    }
}
