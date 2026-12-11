import AppKit
import SwiftUI

/// Which taf a chat's Talk calls: tafs cloud's id for it and its name, with the account's calls.
struct TalkTarget {
    let voice: VoiceCalls
    let cloudID: String
    let name: String
}

/// Talk's place beside the microphone: drawn once tafs cloud's read says calls are on and consent A can be given or is
/// (`VoiceCalls.talkable`). It watches the calls itself, so Talk comes and goes as the read changes.
struct TalkSlot: View {
    let target: TalkTarget
    @ObservedObject private var voice: VoiceCalls
    init(target: TalkTarget) { self.target = target; voice = target.voice }

    var body: some View {
        if voice.talkable { TalkButton(voice: voice, cloudID: target.cloudID, name: target.name) }
    }
}

/// Talk on a taf's chat, beside the message box, as the iPhone's `TalkButton`: the mascot as the call button, with the word
/// "Talk" under it. Drawn only where tafs cloud says calls are on and consent A is given or can be drawn whole
/// (`VoiceCalls.talkable`), and only on a taf's chat, never Coach's.
struct TalkButton: View {
    @Environment(\.words) private var words
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The mockup's slow float (4 s up and down, 3 px), still under Reduce Motion.
    @State private var floating = false
    @ObservedObject var voice: VoiceCalls
    /// tafs cloud's id for the taf, as the chat's reads send it.
    let cloudID: String
    let name: String

    var body: some View {
        Button { Task { await voice.talk(cloudID: cloudID, name: name) } } label: {
            VStack(spacing: 2) {
                // The Calling face, floating slowly, never the taf's state and no rings, in the shared voice mockup's round
                // face (`.talk .face`): 46 points in a 56-point circle of the panel's colour, with a 1-point line and a
                // shadow, as on the iPhone, so it reads over the chat scrolling under it. The app's mascot if it can't be read.
                Group {
                    if let calling = TafRowMascot.still("calling") {
                        Image(nsImage: calling).resizable().scaledToFit()
                            .frame(width: CGFloat(MascotTiming.buttonFace), height: CGFloat(MascotTiming.buttonFace))
                            .offset(y: floating && !reduceMotion ? -3 : 0)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 2).repeatForever(autoreverses: true), value: floating)
                            .onAppear { floating = true }
                            .accessibilityHidden(true)
                    } else {
                        Mascot(size: CGFloat(MascotTiming.buttonFace))
                    }
                }
                .frame(width: CGFloat(MascotTiming.buttonFrame), height: CGFloat(MascotTiming.buttonFrame))
                .background(Circle().fill(Theme.panel))
                .overlay(Circle().stroke(Theme.line))
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.12), radius: 6, y: 4)
                Text(words.line("voice.bubble.talk")).font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(voice.busy || voice.call != nil)
        .accessibilityLabel(words.line("voice.bubble.label", ["taf": name]))
    }
}

/// tafs cloud's words for a call that didn't start, or the app's for the microphone, above the message box: only on the
/// chat of the taf it's about.
struct VoiceErrorLine: View {
    @ObservedObject var voice: VoiceCalls
    /// tafs cloud's id for this chat's taf.
    let cloudID: String?

    var body: some View {
        if let error = voice.error, cloudID != nil, voice.errorTaf == cloudID, voice.asking == nil, voice.call == nil {
            Text(verbatim: error).font(.system(size: 13)).foregroundColor(Theme.no)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 4)
        }
    }
}

/// The voice sheets where there are calls to show; nothing where there aren't.
struct OptionalVoiceSurfaces: ViewModifier {
    let voice: VoiceCalls?
    /// tafs cloud's id for the taf whose chat this is.
    let taf: String?
    func body(content: Content) -> some View {
        if let voice { content.modifier(VoiceSurfaces(voice: voice, taf: taf)) } else { content }
    }
}

/// Consent A's sheet and the call's window, on the view that shows Talk.
struct VoiceSurfaces: ViewModifier {
    @Environment(\.words) private var words
    @ObservedObject var voice: VoiceCalls
    /// tafs cloud's id for the taf whose chat this is; nil for Account.
    var taf: String? = nil

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { voice.asking != nil }, set: { shown in if !shown { voice.notNow() } })) {
                VoiceConsentSheet(voice: voice).environment(\.words, words)
            }
            .sheet(isPresented: Binding(get: { voice.call != nil }, set: { shown in if !shown { voice.hangUp(); voice.close() } })) {
                VoiceCallScreen(voice: voice).environment(\.words, words)
            }
            .onAppear { voice.surfaceShown(taf: taf) }
            .onDisappear { voice.surfaceGone(taf: taf) }
    }
}

