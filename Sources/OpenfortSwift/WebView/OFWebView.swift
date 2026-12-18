//
//  WebView.swift
//  OpenfortAuthorization
//
//  Created by Pavel Gurkovskii on 2025-06-22.
//

import SwiftUI
import WebKit

internal class OFWebView: WKWebView {
    let fileUrl: URL
    let delegate: WKNavigationDelegate?
    let scriptMessageHandler: WKScriptMessageHandler?
    let provider: String?
    
    init(fileUrl: URL, delegate: WKNavigationDelegate?, scriptMessageHandler: WKScriptMessageHandler?, provider: String? = nil, getAccessToken: (() async throws -> String?)? = nil) {
        self.fileUrl = fileUrl
        self.delegate = delegate
        self.scriptMessageHandler = scriptMessageHandler
        self.provider = provider
        
        // Configure webpage preferences for JavaScript
        let webPagePreferences = WKWebpagePreferences()
        webPagePreferences.allowsContentJavaScript = true

        // Configure the user content controller (message handler for JS-to-Swift bridge)
        let userContentController = WKUserContentController()
        if let messageHandler = scriptMessageHandler {
            userContentController.add(messageHandler, name: "userHandler")
            userContentController.add(messageHandler, name: "secureHandler")
        }
        if let getAccessToken = getAccessToken {
            let authHandler = OFAuthReplyHandler()
            authHandler.getAccessToken = {
                try await getAccessToken()
            }
            userContentController.addScriptMessageHandler(authHandler, contentWorld: .page, name: "authHandler")
        }
        
        // Inject the compiled-in secure storage bridge into all frames (including the embedded iframe).
        // Main-frame scripts (storage.js, openfort.js, utils.js, openfort-sync.js) load via <script> tags in index.html.
        let secureStorageScript = WKUserScript(
            source: OFSecureStorageScript.source,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        userContentController.addUserScript(secureStorageScript)

        let script = OFConfig.openfortSyncScript(provider: provider)
        let userScript = WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        userContentController.addUserScript(userScript)
        

        // Configure the web view
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences = webPagePreferences
        config.setValue(true, forKey: "allowUniversalAccessFromFileURLs")
        config.userContentController = userContentController

        // Call the designated initializer for WKWebView (super)
        super.init(frame: .zero, configuration: config)

        // Configure 'self'
        self.navigationDelegate = delegate

        // Debug builds: allow Safari Web Inspector to attach to this WebView so the embedded
        // openfort.js console (e.g. embedded-wallet/Shield setup errors) is inspectable.
        #if DEBUG
        if #available(iOS 16.4, macOS 13.3, *) {
            self.isInspectable = true
        }
        #endif

        // Load the local file URL
        self.loadFileURL(fileUrl, allowingReadAccessTo: fileUrl.deletingLastPathComponent())
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
