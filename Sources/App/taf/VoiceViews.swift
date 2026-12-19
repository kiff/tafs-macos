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
        // Hidden while a call is on: the call bar stands in its place.
        if voice.talkable, voice.call == nil { TalkButton(voice: voice, cloudID: target.cloudID, name: target.name) }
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
                // The Calling face, floating slowly (moving by itself only with tafs cloud's `rich`), never the taf's state and
                // no rings, in the shared voice mockup's round face (`.talk .face`): 46 points in a 56-point circle of the
                // panel's colour, with a 1-point line and a shadow, as on the iPhone, so it reads over the chat scrolling
                // under it. The app's mascot if it can't be read.
                Group {
                    if ServedLook.motion == .rich {
                        MovingMascot(state: .calling, face: CGFloat(MascotTiming.buttonFace))
                    } else if let calling = TafRowMascot.still("calling") {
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
            // The call's window, unless the call is made small (the call bar over its chat stands in for it). Made small is
            // never a hang-up: only a window closed some other way ends the call.
            .sheet(isPresented: Binding(get: { voice.call != nil && !voice.small },
                                        set: { shown in if !shown, !voice.small { voice.hangUp(); voice.close() } })) {
                VoiceCallScreen(voice: voice).environment(\.words, words)
            }
            .onAppear { voice.surfaceShown(taf: taf) }
            .onDisappear { voice.surfaceGone(taf: taf) }
    }
}

/// The call made small (the shared voice mockup's "During the call, made small"), as the iPhone's `VoiceCallBar`: a bar over
/// its taf's chat, under its name, with the Calling still, the status as in the call's window (or Muted), the call's time,
/// Mute and End call. A click on the bar opens the window again ("Open the call with {taf}"). Mute is a mic in a dark
/// circle; muted, a struck-through mic in a light one, named Unmute.
struct VoiceCallBar: View {
    @Environment(\.words) private var words
    @ObservedObject var voice: VoiceCalls
    /// tafs cloud's id for the chat's taf: the bar shows only over the chat of the taf in the call.
    let cloudID: String

    var body: some View {
        if voice.small, let call = voice.call, call.cloudID == cloudID, !call.state.over {
            let status = voice.muted ? words.line("voice.call.muted") : call.state.stateWords(words)
            HStack(spacing: 10) {
                Button { voice.makeSmall(false) } label: {
                    HStack(spacing: 10) {
                        if let calling = TafRowMascot.still("calling") {
                            Image(nsImage: calling).resizable().scaledToFit().frame(width: 30, height: 30)
                        } else {
                            Mascot(size: 30)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: status).font(.system(size: 13, weight: .semibold)).foregroundColor(VoiceCallScreen.text)
                            TimelineView(.periodic(from: Date(), by: 1)) { now in
                                Text(verbatim: Self.time(since: voice.openedAt, now: now.date))
                                    .font(.system(size: 13).monospacedDigit()).foregroundColor(VoiceCallScreen.soft)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words.line("voice.call.bar_label", ["taf": call.name]))
                .accessibilityValue(status)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("voice-call.bar")
                Button { voice.mute(!voice.muted) } label: {
                    Image(systemName: voice.muted ? "mic.slash" : "mic").font(.system(size: 14, weight: .semibold))
                        .foregroundColor(voice.muted ? VoiceCallScreen.ground : VoiceCallScreen.text)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(voice.muted ? VoiceCallScreen.text : VoiceCallScreen.panel))
                }
                .buttonStyle(.plain)
                .help(words.line(voice.muted ? "voice.call.unmute" : "voice.call.mute"))
                .accessibilityLabel(words.line(voice.muted ? "voice.call.unmute" : "voice.call.mute"))
                .accessibilityIdentifier("voice-call.mute")
                Button { voice.hangUp(); voice.close() } label: {
                    Text(verbatim: words.line("voice.call.end_call")).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        .padding(.horizontal, 12).frame(minHeight: 34).background(Capsule().fill(VoiceCallScreen.end))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("voice-call.bar-end")
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 54)
            .background(VoiceCallScreen.ground)
            .environment(\.colorScheme, .dark)
        }
    }

    /// The call's time on the bar, minutes and seconds ("0:58"), in the Mac's digits.
    static func time(since opened: Date?, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(opened ?? now)))
        let two = NumberFormatter()
        two.minimumIntegerDigits = 2
        return (NumberFormatter().string(from: NSNumber(value: seconds / 60)) ?? "\(seconds / 60)") + ":"
            + (two.string(from: NSNumber(value: seconds % 60)) ?? "\(seconds % 60)")
    }
}

