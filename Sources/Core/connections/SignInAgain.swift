import Foundation

/// A connection to sign in again, as Your brief's `connection` decision names it (`ref`: the app's name as its `id`, its
/// taf, and the Connect apps `entry` when planque names one) and as Needs you's reconnect does (`vendor`, `taf`, `entry`).
/// Neither names the connection itself: it's found among this account's connections (`opens`), and its own Sign in again
/// opens, the one its row in "Your {app} connections" has. Signing in grants access, so it's never done from this Mac: that
/// Sign in again says to approve on another device and sends nothing, as the taf page's Connect again does.
struct SignInAgain: Equatable {
    /// The Connect apps entry its sign-in starts from; nil when tafs cloud names none.
    var entry: String?
    /// The app, by the name tafs cloud gives it ("Outlook").
    var app: String
    /// tafs cloud's id of the taf it's for; "" when none is named.
    var taf: String
    /// The connection itself, when the item names it.
    var grant: String?

    init(entry: String? = nil, app: String, taf: String = "", grant: String? = nil) {
        let entry = entry?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.entry = entry?.isEmpty == false ? entry : nil
        self.app = app.trimmingCharacters(in: .whitespacesAndNewlines)
        self.taf = taf
        let grant = grant?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.grant = grant?.isEmpty == false ? grant : nil
    }

    /// Needs you's reconnect: its app, taf and entry.
    init(_ reconnect: Reconnect) {
        self.init(entry: reconnect.entry, app: reconnect.vendor, taf: reconnect.tafID, grant: reconnect.grant)
    }

    /// Where it opens in Connect apps, always on its Apps tab.
    enum Opens: Equatable {
        /// The app's connections, with this connection's Sign in again as after a click on it (`gate`, nil where its row
        /// draws none): on its row (`<grant>|fix`), or, for planque's own row, on its page (`page`), by the action's place.
        case connection(Apps.App, grant: String, gate: String?, page: Bool)
        /// The app's connections, none of them named.
        case app(Apps.App)
        /// The Apps tab, the app not found.
        case apps
    }

    /// The app by its entry (any of its routes'), else by its name; the account's own row first. Then its connection: the one
    /// named, else the one for this taf that needs signing in again (by tafs cloud's placing or the taf's KIFF agent), else,
    /// with no taf named, the only one that does.
    static func opens(_ s: SignInAgain, apps: [Apps.App], grants: [AppConnections.Grant], tafs: [Home.Taf]) -> Opens {
        let ordered = apps.filter(\.isYours) + apps.filter { !$0.isYours }
        let byEntry = s.entry.flatMap { entry in ordered.first { $0.entries.contains(entry) } }
        let name = s.app.lowercased()
        guard let app = byEntry ?? (name.isEmpty ? nil : ordered.first { $0.name.lowercased() == name }) else { return .apps }
        let all = AppConnections.connections(of: app, in: grants)
        // Only the signed-out connection tafs cloud names for this taf (`grant`): with none named, or one this Mac's read
        // doesn't hold, the app's connections open with no Sign in again started, and the person picks the row, as on the
        // iPhone and Android. Sign in again never starts a guessed connection, nor another taf's on the same app.
        guard let named = s.grant, let grant = all.first(where: { $0.id == named }) else { return .app(app) }
        if grant.rowFromPlanque {
            // planque's own row draws its actions on its page, each by its place in planque's list.
            let place = grant.knownActions.firstIndex { $0.id == AppConnections.Grant.Action.signInAgain }
            return .connection(app, grant: grant.id, gate: place.map { "\($0)" }, page: true)
        }
        // The row's own Sign in again (or Replace the key), which a provider's connection and one still waiting don't draw.
        let draws = !grant.signsInThroughProvider && !grant.cancellable
        return .connection(app, grant: grant.id, gate: draws ? grant.id + "|fix" : nil, page: false)
    }
}
