//
//  BankCheckView.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import SwiftUI
import WebKit

/// The card's bank checking who pays, on its own page.
struct BankCheckView: View {
    let page: BmlCardPayClient.CheckPage
    let onEnd: (BmlCardPayClient.CheckEnd) -> Void
    @State private var progress = CheckProgress()

    var body: some View {
        NavigationStack {
            CheckWebView(page: page, progress: progress, onEnd: onEnd)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(progress.host ?? page.url.host ?? "Your bank")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { onEnd(progress.passedOn ? .unclear : .cancelled) }
                    }
                }
        }
    }
}

@MainActor
@Observable
private final class CheckProgress {
    var host: String?
    /// The answer is on its way to the merchant's bank, which can charge from then on.
    var passedOn = false
}

private struct CheckWebView: UIViewRepresentable {
    let page: BmlCardPayClient.CheckPage
    let progress: CheckProgress
    let onEnd: (BmlCardPayClient.CheckEnd) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        Task {
            guard let html = page.html else { web.load(URLRequest(url: page.url)); return }
            for cookie in page.cookies { await config.websiteDataStore.httpCookieStore.setCookie(cookie) }
            // What the bank already sent. Asking again could use up the check.
            web.loadHTMLString(html, baseURL: page.url)
        }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let parent: CheckWebView
        private var ended = false

        init(_ parent: CheckWebView) { self.parent = parent }

        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard action.targetFrame?.isMainFrame == true, let url = action.request.url, let host = url.host else { return .allow }
            // Back at the payment page, so the bank has the result. The app takes it from here.
            if host == parent.page.returnHost {
                end()
                return .cancel
            }
            parent.progress.host = host
            if host != parent.page.url.host || url.lastPathComponent == "complete" { parent.progress.passedOn = true }
            return .allow
        }

        private func end() {
            guard !ended else { return }
            ended = true
            parent.onEnd(.done)
        }
    }
}
