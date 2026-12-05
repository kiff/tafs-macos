import SwiftUI

/// Connect an app, as every app draws it: For first, with nothing picked even with one taf, then
/// Sign in first and simply, then Other ways (the app's server, a key). This Mac holds no approval key, and tafs cloud
/// holds no request one device starts for another to approve, so each way goes on in Coach for that taf
/// and app: Coach drafts the connect card, and the phone approves it in Coach's thread.
struct ConnectSheet: View {
    @Environment(\.words) private var words
    let app: Apps.App
    /// The tafs this app can be connected for (`Apps.connectable`), in tafs cloud's order.
    let tafs: [Home.Taf]
    /// Goes on in Coach for the taf picked. "A new taf" isn't drawn: tafs cloud can't yet open Coach with the app named.
    let goOn: (Home.Taf) -> Void
    let cancel: () -> Void
    @State private var picked: String?

    var body: some View {
        let ways = Apps.connectWays(app)
        VStack(alignment: .leading, spacing: 14) {
            Text(words("connect.prompt.connect_app", ["vendor": app.name])).font(.system(size: 22, weight: .semibold))
            Text(words("connect.v2.pick_taf")).font(.system(size: 13)).foregroundColor(Theme.soft)
            Text(words("connect.v2.for")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.soft)
            // Nothing is picked, even with one taf: Sign in waits for the click.
            VStack(alignment: .leading, spacing: 6) {
                ForEach(tafs) { taf in
                    choice(taf.name, on: picked == taf.id) { picked = taf.id }
                }
            }
            if let signIn = ways.signIn {
                Button { go() } label: {
                    Text(words("connect.v2.sign_in_to", ["app": app.name])).frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(picked == nil)
                Text(verbatim: signIn.line { words($0) }).font(.system(size: 12)).foregroundColor(Theme.dim)
            }
            if !ways.others.isEmpty {
                Text(words("connect.v2.other_ways")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.soft).padding(.top, 6)
                ForEach(ways.others, id: \.entry) { way in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(words(way.titleKey, ["app": app.name])).font(.system(size: 14))
                            Text(verbatim: way.line { words($0) }).font(.system(size: 12)).foregroundColor(Theme.dim)
                        }
                        Spacer()
                        Button(words(way.buttonKey)) { go() }
                            .buttonStyle(OutlineButtonStyle()).fixedSize().disabled(picked == nil)
                    }
                }
            }
            HStack { Spacer(); Button(words("common.cancel"), action: cancel).keyboardShortcut(.cancelAction) }
        }
        .padding(24)
        .frame(width: 440)
    }

    private func go() {
        guard let taf = tafs.first(where: { $0.id == picked }) else { return }
        goOn(taf)
    }

    private func choice(_ name: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundColor(on ? Theme.amberText : Theme.soft)
                Text(verbatim: name).font(.system(size: 14))
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
