import SwiftUI

/// The pieces every screen shares, to the iPad app's look.
enum Look {
    /// A screen's own inset from the sidebar and the window's edges.
    static let inset: CGFloat = 32
    /// The radius of a grouped panel.
    static let panelRadius: CGFloat = 18
}

/// The most a page's column takes on a wide window, the same on every app (kiff/tafs `docs/parity.md`, "One layout on every
/// app"): the iPad's and the Mac's caps. Every page sets its width only through `pageColumn`, never a number of its own.
enum PageColumn: CGFloat {
    /// Account and its pages, Devices, People, Alerts, Chrome, a connection: what's read or written keeps a line that can be read.
    case reading = 720
    /// An app's connections.
    case list = 980
    /// Lists and tables (Overview, Needs you, Connect apps, Calendar, Plan & usage): they begin beside the sidebar and take the window's
    /// width, up to here, where a large screen would only stretch a row.
    case lists = 1640
    /// The recipe gallery.
    case gallery = 640
    /// The Brief.
    case brief = 1100

    /// Whether the page begins beside the sidebar, as lists do, in place of standing in the middle of the window.
    var startsBesideSidebar: Bool { self == .lists }
}

extension View {
    /// The page's column: at most `column`'s width, centred in the window, its own rows aligned left. A window narrower than
    /// the cap is unchanged.
    func pageColumn(_ column: PageColumn) -> some View {
        // Lists begin beside the sidebar; a column for reading stands in the middle.
        frame(maxWidth: column.rawValue, alignment: .leading).frame(maxWidth: .infinity, alignment: column.startsBesideSidebar ? .leading : .center)
    }
}

/// A screen's large title, with its one line under it when it has one, as the iPad's: rounded
/// bold at 30 (the Overview), 34 for Record and Needs you; a plain bold large title for the
/// iPad's navigation titles (Account, Connect apps, Devices). The line is `dim`.
struct ScreenTitle: View {
    let title: String
    var lead: String?
    var size: CGFloat = 30
    var rounded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: size, weight: .bold, design: rounded ? .rounded : .default)).foregroundColor(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let lead { Text(lead).font(.system(size: 14)).foregroundColor(Theme.dim) }
        }
    }
}

/// A choice among a few, as the iPad's pill: 13 regular, dark and filled when chosen, white
/// and outlined with its words in `soft` when not.
struct Chip: View {
    let title: String
    let chosen: Bool
    /// A taf's colour, as a dot before its name.
    var dot: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8).accessibilityHidden(true) }
                Text(title).font(.system(size: 13))
            }
                .foregroundColor(chosen ? Theme.onFill : Theme.soft)
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(Capsule().fill(chosen ? Theme.ink : Theme.panel))
                .overlay(Capsule().stroke(chosen ? Color.clear : Theme.line))
                .clipShape(Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A small heading in capitals over a column or a group, as the iPad's `Eyebrow`: 12
/// monospaced, tracking 0.7, in `dim`. Korean, Japanese, Chinese and Arabic keep the plain face
/// with no tracking (`Script.ideographic`): the monospaced face's wide spaces split Hangul, and
/// tracking cuts Arabic's joined letters apart.
struct Eyebrow: View {
    @Environment(\.words) private var words
    let text: String
    var color: Color = Theme.dim

    var body: some View {
        let plain = Script.ideographic(text)
        Text(verbatim: words.drawn(Script.caps(text, language: words.language))).tracking(plain ? 0 : 0.7)
            .font(.system(size: 12, design: plain ? .default : .monospaced)).foregroundColor(color)
    }
}

/// A taf's avatar, as the iPad's `TafAvatar`: its colour, a continuous square with corners at
/// 0.3 of its size, and its initial in white, rounded bold at half its size.
struct TafAvatar: View {
    let name: String
    let color: Int
    var size: CGFloat = 40

    var body: some View {
        Text(verbatim: String(name.prefix(1)).uppercased())
            .font(Theme.display(size * 0.5))
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(Theme.tafColor(color)))
            .accessibilityHidden(true)
    }
}

