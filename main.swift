import Cocoa
import WebKit

let clickScript = """
document.addEventListener('mousedown', function () {
  window.webkit.messageHandlers.active.postMessage(location.host);
}, true);
document.addEventListener('click', function (e) {
  var box = e.target.closest('img, figure, a[href*="/view/"]');
  if (!box) return;
  var img = box.tagName === 'IMG' ? box : box.querySelector('img');
  var src = img && (img.currentSrc || img.src);
  if (!src || !/^https:\\/\\/media\\d*\\.(giphy|tenor)\\.com\\//.test(src)) return;
  e.preventDefault();
  e.stopImmediatePropagation();
  if (e.altKey) {
    var link = img.closest('a');
    if (link) location.href = link.href;
    return;
  }
  window.webkit.messageHandlers.copyGif.postMessage(src);
}, true);
"""

enum Site: Int, CaseIterable {
    case giphy, tenor

    var home: URL { URL(string: self == .giphy ? "https://giphy.com/" : "https://tenor.com/")! }

    func searchURL(_ words: String) -> URL? {
        guard let encoded = words.addingPercentEncoding(
            withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-"))) else { return nil }
        switch self {
        case .giphy: return URL(string: "https://giphy.com/search/\(encoded)")
        case .tenor: return URL(string: "https://tenor.com/search/\(encoded)-gifs")
        }
    }

    func owns(_ host: String?) -> Bool {
        guard let host = host else { return false }
        let domain = self == .giphy ? "giphy.com" : "tenor.com"
        return host == domain || host.hasSuffix("." + domain)
    }

    static func of(_ host: String?) -> Site? { allCases.first { $0.owns(host) } }
}

/// 미리보기 주소를 원본 크기 GIF 주소로 바꾼다.
func fullGifURL(_ src: String) -> URL? {
    guard let components = URLComponents(string: src), let host = components.host else { return nil }
    let pathParts = components.path.split(separator: "/").map(String.init)
    var original = components
    if host.range(of: #"^media\d*\.giphy\.com$"#, options: .regularExpression) != nil {
        guard pathParts.count >= 3, pathParts[0] == "media" else { return nil }
        original.path = "/" + pathParts.dropLast().joined(separator: "/") + "/giphy.gif"
        return original.url
    }
    if host.range(of: #"^media\d*\.tenor\.com$"#, options: .regularExpression) != nil {
        // 예: /5dhfw7W12VUAAAAM/funny-cat.gif → /5dhfw7W12VUAAAAC/funny-cat.gif (AAAAC: 원본 GIF)
        guard pathParts.count >= 2 else { return nil }
        var parts = pathParts
        let i = parts.count - 2
        guard parts[i].count > 5 else { return nil }
        parts[i] = String(parts[i].dropLast(5)) + "AAAAC"
        parts[i + 1] = (parts[i + 1] as NSString).deletingPathExtension + ".gif"
        original.path = "/" + parts.joined(separator: "/")
        return original.url
    }
    return nil
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    var window: NSWindow!
    var webViews: [Site: WKWebView] = [:]
    var activeSite = Site.giphy
    let webArea = NSStackView()
    // 0: GIPHY, 1: Tenor, 2: 같이
    let sourcePicker = NSSegmentedControl(labels: ["GIPHY", "Tenor", "같이"], trackingMode: .selectOne, target: nil, action: nil)
    let search = NSSearchField()
    let status = NSTextField(labelWithString: "GIF를 클릭하면 복사됩니다 (⌥클릭: 상세 페이지)")
    let fileOnly = NSButton(checkboxWithTitle: "파일만 복사", target: nil, action: nil)
    var latestRequest = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        try? FileManager.default.removeItem(at: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("GifPick"))

        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(
            WKUserScript(source: clickScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController.add(self, name: "copyGif")
        config.userContentController.add(self, name: "active")
        webArea.orientation = .horizontal
        webArea.distribution = .fillEqually
        webArea.spacing = 6
        for site in Site.allCases {
            let webView = WKWebView(frame: .zero, configuration: config)
            webView.navigationDelegate = self
            webView.uiDelegate = self
            webView.allowsBackForwardNavigationGestures = true
            webViews[site] = webView
            webArea.addArrangedSubview(webView)
            webView.heightAnchor.constraint(equalTo: webArea.heightAnchor).isActive = true
        }

        sourcePicker.target = self
        sourcePicker.action = #selector(changeSource)
        let saved = UserDefaults.standard.object(forKey: "source") as? Int ?? 2
        sourcePicker.selectedSegment = (0...2).contains(saved) ? saved : 2

        search.placeholderString = "검색 후 Enter"
        search.sendsWholeSearchString = true
        search.target = self
        search.action = #selector(runSearch)

        status.isSelectable = true
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let back = NSButton(title: "◀", target: self, action: #selector(goBack))
        let top = NSStackView(views: [back, sourcePicker, search, fileOnly])
        let stack = NSStackView(views: [top, webArea, status])
        stack.orientation = .vertical
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: sourcePicker.selectedSegment == 2 ? 1100 : 620, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "GifPick"
        window.contentView = stack
        NSLayoutConstraint.activate([
            top.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16),
            webArea.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16),
            webArea.heightAnchor.constraint(greaterThanOrEqualToConstant: 400),
        ])
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(search)
        for (site, webView) in webViews { webView.load(URLRequest(url: site.home)) }
        applySource()
    }

    var visibleSites: [Site] {
        switch sourcePicker.selectedSegment {
        case 0: return [.giphy]
        case 1: return [.tenor]
        default: return Site.allCases
        }
    }

    func applySource() {
        for (site, webView) in webViews { webView.isHidden = !visibleSites.contains(site) }
        if !visibleSites.contains(activeSite) { activeSite = visibleSites[0] }
    }

    @objc func changeSource() {
        UserDefaults.standard.set(sourcePicker.selectedSegment, forKey: "source")
        applySource()
        // 검색어가 있으면 새로 보이는 사이트도 같은 검색 결과를 보여 준다.
        if !search.stringValue.isEmpty { runSearch() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // 마지막으로 클릭한 쪽 웹뷰를 뒤로 보낸다.
    @objc func goBack() { webViews[activeSite]?.goBack() }

    @objc func focusSearch() { window.makeFirstResponder(search) }

    @objc func runSearch() {
        let words = search.stringValue.split(separator: " ").joined(separator: "-")
        guard !words.isEmpty else { return }
        for site in visibleSites {
            guard let url = site.searchURL(words), let webView = webViews[site] else { continue }
            if webView.url != url { webView.load(URLRequest(url: url)) }
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? String else { return }
        if message.name == "active" {
            if let site = Site.of(body) { activeSite = site }
            return
        }
        let src = body
        // 원본 크기 GIF를 먼저 시도하고, 안 되면 화면에 보이는 GIF를 그대로 쓴다.
        var candidates: [URL] = []
        if let full = fullGifURL(src) { candidates.append(full) }
        if let shown = URL(string: src), shown.pathExtension.lowercased() == "gif", !candidates.contains(shown) {
            candidates.append(shown)
        }
        latestRequest += 1
        status.stringValue = "가져오는 중…"
        download(candidates, source: src, request: latestRequest)
    }

    func download(_ candidates: [URL], source: String, request: Int) {
        guard let url = candidates.first else {
            status.stringValue = "복사 실패: \(source)"
            NSLog("GifPick 복사 실패: %@", source)
            return
        }
        URLSession.shared.dataTask(with: url) { data, response, _ in
            DispatchQueue.main.async {
                guard request == self.latestRequest else { return }
                guard let data = data,
                      (response as? HTTPURLResponse)?.statusCode == 200,
                      data.starts(with: Array("GIF8".utf8)) else {
                    self.download(Array(candidates.dropFirst()), source: source, request: request)
                    return
                }
                self.copy(data, named: url.lastPathComponent, id: url.deletingLastPathComponent().lastPathComponent)
            }
        }.resume()
    }

    func copy(_ data: Data, named name: String, id: String) {
        do {
            let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("GifPick/\(id)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent(name)
            try data.write(to: file, options: .atomic)

            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            let ok: Bool
            if fileOnly.state == .on {
                ok = pasteboard.writeObjects([file as NSURL])
            } else {
                let item = NSPasteboardItem()
                item.setString(file.absoluteString, forType: .fileURL)
                item.setData(data, forType: NSPasteboard.PasteboardType("com.compuserve.gif"))
                ok = pasteboard.writeObjects([item])
            }
            status.stringValue = ok ? "✅ 복사 완료. LINE에서 ⌘V" : "클립보드에 쓰지 못했습니다"
        } catch {
            status.stringValue = "저장 실패: \(error.localizedDescription)"
        }
    }

    // GIPHY·Tenor 밖의 링크는 기본 브라우저로 연다.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, action.targetFrame?.isMainFrame == true,
           url.host != nil, Site.of(url.host) == nil {
            if action.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if Site.of(url.host) != nil { webView.load(action.request) }
            else { NSWorkspace.shared.open(url) }
        }
        return nil
    }

    // 메뉴가 없으면 ⌘C, ⌘V, ⌘Q 가 동작하지 않는다.
    func buildMenu() {
        let main = NSMenu()
        func addMenu(_ title: String, _ items: [(String, Selector, String)]) {
            let holder = NSMenuItem()
            let menu = NSMenu(title: title)
            for (label, action, key) in items { menu.addItem(withTitle: label, action: action, keyEquivalent: key) }
            holder.submenu = menu
            main.addItem(holder)
        }
        addMenu("GifPick", [("GifPick 종료", #selector(NSApplication.terminate(_:)), "q")])
        addMenu("편집", [
            ("잘라내기", #selector(NSText.cut(_:)), "x"),
            ("복사", #selector(NSText.copy(_:)), "c"),
            ("붙여넣기", #selector(NSText.paste(_:)), "v"),
            ("전체 선택", #selector(NSText.selectAll(_:)), "a"),
            ("검색창으로", #selector(focusSearch), "l"),
        ])
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
