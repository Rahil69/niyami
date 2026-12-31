//
//  WebViewDriver.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import Foundation
import WebKit

// Port of the booking engine's page helpers + the fare transport (see docs/).
//
// A hidden WKWebView drives the two Maldivian sites; this is the
// WKWebView equivalent for the iOS app. The WebView is hidden and never shown
// except for a Turnstile tap and the BML payment page (that is the UI layer's
// job — this file only exposes the browser primitives). The booking engine puts
// everything a page shows into an inline `pageDefinitionConfig` JSON blob and
// then moves on with plain form posts, so past the search there is no HTML to
// scrape: we read that blob, submit forms, and issue the one AJAX fare call.

// MARK: - JSON

/// A small JSON value, so `business`/`errorList` blobs can be walked the way
/// engine.ts walks `cfg.pageData.business.Search.tripType` etc. in JS.
enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    indirect case array([JSONValue])
    indirect case object([String: JSONValue])

    init(any: Any) {
        switch any {
        case is NSNull:
            self = .null
        case let s as String:
            self = .string(s)
        case let n as NSNumber:
            // JSONSerialization returns both Bool and numbers as NSNumber;
            // the CFBoolean type id is the only reliable way to tell them apart.
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                self = .bool(n.boolValue)
            } else {
                self = .number(n.doubleValue)
            }
        case let a as [Any]:
            self = .array(a.map(JSONValue.init(any:)))
        case let o as [String: Any]:
            self = .object(o.mapValues(JSONValue.init(any:)))
        default:
            self = .null
        }
    }

    init(data: Data) throws {
        let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        self = JSONValue(any: obj)
    }

    var string: String? { if case .string(let s) = self { return s }; return nil }
    var double: Double? { if case .number(let d) = self { return d }; return nil }
    var int: Int? { if case .number(let d) = self { return Int(d) }; return nil }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var array: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    var object: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var isNull: Bool { if case .null = self { return true }; return false }

    subscript(_ key: String) -> JSONValue? { object?[key] }
    subscript(_ index: Int) -> JSONValue? {
        guard let a = array, a.indices.contains(index) else { return nil }
        return a[index]
    }

    /// A scalar coerced to a string (engine ids/amounts arrive as either).
    var coercedString: String? {
        switch self {
        case .string(let s): return s
        case .number(let d): return d == d.rounded() ? String(Int(d)) : String(d)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    /// `requestParameters` and similar maps come back as a flat object of
    /// strings; coerce numbers/bools so they survive into a form body.
    var stringDictionary: [String: String]? {
        guard let o = object else { return nil }
        var out: [String: String] = [:]
        for (k, v) in o {
            switch v {
            case .string(let s): out[k] = s
            case .number(let d): out[k] = d == d.rounded() ? String(Int(d)) : String(d)
            case .bool(let b): out[k] = b ? "true" : "false"
            default: break
            }
        }
        return out
    }
}

// MARK: - Engine replies

/// One engine reply, mirroring `EnginePage` in engine.ts.
struct EnginePage: Sendable {
    var pageId: String
    var pageTicket: String
    var business: JSONValue?
    var errors: JSONValue?
    var url: String
}

/// A background AjaxCall reply: `{ data: <pageData>, sessionId }`, with no
/// `pageId` of its own (see fare.ts).
struct AjaxReply: Sendable {
    var status: Int
    var rawText: String
    var data: JSONValue
    var sessionId: String?
}

/// The session identifiers scraped from a live engine page (see fare.ts).
struct EngineContext: Sendable {
    /// The common fields (`LANGUAGE`, `SITE`, `OFFICE_ID`, …) that every post
    /// must carry; present on the first engine page.
    var requestParameters: [String: String]?
    /// The `;jsessionid=<id>` carried in the page URL/source.
    var jsessionid: String?
}

enum WebViewDriverError: Error {
    case pageTimeout(allowed: String, timeoutMs: Int, diagnostic: String)
    case conditionTimeout(ms: Int)
    case urlTimeout(pattern: String, ms: Int)
    case ajaxNotJSON(status: Int, url: String, bodyStart: String)
    case unexpectedJSResult
    case noForm
}

// MARK: - Driver

@MainActor
final class WebViewDriver {
    /// The hidden WebView. The UI layer owns visibility: it stays off-screen
    /// except for a Turnstile tap and the BML payment page.
    let webView: WKWebView
    private let navigator = Navigator()

    private static let engineBase = "https://book.maldivian.aero/plnext/MaldivianAero"
    private static let pollInterval: UInt64 = 300_000_000 // 300ms

    init() {
        let config = WKWebViewConfiguration()
        // Default data store is persistent, so cookies (incl. JSESSIONID) carry
        // across the whole flow, like Playwright's persistent profile dir.
        config.websiteDataStore = .default()
        // The airline site's anti-bot scripts probe `navigator.geolocation`.
        // Once the app has a location usage string (for the RTL map), that probe
        // would pop a system location prompt on the flight page. Stub geolocation
        // to deny immediately so the engine never asks the user for location.
        let geoStub = """
        (function () {
          try {
            var deny = function (_s, err) {
              if (typeof err === 'function') {
                err({ code: 1, message: 'User denied Geolocation', PERMISSION_DENIED: 1,
                      POSITION_UNAVAILABLE: 2, TIMEOUT: 3 });
              }
            };
            var geo = { getCurrentPosition: deny, watchPosition: function () { return 0; },
                        clearWatch: function () {} };
            Object.defineProperty(navigator, 'geolocation', {
              configurable: true, get: function () { return geo; }
            });
          } catch (e) {}
        })();
        """
        config.userContentController.addUserScript(
            WKUserScript(source: geoStub, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        webView = WKWebView(frame: .zero, configuration: config)
        webView.isHidden = true
        webView.navigationDelegate = navigator
        webView.uiDelegate = navigator
        // Do NOT set a custom user agent. The real booking engine's Turnstile
        // fails with 600010 when a desktop UA is paired with Android-WebView
        // Sec-CH-UA headers — keep WebView's own UA (see README). No stealth
        // flags or webdriver spoofing either: Turnstile runs in the real
        // WebView and, if challenged, the user taps it.
    }

    var currentURL: String { webView.url?.absoluteString ?? "" }

    // MARK: Navigation

    /// Navigate and resolve when that navigation finishes. Engine pages then
    /// auto-submit `redirect_form`s; callers follow those with `waitForPage`.
    func load(_ url: URL) async throws {
        let nav = webView.load(URLRequest(url: url))
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            navigator.onFinish = { [weak navigator] finished in
                guard finished === nav || nav == nil else { return }
                navigator?.clear()
                cont.resume()
            }
            navigator.onFail = { [weak navigator] failed, error in
                guard failed === nav || nav == nil else { return }
                navigator?.clear()
                cont.resume(throwing: error)
            }
        }
    }

    /// Navigate without waiting, for pages that move on by themselves.
    func open(_ url: URL) { webView.load(URLRequest(url: url)) }

    // MARK: Reading the page

    /// Read the current engine page. Mirrors `readPage` in engine.ts: prefer a
    /// `window.pageDefinitionConfig` global, else brace-walk the inline script
    /// that defines it (respecting strings) and parse the matched object.
    func readPage() async throws -> EnginePage {
        guard let raw = try await run(Self.extractJS) as? String,
              let data = raw.data(using: .utf8),
              let cfg = try? JSONValue(data: data) else {
            return EnginePage(pageId: "UNKNOWN", pageTicket: "", business: nil, errors: nil, url: currentURL)
        }
        return EnginePage(
            pageId: cfg["pageId"]?.string ?? "UNKNOWN",
            pageTicket: cfg["pageData"]?["pageTicket"]?.string ?? "",
            business: cfg["pageData"]?["business"],
            errors: cfg["pageData"]?["errorList"],
            url: currentURL
        )
    }

    /// Poll until the engine shows a page whose `pageId` is one of `ids`.
    func waitForPage(ids: [String], timeout: TimeInterval = 30) async throws -> EnginePage {
        try await waitForPage(timeout: timeout, label: ids.joined(separator: "/")) { ids.contains($0) }
    }

    /// Poll until the engine shows a page whose `pageId` satisfies `matches`
    /// (e.g. "contains CONF" for the confirmation page).
    func waitForPage(
        where matches: @escaping (String) -> Bool,
        timeout: TimeInterval = 30,
        label: String = "predicate"
    ) async throws -> EnginePage {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let page = try? await readPage()
            if let page, matches(page.pageId) { return page }
            try await Task.sleep(nanoseconds: Self.pollInterval)
        } while Date() < deadline

        // Dump what we can see so the error is actionable (engine.ts does this).
        let diag = (try? await run(Self.diagnosticJS) as? String) ?? "{}"
        throw WebViewDriverError.pageTimeout(
            allowed: label, timeoutMs: Int(timeout * 1000), diagnostic: diag
        )
    }

    private func waitForPage(
        timeout: TimeInterval,
        label: String,
        matches: @escaping (String) -> Bool
    ) async throws -> EnginePage {
        try await waitForPage(where: matches, timeout: timeout, label: label)
    }

    /// Poll a boolean JS expression (e.g. Turnstile: `ibe.ready` + a token).
    /// Playwright's `waitForFunction` equivalent.
    func waitForCondition(_ expression: String, timeout: TimeInterval = 90) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        let body = "return !!(\(expression));"
        repeat {
            if let r = try? await run(body), truthy(r) { return }
            try await Task.sleep(nanoseconds: Self.pollInterval)
        } while Date() < deadline
        throw WebViewDriverError.conditionTimeout(ms: Int(timeout * 1000))
    }

    /// Poll until the WebView lands on a URL containing `pattern` (used for the
    /// hand-off to the BML payment host).
    @discardableResult
    func waitForURL(containing pattern: String, timeout: TimeInterval = 60) async throws -> String {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if currentURL.contains(pattern) { return currentURL }
            try await Task.sleep(nanoseconds: 300_000_000)
        } while Date() < deadline
        throw WebViewDriverError.urlTimeout(pattern: pattern, ms: Int(timeout * 1000))
    }

    /// Await the WebView's next navigation to a URL containing `host`, cancel that
    /// navigation (so a page we can't render — the Cloudflare-fronted BML gateway —
    /// is never loaded), and return the URL. Returns nil on timeout.
    func interceptNavigation(toHost host: String, timeout: TimeInterval = 300) async -> String? {
        if currentURL.contains(host) { return currentURL }
        let result = await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            navigator.interceptHost = host
            // The delegate calls onIntercept on the main thread; hop onto the main
            // actor so the single-resume bookkeeping stays actor-isolated.
            navigator.onIntercept = { [weak self] url in
                Task { @MainActor in self?.resolveIntercept(url) }
            }
            interceptContinuation = cont
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                resolveIntercept(nil)
            }
        }
        return result
    }

    private var interceptContinuation: CheckedContinuation<String?, Never>?

    private func resolveIntercept(_ url: String?) {
        guard let cont = interceptContinuation else { return }
        interceptContinuation = nil
        navigator.interceptHost = nil
        navigator.onIntercept = nil
        cont.resume(returning: url)
    }

    // MARK: Forms

    /// Set the named fields on the page's form (creating hidden inputs for any
    /// that are missing) and submit it. Used for the engine's plain form posts,
    /// which have no JS submit handler.
    func fillAndSubmit(fields: [String: String], formSelector: String = "form") async throws {
        _ = try await run(Self.fillAndSubmitJS, ["fields": fields, "formSelector": formSelector])
    }

    /// Set the fields, then fire the form's own submit path (`requestSubmit`,
    /// falling back to clicking the submit control). Unlike `fillAndSubmit`'s
    /// bare `submit()`, this runs the site's submit handler — needed on the home
    /// search form, whose handler executes Turnstile before posting.
    func fillAndRequestSubmit(fields: [String: String], formSelector: String) async throws {
        _ = try await run(Self.fillAndRequestSubmitJS, ["fields": fields, "formSelector": formSelector])
    }

    /// Create a hidden form, fill it, and submit it (a navigating POST). Used
    /// for the engine's booking steps, whose SPA pages carry no form of their
    /// own — the page navigates to the next engine page.
    func createAndSubmitForm(action: String, fields: [String: String]) async throws {
        let js = #"""
          const f = document.createElement('form');
          f.method = 'POST';
          f.action = action;
          f.style.display = 'none';
          f.acceptCharset = 'iso-8859-1';
          for (const [name, value] of Object.entries(fields)) {
            const input = document.createElement('input');
            input.type = 'hidden';
            input.name = name;
            input.value = value;
            f.appendChild(input);
          }
          document.body.appendChild(f);
          f.submit();
        """#
        _ = try await run(js, ["action": action, "fields": fields])
    }

    /// Set form field values without submitting (creates hidden inputs for any
    /// that are missing).
    func fill(fields: [String: String], formSelector: String) async throws {
        let js = #"""
          const f = document.querySelector(formSelector);
          if (!f) throw new Error('no form');
          for (const [name, value] of Object.entries(fields)) {
            let el = f.querySelector('[name="' + name + '"]');
            if (!el) {
              el = document.createElement('input');
              el.type = 'hidden';
              el.name = name;
              f.appendChild(el);
            }
            el.value = value;
          }
        """#
        _ = try await run(js, ["fields": fields, "formSelector": formSelector])
    }

    /// Tick the terms box and submit the maldivian.aero EXTMPI payment page
    /// (the user already accepted terms in-app). Its fields are signed server-
    /// side, so we only tick + submit; it then navigates to the BML portal.
    func acceptExtmpiTerms() async throws {
        let js = #"""
          const t = document.querySelector('#terms_agree');
          if (t) { t.checked = true; t.dispatchEvent(new Event('change', { bubbles: true })); }
          const b = document.querySelector('#form-submit');
          if (b) { b.click(); return JSON.stringify({ ok: true }); }
          const f = document.querySelector('form');
          if (f) { f.submit(); return JSON.stringify({ ok: true }); }
          return JSON.stringify({ ok: false });
        """#
        _ = try await run(js)
    }

    /// Click an element (dispatches a real click, firing the site's handlers).
    @discardableResult
    func click(_ selector: String) async throws -> Bool {
        let js = #"""
          const el = document.querySelector(selector);
          if (!el) return false;
          el.click();
          return true;
        """#
        return (try await run(js, ["selector": selector]) as? Bool) ?? false
    }

    /// Alerts the page fired since the last read (WKWebView drops them
    /// otherwise). The home form reports a bad field with `alert()`.
    var jsAlerts: [String] { navigator.alerts }
    func clearAlerts() { navigator.alerts.removeAll() }

    // MARK: AjaxCall

    /// Issue an engine AjaxCall from inside the page via `fetch`, so the request
    /// shares the page's cookie jar and origin. This is the fare-check model
    /// from fare.ts: the FPOW page is an Amadeus SPA with no submittable form,
    /// so the price check is `POST AjaxCall.action;jsessionid=<id>?UID=FARE`.
    func ajaxCall(
        uid: String,
        uiAction: String = "ajax",
        jsessionid: String,
        fields: [String: String]
    ) async throws -> AjaxReply {
        let url = "\(Self.engineBase)/AjaxCall.action;jsessionid=\(jsessionid)?UID=\(uid)&UI_ACTION=\(uiAction)"
        guard let raw = try await run(Self.ajaxJS, ["url": url, "fields": fields]) as? String,
              let wrapData = raw.data(using: .utf8),
              let wrap = try? JSONValue(data: wrapData) else {
            throw WebViewDriverError.unexpectedJSResult
        }
        let status = wrap["status"]?.int ?? 0
        let text = wrap["text"]?.string ?? ""

        // The engine answers 200-with-HTML when the session is stale; only a
        // JSON body is a real reply.
        guard let textData = text.data(using: .utf8),
              let json = try? JSONValue(data: textData),
              json.object != nil else {
            throw WebViewDriverError.ajaxNotJSON(status: status, url: url, bodyStart: String(text.prefix(300)))
        }
        return AjaxReply(
            status: status,
            rawText: text,
            data: json["data"] ?? .object([:]),
            sessionId: json["sessionId"]?.string
        )
    }

    /// Run a JS function body that returns a JSON string (or null) and parse it.
    /// A generic escape hatch for site-specific reads (e.g. the home page's
    /// airport/route catalog) that don't belong in the driver itself.
    func evaluateJSON(_ body: String) async throws -> JSONValue? {
        try await evaluateJSON(body, [:])
    }

    /// As above, with arguments passed into the JS function body by name.
    func evaluateJSON(_ body: String, _ args: [String: Any]) async throws -> JSONValue? {
        guard let raw = try await run(body, args) as? String,
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONValue(data: data)
    }

    // MARK: Session identifiers

    /// Scrape `requestParameters` and the in-URL `jsessionid` from the live
    /// page, exactly as fare.ts does before a fare check.
    func readEngineContext() async throws -> EngineContext {
        guard let raw = try await run(Self.engineContextJS) as? String,
              let data = raw.data(using: .utf8),
              let v = try? JSONValue(data: data) else {
            return EngineContext(requestParameters: nil, jsessionid: nil)
        }
        return EngineContext(
            requestParameters: v["requestParameters"]?.stringDictionary,
            jsessionid: v["jsessionid"]?.string
        )
    }

    /// The JSESSIONID cookie is scoped to a non-matching path
    /// (`/pathTForLateLogin`), so a URL-filtered lookup misses it — read the
    /// whole jar and match by name and domain (fare.ts).
    func cookieJSESSIONID() async -> String? {
        let cookies = await allCookies()
        return cookies.first { $0.name == "JSESSIONID" && $0.domain.hasSuffix("maldivian.aero") }?.value
    }

    private func allCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { cont in
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cont.resume(returning: $0) }
        }
    }

    // MARK: - Native-URLSession experiment (option 2)

    /// The WebView's own User-Agent. A URLSession replay must send exactly this:
    /// Cloudflare binds `cf_clearance` to the UA (and the TLS fingerprint, which
    /// we can't match — the whole point of the probe).
    func userAgent() async -> String? {
        (try? await webView.evaluateJavaScript("navigator.userAgent")) as? String
    }

    /// Every maldivian.aero cookie minted in the WebView — `cf_clearance`,
    /// `__cf_bm`, `JSESSIONID`, … — to replay from URLSession.
    func engineCookies() async -> [HTTPCookie] {
        await allCookies().filter { $0.domain.contains("maldivian.aero") }
    }

    /// Wipe every stored cookie and cache so the next load negotiates a fresh
    /// Cloudflare clearance. A persisted `cf_clearance`/`__cf_bm` from a flagged
    /// session makes the challenge "sticky" across launches; clearing it is the
    /// one lever we have app-side when a device stays challenged.
    func clearBrowsingData() async {
        let store = webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await withCheckedContinuation { cont in
            store.removeData(ofTypes: types, modifiedSince: .distantPast) { cont.resume() }
        }
    }

    // MARK: JS bridge

    @discardableResult
    private func run(_ body: String, _ args: [String: Any] = [:]) async throws -> Any? {
        // Run in the page content world so `window.pageDefinitionConfig`, the
        // DOM, and same-origin cookies are the page's own.
        try await webView.callAsyncJavaScript(body, arguments: args, in: nil, contentWorld: .page)
    }

    private func truthy(_ value: Any?) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        return false
    }
}

// MARK: - Navigation delegate

private final class Navigator: NSObject, WKNavigationDelegate, WKUIDelegate {
    var onFinish: ((WKNavigation?) -> Void)?
    var onFail: ((WKNavigation?, Error) -> Void)?
    var alerts: [String] = []

    /// When set, a navigation to a URL containing this host is cancelled and
    /// reported via `onIntercept` instead of loading — used to grab the BML
    /// payment URL without ever rendering the (un-loadable) BML page.
    var interceptHost: String?
    var onIntercept: ((String) -> Void)?

    func clear() { onFinish = nil; onFail = nil }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let host = interceptHost,
           let url = navigationAction.request.url?.absoluteString, url.contains(host) {
            interceptHost = nil
            decisionHandler(.cancel)
            onIntercept?(url)
            return
        }
        decisionHandler(.allow)
    }

    // Capture and auto-dismiss alert()/confirm() so the page doesn't stall and
    // we can see validation messages.
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        alerts.append(message)
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        alerts.append("[confirm] \(message)")
        completionHandler(true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onFinish?(navigation)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        onFail?(navigation, error)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        onFail?(navigation, error)
    }
}

// MARK: - Injected JavaScript

extension WebViewDriver {
    // Prefer a global if the engine set one; otherwise find the inline script
    // containing pageDefinitionConfig and brace-walk to its matching close,
    // respecting strings. Returns the config as a JSON string, or null.
    fileprivate static let extractJS = #"""
      const cfg = (function () {
        if (window.pageDefinitionConfig) return window.pageDefinitionConfig;
        const scripts = document.querySelectorAll('script:not([src])');
        for (const s of scripts) {
          const text = s.textContent || '';
          const idx = text.indexOf('"pageDefinitionConfig"');
          if (idx === -1) continue;
          const braceStart = text.indexOf('{', idx);
          if (braceStart === -1) continue;
          let depth = 0, inStr = false, esc = false, end = -1;
          for (let i = braceStart; i < text.length; i++) {
            const ch = text[i];
            if (inStr) {
              if (esc) { esc = false; continue; }
              if (ch === '\\') { esc = true; continue; }
              if (ch === '"') inStr = false;
              continue;
            }
            if (ch === '"') { inStr = true; continue; }
            if (ch === '{') depth++;
            else if (ch === '}') {
              depth--;
              if (depth === 0) { end = i + 1; break; }
            }
          }
          if (end === -1) continue;
          try { return JSON.parse(text.slice(braceStart, end)); } catch (e) { continue; }
        }
        return null;
      })();
      return cfg ? JSON.stringify(cfg) : null;
    """#

    fileprivate static let diagnosticJS = #"""
      return JSON.stringify({
        url: location.href,
        title: document.title,
        bodyStart: (document.body ? document.body.innerText : '').slice(0, 500),
        scriptCount: document.querySelectorAll('script').length,
        hasGlobal: typeof window.pageDefinitionConfig
      });
    """#

    fileprivate static let fillAndSubmitJS = #"""
      const f = document.querySelector(formSelector) || document.forms[0];
      if (!f) throw new Error('no form');
      for (const [name, value] of Object.entries(fields)) {
        let el = f.querySelector('[name="' + name + '"]');
        if (!el) {
          el = document.createElement('input');
          el.type = 'hidden';
          el.name = name;
          f.appendChild(el);
        }
        el.value = value;
      }
      f.submit();
    """#

    // Issue the AjaxCall with the page's own cookies. `credentials: 'include'`
    // carries JSESSIONID; URLSearchParams gives the form-urlencoded body.
    fileprivate static let fillAndRequestSubmitJS = #"""
      const f = document.querySelector(formSelector);
      if (!f) throw new Error('no form');
      for (const [name, value] of Object.entries(fields)) {
        let el = f.querySelector('[name="' + name + '"]');
        if (!el) {
          el = document.createElement('input');
          el.type = 'hidden';
          el.name = name;
          f.appendChild(el);
        }
        el.value = value;
      }
      // Fire the site's own submit handler (which runs Turnstile), not a bare
      // form.submit() that would skip it.
      if (typeof f.requestSubmit === 'function') {
        f.requestSubmit();
      } else {
        const btn = f.querySelector('[type="submit"], button');
        if (btn) { btn.click(); } else { f.submit(); }
      }
    """#

    fileprivate static let ajaxJS = #"""
      const body = new URLSearchParams();
      for (const [k, v] of Object.entries(fields)) body.append(k, v);
      const resp = await fetch(url, {
        method: 'POST',
        credentials: 'include',
        headers: { 'X-Requested-With': 'XMLHttpRequest', 'Accept': 'application/json' },
        body
      });
      const text = await resp.text();
      return JSON.stringify({ status: resp.status, text });
    """#

    fileprivate static let engineContextJS = #"""
      const html = document.documentElement.outerHTML;
      let requestParameters = null;
      const rp = html.match(/"requestParameters"\s*:\s*(\{[^{}]*\})/);
      if (rp) { try { requestParameters = JSON.parse(rp[1]); } catch (e) { /* ignore */ } }
      const js = html.match(/;jsessionid=([A-Za-z0-9!._-]+)/);
      return JSON.stringify({ requestParameters, jsessionid: js ? js[1] : null });
    """#
}
