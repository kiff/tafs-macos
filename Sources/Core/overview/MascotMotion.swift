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

/// The body's own motion (kiff/tafs `vectors/mascot-motion.json` `body`, `scripts/mascot_body.py`): each state's body still
/// is moved, scaled and turned about its pivot, as a function of the time since the state began, at the screen's own rate.
/// The iPhone's `MascotBody`, number for number; plain `Double`s, so Core builds where there's no CoreGraphics.
enum MascotBody {
    struct Pose: Equatable { var dx = 0.0, dy = 0.0, sx = 1.0, sy = 1.0, rot = 0.0 }
    /// The drawings' own width, in which the amplitudes were set.
    static let units = 1024.0
    /// Idle plays three 3.2 s breaths, ending at rest; Success plays its 2 s loop once. Both then show their still.
    static let idleEnds = 9.6, successEnds = 2.0

    /// Each state's pivot, the bottom centre of its body, as fractions of the still's width and height.
    static func pivot(_ state: MascotState) -> (x: Double, y: Double) {
        switch state {
        case .idle: return (478 / units, 857 / units)
        case .calling: return (461 / units, 857 / units)
        case .working: return (461 / units, 858 / units)
        case .needsYou: return (511 / units, 857 / units)
        case .success: return (511 / units, 933 / units)
        }
    }

    private static func bump(_ q: Double) -> Double { sin(q * .pi) }

    /// The state's pose `s` seconds after it began: `dx`, `dy` as fractions of the drawn width (y down), `sx`, `sy` and
    /// `rot` (radians, clockwise) about the pivot.
    static func pose(_ state: MascotState, _ s: Double) -> Pose {
        switch state {
        case .idle:
            let b = sin(s * 2 * .pi / 3.2)
            return Pose(dx: 0, dy: -8 * (1 - cos(s * 2 * .pi / 3.2)) / units, sx: 1 + 0.015 * b, sy: 1 - 0.015 * b,
                        rot: 0.02 * sin(s * 2 * .pi / 6.4))
        case .calling:
            let h = bump(s.truncatingRemainder(dividingBy: 1.2) / 1.2)
            return Pose(dx: 0, dy: -26 * h / units, sx: 1 - 0.03 * h, sy: 1 + 0.03 * h, rot: 0.05 * sin(s * 2 * .pi / 2.4))
        case .working:
            let w = sin(s * 2 * .pi / 0.7)
            return Pose(dx: 8 * w / units, dy: 0, sx: 1, sy: 1, rot: 0.07 * w)
        case .needsYou:
            let p = s.truncatingRemainder(dividingBy: 1.6) / 1.6
            var pose = Pose()
            if p < 0.12 { let k = bump(p / 0.12); pose.sx = 1 + 0.06 * k; pose.sy = 1 - 0.06 * k }
            else if p < 0.5 { let k = bump((p - 0.12) / 0.38); pose.dy = -60 * k / units; pose.sx = 1 - 0.03 * k; pose.sy = 1 + 0.03 * k }
            else if p < 0.6 { let k = bump((p - 0.5) / 0.1); pose.sx = 1 + 0.05 * k; pose.sy = 1 - 0.05 * k }
            return pose
        case .success:
            let p = s.truncatingRemainder(dividingBy: 2) / 2
            var pose = Pose()
            if p < 0.1 { let k = bump(p / 0.1); pose.sx = 1 + 0.08 * k; pose.sy = 1 - 0.08 * k }
            else if p < 0.55 {
                let q = (p - 0.1) / 0.45, k = bump(q)
                pose.dy = -120 * k / units; pose.sx = 1 - 0.05 * k; pose.sy = 1 + 0.05 * k; pose.rot = 0.12 * sin(q * 2 * .pi)
            } else if p < 0.68 { let k = bump((p - 0.55) / 0.13); pose.sx = 1 + 0.1 * k; pose.sy = 1 - 0.1 * k }
            return pose
        }
    }

    /// Whether the body still moves `s` seconds in: Idle and Success end on their still, the others loop.
    static func moves(_ state: MascotState, _ s: Double) -> Bool {
        switch state {
        case .idle: return s < idleEnds
        case .success: return s < successEnds
        default: return true
        }
    }
}
