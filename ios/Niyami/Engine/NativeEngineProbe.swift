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

    /// Raw reply from one request: status, content-type, full body, byte count.
    struct Raw {
        let status: Int
        let contentType: String
        let body: String
        let bytes: Int
        let error: String?
    }

    /// POST urlencoded form fields and return the full, untruncated body — for
    /// callers that parse the engine JSON (e.g. the native fare check), not just
    /// classify it.
    /// `asXHR` sends `X-Requested-With: XMLHttpRequest` — correct for the engine's
    /// AjaxCall, but NOT for a normal form-submit action (which would make the
    /// engine answer as if to an XHR and break the HTML page parse).
    func postRaw(_ urlString: String, fields: [String: String], asXHR: Bool = false) async -> Raw {
        let body = fields
            .map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
        return await perform(urlString, method: "POST", body: body, asXHR: asXHR)
    }

    private func send(_ urlString: String, method: String, body: String?) async -> Result {
        let raw = await perform(urlString, method: method, body: body, asXHR: body != nil)
        if let error = raw.error {
            return Result(url: urlString, status: raw.status, kind: .other,
                          contentType: "", bytes: 0, snippet: error)
        }
        return Result(
            url: urlString,
            status: raw.status,
            kind: Self.classify(status: raw.status, body: raw.body),
            contentType: raw.contentType,
            bytes: raw.bytes,
            snippet: String(raw.body.replacingOccurrences(of: "\n", with: " ").prefix(200))
        )
    }

    private func perform(_ urlString: String, method: String, body: String?, asXHR: Bool) async -> Raw {
        guard let url = URL(string: urlString), let host = url.host else {
            return Raw(status: -1, contentType: "", body: "", bytes: 0, error: "bad url")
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
            // Only mark it as an XHR for the AjaxCall; a form action is a normal
            // navigation POST and must not carry this header.
            if asXHR { req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With") }
        }

        let header = cookies
            .filter { host.hasSuffix($0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain) }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        if !header.isEmpty { req.setValue(header, forHTTPHeaderField: "Cookie") }

        do {
            let (data, resp) = try await session.data(for: req)
            let http = resp as? HTTPURLResponse
            let ctype = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
            return Raw(
                status: http?.statusCode ?? -1,
                contentType: ctype,
                body: Self.decode(data, contentType: ctype),
                bytes: data.count,
                error: nil
            )
        } catch {
            return Raw(status: -1, contentType: "", body: "", bytes: 0,
                       error: "error: \(error.localizedDescription)")
        }
    }

    /// Decode the body using the response charset. The engine serves
    /// `iso-8859-1`, whose high bytes aren't valid UTF-8, so decoding as UTF-8
    /// would fail and drop the whole page. Latin-1 maps every byte, so it's a
    /// safe fallback.
    private static func decode(_ data: Data, contentType: String) -> String {
        let ct = contentType.lowercased()
        if ct.contains("iso-8859-1") || ct.contains("latin1") || ct.contains("windows-1252") {
            return String(data: data, encoding: .isoLatin1) ?? ""
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    // MARK: - Engine page parsing (native postAction)

    /// Build an `EnginePage` from a form-POST HTML response by extracting the
    /// embedded `pageDefinitionConfig` — the same blob `readPage` reads from the
    /// live DOM, but parsed from the raw HTML here.
    static func parseEnginePage(html: String, url: String) -> EnginePage? {
        guard let cfg = extractPageConfig(html) else { return nil }
        return EnginePage(
            pageId: cfg["pageId"]?.string ?? "UNKNOWN",
            pageTicket: cfg["pageData"]?["pageTicket"]?.string ?? "",
            business: cfg["pageData"]?["business"],
            errors: cfg["pageData"]?["errorList"],
            url: url
        )
    }

    /// Find `"pageDefinitionConfig"` then brace-walk to its matching close,
    /// respecting strings and escapes (a Swift port of `extractJS`).
    static func extractPageConfig(_ html: String) -> JSONValue? {
        guard let key = html.range(of: "\"pageDefinitionConfig\""),
              let braceStart = html.range(of: "{", range: key.upperBound..<html.endIndex)?.lowerBound
        else { return nil }

        var depth = 0, inStr = false, esc = false
        var end: String.Index?
        var i = braceStart
        while i < html.endIndex {
            let ch = html[i]
            if inStr {
                if esc { esc = false }
                else if ch == "\\" { esc = true }
                else if ch == "\"" { inStr = false }
            } else if ch == "\"" {
                inStr = true
            } else if ch == "{" {
                depth += 1
            } else if ch == "}" {
                depth -= 1
                if depth == 0 { end = html.index(after: i); break }
            }
            i = html.index(after: i)
        }
        guard let end,
              let data = String(html[braceStart..<end]).data(using: .utf8),
              let value = try? JSONValue(data: data) else { return nil }
        return value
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
