import SwiftUI
import WebKit

struct OfficialForm: UIViewRepresentable {
    let service: StudentService
    let client: AcademicClient
    let row: StudentApplication?

    var contact: [String: String] = [:]

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        if service == .vacation, row == nil, !contact.isEmpty,
            let data = try? JSONEncoder().encode(contact)
        {
            let script = """
                if (location.origin === 'https://xgxt.mju.edu.cn' && location.pathname === '/apply/lxqxdj') {
                    const saved = \(String(decoding: data, as: UTF8.self));
                    const observer = new MutationObserver(() => {
                        for (const label of document.querySelectorAll('label')) {
                            const text = label.textContent.replace(/[\\s*：:]/g, '');
                            const key = text === '紧急联系人姓名' ? 'name' :
                                ['紧急联系人联系方式','紧急联系人电话'].includes(text) ? 'phone' : null;
                            const input = label.closest('.el-form-item')?.querySelector('input');
                            if (!key || !saved[key] || !input || input.disabled || input.readOnly) continue;
                            if (!input.value) {
                                input.value = saved[key];
                                input.dispatchEvent(new Event('input', { bubbles: true }));
                            }
                            delete saved[key];
                        }
                        if (!Object.keys(saved).length) observer.disconnect();
                    });
                    observer.observe(document.body, { childList: true, subtree: true });
                }
                """
            config.userContentController.addUserScript(
                WKUserScript(
                    source: script, injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true, in: .defaultClient))
        }
        let view = WKWebView(frame: .zero, configuration: config)
        Task {
            for cookie in await client.studentCookies() where cookie.domain == "xgxt.mju.edu.cn" {
                await config.websiteDataStore.httpCookieStore.setCookie(cookie)
            }
            var url = service.applicationURL
            if let row {
                let code = service.rawValue
                let root = CampusHTTP.student.deletingLastPathComponent()
                url = CampusHTTP.url(
                    root.appending(path: "apply-detail/\(code)/\(code)/result/\(row.instance)"),
                    query: [("id", row.id), ("sceneCode", "xssqck")])
            }
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}

#if DEBUG
    #Preview { OfficialForm(service: .leave, client: AcademicClient(portal: .student), row: nil) }
#endif
