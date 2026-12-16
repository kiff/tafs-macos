import Combine

/// The pairing part's tests that need a Mac.
let pairingMacTests: [Test] = pairingSigningTests + pairingModelTests + pairingQRTests + pairingFreshKeyTests + pairingKeychainTests + pairingSecurityKeyMacTests + pairingKeyScreenTests + pairingSignInScreenTests + pairingAppSignInMacTests + pairingOnboardingScreenTests + pairingTraceparentMacTests
