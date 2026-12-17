import Cocoa
import WebKit

let clickScript = """
document.addEventListener('click', function (e) {
  var box = e.target.closest('img, figure, a[href*="/view/"]');
  if (!box) return;
  var img = box.tagName === 'IMG' ? box : box.querySelector('img');
  var src = img && (img.currentSrc || img.src);
  if (!src || !/^https:\\/\\/media\\d*\\.tenor\\.com\\//.test(src)) return;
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

/// 썸네일 주소(webp, 작은 gif)를 원본 크기 GIF 주소로 바꾼다.
func fullGifURL(_ src: String) -> URL? {
    let pattern = #"^https://media\d*\.tenor\.com/(?:m/)?([A-Za-z0-9_-]+)AAA[A-Za-z0-9_-]{2}/([^/?#]+)\.(?:gif|webp|png|mp4)"#
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: src, range: NSRange(src.startIndex..., in: src)),
          let id = Range(match.range(at: 1), in: src),
          let name = Range(match.range(at: 2), in: src) else { return nil }
    return URL(string: "https://media.tenor.com/\(src[id])AAAAC/\(src[name]).gif")
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    var window: NSWindow!
    var webView: WKWebView!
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
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true

        search.placeholderString = "Tenor에서 검색 후 Enter"
        search.sendsWholeSearchString = true
        search.target = self
        search.action = #selector(runSearch)

        status.isSelectable = true
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let back = NSButton(title: "◀", target: self, action: #selector(goBack))
        let top = NSStackView(views: [back, search, fileOnly])
        let stack = NSStackView(views: [top, webView, status])
        stack.orientation = .vertical
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "GifPick"
        window.contentView = stack
        NSLayoutConstraint.activate([
            top.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16),
            webView.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16),
            webView.heightAnchor.constraint(greaterThanOrEqualToConstant: 400),
        ])
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(search)
        webView.load(URLRequest(url: URL(string: "https://tenor.com/ko/")!))
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    @objc func goBack() { webView.goBack() }

    @objc func focusSearch() { window.makeFirstResponder(search) }

    @objc func runSearch() {
        let words = search.stringValue.split(separator: " ").joined(separator: "-")
        guard !words.isEmpty,
              let encoded = words.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-"))),
              let url = URL(string: "https://tenor.com/ko/search/\(encoded)-gifs") else { return }
        webView.load(URLRequest(url: url))
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let src = message.body as? String else { return }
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

    // Tenor 밖의 링크는 기본 브라우저로 연다.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, action.targetFrame?.isMainFrame == true,
           let host = url.host, host != "tenor.com", !host.hasSuffix(".tenor.com") {
            if action.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if url.host?.hasSuffix("tenor.com") == true { webView.load(action.request) }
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
