//
//  WebViewHandler.swift
//  ARTLY
//

import UIKit
import WebKit
import AVFoundation

// MARK: - Delegate Protocol
protocol WebViewHandlerDelegate: AnyObject {
    func webViewLoadingStateChanged(isLoading: Bool)
    func webViewShouldOpenExternal(url: URL) -> Bool
    func webViewNeedsPermissionAlert()
    func webViewDidReceiveJSMessage(name: String, body: Any)
}

// MARK: - WebViewHandler Class
final class WebViewHandler: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    
    // MARK: - Constants
    private let messageHandlerName = "NativeBridge"
    private let setUserIdHandlerName = "setUserId"
    private let getFcmTokenHandlerName = "getFcmToken"
    
    // MARK: - Properties
    weak var delegate: WebViewHandlerDelegate?
    let webView: WKWebView

    // MARK: - Init
    override init() {
        let webConfiguration = WKWebViewConfiguration()
        
        self.webView = WKWebView(frame: .zero, configuration: webConfiguration)
        
        super.init() // ✅ NSObject 초기화
        
        setupUserContentController(webConfiguration.userContentController)
        
        self.webView.navigationDelegate = self
        self.webView.uiDelegate = self
        self.webView.allowsBackForwardNavigationGestures = true
        self.webView.translatesAutoresizingMaskIntoConstraints = false
        self.webView.configuration.preferences.javaScriptEnabled = true
        
        if #available(iOS 14.0, *) {
            self.webView.configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        }
        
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
    
    // MARK: - Public Methods
    func loadInitialPage() {
        guard let url = URL(string: "https://artly.soundgram.co.kr/") else { return }
        
        let request = URLRequest(url: url)
        delegate?.webViewLoadingStateChanged(isLoading: true)
        
        DispatchQueue.main.async { [weak self] in
            self?.webView.load(request)
        }
    }
    
    // MARK: - Private Setup Methods
    private func setupUserContentController(_ contentController: WKUserContentController) {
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
        
        // [Script 2] iOS Service Worker 충돌 방지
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
    }
}

// MARK: - WKNavigationDelegate Implementation
// ✅ Extension에는 프로토콜 이름을 제거하여 'Redundant conformance' 오류 해결
extension WebViewHandler {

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

        // 1. target="_blank" (새 창 열기) 처리
        // 링크가 새 창을 요구하는 경우(targetFrame이 nil), 현재 웹뷰에서 로드하도록 강제
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
            decisionHandler(.cancel)
            return
        }

        // 2. [핵심] 서브 프레임(iframe) 내부 동작은 무조건 허용
        // "Attempting to perform subframe navigation" 오류 및 기능 차단 방지
        if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
            decisionHandler(.allow)
            return
        }

        // 3. 메인 프레임(전체 화면) 이동일 때만 외부 링크인지 확인
        if delegate?.webViewShouldOpenExternal(url: url) == true {
            // 외부 링크라면 Safari 앱으로 열기
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            
            // 웹뷰 내부 이동은 취소
            decisionHandler(.cancel)
            return
        }

        // 내부 링크라면 웹뷰 이동 허용
        decisionHandler(.allow)
    }
    
    // 렌더링 프로세스 종료 시 자동 새로고침 (흰 화면 방지)
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - WKUIDelegate Implementation
extension WebViewHandler {
    
    // 1. Alert 처리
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

    // 2. Confirm 처리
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
    
    // 3. 새 창 열기 (window.open / target="_blank") 처리
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // 외부 링크/내부 링크 판단하여 Safari로 열거나 현재 웹뷰에서 로드
        if let url = navigationAction.request.url {
            if delegate?.webViewShouldOpenExternal(url: url) == true {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            } else {
                webView.load(navigationAction.request)
            }
        }
        return nil // 새 WKWebView를 만들지 않음 (팝업 차단)
    }

    // 4. 권한 요청 (카메라 등)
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

// MARK: - WKScriptMessageHandler Implementation
extension WebViewHandler {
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
