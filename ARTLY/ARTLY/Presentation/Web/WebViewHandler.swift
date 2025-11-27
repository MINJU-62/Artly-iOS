// WebViewHandler.swift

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
    
    // MARK: - Constants
    private let messageHandlerName = "NativeBridge"
    private let setUserIdHandlerName = "setUserId"
    private let getFcmTokenHandlerName = "getFcmToken"
    
    // MARK: - Properties
    weak var delegate: WebViewHandlerDelegate?
    let webView: WKWebView

    // MARK: - Init
    override init() {
        // 1. Configuration 설정
        let webConfiguration = WKWebViewConfiguration()
        
        // 2. WKWebView 생성
        self.webView = WKWebView(frame: .zero, configuration: webConfiguration)
        
        // User-Agent 설정 (서버 차단이나 모바일 뷰 깨짐 방지를 위해 기본값 사용 권장)
        // self.webView.customUserAgent = "..." // 필요 시에만 주석 해제
        
        super.init()
        
        // 3. UserContentController 설정
        let contentController = webView.configuration.userContentController
        
        // [Script 1] Zoom 방지
        let zoomScript = WKUserScript(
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
        contentController.addUserScript(zoomScript)
        
        // [Script 2] iOS Service Worker 충돌 방지 (흰 화면 방지용 안전 장치)
        let swPolyfillScript = WKUserScript(
            source: """
            if (typeof navigator.serviceWorker === 'undefined') {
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
        
        // [Handlers] 메시지 핸들러 등록
        contentController.add(self, name: messageHandlerName)
        contentController.add(self, name: setUserIdHandlerName)
        contentController.add(self, name: getFcmTokenHandlerName)
        
        // 4. Delegate 및 설정
        self.webView.navigationDelegate = self
        self.webView.uiDelegate = self
        self.webView.allowsBackForwardNavigationGestures = true
        self.webView.translatesAutoresizingMaskIntoConstraints = false
        
        self.webView.configuration.preferences.javaScriptEnabled = true
        if #available(iOS 14.0, *) {
            self.webView.configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        }
        
        // iOS 16.4+ 디버깅 허용 (배포 시 필요 없으면 #if DEBUG로 감싸도 됨)
        if #available(iOS 16.4, *) {
            self.webView.isInspectable = true
        }
    }

    deinit {
        webView.configuration.userContentController.removeAllUserScripts()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: messageHandlerName)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: setUserIdHandlerName)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: getFcmTokenHandlerName)
    }

    func loadInitialPage() {
        guard let url = URL(string: "https://artly.soundgram.co.kr/") else { return }
        
        let request = URLRequest(url: url)
        delegate?.webViewLoadingStateChanged(isLoading: true)
        
        DispatchQueue.main.async { [weak self] in
            self?.webView.load(request)
        }
    }
}

// MARK: - WKNavigationDelegate
extension WebViewHandler: WKNavigationDelegate {

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        delegate?.webViewLoadingStateChanged(isLoading: true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        delegate?.webViewLoadingStateChanged(isLoading: false)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        delegate?.webViewLoadingStateChanged(isLoading: false)
    }
    
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        delegate?.webViewLoadingStateChanged(isLoading: false)
    }
    
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        
        if delegate?.webViewShouldOpenExternal(url: url) == true {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        
        decisionHandler(.allow)
    }
    
    // 렌더링 프로세스 종료 시 자동 새로고침 (흰 화면 방지)
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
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
        let alertController = UIAlertController(title: nil, message: message, preferredStyle: .alert)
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
        let alertController = UIAlertController(title: nil, message: message, preferredStyle: .alert)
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
        guard type == .camera else {
            decisionHandler(.deny)
            return
        }

        let authStatus = AVCaptureDevice.authorizationStatus(for: .video)
        switch authStatus {
        case .authorized:
            decisionHandler(.grant)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if !granted {
                        self.delegate?.webViewNeedsPermissionAlert()
                    }
                    decisionHandler(granted ? .grant : .deny)
                }
            }
        case .denied, .restricted:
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
        switch message.name {
        case setUserIdHandlerName:
            handleSetUserId(message: message)
            
        case getFcmTokenHandlerName:
            handleGetFcmToken(message: message)
            
        case messageHandlerName:
            delegate?.webViewDidReceiveJSMessage(name: message.name, body: message.body)
            
        default:
            break
        }
    }
    
    private func handleSetUserId(message: WKScriptMessage) {
        var finalUserId: Int? = nil
        
        if let intValue = message.body as? Int { finalUserId = intValue }
        else if let strValue = message.body as? String { finalUserId = Int(strValue) }
        else if let doubleValue = message.body as? Double { finalUserId = Int(doubleValue) }
        else if let numValue = message.body as? NSNumber { finalUserId = numValue.intValue }
        
        guard let userId = finalUserId else { return }
        
        // 1. UserID 저장
        FCMService.shared.saveUserId(userId)
        
        // 2. 현재 토큰이 있다면 서버로 즉시 전송
        if let token = FCMService.shared.getToken() {
            FCMService.shared.sendTokenToServer(token, userId: userId)
        }
    }
    
    private func handleGetFcmToken(message: WKScriptMessage) {
        let token = FCMService.shared.getToken() ?? ""
        
        let script = """
            if (window.receiveFcmToken) {
                window.receiveFcmToken('\(token)');
            }
        """
        
        webView.evaluateJavaScript(script, completionHandler: nil)
    }
}

// MARK: - Helper Extension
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
