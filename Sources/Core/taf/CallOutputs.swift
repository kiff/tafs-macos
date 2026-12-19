import Foundation

/// One of this Mac's sound outputs, as the call screen's Audio lists it (work#907's frame, as the iPhone's): its name as
/// the system gives it, never translated, and what it is, for its icon.
struct CallOutput: Equatable, Identifiable {
    enum Kind: Equatable {
        case builtIn, headphones, bluetooth, airPlay, display, other
    }

    let id: UInt32
    /// The system's own name, as it comes: a device's name is the device's, not ours.
    let name: String
    let kind: Kind

    /// The name as drawn: without direction characters of its own, so none can turn the button's line around.
    var drawnName: String { Words.withoutDirection(name).trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The icon, by what the output is.
    var symbol: String {
        switch kind {
        case .builtIn, .other: return "speaker.wave.2.fill"
        case .headphones, .bluetooth: return "headphones"
        case .airPlay: return "airplayaudio"
        case .display: return "tv"
        }
    }
}

/// The outputs a call may play on and the one it plays on: what the call screen's Audio draws and what its click does.
struct CallOutputs: Equatable {
    var all: [CallOutput]
    /// The output the call plays on now; nil where it can't tell.
    var current: UInt32?

    static let none = CallOutputs(all: [], current: nil)

    /// What a click on Audio does.
    enum Click: Equatable {
        /// One output, or none to pick from: `voice.call.only_output` shows under the buttons for a few seconds.
        case alone
        /// More than one: the list opens, the current one ticked.
        case list
    }

    var click: Click { all.count > 1 ? .list : .alone }

    /// The output in use, when it's listed.
    var inUse: CallOutput? { all.first { $0.id == current } }

    /// The button's name: the output in use, by its own name; nil when it has none that draws, and the button says Audio.
    var label: String? {
        guard let name = inUse?.drawnName, !name.isEmpty else { return nil }
        return name
    }

    /// The button's icon: the output in use's, else a speaker's.
    var symbol: String { inUse?.symbol ?? "speaker.wave.2.fill" }

    /// Whether the output the call was put on reads as gone from one raw read of the system's devices: every device id,
    /// with no per-device filter, so a device whose own properties fail to read still counts as there. A read that failed
    /// (nil) or lists nothing is no evidence, never every output gone.
    static func gone(picked: UInt32?, present: [UInt32]?) -> Bool {
        guard let picked, let present, !present.isEmpty else { return false }
        return !present.contains(picked)
    }

    /// The output a call goes on when the one it was put on is gone (unplugged, switched off): the system's default, only
    /// when two raw reads, the second a moment after the first, both say so. A blip (a Bluetooth headset changing profile,
    /// a device back within the wait) or a failed read leaves the call where it is, so a headset call never moves to the
    /// speakers on a bad read.
    static func fallback(picked: UInt32?, first: [UInt32]?, confirmed: [UInt32]?, systemDefault: UInt32?) -> UInt32? {
        guard gone(picked: picked, present: first), gone(picked: picked, present: confirmed) else { return nil }
        return systemDefault
    }

    /// How long a picked output must stay gone before the call moves off it.
    static let goneFor: UInt64 = 1_500_000_000
}
