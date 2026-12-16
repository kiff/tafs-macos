import SwiftUI

/// A switch's ⓘ, opening its sheet in tafs cloud's words (`SwitchSheet`): the title, then each section's heading and text,
/// in order. Drawn only with a whole sheet, so a language tafs cloud has no words for shows no ⓘ, never the app's own.
struct InfoSheetButton: View {
    let sheet: SwitchSheet
    @State private var open = false

    /// The sheet's width: room for a section's text at reading length.
    static let width: CGFloat = 380

    var body: some View {
        Button { open = true } label: {
            Image(systemName: "info.circle").font(.system(size: 14)).foregroundColor(Theme.dim)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: sheet.title))
        .help(sheet.title)
        .popover(isPresented: $open, arrowEdge: .bottom) { InfoSheetContent(sheet: sheet).frame(width: Self.width) }
    }
}

/// The sheet itself, its words as tafs cloud sent them.
struct InfoSheetContent: View {
    let sheet: SwitchSheet

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: sheet.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(sheet.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: section.heading).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                        Text(verbatim: section.text).font(.system(size: 13)).foregroundColor(Theme.soft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
        }
        .frame(maxHeight: 480)
    }
}
