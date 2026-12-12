import UIKit
import WebKit

// The launcher view can request only IDs approved when this build was signed.
// Give each game a plain WebKit view without Tauri IPC, account scripts or native handlers.
enum WebPlayers {
    static let titles: [String: URL] = {
        guard let file = Bundle.main.url(forResource: "WebPlayers", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let entries = try? JSONDecoder().decode([String: URL].self, from: data) else { return [:] }
        return entries.filter { $0.value.scheme == "https" && $0.value.host != nil }
    }()
}

@_cdecl("rl_play_store")
func playStore(_ raw: UnsafePointer<CChar>, _ context: UnsafeMutableRawPointer) {
    let id = String(cString: raw)
    DispatchQueue.main.async {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard let window = scene?.keyWindow, let root = window.rootViewController,
              root.presentedViewController == nil else {
            rl_complete(context, false)
            return
        }
        if let name = NativePlayer.titles[id] {
            NativePlayer.start(name: name, launcher: window) { success in rl_complete(context, success) }
            return
        }
        guard let url = WebPlayers.titles[id] else {
            rl_complete(context, false)
            return
        }
        let player = WebPlayer(url: url) { success in rl_complete(context, success) }
        root.present(player, animated: true)
    }
}

private final class WebPlayer: UIViewController, WKNavigationDelegate {
    private let url: URL
    private var completion: ((Bool) -> Void)?
    private let web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retry = UIButton(type: .system)

    init(url: URL, completion: @escaping (Bool) -> Void) {
        self.url = url
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        overrideUserInterfaceStyle = .dark
        let close = UIButton(type: .close)
        close.addTarget(self, action: #selector(exitGame), for: .touchUpInside)
        let host = UILabel()
        host.text = url.host
        host.textColor = .secondaryLabel
        host.font = .preferredFont(forTextStyle: .caption1)
        retry.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        retry.addTarget(self, action: #selector(loadGame), for: .touchUpInside)
        let controls = UIStackView(arrangedSubviews: [close, host, spinner, retry])
        controls.alignment = .center
        controls.spacing = 12
        web.navigationDelegate = self
        web.isOpaque = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        for child in [controls, web] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            controls.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 10),
            controls.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -10),
            controls.topAnchor.constraint(equalTo: safe.topAnchor),
            controls.heightAnchor.constraint(equalToConstant: 44),
            close.widthAnchor.constraint(equalToConstant: 44),
            close.heightAnchor.constraint(equalToConstant: 44),
            retry.widthAnchor.constraint(equalToConstant: 44),
            retry.heightAnchor.constraint(equalToConstant: 44),
            web.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            web.topAnchor.constraint(equalTo: controls.bottomAnchor),
            web.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        ])
        loadGame()
    }

    @objc private func loadGame() {
        spinner.startAnimating()
        retry.isHidden = true
        web.load(URLRequest(url: url, timeoutInterval: 40))
    }

    private func failed() {
        spinner.stopAnimating()
        retry.isHidden = false
    }

    private func finish(_ success: Bool) {
        spinner.stopAnimating()
        completion?(success)
        completion = nil
    }

    @objc private func exitGame() {
        web.navigationDelegate = nil
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
        finish(false)
        dismiss(animated: true)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let target = action.request.url, target.scheme == "https", target.host == url.host,
              target.port == url.port, target.path.hasPrefix(url.path) else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
            failed()
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(true)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { failed() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failed()
    }
}