/// A taf's row in the tafs list (the sidebar's Your tafs, as the iPad's sidebar): the mascot's still for the taf's state, in
/// place of its initial (design/voice-f-mockup "Home, ten tafs"; `Home.Taf.rowFace`), as the iPhone's `TafRowMascot`. It
/// never moves. Bare, as the frame draws it: the still alone at the row's size, with no tile, rim or line, one shape on
/// every device. With no picture to read, the initial, as before. Every other screen keeps `TafAvatar`.
/// The mascot moving by itself (`MascotBody`, the shared `body` motion): the state's body still, moved, scaled and turned
/// about its pivot on every frame the screen draws, as the iPhone's call screen. Under Reduce Motion, or once Idle and
/// Success end, it's the state's own still (`mascot-<state>`, the spec's `still_under`). Talk and the call draw it in
/// Calling; the call keeps Calling's two rings around it (the spec's `keeps`), Talk has none.
struct MovingMascot: View {
    let state: MascotState
    /// The drawn face, in points.
    var face: CGFloat
    /// Calling's rings, at this frame's size (the iPhone's: from 0.9 to 1.25 of it), or none.
    var rings: CGFloat? = nil
    /// A moment to draw, in seconds since the state began, for a screenshot: the pose then, whatever Reduce Motion says
    /// (the screenshots' Mac may have it on). Nil on screen.
    var frozenAt: Double? = nil
    /// The state's still, never the body's motion: only Calling's rings move around it (the call under `simple`, as the
    /// iPhone's call drew it before the body motion). Nothing moves under Reduce Motion.
    var stillBody = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var began = Date()

    /// The body still for a state, or nil when it can't be read.
    static func body(_ state: MascotState) -> NSImage? {
        TafRowMascot.folder.flatMap { NSImage(contentsOf: $0.appendingPathComponent("mascot-body-\(state.rawValue).png")) }
    }

    var body: some View {
        Group {
            if stillBody {
                if let frozenAt {
                    ringed(frozenAt)
                } else if !reduceMotion {
                    TimelineView(.animation) { context in ringed(context.date.timeIntervalSince(began)) }
                } else {
                    stateStill
                }
            } else if let image = Self.body(state), let frozenAt {
                moment(image, frozenAt)
            } else if let image = Self.body(state), !reduceMotion {
                TimelineView(.animation) { context in moment(image, context.date.timeIntervalSince(began)) }
            } else {
                stateStill
            }
        }
        .frame(width: rings ?? face, height: rings ?? face)
        .onChange(of: state) { _ in began = Date() }
        .accessibilityHidden(true)
    }

    /// The mascot `s` seconds into its state: Calling's rings around it, and the body posed, or the state's still once its
    /// motion ends.
    private func moment(_ image: NSImage, _ s: Double) -> some View {
        ZStack {
            if let rings, state == .calling { self.rings(rings, s) }
            if MascotBody.moves(state, s) { posed(image, MascotBody.pose(state, s)) } else { stateStill }
        }
    }

    /// The state's still `s` seconds in, with Calling's rings around it.
    private func ringed(_ s: Double) -> some View {
        ZStack {
            if let rings, state == .calling { self.rings(rings, s) }
            stateStill
        }
    }

    /// The state's own still, as the rows draw it, else its body still, else the app's mascot.
    @ViewBuilder private var stateStill: some View {
        if let image = TafRowMascot.still(state.rawValue) ?? Self.body(state) { still(image) } else { Mascot(size: face) }
    }

    private func still(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().scaledToFit().frame(width: face, height: face)
    }

    /// Two rings, each growing from 0.9 to 1.25 of `size` and fading from 0.55 to nothing over 1.6 s, the second 0.8 s
    /// behind (`MascotTiming`, the iPhone's numbers), timed from the same clock as the body.
    private func rings(_ size: CGFloat, _ s: Double) -> some View {
        ZStack {
            ForEach(0..<MascotTiming.rings, id: \.self) { i in
                let t = s - Double(i) * MascotTiming.ringStagger
                let p = t < 0 ? 0 : t.truncatingRemainder(dividingBy: MascotTiming.ringPeriod) / MascotTiming.ringPeriod
                Circle().stroke(Theme.ring, lineWidth: max(1, face / 60))
                    .frame(width: size, height: size)
                    .scaleEffect(MascotTiming.ringFrom + (MascotTiming.ringTo - MascotTiming.ringFrom) * p)
                    .opacity(t < 0 ? 0 : MascotTiming.ringOpacity * (1 - p))
            }
        }
    }

    /// The still in a pose: moved by fractions of the drawn width, then scaled and turned about its pivot.
    private func posed(_ image: NSImage, _ pose: MascotBody.Pose) -> some View {
        let pivot = MascotBody.pivot(state)
        let anchor = UnitPoint(x: pivot.x, y: pivot.y)
        return still(image)
            .scaleEffect(x: pose.sx, y: pose.sy, anchor: anchor)
            .rotationEffect(.radians(pose.rot), anchor: anchor)
            .offset(x: pose.dx * face, y: pose.dy * face)
    }
}