/// The box's dictation mic, off and dimmed while a call holds the microphone (typing stays on), as the iPhone's. Coach's
/// chat has no call, so its mic is as it is.
struct CallHoldsMic<Content: View>: View {
    @ObservedObject var voice: VoiceCalls
    @ViewBuilder let content: () -> Content

    var body: some View {
        content().disabled(voice.call != nil).opacity(voice.call != nil ? 0.4 : 1)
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
    /// The call's outputs, listed from Audio.
    @State private var outputsOpen = false
    /// The one-output line under the buttons, for a few seconds after a click on Audio.
    @State private var aloneShown = false
    @State private var aloneHide: Task<Void, Never>?

    /// The call's own dark, in every theme, as the design draws it.
    static let ground = Color(red: 0x11 / 255, green: 0x13 / 255, blue: 0x1A / 255)
    static let text = Color(red: 0xE9 / 255, green: 0xEC / 255, blue: 0xF3 / 255)
    static let status = Color(red: 0xCF / 255, green: 0xE9 / 255, blue: 0xFF / 255)
    static let soft = Color(red: 0xC9 / 255, green: 0xCE / 255, blue: 0xDE / 255)
    /// The voice's note, under its label (the mockup's `.vnote`).
    static let noteText = Color(red: 0x9A / 255, green: 0xA3 / 255, blue: 0xB8 / 255)
    static let end = Color(red: 0xD6 / 255, green: 0x45 / 255, blue: 0x45 / 255)
    /// The call's raised surface: the chevron's circle and Mute's (the mockup's call bar mute).
    static let panel = Color(red: 0x2A / 255, green: 0x2E / 255, blue: 0x3A / 255)

    /// The taf's name, with the chevron at its start side that makes the call small (the mockup's): the call bar over the
    /// chat stands in for this window, and the call goes on. Never on a call that's over.
    private func nameRow(_ name: String, over: Bool) -> some View {
        Text(verbatim: name).font(.system(size: 18, weight: .semibold)).foregroundColor(Self.text)
            .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, minHeight: 36)
            .overlay(alignment: .leading) {
                if !over {
                    Button { voice.makeSmall(true) } label: {
                        Image(systemName: "chevron.down").font(.system(size: 14, weight: .semibold)).foregroundColor(Self.text)
                            .frame(width: 36, height: 36).background(Circle().fill(Self.panel))
                    }
                    .buttonStyle(.plain)
                    .help(words.line("voice.call.minimize"))
                    .accessibilityLabel(words.line("voice.call.minimize"))
                    .accessibilityIdentifier("voice-call.small")
                }
            }
    }

    /// The status under the mascot; muted from the bar, it says so, with Unmute under it.
    @ViewBuilder private func statusLine(_ state: VoiceCallState) -> some View {
        let muted = voice.muted && !state.over
        // Muted, the line says the taf can't hear you, as the iPhone's, until the call is over; the Mute button beside End
        // call is Unmute until then. The call bar keeps its own "Muted".
        Text(verbatim: muted ? words.line("voice.call.muted_cant_hear") : state.stateWords(words))
            .font(.system(size: 15, weight: .semibold)).foregroundColor(Self.status)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    /// One of the call's round buttons, with its name under it (the mockup's `.ctl`, at the iPhone's sizes).
    static func control(_ symbol: String, _ label: String, fill: Color, ink: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundColor(ink)
                .frame(width: 64, height: 64).background(Circle().fill(fill))
            Text(verbatim: label).font(.system(size: 12)).foregroundColor(Self.soft).lineLimit(1).frame(maxWidth: 84)
        }
    }

