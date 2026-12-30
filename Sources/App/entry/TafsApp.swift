import AppKit
import SwiftUI

@main
struct TafsApp: App {
    #if PUSH
    /// AppKit's push registration answers, for alerts with tafs closed (`PushToken`), and closing tafs (`TafsAppDelegate`).
    @NSApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    #else
    /// Closing tafs with something waiting for the internet asks once (`TafsAppDelegate`).
    @NSApplicationDelegateAdaptor(TafsAppDelegate.self) private var appDelegate
    #endif
    /// The app's language, kept for this Mac and changed from Account › Language.
    @StateObject private var language = AppLanguage()
    @StateObject private var signIn = TafsApp.signInModel(words: Words.load())
    /// The sample, while it's open (`Sample`): one transport for the window, so the rounds it plays stay. Kept between
    /// launches (`SampleStore`, as the iPad's) and opened again at launch when no one is signed in; left with Account's
    /// Clear the sample, and forgotten by a sign-in.
    @State private var sample: SampleTransport?

    init() {
        // The launch's time, for how long the first window and the first list take.
        _ = LaunchClock.started
        // A file copy a quit or a crash left behind (`FilesModel.copiesFolder`): none is kept past its screen.
        FilesModel.clearCopies()
    }

    private var words: Words { language.words }

    var body: some Scene {
        WindowGroup {
            Group {
                if let session = signIn.session, !signIn.isPairing {
                    // Every read the window makes is watched: one KIFF or tafs cloud refuses with 401
                    // ends the session once, and sign-in opens (`SessionWatch`).
                    let watch = signIn.sessionWatch(session)
                    // The session's own key: after a pairing it is the new one.
                    SignedInView(account: AccountClient(session: session, key: signIn.key, language: words.language,
                                                        transport: WatchedTransport(inner: NetworkTransport(), watch: watch)),
                                 cloud: CloudClient(transport: WatchedTransport(inner: NetworkTransport(base: URL(string: CloudClient.base)!), watch: watch),
                                                    session: session, language: words.language),
                                 route: ApprovalRoute.of(.passkey, securityKey: securityKey != nil), streamer: NetworkLineStream(),
                                 signedOut: { signIn.signedOut() }, addThisMac: { Task { await signIn.pair() } },
                                 softwareKey: signIn.key.keyStore == "software", deviceKey: signIn.key.publicKeyDER, securityKey: securityKey,
                                 startOn: language.changedIn == session.accessToken ? .account : .overview)
                        // A new language makes every client again, so every request's
                        // Accept-Language follows; the window opens on Account, where it was chosen.
                        .id(session.accessToken + "|" + words.language)
                        .environment(\.languageChooser, language.chooser(session: session.accessToken))
                } else if let transport = sample {
                    // The sample, as the iPad's `startSample`: the same window, its clients answered by the sample in
                    // memory (`SampleTransport`), with no key, no stream and no network. Signing out of it clears it.
                    SignedInView(account: AccountClient(transport: transport, session: Sample.session, language: words.language),
                                 cloud: CloudClient(transport: transport, session: Sample.session, language: words.language),
                                 route: .phoneOrPasskey, signedOut: { transport.forget(); sample = nil }, inSample: true,
                                 playNextSample: { transport.playNext() })
                        .id("sample|" + words.language)
                } else {
                    SignInView(model: signIn, trySample: { sample = Self.sample(words) })
                }
            }
            // The sample kept from an earlier launch, as the iPad's `restore`: opened again when no one is signed in.
            .onAppear { if signIn.session == nil, sample == nil, SampleStore.standard.load() != nil { sample = Self.sample(words) } }
            // A sign-in ends the sample and forgets it, as the iPad's sign-out clears its `SampleStore`.
            .onChange(of: signIn.session != nil) { signedIn in
                if signedIn {
                    SampleStore.standard.clear()
                    sample = nil
                }
            }
            // A session just gained, on either path: celebrated once, over home.
            .overlay(Group { if signIn.justConnected { ConnectedView { signIn.celebrated() } } })
            // Then the first pages, when tafs cloud says so (once per person, on any device), out to Coach's box.
            .overlay(Group {
                if signIn.showsFirstPages {
                    FirstPagesView {
                        signIn.firstPagesDone()
                        NotificationCenter.default.post(name: .tafsOpenCoach, object: nil)
                    }
                }
            })
            .frame(minWidth: ShellView.minimumSize.width, minHeight: ShellView.minimumSize.height)
            // The iPad's frame at first launch, remembered after (`WindowSize`).
            .background(WindowFrame())
            // The words, mirrored for a language written right to left (`inLanguage`).
            .inLanguage(words)
            // The theme the person chose, from the last launch.
            .onAppear { ThemeChoice.saved().apply() }
            // The internet watched once, for every chat's quiet line without it (`Internet`).
            .onAppear { Internet.shared.watch() }
        }
    }

    /// The security key that goes with this Mac, registered through its pairing: its credential
    /// id, read from the Keychain (`SecurityKeyStore`). Its route is given only once passkey
    /// approvals are on (`ApprovalRoute.of(_:securityKey:)`).
    private var securityKey: Data? { SecurityKeyStore(store: KeychainStore()).load() }

    /// This Mac's device key, from the Keychain or the Secure Enclave. If neither can keep one,
    /// a key for this launch only: it signs in, and the next launch signs in again.
    private static let key: SigningKey = (try? DeviceKey.load(from: KeychainStore())) ?? SoftwareKey(key: .init())

    /// This Mac's keys and session, from the Keychain. A Mac with no Secure Enclave has a
    /// software device key and no approval key: it approves on the phone or with a passkey.
    /// The sample, kept between launches in the app's own folder.
    private static func sample(_ words: Words) -> SampleTransport {
        SampleTransport(words: words, load: sampleWords, store: .standard)
    }

    /// Another language's words for the sample, from the app's own strings: the language chosen in Account while in it.
    private static func sampleWords(_ language: String) -> Words? {
        let words = Words.load(preferred: [language], chosen: language)
        return words.language == language ? words : nil
    }

    @MainActor private static func signInModel(words: Words) -> SignInModel {
        let store = KeychainStore()
        let model = SignInModel(client: KIFFClient(transport: NetworkTransport()), key: key, approval: .passkey,
                           sessions: SessionStore(store: store), deviceName: words("pair.device_name", ["device": words("device.mac")]),
                           // The security key that goes with this Mac, registered by its pairing.
                           securityKey: PairingSecurityKey(words: words, authenticator: FidoKey(), readTries: { try await FidoKey().triesLeft() }),
                           // KIFF's sign-in page for the welcome's Continue: the system's private sheet.
                           sheet: SystemKIFFSheet(),
                           // Touch ID's ending key, made at sign-in, deleted at sign-out (`EndingKey`).
                           endingKey: EndingKey.hook(store: store),
                           // The view-only session a pairing replaced is ended at KIFF with its own key.
                           endSession: { old, oldKey in
                               try? await AccountClient(session: old, key: oldKey, language: words.language).signOut()
                           })
        // The first pages' read and their leaving go to tafs cloud (`FirstScreens`).
        model.welcomeTransport = NetworkTransport(base: URL(string: CloudClient.base)!)
        return model
    }
}
