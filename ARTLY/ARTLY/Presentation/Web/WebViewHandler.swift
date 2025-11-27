import UIKit
import WebKit
import AVFoundation

protocol WebViewHandlerDelegate: AnyObject {
    func webViewLoadingStateChanged(isLoading: Bool)
    func webViewShouldOpenExternal(url: URL) -> Bool
    func webViewNeedsPermissionAlert()
    func webViewDidReceiveJSMessage(name: String, body: Any)
}

final class WebViewHandler: NSObject {
    
    private let messageHandlerName = "NativeBridge"
    private let setUserIdHandlerName = "setUserId"
    private let getFcmTokenHandlerName = "getFcmToken"
    
    weak var delegate: WebViewHandlerDelegate?
    
    let webView: WKWebView

    override init() {
        print("[WebViewHandler] 🏗️ 초기화 시작")
        
        // ✅ 1단계: Configuration 설정
        let webConfiguration = WKWebViewConfiguration()
        
        // ✅ 2단계: WKWebView 생성
        self.webView = WKWebView(frame: .zero, configuration: webConfiguration)
        
        //self.webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"
        
        // ✅ 3단계: super.init() 호출
        super.init()
        
        // ✅ 4단계: 설정
        let contentController = webView.configuration.userContentController
        
        // zoom 방지 스크립트 추가
        let script = WKUserScript(
            source: """
            var meta = document.createElement('meta');
            meta.name = 'viewport';
            meta.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no';
            var head = document.getElementsByTagName('head')[0];
            if (head) { head.appendChild(meta); }
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        contentController.addUserScript(script)
        
        let debugScript = WKUserScript(
            source: """
            window.onerror = function(msg, url, line, col, error) {
                var body = {
                    name: 'NativeBridge', // 메시지 핸들러 이름
                    body: {
                        type: 'JS_ERROR',
                        message: msg,
                        line: line
                    }
                };
                // 에러를 네이티브로 전송
                window.webkit.messageHandlers.NativeBridge.postMessage(body.body);
            };
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        contentController.addUserScript(debugScript)
        
        // 2. 👇 [추가] Service Worker 에러 방지용 가짜 객체 주입
        let swPolyfillScript = WKUserScript(
            source: """
            if (typeof navigator.serviceWorker === 'undefined') {
                // navigator.serviceWorker가 없으면 깡통 객체를 만들어서 에러를 막음
                Object.defineProperty(navigator, 'serviceWorker', {
                    value: {
                        register: function() { return Promise.resolve(); },
                        addEventListener: function() {},
                        removeEventListener: function() {},
                        ready: Promise.resolve()
                    },
                    writable: false
                });
            }
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        contentController.addUserScript(swPolyfillScript)
        
        // 메시지 핸들러 등록
        contentController.add(self, name: messageHandlerName)
        contentController.add(self, name: setUserIdHandlerName)
        contentController.add(self, name: getFcmTokenHandlerName)
        
        print("[WebViewHandler] ✅ 메시지 핸들러 등록 완료: \(messageHandlerName), \(setUserIdHandlerName), \(getFcmTokenHandlerName)")
        
        // ✅ 5단계: WebView Delegate 및 기타 설정
        self.webView.navigationDelegate = self
        self.webView.uiDelegate = self
        self.webView.allowsBackForwardNavigationGestures = true
        self.webView.translatesAutoresizingMaskIntoConstraints = false
        
        // ✅ 추가 설정
        self.webView.configuration.preferences.javaScriptEnabled = true
        if #available(iOS 14.0, *) {
            self.webView.configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        }
        
        // 디버깅 가능하도록 설정 (iOS 16.4+)
        if #available(iOS 16.4, *) {
            self.webView.isInspectable = true
        }
        
        print("[WebViewHandler] ✅ 초기화 완료")
    }

    deinit {
        print("[WebViewHandler] ♻️ deinit")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: messageHandlerName)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: setUserIdHandlerName)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: getFcmTokenHandlerName)
    }

    func loadInitialPage() {
        guard let url = URL(string: "https://artly.soundgram.co.kr/") else {
            print("[WebViewHandler] ❌ Invalid URL")
            return
        }
        
        print("[WebViewHandler] 🚀 페이지 로드 시작: \(url.absoluteString)")
        
        let request = URLRequest(url: url)
        delegate?.webViewLoadingStateChanged(isLoading: true)
        
        DispatchQueue.main.async { [weak self] in
            self?.webView.load(request)
            print("[WebViewHandler] 📱 load() 메서드 호출 완료")
        }
    }
}

// MARK: - WKNavigationDelegate
extension WebViewHandler: WKNavigationDelegate {

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        print("[WebViewHandler] 🔄 didStartProvisionalNavigation")
        delegate?.webViewLoadingStateChanged(isLoading: true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        print("[WebViewHandler] ✅ didFinish - 로딩 완료")
        print("[WebViewHandler] 현재 URL: \(webView.url?.absoluteString ?? "nil")")
        print("[WebViewHandler] 현재 Title: \(webView.title ?? "nil")")
        delegate?.webViewLoadingStateChanged(isLoading: false)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        print("[WebViewHandler] ❌ didFail: \(error.localizedDescription)")
        delegate?.webViewLoadingStateChanged(isLoading: false)
    }
    
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        print("[WebViewHandler] ❌ didFailProvisionalNavigation: \(error.localizedDescription)")
        print("[WebViewHandler] Error code: \((error as NSError).code)")
        delegate?.webViewLoadingStateChanged(isLoading: false)
    }
    
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            print("[WebViewHandler] ⚠️ decidePolicyFor - URL이 nil")
            decisionHandler(.allow)
            return
        }
        
        print("[WebViewHandler] 🔍 decidePolicyFor: \(url.absoluteString)")
        
        if delegate?.webViewShouldOpenExternal(url: url) == true {
            print("[WebViewHandler] 🌐 외부 브라우저로 열기")
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        
        print("[WebViewHandler] ✓ Navigation 허용")
        decisionHandler(.allow)
    }
    
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if let httpResponse = navigationResponse.response as? HTTPURLResponse {
            print("[WebViewHandler] 📥 HTTP Status: \(httpResponse.statusCode)")
        }
        decisionHandler(.allow)
    }
    
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        print("[WebViewHandler] ⚠️ WebContent Process Terminated - 자동 새로고침")
        webView.reload()
    }
}

// MARK: - WKUIDelegate
extension WebViewHandler: WKUIDelegate {
    
    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        print("[WebViewHandler] 🔔 JS Alert: \(message)")
        let alertController = UIAlertController(title: "", message: message, preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: "확인", style: .default, handler: { _ in
            completionHandler()
        }))
        webView.presentingViewController()?.present(alertController, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        print("[WebViewHandler] 🔔 JS Confirm: \(message)")
        let alertController = UIAlertController(title: "", message: message, preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: "취소", style: .cancel, handler: { _ in
            completionHandler(false)
        }))
        alertController.addAction(UIAlertAction(title: "확인", style: .default, handler: { _ in
            completionHandler(true)
        }))
        webView.presentingViewController()?.present(alertController, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        print("[WebViewHandler] 📷 카메라 권한 요청")
        guard type == .camera else {
            decisionHandler(.deny)
            return
        }

        let authStatus = AVCaptureDevice.authorizationStatus(for: .video)
        switch authStatus {
        case .authorized:
            print("[WebViewHandler] ✅ 카메라 권한 승인됨")
            decisionHandler(.grant)
        case .notDetermined:
            print("[WebViewHandler] ❓ 카메라 권한 미결정 - 요청 중")
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if !granted {
                        print("[WebViewHandler] ❌ 카메라 권한 거부됨")
                        self.delegate?.webViewNeedsPermissionAlert()
                    }
                    decisionHandler(granted ? .grant : .deny)
                }
            }
        case .denied, .restricted:
            print("[WebViewHandler] ❌ 카메라 권한 거부됨 (이전에 거부)")
            delegate?.webViewNeedsPermissionAlert()
            decisionHandler(.deny)
        @unknown default:
            decisionHandler(.deny)
        }
    }
}

// MARK: - WKScriptMessageHandler
extension WebViewHandler: WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        print("[WebViewHandler] 💬 JS 메시지 수신: \(message.name)")
        print("[WebView Bridge Log] \(message.name): \(message.body)")
        
        switch message.name {
        case setUserIdHandlerName:
            handleSetUserId(message: message)
            
        case getFcmTokenHandlerName:
            handleGetFcmToken(message: message)
            
        case messageHandlerName:
            delegate?.webViewDidReceiveJSMessage(name: message.name, body: message.body)
            
        default:
            print("[WebViewHandler] ⚠️ 알 수 없는 메시지: \(message.name)")
            break
        }
    }
    
    private func handleSetUserId(message: WKScriptMessage) {
        // 타입 안전하게 변환
        var finalUserId: Int? = nil
        
        if let intValue = message.body as? Int { finalUserId = intValue }
        else if let strValue = message.body as? String { finalUserId = Int(strValue) }
        else if let doubleValue = message.body as? Double { finalUserId = Int(doubleValue) }
        else if let numValue = message.body as? NSNumber { finalUserId = numValue.intValue }
        
        guard let userId = finalUserId else {
            print("[WebViewHandler] ❌ Invalid userId format: \(message.body)")
            return
        }
        
        print("[WebViewHandler] ✅ userId 수신: \(userId)")
        
        // userId 저장
        FCMService.shared.saveUserId(userId)
        
        // FCM 토큰이 있으면 서버로 전송
        if let token = FCMService.shared.getToken() {
            print("[WebViewHandler] 📤 FCM 토큰이 있음 - 서버로 전송")
            FCMService.shared.sendTokenToServer(token, userId: userId)
        } else {
            print("[WebViewHandler] ⏳ FCM 토큰 없음 - 나중에 전송됨")
        }
    }
    
    private func handleGetFcmToken(message: WKScriptMessage) {
        let token = FCMService.shared.getToken() ?? ""
        
        print("[WebViewHandler] 📥 getFcmToken 요청 - 토큰: \(token.isEmpty ? "없음" : "있음")")
        
        let script = """
            if (window.receiveFcmToken) {
                window.receiveFcmToken('\(token)');
                console.log('[iOS Native] FCM 토큰 전달 완료');
            } else {
                console.log('[iOS Native] window.receiveFcmToken 함수가 없습니다');
            }
        """
        
        webView.evaluateJavaScript(script) { result, error in
            if let error = error {
                print("[WebViewHandler] ❌ JS 실행 실패: \(error)")
            } else {
                print("[WebViewHandler] ✅ JS로 토큰 전달 완료")
            }
        }
    }
}

extension WKWebView {
    func presentingViewController() -> UIViewController? {
        var responder: UIResponder? = self
        while let nextResponder = responder?.next {
            responder = nextResponder
            if let vc = responder as? UIViewController {
                return vc
            }
        }
        return nil
    }
}
