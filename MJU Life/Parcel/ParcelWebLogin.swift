import SwiftUI
import WebKit

/// 淘宝的账号选择和额外身份核验均交给登录页完成。顺丰短信由用户通过极验后发起。
struct ParcelWebLogin: UIViewRepresentable {
    enum Result {
        case taobao(ParcelAccount)
        case captcha([String: String])
        case failed
    }

    let taobao: Bool
    let didFinish: (Result) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        if !taobao { config.userContentController.add(context.coordinator, name: "verification") }
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.scrollView.keyboardDismissMode = .onDrag
        if taobao {
            view.load(URLRequest(url: URL(string: "https://login.m.taobao.com/login.htm")!))
            let cookies = config.websiteDataStore.httpCookieStore
            cookies.add(context.coordinator)
        } else {
            view.loadHTMLString(
                Self.challenge,
                baseURL: URL(string: "https://mcs-mimp-web.sf-express.com/")
            )
        }
        return view
    }

    func updateUIView(_: WKWebView, context _: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.completed = true
        view.configuration.websiteDataStore.httpCookieStore.remove(coordinator)
        view.configuration.userContentController.removeScriptMessageHandler(forName: "verification")
        view.stopLoading()
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKHTTPCookieStoreObserver,
        WKScriptMessageHandler
    {
        let login: ParcelWebLogin
        var completed = false

        init(_ login: ParcelWebLogin) { self.login = login }

        private func finish(_ result: Result) {
            guard !completed else { return }
            completed = true
            login.didFinish(result)
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            Task {
                let cookies = await cookieStore.allCookies()
                var jar: [String: String] = [:]
                for cookie in cookies
                    where cookie.domain == ".taobao.com" || cookie.domain == "taobao.com"
                    || cookie.domain == ".m.taobao.com" || cookie.domain == "h5api.m.taobao.com"
                {
                    if !cookie.value.isEmpty { jar[cookie.name] = cookie.value }
                }
                guard let number = jar["unb"], number != "0", jar["cookie2"] != nil else { return }
                let token = jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
                finish(.taobao(ParcelAccount(platform: .cainiao, number: number, token: token)))
            }
        }

        func webView(_: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void)
        {
            let scheme = action.request.url?.scheme
            decisionHandler(scheme == "https" || scheme == "about" ? .allow : .cancel)
        }

        func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!,
                     withError error: Error)
        {
            if (error as NSError).code != NSURLErrorCancelled { finish(.failed) }
        }

        func userContentController(_: WKUserContentController,
                                   didReceive message: WKScriptMessage)
        {
            guard message.frameInfo.isMainFrame,
                  let values = message.body as? [String: String],
                  ["lot_number", "captcha_output", "pass_token", "gen_time"].allSatisfy({
                      values[$0]?.isEmpty == false
                  }) else { finish(.failed); return }
            finish(.captcha(values))
        }
    }

    private static let challenge = """
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <body style="text-align:center;font:16px system-ui;color:#666;padding-top:20vh">
    正在加载安全验证…
    <script>
    function failed(){ window.webkit.messageHandlers.verification.postMessage({}); }
    </script>
    <script src="https://static.geetest.com/v4/gt4.js" onerror="failed()"></script>
    <script>
    initGeetest4({captchaId:"d6ee898c223af2b2374447d5af25d51b",product:"bind"}, cap => {
        cap.onReady(()=>cap.showCaptcha());
        cap.onError(failed);
        cap.onClose(failed);
        cap.onSuccess(()=>{
            const v = cap.getValidate();
            window.webkit.messageHandlers.verification.postMessage({
                lot_number:v.lot_number, captcha_output:v.captcha_output,
                pass_token:v.pass_token, gen_time:String(v.gen_time)
            });
        });
    });
    </script>
    </body>
    """
}

#if DEBUG
    #Preview("网页验证") { ParcelWebLogin(taobao: true) { _ in } }
#endif