struct TafRowMascot: View {
    let taf: Home.Taf
    var size: CGFloat = 40
    /// Where the stills are: the app's resources, or a test's folder.
    static var folder = Bundle.main.resourceURL

    /// The still for a face, or nil when it can't be read.
    static func still(_ face: String) -> NSImage? {
        folder.flatMap { NSImage(contentsOf: $0.appendingPathComponent("mascot-\(face).png")) }
    }

    var body: some View {
        if let image = Self.still(taf.rowFace) {
            Image(nsImage: image).resizable().scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            TafAvatar(name: taf.name, color: taf.color, size: size)
        }
    }
}

/// The iPad's main button (`PrimaryLook`): 16 semibold on the brand fill, at least 54 high;
/// while disabled, a neutral fill with the soft ink, so it stays readable on any ground.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Look(configuration: configuration)
    }

    private struct Look: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.buttonsFitWords) private var fits

        var body: some View {
            configuration.label
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(fits ? 1 : 0.8)
                .padding(.horizontal, fits ? ButtonWidth.clear : 18)
                .frame(minWidth: fits ? ButtonWidth.approveAtLeast : nil, maxWidth: fits ? nil : .infinity, minHeight: 54)
                // White on the brand, as the iPad's `amberInk`.
                .foregroundColor(isEnabled ? .white : Theme.soft)
                .background(fill)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }

        @ViewBuilder private var fill: some View {
            if isEnabled {
                Theme.brand.opacity(configuration.isPressed ? 0.8 : 1)
            } else {
                Theme.dim.opacity(0.22)
            }
        }
    }
}

/// The iPad's outlined button: 15 medium in ink, at least 48 high, on a continuous rounded
/// stroke at 40%, faded while disabled.
struct OutlineButtonStyle: ButtonStyle {
    var color: Color = Theme.ink
    /// 48, or 54 beside a primary button, as a card's Decline beside its Approve (design/card-on-a-computer).
    var minHeight: CGFloat = 48

    func makeBody(configuration: Configuration) -> some View {
        Look(configuration: configuration, color: color, minHeight: minHeight)
    }

    private struct Look: View {
        let configuration: Configuration
        let color: Color
        let minHeight: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.buttonsFitWords) private var fits

        var body: some View {
            configuration.label
                .font(.system(size: 15, weight: .medium))
                .padding(.horizontal, fits ? ButtonWidth.clear : 0)
                .frame(maxWidth: fits ? nil : .infinity, minHeight: minHeight)
                .foregroundColor(color)
                .background(Theme.ink.opacity(configuration.isPressed ? 0.08 : 0))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color.opacity(0.4), lineWidth: 1))
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.4)
        }
    }
}

/// A request's buttons on a computer (design/card-on-a-computer, the owner's yes of 23 December): as wide as their words, together
/// at the start, whatever the card's width, 24 clear on each side of the words and Approve 132 at the least. A card says it's wide
/// enough (`requestButtonsFit()`); in the Coach panel, a narrow window or a phone's width they keep the card's width, as before.
enum ButtonWidth {
    static let clear: CGFloat = 24
    static let approveAtLeast: CGFloat = 132
    /// Below this, a card is narrow: two buttons fitted to their words would leave nothing beside them worth the change.
    static let wideFrom: CGFloat = 560

    static func fits(cardWidth: CGFloat) -> Bool { cardWidth >= wideFrom }
}

private struct ButtonsFitWordsKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Whether the buttons inside are drawn as wide as their words (`ButtonWidth`), set by `requestButtonsFit()`.
    var buttonsFitWords: Bool {
        get { self[ButtonsFitWordsKey.self] }
        set { self[ButtonsFitWordsKey.self] = newValue }
    }
}

private struct WidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct RequestButtonsFit: ViewModifier {
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.buttonsFitWords, ButtonWidth.fits(cardWidth: width))
            // The room it stands in, and never the buttons' own row: fitted, a row of buttons is narrow, and read as the card
            // it would undo itself, one width after the other.
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { Color.clear.preference(key: WidthKey.self, value: $0.size.width) })
            .onPreferenceChange(WidthKey.self) { width = $0 }
    }
}

extension View {
    /// A request card's buttons as wide as their words where the card is wide (`ButtonWidth`).
    func requestButtonsFit() -> some View { modifier(RequestButtonsFit()) }

}
