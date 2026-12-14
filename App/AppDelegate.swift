import UIKit
import WebKit
import UniformTypeIdentifiers

/// Serves the game at app://local/ so fetch() and saves (localStorage) work like a
/// normal web origin. Files come from the latest downloaded update, else the bundle.
final class GameSchemeHandler: NSObject, WKURLSchemeHandler {
    let updater: GameUpdater
    init(updater: GameUpdater) { self.updater = updater }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        path = String(path.dropFirst())
        guard let file = updater.resolve(path),
              let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            let resp = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!
            task.didReceive(resp); task.didReceive(Data()); task.didFinish()
            return
        }
        let ext = (path as NSString).pathExtension
        let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
        let headers = ["Content-Type": mime, "Content-Length": String(data.count),
                       "Access-Control-Allow-Origin": "*", "Cache-Control": "no-cache"]
        let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(resp)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

final class GameViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    var webView: WKWebView!
    let updater = GameUpdater()
    lazy var handler = GameSchemeHandler(updater: updater)

    override func loadView() {
        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(handler, forURLScheme: "app")
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        if let js = Bundle.main.url(forResource: "updater", withExtension: "js"),
           let src = try? String(contentsOf: js) {
            cfg.userContentController.addUserScript(
                WKUserScript(source: src, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        cfg.userContentController.add(self, name: "trsApp")
        webView = WKWebView(frame: .zero, configuration: cfg)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        webView.load(URLRequest(url: URL(string: "app://local/index.html")!))
        NotificationCenter.default.addObserver(self, selector: #selector(saveGame),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resumed),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    /// Autosave when the app goes to the background (iOS may close it later).
    @objc func saveGame() { webView.evaluateJavaScript("window.trsApp&&trsApp.save()") }
    @objc func resumed() { webView.evaluateJavaScript("window.trsApp&&trsApp.check(false)") }

    private func send(_ fn: String, _ obj: Encodable) {
        guard let d = try? JSONEncoder().encode(AnyEncodable(obj)), let s = String(data: d, encoding: .utf8) else { return }
        DispatchQueue.main.async { self.webView.evaluateJavaScript("window.trsApp&&trsApp.\(fn)(\(s))") }
    }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "info":
            send("onInfo", ["label": updater.active.label, "build": String(updater.active.build),
                            "app": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""])
        case "check":
            Task { send("onCheck", await updater.check()) }
        case "install":
            Task {
                do {
                    var last = Date.distantPast
                    try await updater.install { done, total in
                        if Date().timeIntervalSince(last) > 0.25 || done == total {
                            last = Date()
                            self.send("onProgress", ["done": done, "total": total])
                        }
                    }
                    DispatchQueue.main.async { self.webView.reload() }
                } catch {
                    send("onError", ["error": error.localizedDescription])
                }
            }
        default: break
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "ยกเลิก", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "ตกลง", style: .default) { _ in completionHandler(true) })
        present(a, animated: true)
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
}

struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ v: Encodable) { value = v }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = GameViewController()
        window?.makeKeyAndVisible()
        return true
    }
}
