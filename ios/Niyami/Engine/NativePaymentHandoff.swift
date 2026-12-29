//
//  NativePaymentHandoff.swift
//  Niyami
//
//  Created by Yazak on 29-12-26.
//

import Foundation

/// Drives BookTripPlan → EXTMPI terms → Bank of Maldives entirely over
/// URLSession (Stage 3), so the payment hand-off needs no WebView. It keeps its
/// own cookie jar — seeded from the WebView's clearance — because the EXTMPI
/// flow sets cookies between hops. The sequence is:
///
///   1. POST `BookTripPlan.action` → an HTML page that auto-submits a form to
///      `maldivian.aero/EXTMPI/payment.action` (carrying signed ENC/ENCT).
///   2. POST that form → the EXTMPI terms page.
///   3. POST the terms form (with the terms checkbox ticked) → a redirect to
///      `transaction.merchants.bankofmaldives.com.mv/<id>`, which we capture
///      WITHOUT following (the BML gateway is Cloudflare-fronted and the native
///      card client takes over from the transaction id).
///
/// UNVALIDATED: this can only be exercised by a real booking (it holds seats and
/// the chain ends in a real charge). The WebView hand-off remains the fallback.
final class NativePaymentHandoff: NSObject, @unchecked Sendable {
    enum HandoffError: Error {
        case paymentInProgress
        case parseFailed(stage: String, status: Int, bodyStart: String)
        case noRedirect(stage: String)
        case transport(String)
    }

    private let userAgent: String
    private var urlSession: URLSession!

    // Set around a request that should stop (not follow) a redirect to this host.
    private var stopHost: String?
    private var capturedRedirect: String?

