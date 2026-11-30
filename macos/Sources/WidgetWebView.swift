import AppKit
import WebKit

/// One widget page from the daemon (the same HTML as on Windows and KDE) in a transparent web view.
/// The daemon polls OPNsense only while a page is connected, so load() when the widget is on
/// screen and unload() when it is not.
final class WidgetWebView: NSView, WKNavigationDelegate, WKUIDelegate {
    let kind: WidgetKind

    /// Items for the right-click menu, in place of WebKit's own (Reload, Inspect, ...).
    var menuItems: () -> [NSMenuItem] = { [] }

    /// Show made-up data instead of the router's, to try the widgets without one.
    static var demo: Bool {
        get { UserDefaults.standard.bool(forKey: "demo") }
        set { UserDefaults.standard.set(newValue, forKey: "demo") }
    }

    /// On screen: between load() and unload().
    var isActive: Bool { active }

    private let instanceId: String
    private let port: Int
    private let webView: MenuWebView
    private let placeholder = NSTextField(labelWithString: "Starting the widget service…")
    private var active = false
    private var loaded = false
    private var pendingScripts: [String] = []
    private var retry: DispatchWorkItem?

    /// instanceId keeps each view's state apart in the daemon (view, settings in progress, history).
    init(kind: WidgetKind, instanceId: String, port: Int) {
        self.kind = kind
        self.instanceId = instanceId
        self.port = port

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = MenuWebView(frame: .zero, configuration: configuration)
        super.init(frame: .zero)

        webView.setValue(false, forKey: "drawsBackground")
        webView.underPageBackgroundColor = .clear
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.menuItems = { [weak self] in self?.menuItems() ?? [] }

        placeholder.font = .systemFont(ofSize: 12)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.isHidden = true

        for view in [webView, placeholder] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor),
            placeholder.centerXAnchor.constraint(equalTo: centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: centerYAnchor),
            placeholder.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -32)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The daemon redirects /widget to the page for the widget's current view (data, settings or status).
    private var pageURL: URL {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = port
        if Self.demo {
            // Without def and id the page has no daemon connection and runs on its demo data.
            components.path = kind.pagePath
            components.queryItems = [URLQueryItem(name: "host", value: "mac")]
            return components.url!
        }
        components.path = "/widget"
        components.queryItems = [
            URLQueryItem(name: "def", value: kind.definitionId),
            URLQueryItem(name: "id", value: instanceId),
            URLQueryItem(name: "host", value: "mac")
        ]
        return components.url!
    }

    func load() {
        active = true
        if !loaded { webView.load(URLRequest(url: pageURL)) }
    }

    /// Closes the page, and with it the socket, so the daemon stops polling for this view.
    func unload() {
        active = false
        loaded = false
        pendingScripts.removeAll()
        retry?.cancel()
        webView.load(URLRequest(url: URL(string: "about:blank")!))
    }

    func reload() {
        loaded = false
        active = true
        webView.load(URLRequest(url: pageURL))
    }

    /// Same verb as the status page's Settings button; the daemon switches this view to settings.
    func openSettings() {
        run("window.Widget && Widget.action('openSettings')")
    }

    private func run(_ script: String) {
        if loaded {
            webView.evaluateJavaScript(script)
        } else {
            pendingScripts.append(script)
        }
    }

    private func isPage(_ url: URL?) -> Bool {
        url?.host == "127.0.0.1" && url?.port == port
    }

    private func showUnreachable() {
        guard active else { return }
        loaded = false
        placeholder.isHidden = false
        webView.isHidden = true
        retry?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.active else { return }
            self.webView.load(URLRequest(url: self.pageURL))
        }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard isPage(webView.url) else { return }
        loaded = true
        placeholder.isHidden = true
        webView.isHidden = false
        let scripts = pendingScripts
        pendingScripts.removeAll()
        scripts.forEach { webView.evaluateJavaScript($0) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    /// A navigation replaced by another one (a view switch, a reload) is not a failure.
    private func failed(_ error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { showUnreachable() }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if active { reload() }
    }

    /// The pages only navigate among themselves; anything else goes to the browser.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url
        if url?.scheme == "about" || isPage(url) {
            decisionHandler(.allow)
            return
        }
        if let url, url.scheme == "http" || url.scheme == "https" {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { NSWorkspace.shared.open(url) }
        return nil
    }
}

/// WKWebView with the app's own context menu.
private final class MenuWebView: WKWebView {
    var menuItems: () -> [NSMenuItem] = { [] }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        // Keep Copy for selected text (device names, IPs, MACs); replace the rest.
        let copy = menu.items.filter { $0.identifier?.rawValue == "WKMenuItemIdentifierCopy" }
        menu.removeAllItems()
        copy.forEach(menu.addItem)
        let items = menuItems()
        if !copy.isEmpty && !items.isEmpty { menu.addItem(.separator()) }
        items.forEach(menu.addItem)
    }
}
