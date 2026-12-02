import SwiftUI
import WebKit

/// Account › Brand's preview: the draft as mail, as tafs cloud renders it (`POST /v1/brand/preview`), redrawn a moment
/// after each change. Its heading and note are tafs cloud's words; nothing in it is sent or kept.
struct BrandPreviewPanel: View {
    @ObservedObject var model: BrandModel
    let words: BrandKit.Words

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = words.previewTitle {
                Text(verbatim: title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink).accessibilityAddTraits(.isHeader)
            }
            if let note = words.previewNote {
                Text(verbatim: note).font(.system(size: 12)).foregroundColor(Theme.soft)
            }
            if let html = model.preview?.replyHTML {
                BrandPreviewView(html: html)
                    .frame(minHeight: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.soft.opacity(0.3)))
                    .accessibilityIdentifier("brand.preview")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // A short pause after each change, so typing doesn't ask tafs cloud for every letter.
        .task(id: model.draft) {
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            await model.refreshPreview()
        }
    }
}

/// The preview's HTML in a view that can't run or reach anything (kiff/tafs `contracts/README.md`, the brand preview):
/// no script, a content rule list that blocks every URL but `data:` (the logo tafs cloud inlines), and a navigation
/// delegate that cancels every link. Nothing is shown until the rule list is in place.
struct BrandPreviewView: NSViewRepresentable {
    let html: String

    /// Block everything, then let `data:` through: the only thing the preview may load.
    static let rules = #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}},{"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}}]"#

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.allowsLinkPreview = false
        context.coordinator.view = view
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "tafs-brand-preview", encodedContentRuleList: Self.rules) { [weak view] list, _ in
            DispatchQueue.main.async {
                // The view keeps its own copy of the configuration: the rules go on that one.
                guard let list, let view else { return }
                view.configuration.userContentController.add(list)
                context.coordinator.ready = true
                context.coordinator.show()
            }
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.html = html
        context.coordinator.show()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var view: WKWebView?
        var html = ""
        var ready = false
        private var shown = ""

        /// Loads the HTML once the rules are in, and only when it changed.
        func show() {
            guard ready, let view, html != shown else { return }
            shown = html
            view.loadHTMLString(html, baseURL: nil)
        }

        /// The preview's own load is allowed; every link or redirect is cancelled.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let own = action.navigationType == .other && (action.request.url?.absoluteString == "about:blank")
            decisionHandler(own ? .allow : .cancel)
        }
    }
}
