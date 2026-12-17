import UIKit
import WebKit

/// A floating web browser. YouTube and Spotify panels use the mobile sites; the main Browser defaults to desktop.
final class BrowserPanel: NSObject, WKNavigationDelegate, WKUIDelegate, UITextFieldDelegate {
    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    let panel: SpatialPanel
    let webView: WKWebView
    private let urlField = UITextField()
    private let home: URL
    private var urlObservation: NSKeyValueObservation?
    private let allowsDesktopToggle: Bool
    private var desktopMode: Bool
    private var siteModeButton: UIButton?

    init(title: String, symbol: String, home: URL, quickLinks: [(String, String)],
         contentSize: CGSize, widthMeters: Float, distance: Float,
         defaultDesktop: Bool = false) {
        self.home = home
        self.allowsDesktopToggle = defaultDesktop
        self.desktopMode = defaultDesktop
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.defaultWebpagePreferences.preferredContentMode = defaultDesktop ? .desktop : .mobile
        webView = WKWebView(frame: .zero, configuration: cfg)
        let chrome = PanelChromeView(title: title, symbol: symbol, contentSize: contentSize)
        panel = SpatialPanel(chrome: chrome, widthMeters: widthMeters, distance: distance)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.backgroundColor = .black
        webView.isOpaque = false
        applySiteMode()

        urlField.delegate = self
        urlField.font = .systemFont(ofSize: 18)
        urlField.textColor = Theme.ink
        urlField.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        urlField.layer.cornerRadius = 14
        urlField.attributedPlaceholder = NSAttributedString(string: "Search or type a website",
                                                            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.4)])
        urlField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 10)); urlField.leftViewMode = .always
        urlField.keyboardType = .webSearch
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        urlField.returnKeyType = .go
        urlField.clearButtonMode = .whileEditing
        urlField.heightAnchor.constraint(equalToConstant: 50).isActive = true

        let back = makeButton(symbol: "chevron.backward", fontSize: 18) { [weak self] in self?.webView.goBack() }
        let fwd = makeButton(symbol: "chevron.forward", fontSize: 18) { [weak self] in self?.webView.goForward() }
        let reload = makeButton(symbol: "arrow.clockwise", fontSize: 18) { [weak self] in self?.webView.reload() }
        let homeB = makeButton(symbol: "house", fontSize: 18) { [weak self] in self?.goHome() }
        var barItems: [UIView] = [back, fwd, reload, homeB]
        if defaultDesktop {
            let mode = makeButton("Desktop", fontSize: 15) { [weak self] in self?.toggleSiteMode() }
            siteModeButton = mode
            barItems.append(mode)
        }
        barItems.append(urlField)
        let bar = hstack(barItems, spacing: 8)

        let links = UIScrollView()
        links.showsHorizontalScrollIndicator = false
        let linkRow = hstack(quickLinks.map { name, url in
            makeButton(name, fontSize: 17) { [weak self] in self?.load(url) }
        }, spacing: 8)
        links.addSubview(linkRow)
        linkRow.pin(to: links)
        linkRow.heightAnchor.constraint(equalTo: links.frameLayoutGuide.heightAnchor).isActive = true
        links.heightAnchor.constraint(equalToConstant: 54).isActive = true

        let column = vstack([bar, webView, links], spacing: 10)
        chrome.content.addSubview(column)
        column.pin(to: chrome.content)
        chrome.content.layer.cornerRadius = 0

        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            guard let self, !self.urlField.isEditing else { return }
            self.urlField.text = wv.url?.absoluteString
        }
    }

    private func applySiteMode() {
        if desktopMode {
            webView.customUserAgent = Self.desktopUserAgent
        } else {
            webView.customUserAgent = nil
        }
        updateSiteModeButton()
    }

    private func updateSiteModeButton() {
        guard let siteModeButton else { return }
        let title = desktopMode ? "Desktop" : "Mobile"
        var cfg = siteModeButton.configuration ?? .filled()
        var t = AttributedString(title)
        t.font = .systemFont(ofSize: 15, weight: .semibold)
        cfg.attributedTitle = t
        cfg.baseBackgroundColor = desktopMode ? Theme.accent : UIColor.white.withAlphaComponent(0.12)
        cfg.baseForegroundColor = desktopMode ? UIColor(white: 0, alpha: 0.9) : Theme.ink
        siteModeButton.configuration = cfg
    }

    private func toggleSiteMode() {
        desktopMode.toggle()
        applySiteMode()
        webView.configuration.defaultWebpagePreferences.preferredContentMode = desktopMode ? .desktop : .mobile
        webView.reload()
    }

    func goHome() { webView.load(URLRequest(url: home)) }

    func ensureLoaded() { if webView.url == nil { goHome() } }

    /// Accepts a full URL, a bare domain, or search words.
    func load(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let url: URL?
        if t.lowercased().hasPrefix("http://") || t.lowercased().hasPrefix("https://") {
            url = URL(string: t)
        } else if t.range(of: #"^[^\s]+\.[a-z]{2,}(/.*)?$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            url = URL(string: "https://" + t)
        } else {
            var c = URLComponents(string: "https://www.google.com/search")!
            c.queryItems = [URLQueryItem(name: "q", value: t)]
            url = c.url
        }
        if let url { webView.load(URLRequest(url: url)) }
    }

    func textFieldShouldReturn(_ tf: UITextField) -> Bool {
        load(tf.text ?? "")
        tf.resignFirstResponder()
        return true
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if allowsDesktopToggle {
            preferences.preferredContentMode = desktopMode ? .desktop : .mobile
        }
        decisionHandler(.allow, preferences)
    }

    /// Links that try to open a new window load in place instead.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
}

extension WKWebView {
    /// Clicks the element under a point given in this web view's own coordinates.
    func simulateClick(at p: CGPoint) {
        let js = """
        (function(x,y){var e=document.elementFromPoint(x,y);if(!e)return;
        var o={bubbles:true,cancelable:true,clientX:x,clientY:y,view:window};
        try{e.dispatchEvent(new PointerEvent('pointerdown',o));}catch(_){}
        e.dispatchEvent(new MouseEvent('mousedown',o));
        try{e.dispatchEvent(new PointerEvent('pointerup',o));}catch(_){}
        e.dispatchEvent(new MouseEvent('mouseup',o));
        e.click();if(e.focus)e.focus();})(\(p.x),\(p.y));
        """
        evaluateJavaScript(js, completionHandler: nil)
    }
}