/// Consent A (kiff/tafs docs/voice.md): tafs cloud's words, as sent, then Allow and Not now. It's drawn only whole, so
/// Allow always names the words on the screen. Every word is tafs cloud's.
struct VoiceConsentSheet: View {
    @ObservedObject var voice: VoiceCalls

    var body: some View {
        if let read = voice.read, read.drawable(sha256: VoiceCalls.sha256) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: read.words.title).font(Theme.display(24)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: read.words.body).font(.system(size: 15)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let why = voice.error {
                        Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                    }
                    Button(read.words.allow) { Task { await voice.allow() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(voice.busy)
                    Button(read.words.notNow) { voice.notNow() }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(voice.busy)
                        .keyboardShortcut(.cancelAction)
                }
                .padding(28)
            }
            .frame(minWidth: 480, idealWidth: 520, minHeight: 420, idealHeight: 560)
            .background(Theme.background)
        } else {
            // Words that aren't whole aren't drawn: the sheet goes, and nothing is sent.
            Color.clear.frame(width: 1, height: 1).onAppear { voice.notNow() }
        }
    }
}

/// A call, as the approved voice design draws it (kiff/tafs design/voice-f-mockup): the taf's name, the line on where the
/// voice goes, the minutes, the mascot (clicking it is the stop), the status right under it (Listening, Thinking,
/// Speaking, or why it ended), the latest words under that and the voice's note, then one End call, which hangs up and
/// goes back to the chat, where the results are as cards. Hiding the app ends the call: no microphone listens while
/// the app isn't seen.
struct VoiceCallScreen: View {
    @Environment(\.words) private var words
    @ObservedObject var voice: VoiceCalls
    /// About voice: consent A's words again, one click away on every call, as the iPhone's.
    @State private var about = false

    /// The call's own dark, in every theme, as the design draws it.
    static let ground = Color(red: 0x11 / 255, green: 0x13 / 255, blue: 0x1A / 255)
    static let text = Color(red: 0xE9 / 255, green: 0xEC / 255, blue: 0xF3 / 255)
    static let status = Color(red: 0xCF / 255, green: 0xE9 / 255, blue: 0xFF / 255)
    static let soft = Color(red: 0xC9 / 255, green: 0xCE / 255, blue: 0xDE / 255)
    /// The voice's note, under its label (the mockup's `.vnote`).
    static let noteText = Color(red: 0x9A / 255, green: 0xA3 / 255, blue: 0xB8 / 255)
    static let end = Color(red: 0xD6 / 255, green: 0x45 / 255, blue: 0x45 / 255)

    var body: some View {
        Group {
            if let call = voice.call {
                let state = call.state
                VStack(spacing: 0) {
                    Text(verbatim: call.name).font(.system(size: 18, weight: .semibold)).foregroundColor(Self.text)
                        .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    Text(words.line("voice.call.line")).font(.system(size: 12)).foregroundColor(Self.soft)
                        .multilineTextAlignment(.center).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
                    if !state.over, let minutes = state.minutesLine(words) {
                        Text(verbatim: minutes).font(.system(size: 12)).foregroundColor(Self.soft).padding(.top, 4)
                    }
                    if !state.over, let language = state.languageLine {
                        Text(verbatim: language).font(.system(size: 12)).foregroundColor(Self.soft).padding(.top, 4)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    }
                    // The mascot at the call's size, as the approved design and the iPhone's (`MascotTiming.callFrame`):
                    // clicking it is the stop.
                    Button { voice.stop() } label: { Mascot(size: CGFloat(MascotTiming.callFrame)).contentShape(Circle()) }
                        .buttonStyle(.plain)
                        .disabled(state.over)
                        .padding(.top, 24).padding(.bottom, 10)
                        .accessibilityLabel(state.stateWords(words))
                    Text(verbatim: state.stateWords(words)).font(.system(size: 15, weight: .semibold)).foregroundColor(Self.status)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    if !state.heard.isEmpty {
                        Text(verbatim: state.heard).font(.system(size: 13)).foregroundColor(Self.soft)
                            .multilineTextAlignment(.center).padding(.top, 6)
                    }
                    if !state.note.isEmpty {
                        // The voice's wording of what it heard, never the person's words or what's sent: labelled as its
                        // note, not sent to the taf (the mockup's call frame, `voice.call.note_label`).
                        (Text(verbatim: words.line("voice.call.note_label")).fontWeight(.semibold).foregroundColor(Self.soft)
                            + Text(verbatim: " ") + Text(verbatim: state.note).italic().foregroundColor(Self.noteText))
                            .font(.system(size: 13)).multilineTextAlignment(.center).padding(.top, 4)
                            .accessibilityIdentifier("voice-call.note")
                    }
                    Spacer(minLength: 24)
                    VStack(spacing: 8) {
                        // The whole of consent A, to read again during the call: only where it can be drawn whole.
                        if voice.read?.drawable(sha256: VoiceCalls.sha256) == true {
                            Button { about = true } label: {
                                Text(words.line("voice.call.about")).underline().font(.system(size: 13)).foregroundColor(Self.soft)
                                    .frame(minHeight: 32).padding(.horizontal, 16)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("voice-call.about")
                        }
                        // One End call: it hangs up and goes back to the chat, where the results are.
                        Button { voice.hangUp(); voice.close() } label: {
                            Text(words.line("voice.call.end_call")).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                                .frame(maxWidth: 220, minHeight: 44)
                                .background(Capsule().fill(Self.end))
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                    }
                }
                .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 22)
            } else {
                Color.clear
            }
        }
        .frame(minWidth: 420, idealWidth: 460, minHeight: 620, idealHeight: 660)
        .background(Self.ground)
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $about) { VoiceAboutSheet(voice: voice) { about = false }.environment(\.words, words) }
        // No call runs unseen: `VoiceCalls` ends it when the app is hidden, minimized, asleep or locked (the iPhone's
        // background), and the chat is what's there on return. Another app in front (the iPhone's inactive) doesn't.
    }
}

