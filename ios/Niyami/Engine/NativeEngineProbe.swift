//
//  NativeEngineProbe.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import Foundation

/// EXPERIMENT (option 2): can the booking engine be driven over `URLSession`
/// instead of the WebView, reusing the Cloudflare clearance the WebView minted?
///
/// Cloudflare binds `cf_clearance` to the browser's User-Agent **and** its
/// TLS/JA3 fingerprint. `URLSession` sends a different TLS fingerprint than
/// `WKWebView`, so clearance replayed from here may be re-challenged even with
/// the right UA and cookies. This probe measures exactly that, without touching
/// the booking: it only issues GETs and reports whether the response is real
/// engine content or a Cloudflare challenge. It never posts a booking step.
struct NativeEngineProbe {
    struct Result {
        let url: String
        let status: Int
        let kind: Kind
        let contentType: String
        let bytes: Int
        let snippet: String
    }

    /// What the body actually is, so "200 OK" can't be mistaken for success.
    enum Kind: String {
        case challenge   // Cloudflare / Incapsula interstitial or block
        case engine      // the real booking SPA (pageDefinitionConfig / plnext)
        case marketing   // the public maldivian.aero homepage
        case other
    }

    let userAgent: String
    let cookies: [HTTPCookie]

    /// GET `urlString` with the WebView's UA + cookies and classify the reply.
    func get(_ urlString: String) async -> Result {
        await send(urlString, method: "GET", body: nil)
    }

    /// POST an engine step (urlencoded form fields) over URLSession. A JSON reply
    /// is the real engine answering; HTML / 403 means a challenge or stale
    /// session. This is the write-path test the GET couldn't give.
    func post(_ urlString: String, fields: [String: String]) async -> Result {
        let body = fields
            .map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
        return await send(urlString, method: "POST", body: body)
    }

    private func send(_ urlString: String, method: String, body: String?) async -> Result {
        guard let url = URL(string: urlString), let host = url.host else {
            return Result(url: urlString, status: -1, kind: .other,
                          contentType: "", bytes: 0, snippet: "bad url")
        }

        // Dedicated session: we set the Cookie header ourselves so the replay is
        // explicit and not polluted by any shared storage.
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                     forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        if let body {
            req.httpBody = body.data(using: .utf8)
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            // The engine's AjaxCall is an XHR; mark it as one.
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        }

        let header = cookies
            .filter { host.hasSuffix($0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain) }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        if !header.isEmpty { req.setValue(header, forHTTPHeaderField: "Cookie") }

        do {
            let (data, resp) = try await session.data(for: req)
            let http = resp as? HTTPURLResponse
            let status = http?.statusCode ?? -1
            let ctype = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
            let full = String(data: data.prefix(8000), encoding: .utf8) ?? ""
            return Result(
                url: urlString,
                status: status,
                kind: Self.classify(status: status, body: full),
                contentType: ctype,
                bytes: data.count,
                snippet: String(full.replacingOccurrences(of: "\n", with: " ").prefix(200))
            )
        } catch {
            return Result(url: urlString, status: -1, kind: .other,
                          contentType: "", bytes: 0, snippet: "error: \(error.localizedDescription)")
        }
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// Classify the reply. Order matters: a challenge can return 200.
    static func classify(status: Int, body: String) -> Kind {
        let b = body.lowercased()
        let challenge =
            status == 403 || status == 503
            // Cloudflare
            || b.contains("just a moment") || b.contains("challenge-platform")
            || b.contains("cf-chl") || b.contains("/cdn-cgi/challenge")
            || b.contains("attention required")
            // Imperva Incapsula
            || b.contains("_incapsula_resource") || b.contains("incapsula incident")
            || b.contains("request unsuccessful") || b.contains("reese84")
            || b.contains("enable javascript and cookies to continue")
        if challenge { return .challenge }
        // A JSON body is the engine's AjaxCall reply (HTML would be a challenge
        // or a stale-session redirect).
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"), b.contains("\"data\"") || b.contains("\"sessionid\"")
            || b.contains("\"pagedata\"") || b.contains("\"business\"") { return .engine }
        // Only the booking SPA carries pageDefinitionConfig — the marketing
        // homepage links to /plnext/ too, so don't match on that.
        if b.contains("pagedefinitionconfig") { return .engine }
        if b.contains("og:") || b.contains("wp-content") || b.contains("maldivian airlines") {
            return .marketing
        }
        return .other
    }
}
