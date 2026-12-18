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

    /// tafs cloud's rule (kiff/tafs `docs/api.md`, Home's `work`): while `work.attention` is true, the taf's status is
    /// `work.line`, as served, with no state chip of the app's ("Ready", "Running", "Working") and no next run, so no
    /// screen says a taf is ready or running when it can't reach its app. Nil while it isn't, or with no line to draw.
    /// The Overview's Now, the sidebar's row and the taf's head all read it here, so they can't differ.
    static func attentionLine(attention: Bool, workLine: String?) -> String? {
        guard attention, let line = workLine, !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return CallNames.visible(line)
    }

    static func head(state: String, attention: Bool, workStatus: String?, workLine: String?) -> Head? {
        // Flagged by tafs cloud: its line, never a chip; none drawn with no line.
        if attention { return attentionLine(attention: attention, workLine: workLine).map(Head.line) }
        if state == "working", let status = workStatus, status != "working" {
            if let line = workLine?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty { return .line(line) }
            return .chip(key: "taf.state.ready", tone: .soft)
        }
        return chip(state: state, attention: attention).map { .chip(key: $0.key, tone: $0.tone) }
    }
}