/// About voice, from the call: consent A's words as given, to read again, as the iPhone's `VoiceAboutSheet`. Nothing is
/// asked or sent here.
struct VoiceAboutSheet: View {
    @Environment(\.words) private var words
    @ObservedObject var voice: VoiceCalls
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let read = voice.read, read.drawable(sha256: VoiceCalls.sha256) {
                    Text(verbatim: read.words.title).font(Theme.display(22)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: read.words.body).font(.system(size: 15)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(words.line("common.done"), action: done)
                    .buttonStyle(OutlineButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(28)
        }
        .frame(minWidth: 460, idealWidth: 520, minHeight: 420, idealHeight: 560)
        .background(Theme.background)
    }
}

/// Account › Voice (kiff/tafs docs/voice.md), as the iPhone's `VoiceAccountSection`: a switch, on while consent A is
/// given. Turning it off withdraws consent A, which ends a call at once; turning it on shows consent A, with no call
/// after it. Nothing shows until tafs cloud says calls are on.
struct VoiceAccountGroup: View {
    @Environment(\.words) private var words
    @ObservedObject var voice: VoiceCalls

    var body: some View {
        Group {
            if let read = voice.read, read.on, read.given || read.drawable(sha256: VoiceCalls.sha256) {
                AccountGroup(words("account.voice.title")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(words.line("account.voice.switch"), isOn: Binding(get: { read.given }, set: { on in
                            if on { voice.askFromAccount() } else { Task { await voice.withdraw() } }
                        }))
                        .toggleStyle(.switch)
                        .disabled(voice.busy)
                        Text(words.line("account.voice.about")).font(.system(size: 13)).foregroundColor(Theme.soft)
                            .fixedSize(horizontal: false, vertical: true)
                        if let why = voice.error, voice.errorTaf == nil, voice.asking == nil {
                            Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
        }
        .modifier(VoiceSurfaces(voice: voice))
        .task { await voice.load() }
    }
}

/// A call's turn in the taf's chat (`contracts/voice-call-turns.json`, the mockup's "After the call" frame): the person's
/// words said in the call in their own bubble on their side, and the voice's full width under its own name
/// (`voice.turn.voice`), never the taf's, so it never reads as the taf's answer. Each carries the mark that it was said in a
/// call (`voice.turn.said_in_call`). Plain text: nothing in a spoken turn opens, and it answers no card.
struct SpokenTurn: View {
    @Environment(\.words) private var words
    let message: Thread.Message

    var body: some View {
        if message.from == "voice" {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: words.line("voice.turn.voice") + " · " + words.line("voice.turn.said_in_call"))
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
                Text(verbatim: message.text).font(.system(size: 15)).foregroundColor(Theme.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("voice-turn")
        } else {
            VStack(alignment: .trailing, spacing: 4) {
                Text(verbatim: words.line("voice.turn.said_in_call")).font(.system(size: 12)).foregroundColor(Theme.dim)
                HStack {
                    Spacer(minLength: 48)
                    Text(verbatim: message.text).font(.system(size: 15)).foregroundColor(.white)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.brand))
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("said-turn")
        }
    }
}
