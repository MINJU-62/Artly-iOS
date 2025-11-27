// WebViewController.swift - 수정됨

import UIKit
import WebKit

typealias ActivityIndicatorType = UIActivityIndicatorView

class WebViewController: UIViewController {

    // MARK: - Properties
    
    private let webViewHandler: WebViewHandler = WebViewHandler()
    
    private var webView: WKWebView {
        return webViewHandler.webView
    }
    
    let activityIndicator = ActivityIndicatorType(style: .large)

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        
        print("[WebViewController] viewDidLoad 시작")
        
        // 1. Delegate 설정
        webViewHandler.delegate = self
        
        // 2. UI 설정
        setupUI()
        
        // 3. FCM 초기화 (비동기로 실행하여 UI 블로킹 방지)
        DispatchQueue.global(qos: .background).async {
            FCMService.shared.fetchCurrentToken()
        }
        
        // 4. 페이지 로드
        webViewHandler.loadInitialPage()
        
        print("[WebViewController] viewDidLoad 완료")
    }
    
    // MARK: - Setup

    private func setupUI() {
        print("[WebViewController] setupUI 시작")
        
        view.backgroundColor = .white
        
        // WebView 추가
        view.addSubview(webView)
        
        // ActivityIndicator 추가
        view.addSubview(activityIndicator)
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        activityIndicator.color = .gray

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            // WebView constraints
            webView.topAnchor.constraint(equalTo: safeArea.topAnchor),
            webView.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            
            // ActivityIndicator constraints
            activityIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            activityIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
        
        print("[WebViewController] setupUI 완료")
        print("[WebViewController] WebView frame: \(webView.frame)")
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        print("[WebViewController] viewDidLayoutSubviews - WebView frame: \(webView.frame)")
    }
    
    /// 권한 거부 시 사용자에게 설정 앱으로 이동하도록 안내하는 Alert
    private func showPermissionDeniedAlert() {
        let alert = UIAlertController(
            title: "카메라 접근 불가",
            message: "카메라를 사용하려면 '설정'에서 카메라 접근 권한을 허용해주세요.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "설정으로 이동", style: .default) { _ in
            guard let settingsUrl = URL(string: UIApplication.openSettingsURLString),
                  UIApplication.shared.canOpenURL(settingsUrl) else { return }
            UIApplication.shared.open(settingsUrl)
        })
        alert.addAction(UIAlertAction(title: "취소", style: .cancel))
        self.present(alert, animated: true)
    }
}

// MARK: - WebViewHandlerDelegate
extension WebViewController: WebViewHandlerDelegate {
    
    func webViewLoadingStateChanged(isLoading: Bool) {
        print("[WebViewController] Loading state changed: \(isLoading)")
        DispatchQueue.main.async {
            if isLoading {
                self.activityIndicator.startAnimating()
            } else {
                self.activityIndicator.stopAnimating()
            }
        }
    }
    
    func webViewShouldOpenExternal(url: URL) -> Bool {
        let appHost = URL(string: "https://artly.soundgram.co.kr/")?.host
        let targetHost = url.host
        
        let shouldOpen = targetHost != appHost && (url.scheme == "http" || url.scheme == "https")
        print("[WebViewController] Should open external: \(shouldOpen) for URL: \(url)")
        
        return shouldOpen
    }

    func webViewNeedsPermissionAlert() {
        DispatchQueue.main.async {
            self.showPermissionDeniedAlert()
        }
    }
    
    func webViewDidReceiveJSMessage(name: String, body: Any) {
        print("[WebViewController] JS Message Received (\(name)): \(body)")
    }
}
