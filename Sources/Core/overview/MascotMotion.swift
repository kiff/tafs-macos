import Foundation

/// How the mascot moves, as tafs cloud serves it on Home (`look.mascot_motion`): `simple` (each state's picture moved by the
/// app's own animation code, the default), `rich` (moving pictures, on top of simple) or `still`. Anything else, or
/// nothing, is `simple`. Reduce Motion on this Mac is always `still`, whatever this says (`shown(reduceMotion:)`).
enum MascotMotion: String, Equatable {
    case simple, rich, still

    init(served: String?) {
        let value = served?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        self = MascotMotion(rawValue: value) ?? .simple
    }

    /// What's drawn: `still` under Reduce Motion. `rich` isn't built on the Mac, so it moves as `simple`, its floor.
    func shown(reduceMotion: Bool) -> MascotMotion {
        if reduceMotion { return .still }
        return self == .still ? .still : .simple
    }
}

/// The mascot's states, each its own picture (`mascot-<state>`): what a taf is doing, or the call.
enum MascotState: String, CaseIterable {
    case idle, calling, working, needsYou = "needs-you", success
}

/// `simple`'s timing, the values every app shares (to be read from a shared vector once there is one). Only one picture's
/// position, scale and opacity move, on the system's compositor; sizes are by the drawn face.
enum MascotTiming {
    static let floatPeriod = 4.0
    static let idleSettleLoops = 3
    static let breatheScale = 1.03
    static let ringFrom = 0.9, ringTo = 1.25, ringOpacity = 0.55, ringPeriod = 1.6, ringStagger = 0.8, rings = 2
    static let dots = 6, dotsTurn = 2.4, dotsRadius = 0.52
    static let glowFrom = 0.25, glowTo = 0.5, glowPeriod = 3.0
    static let bounceDuration = 0.7

    /// The drawn face in each frame: 46 points in the 56-point button, 200 in the 220-point call. Every size below is by the
    /// drawn face, not the frame.
    static let buttonFrame = 56.0, buttonFace = 46.0, callFrame = 220.0, callFace = 200.0

    /// The float's height for a face `drawn` points wide: 3 at 46, 8 at 200, in proportion between.
    /// Below 46 it's in proportion to 3 at 46, and above 200 to 8 at 200.
    static func floatPoints(_ drawn: Double) -> Double {
        if drawn < buttonFace { return 3 * drawn / buttonFace }
        if drawn > callFace { return 8 * drawn / callFace }
        return 3 + (drawn - buttonFace) * (8 - 3) / (callFace - buttonFace)
    }
    /// The bounce's height: 14 at the call's 200-point face, in proportion.
    static func bouncePoints(_ drawn: Double) -> Double { 14 * drawn / callFace }
    /// A dot's size: 6 at the call's face, in proportion, never under 2.
    static func dotPoints(_ drawn: Double) -> Double { max(2, 6 * drawn / callFace) }
}
