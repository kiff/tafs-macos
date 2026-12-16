import Foundation

/// A taf's state as the iPad's chip says it, beside its name on its page: tafs cloud's word
/// for where it stands, through the shared lines, and the chip's tone.
enum TafState {
    enum Tone: Equatable { case ok, amber, no, soft }

    /// The chip for tafs cloud's `state`, or none: for a word this app doesn't know, and for a
    /// working taf that needs the person, whose Activity says what went wrong instead.
    static func chip(state: String, attention: Bool) -> (key: String, tone: Tone)? {
        switch state {
        case "working": return attention ? nil : ("taf.state.working", .ok)
        case "waiting": return ("taf.state.waiting", .amber)
        case "idle": return ("taf.state.ready", .soft)
        case "paused": return ("taf.state.paused", .soft)
        case "stopped", "revoked": return ("taf.state.stopped", .no)
        case "halted": return ("taf.state.halted", .no)
        default: return nil
        }
    }

    /// What the head shows at its right. `state` `working` says only that the taf is on: "Working" is drawn only while
    /// tafs cloud's `work.status` says a run is open; between runs it's tafs cloud's `work.line` ("Next run Thu 19:00",
    /// "Works from its chat"), as served (kiff/tafs work.ts). A list without `work.status` draws `state` as before.
    enum Head: Equatable { case chip(key: String, tone: Tone); case line(String) }

    static func head(state: String, attention: Bool, workStatus: String?, workLine: String?) -> Head? {
        if state == "working", let status = workStatus, status != "working" {
            if attention { return nil }
            if let line = workLine?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty { return .line(line) }
            return .chip(key: "taf.state.ready", tone: .soft)
        }
        return chip(state: state, attention: attention).map { .chip(key: $0.key, tone: $0.tone) }
    }
}
