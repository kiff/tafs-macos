import Foundation

/// What tafs cloud last served on Home for every account's look (`look.mascot_motion`): `simple` until the first read.
/// The mascot moves by itself (the shared body motion) only with `rich`; otherwise Talk's face floats and the call draws
/// its still, as before the body motion.
enum ServedLook {
    static var motion: MascotMotion = .simple
}