    init(userAgent: String, cookies: [HTTPCookie]) {
        self.userAgent = userAgent
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = ["User-Agent": userAgent]
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        for cookie in cookies { config.httpCookieStorage?.setCookie(cookie) }
        urlSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    /// Run the full hand-off and return the captured BML transaction URL.
    func reachGateway(bookURL: String, bookFields: [String: String], bmlHost: String) async throws -> String {
        // 1. BookTripPlan → EXTMPI auto-submit form.
        let r1 = try await post(bookURL, fields: bookFields, stopHost: nil)
        if Self.showsInProgress(r1.body) { throw HandoffError.paymentInProgress }
        guard let f1 = Self.parseForm(r1.body, preferActionContains: "payment.action")
                ?? Self.parseForm(r1.body, preferActionContains: "EXTMPI") else {
            throw HandoffError.parseFailed(stage: "booktripplan", status: r1.status, bodyStart: String(r1.body.prefix(300)))
        }
        let extmpiURL = Self.resolve(f1.action, against: r1.finalURL, fallback: bookURL)

        // 2. EXTMPI terms page.
        let r2 = try await post(extmpiURL, fields: f1.fields, stopHost: nil)
        if Self.showsInProgress(r2.body) { throw HandoffError.paymentInProgress }
        guard var f2 = Self.parseForm(r2.body, preferActionContains: nil) else {
            throw HandoffError.parseFailed(stage: "extmpi-terms", status: r2.status, bodyStart: String(r2.body.prefix(300)))
        }
        // Tick any terms-agreement checkbox the form carries.
        for name in f2.fields.keys where Self.looksLikeTerms(name) { f2.fields[name] = "on" }
        if !f2.fields.keys.contains(where: Self.looksLikeTerms) { f2.fields["terms_agree"] = "on" }
        let termsURL = Self.resolve(f2.action, against: r2.finalURL, fallback: extmpiURL)

        // 3. Submit terms → capture the redirect to BML (don't load it).
        let r3 = try await post(termsURL, fields: f2.fields, stopHost: bmlHost)
        if let bml = r3.redirect { return bml }
        if r3.finalURL.contains(bmlHost) { return r3.finalURL }      // landed on it directly
        if Self.showsInProgress(r3.body) { throw HandoffError.paymentInProgress }
        throw HandoffError.noRedirect(stage: "terms-submit")
    }

    // MARK: - HTTP

    private struct Reply { let status: Int; let body: String; let finalURL: String; let redirect: String? }

    private func post(_ urlString: String, fields: [String: String], stopHost: String?) async throws -> Reply {
        guard let url = URL(string: urlString) else { throw HandoffError.transport("bad url \(urlString)") }
        let body = fields
            .map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body.data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        self.stopHost = stopHost
        self.capturedRedirect = nil
        defer { self.stopHost = nil }
        do {
            let (data, resp) = try await urlSession.data(for: req)
            let http = resp as? HTTPURLResponse
            let ctype = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
            return Reply(
                status: http?.statusCode ?? -1,
                body: Self.decode(data, contentType: ctype),
                finalURL: http?.url?.absoluteString ?? urlString,
                redirect: capturedRedirect
            )
        } catch {
            // A deliberately cancelled redirect surfaces as an error, but we
            // captured the URL we wanted first.
            if let bml = capturedRedirect { return Reply(status: -1, body: "", finalURL: urlString, redirect: bml) }
            throw HandoffError.transport(error.localizedDescription)
        }
    }

    // MARK: - Parsing helpers

    static func showsInProgress(_ body: String) -> Bool {
        let b = body.lowercased()
        return b.contains("already in progress") || b.contains("already processing")
    }

    static func looksLikeTerms(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("terms") || n.contains("agree")
    }

    /// Extract a form's action and its input name/value pairs. When
    /// `preferActionContains` is set, pick the form whose action matches it.
    static func parseForm(_ html: String, preferActionContains: String?) -> (action: String, fields: [String: String])? {
        let forms = matches(#"(?is)<form\b([^>]*)>(.*?)</form>"#, in: html)
        var candidates: [(action: String, fields: [String: String])] = []
        for form in forms {
            let attrs = group(form, 1, in: html)
            let inner = group(form, 2, in: html)
            let action = firstGroup(#"(?i)\baction\s*=\s*["']?([^"'\s>]+)"#, in: attrs) ?? ""
            var fields: [String: String] = [:]
            for input in matches(#"(?is)<(?:input|textarea)\b([^>]*)>"#, in: inner) {
                let tag = group(input, 1, in: inner)
                guard let name = firstGroup(#"(?i)\bname\s*=\s*["']([^"']*)["']"#, in: tag), !name.isEmpty
                else { continue }
                let value = firstGroup(#"(?i)\bvalue\s*=\s*["']([^"']*)["']"#, in: tag) ?? ""
                fields[name] = Self.htmlUnescape(value)
            }
            candidates.append((action, fields))
        }
        if let hint = preferActionContains {
            if let m = candidates.first(where: { $0.action.lowercased().contains(hint.lowercased()) }) { return m }
            return nil
        }
        return candidates.first
    }

    static func resolve(_ action: String, against finalURL: String, fallback: String) -> String {
        if action.hasPrefix("http") { return action }
        let base = URL(string: finalURL) ?? URL(string: fallback)
        if let base, let u = URL(string: action, relativeTo: base) { return u.absoluteString }
        return action.isEmpty ? (finalURL.isEmpty ? fallback : finalURL) : action
    }

    static func decode(_ data: Data, contentType: String) -> String {
        let ct = contentType.lowercased()
        if ct.contains("iso-8859-1") || ct.contains("latin1") || ct.contains("windows-1252") {
            return String(data: data, encoding: .isoLatin1) ?? ""
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    static func htmlUnescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    // MARK: - Regex utilities

    private static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }
    private static func group(_ m: NSTextCheckingResult, _ i: Int, in text: String) -> String {
        guard i < m.numberOfRanges, let r = Range(m.range(at: i), in: text) else { return "" }
        return String(text[r])
    }
    private static func firstGroup(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}

// MARK: - Redirect capture

extension NativePaymentHandoff: URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        if let stopHost, let url = request.url?.absoluteString, url.contains(stopHost) {
            capturedRedirect = url
            completionHandler(nil)   // stop — don't load the Cloudflare-fronted BML page
        } else {
            completionHandler(request)
        }
    }
}
