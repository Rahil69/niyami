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
        let challenged: Bool
        let contentType: String
        let bytes: Int
        let snippet: String
    }

    let userAgent: String
    let cookies: [HTTPCookie]

    /// GET `urlString` with the WebView's UA + cookies and classify the reply.
    func get(_ urlString: String) async -> Result {
        guard let url = URL(string: urlString), let host = url.host else {
            return Result(url: urlString, status: -1, challenged: false,
                          contentType: "", bytes: 0, snippet: "bad url")
        }

        // Dedicated session: we set the Cookie header ourselves so the replay is
        // explicit and not polluted by any shared storage.
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                     forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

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
            let body = String(data: data.prefix(6000), encoding: .utf8) ?? ""
            return Result(
                url: urlString,
                status: status,
                challenged: Self.looksLikeChallenge(status: status, body: body),
                contentType: ctype,
                bytes: data.count,
                snippet: String(body.replacingOccurrences(of: "\n", with: " ").prefix(200))
            )
        } catch {
            return Result(url: urlString, status: -1, challenged: false,
                          contentType: "", bytes: 0, snippet: "error: \(error.localizedDescription)")
        }
    }

    /// Cloudflare's interstitial / block signatures.
    static func looksLikeChallenge(status: Int, body: String) -> Bool {
        if status == 403 || status == 503 { return true }
        let b = body.lowercased()
        return b.contains("just a moment")
            || b.contains("challenge-platform")
            || b.contains("cf-chl")
            || b.contains("/cdn-cgi/challenge")
            || b.contains("attention required")
            || b.contains("enable javascript and cookies to continue")
    }
}