    /// The call screen's Mute: Unmute while muted, the microphone sending silence until then. One state with the call
    /// bar's: muting on one shows on the other.
    private var muteButton: some View {
        Button { voice.mute(!voice.muted) } label: {
            Self.control(voice.muted ? "mic.slash.fill" : "mic.fill", words.line(voice.muted ? "voice.call.muted" : "voice.call.mute"),
                         fill: voice.muted ? Self.text : Self.panel, ink: voice.muted ? Self.ground : Self.text)
        }
        .buttonStyle(.plain)
        .help(words.line(voice.muted ? "voice.call.unmute" : "voice.call.mute"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.line(voice.muted ? "voice.call.unmute" : "voice.call.mute"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(voice.muted ? "voice-call.unmute" : "voice-call.screen-mute")
    }

    /// The call screen's Audio: named and drawn as the output the call plays on (Audio when it has no name). With more
    /// than one, a click lists them, the one in use ticked, and a pick plays the call there; with one, a click says it's
    /// the only one for now (`voice.call.only_output`), for a few seconds, read out too.
    private var audioButton: some View {
        let name = voice.outputs.label ?? words.line("voice.call.audio")
        return Button {
            voice.readOutputs()
            switch voice.outputs.click {
            case .list: outputsOpen = true
            case .alone: showAlone()
            }
        } label: {
            Self.control(voice.outputs.symbol, name, fill: Self.panel, ink: Self.text)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("voice-call.audio")
        .popover(isPresented: $outputsOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(voice.outputs.all) { output in
                    let current = output.id == voice.outputs.current
                    Button {
                        outputsOpen = false
                        voice.useOutput(output.id)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: output.symbol).frame(width: 18)
                            Text(verbatim: output.drawnName.isEmpty ? words.line("voice.call.audio") : output.drawnName).lineLimit(1)
                            Spacer(minLength: 12)
                            Image(systemName: "checkmark").opacity(current ? 1 : 0)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 30).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.vertical, 6)
            .frame(minWidth: 220)
            .accessibilityIdentifier("voice-call.outputs")
        }
    }

    /// One output only: the line under the buttons for 4 s, and read out, as the iPhone's.
    private func showAlone() {
        let line = words.line("voice.call.only_output", ["output": voice.outputs.label ?? words.line("voice.call.audio")])
        withAnimation { aloneShown = true }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: line, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        aloneHide?.cancel()
        aloneHide = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { aloneShown = false }
        }
    }

    var body: some View {
        Group {
            if let call = voice.call {
                let state = call.state
                VStack(spacing: 0) {
                    nameRow(call.name, over: state.over)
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
                    // clicking it is the stop. Calling's rings move around it; the body moves by itself only with tafs cloud's
                    // `rich`, and otherwise it's the still, as the iPhone's call before the body motion.
                    Button { voice.stop() } label: {
                        if ServedLook.motion == .rich {
                            MovingMascot(state: .calling, face: CGFloat(MascotTiming.callFace), rings: CGFloat(MascotTiming.callFrame))
                                .frame(width: CGFloat(MascotTiming.callFrame), height: CGFloat(MascotTiming.callFrame)).contentShape(Circle())
                        } else {
                            MovingMascot(state: .calling, face: CGFloat(MascotTiming.callFace), rings: CGFloat(MascotTiming.callFrame), stillBody: true)
                                .frame(width: CGFloat(MascotTiming.callFrame), height: CGFloat(MascotTiming.callFrame)).contentShape(Circle())
                        }
                    }
                        .buttonStyle(.plain)
                        .disabled(state.over)
                        .padding(.top, 24).padding(.bottom, 10)
                        .accessibilityLabel(state.stateWords(words))
                    statusLine(state)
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
                        if !state.over {
                            // Two buttons beside End (work#907's frame, as the iPhone's): Mute, End call, and Audio.
                            HStack(alignment: .top, spacing: 28) {
                                muteButton
                                // One End call: it hangs up and goes back to the chat, where the results are.
                                Button { voice.hangUp(); voice.close() } label: {
                                    Self.control("xmark", words.line("voice.call.end_call"), fill: Self.end, ink: .white)
                                }
                                .buttonStyle(.plain)
                                .keyboardShortcut(.cancelAction)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(words.line("voice.call.end_call"))
                                .accessibilityAddTraits(.isButton)
                                .accessibilityIdentifier("voice-call.end")
                                audioButton
                            }
                            .padding(.top, 4)
                            .onAppear { voice.readOutputs() }
                            if aloneShown {
                                Text(verbatim: words.line("voice.call.only_output", ["output": voice.outputs.label ?? words.line("voice.call.audio")]))
                                    .font(.system(size: 13)).foregroundColor(Self.text)
                                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                                    .transition(.opacity)
                                    .accessibilityIdentifier("voice-call.only-output")
                            }
                        } else {
                            // Over: End call closes the window and goes back to the chat, where the results are.
                            Button { voice.hangUp(); voice.close() } label: {
                                Text(words.line("voice.call.end_call")).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                                    .frame(maxWidth: 220, minHeight: 44)
                                    .background(Capsule().fill(Self.end))
                            }
                            .buttonStyle(.plain)
                            .keyboardShortcut(.cancelAction)
                        }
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
