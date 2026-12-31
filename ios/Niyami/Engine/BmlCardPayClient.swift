//
//  BmlCardPayClient.swift
//  Niyami
//
//  Created by Yazak on 24-12-26.
//

import Foundation
import Security

/// The UI implements this to drive the interactive parts of 3-D Secure: picking
/// a channel (when the issuer's ACS asks) and typing the one-time code the bank
/// sends. All calls are made off the main actor; hop to `@MainActor` inside.
protocol BmlThreeDSDelegate: AnyObject, Sendable {
    /// Ask the user which channel to receive the code on. Return the chosen
    /// `destValue`, or nil to cancel the payment.
    func chooseChannel(_ options: [BmlCardPayClient.Channel]) async -> String?
    /// Ask the user for the code. `retry` is true after a rejected/expired code.
    /// Return the code, or nil to cancel.
    func enterOTP(retry: Bool) async -> String?
    /// Finish the check in a browser, for a page that can't be answered natively.
    func finishCheck(_ page: BmlCardPayClient.CheckPage) async -> BmlCardPayClient.CheckEnd
}

extension BmlThreeDSDelegate {
    func finishCheck(_ page: BmlCardPayClient.CheckPage) async -> BmlCardPayClient.CheckEnd { .unavailable }
}

/// Pays a BML Merchant Services **card-only** payment link natively, replaying
/// the requests the link's own Pomelo card form and the issuer's 3-D Secure page
/// make in a browser. Ported from the user's thijooree `BmlMerchantCardPayClient`
/// (see `~/Dev/Personal/thijooree`, `docs/bmlapi/16-card-payment.md`), adapted
/// for Niyami: no bank login, user-typed OTP on a user-chosen channel.
///
/// One instance per payment — it keeps the ACS session cookies. Never logs card
/// data; the PAN/CVV/expiry are RSA-encrypted before they leave the device and
/// held only for the duration of the call.
final class BmlCardPayClient {

    // MARK: Inputs & outputs

    struct Card {
        let pan: String          // digits only
        let expiryMonth: String  // "07"
        let expiryYear: String   // "28"
        let cvv: String
        let holderName: String
    }

    /// What `/<id>/paynow` tells us about the transaction (from `window.appData`).
    struct PayPage {
        let transactionId: String
        let merchantName: String
        let amount: Double        // major units
        let currency: String
        let state: String
        let supportsBmlPay: Bool
        let supportsCard: Bool
        let pomeloKey: String?
        let payerSession: String?
        var isPaid: Bool { state == "CONFIRMED" }
    }

    /// A 3-D Secure delivery channel offered by the ACS (e.g. mobile/email/token).
    struct Channel: Identifiable, Sendable {
        let value: String   // the `destValue` to submit
        let label: String   // a friendly name for the UI
        var id: String { value }
    }

    enum PayResult {
        /// Paid. `merchantNotified` is false if the return-to-merchant hop failed.
        case success(merchantNotified: Bool)
        /// Not paid, unless `unknown`: the card was sent and the bank's answer never came.
        case failure(String, unknown: Bool)
        /// A Cloudflare wall blocked a native step — the caller should fall back
        /// to revealing the BML web portal (Option A).
        case cloudflareBlocked
        /// The user cancelled (channel pick or OTP entry).
        case cancelled
    }

    /// The page the card's bank answered with, for a browser to go on from.
    struct CheckPage: Identifiable, @unchecked Sendable {
        let id = UUID()
        let url: URL
        /// What the bank already sent, or nil to open `url` itself.
        let html: String?
        let cookies: [HTTPCookie]
        /// The bank's payment page, which it goes back to once it has the result.
        let returnHost: String
    }

    enum CheckEnd {
        case done         // back at the merchant's bank, which knows the result
        case cancelled    // stopped before the result was passed on
        case unclear      // stopped after that
        case unavailable
    }

    /// Loading the payment page: ready with details, blocked (→ Option A), or a
    /// plain error.
    enum PageResult {
        case ready(PayPage)
        case blocked
        case error(String)
    }

    private enum PayError: Error {
        case cloudflare
        case message(String)
        /// The bank answered, and turned the request down.
        case refused(String)
    }

    // MARK: HTTP

    private let session: URLSession
    private let apiBase: String
    private let pageOrigin: String
    private let pollNanos: UInt64
    /// Off when the caller takes the paid transaction back to the merchant itself.
    private let tellsMerchant: Bool

    /// True while the bank could be charging the card, when a lost reply proves nothing.
    private var mayCharge = false

    init(apiBase: String = "https://api.merchants.bankofmaldives.com.mv",
         pageOrigin: String = "https://transaction.merchants.bankofmaldives.com.mv",
         pollNanos: UInt64 = 5_000_000_000, tellsMerchant: Bool = true) {
        self.apiBase = apiBase
        self.pageOrigin = pageOrigin
        self.pollNanos = pollNanos
        self.tellsMerchant = tellsMerchant
        // Keeps its own cookies in memory. `HTTPCookieStorage()` silently drops them.
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        // Cloudflare-fronted hosts (paynow, wibmo ACS) 403 a non-browser UA.
        config.httpAdditionalHeaders = ["User-Agent": Self.browserUA]
        config.timeoutIntervalForRequest = 45
        session = URLSession(configuration: config)
    }

    // MARK: - Entry point

    /// Load the payment page for a merchant link id, so the caller can show the
    /// amount/merchant and decide the card route before taking card details.
    func fetchPayPage(transactionId id: String) async -> PageResult {
        do {
            return .ready(try await loadPayPage(id))
        } catch PayError.cloudflare {
            return .blocked
        } catch PayError.message(let text) {
            return .error(text)
        } catch PayError.refused(let text) {
            return .error(text)
        } catch {
            return .error(error.localizedDescription)
        }
    }

    /// The bank's own page for a transaction, to pay it in a browser.
    static func pageURL(_ id: String) -> URL? { URL(string: "https://transaction.merchants.bankofmaldives.com.mv/\(id)") }

    /// Run the whole card payment. `otp`/channel interaction goes through
    /// `delegate`. Returns a `PayResult`; on `.cloudflareBlocked` the caller
    /// reveals the web portal instead.
    func pay(page: PayPage, card: Card, delegate: BmlThreeDSDelegate) async -> PayResult {
        mayCharge = false
        do {
            return try await runPayment(page: page, card: card, delegate: delegate)
        } catch PayError.cloudflare {
            return mayCharge ? .failure("The bank blocked the app's connection", unknown: true) : .cloudflareBlocked
        } catch PayError.refused(let text) {
            return .failure(text, unknown: false)
        } catch PayError.message(let text) {
            return .failure(text, unknown: mayCharge)
        } catch {
            return .failure("The connection to the bank was lost", unknown: mayCharge)
        }
    }

    // MARK: - Payment steps

    private func runPayment(page: PayPage, card: Card, delegate: BmlThreeDSDelegate) async throws -> PayResult {
        guard let pk = page.pomeloKey else { throw PayError.message("This merchant doesn't accept card payments") }
        guard let payerSession = page.payerSession else { throw PayError.message("Couldn't start the payment session") }
        let id = page.transactionId
        rememberPayerSession(id, payerSession)

        // Announce the browser; record how many declines pre-date this attempt so
        // a new one (e.g. insufficient funds, which never surfaces as POLL) is ours.
        let browserId = try? await announceBrowser(id, payerSession)
        var priorErrorCount: Int?
        if let browserId { priorErrorCount = (try? await paymentErrors(id, browserId, payerSession))?.count }

        // 1. Credentials → RSA public key.
        let creds = try await getJSON("\(apiBase)/public-client/credentials/\(id)", auth: pk)
        guard let keyInfo = creds["publicKey"] as? [String: Any],
              let pem = keyInfo["publicKeyPem"] as? String,
              let publicKeyId = keyInfo["publicKeyId"] as? String,
              let publicKey = Self.rsaPublicKey(fromPEM: pem) else {
            throw PayError.message("Couldn't start card authentication")
        }

        // 2. Tokenise the card.
        let binBody: [String: Any] = [
            "encryptedCardNumber": try Self.encrypt(publicKey, card.pan),
            "encryptedCardSecurityCode": try Self.encrypt(publicKey, card.cvv),
            "encryptedCardExpiry": try Self.encrypt(publicKey, card.expiryYear + card.expiryMonth),
            "cardHolderName": card.holderName,
            "encryptedCardExpiryMonth": card.expiryMonth,  // sent clear despite the name
            "encryptedCardExpiryYear": card.expiryYear,
            "encSerialId": publicKeyId,
            "payerSession": payerSession,
        ]
        let bin = try await postJSON("\(apiBase)/public-client/bin-lookup/\(id)", auth: pk,
                                     origin: true, body: binBody)
        guard let tokenId = (bin["tokenId"] as? String), !tokenId.isEmpty else {
            throw PayError.message("Card was not accepted")
        }

        // 3. Rate options → poll while WAIT → 3-D Secure URL.
        var cardFields: [String: Any] = [
            "payerSession": payerSession,
            "transactionId": id,
            "tokenId": tokenId,
            "cardName": card.holderName,
        ]
        for (from, to) in [("brand", "cardBrand"), ("bin8", "bin8"), ("issuer", "cardIssuer"),
                           ("country", "cardCountry"), ("cardCategory", "cardCategory"),
                           ("isCommercial", "isCommercial"), ("isPrepaid", "isPrepaid"),
                           ("isReloadable", "isReloadable"), ("paddedPan", "paddedPan"),
                           ("ipCountry", "ipCountry")] {
            if let v = bin[from], !(v is NSNull) { cardFields[to] = v }
        }

        mayCharge = true
        var action = try await nextAction(pk, cardFields.merging(["action": "RATE_OPTIONS"]) { _, b in b }.withBrowserInfo())
        let resolved: Set<String> = ["WAIT", "POLL", "TRANSACTION_CONFIRMED", "TRANSACTION_FAILED"]
        if !resolved.contains(action["action"] as? String ?? ""),
           (action["3dsUrl"] as? String ?? "").isEmpty {
            action = try await nextAction(pk, cardFields.merging(["action": "THREEDS"]) { _, b in b }.withBrowserInfo())
        }

        var threeDsUrl: String?
        for attempt in 0...Self.maxPolls {
            if let end = await verdict(action, id) { return end }
            if let url = action["3dsUrl"] as? String, !url.isEmpty { threeDsUrl = url; break }
            if let end = await declined(id, browserId, payerSession, priorErrorCount) { return end }
            if attempt == Self.maxPolls { return .failure("Timed out waiting for the bank", unknown: true) }
            try await Task.sleep(nanoseconds: pollNanos)
            action = await poll(pk, id, payerSession)
        }
        guard let threeDsUrl else { return .failure("Timed out waiting for the bank", unknown: true) }

        // 4. 3-D Secure challenge.
        mayCharge = false
        if let stop = try await runThreeDS(threeDsUrl, delegate: delegate) { return stop }
        mayCharge = true

        // 5. Wait for the gateway verdict to reach BML.
        for _ in 0..<(Self.maxPolls * 2) {
            if let end = await verdict(await poll(pk, id, payerSession), id) { return end }
            if let end = await declined(id, browserId, payerSession, priorErrorCount) { return end }
            try await Task.sleep(nanoseconds: pollNanos / 2)
        }
        return .failure("The bank hasn't said how the payment ended", unknown: true)
    }

    private func verdict(_ action: [String: Any], _ id: String) async -> PayResult? {
        switch action["action"] as? String {
        case "TRANSACTION_CONFIRMED": return .success(merchantNotified: tellsMerchant ? await returnToMerchant(id) : false)
        case "TRANSACTION_FAILED": return .failure("The bank declined the payment", unknown: false)
        default: return nil
        }
    }

    /// A decline that no poll reports, only the transaction's history.
    private func declined(_ id: String, _ browserId: String?, _ payerSession: String, _ prior: Int?) async -> PayResult? {
        guard let browserId, let prior, let errors = try? await paymentErrors(id, browserId, payerSession),
              errors.count > prior, let latest = errors.last else { return nil }
        return .failure(latest.message.isEmpty ? "The bank declined the payment" : latest.message, unknown: false)
    }

    // MARK: - 3-D Secure (Wibmo ACS)

    /// Drives the ACS challenge. Returns nil on success, or a terminal result to
    /// stop the payment (cancel / rejected code).
    private func runThreeDS(_ threeDsUrl: String, delegate: BmlThreeDSDelegate) async throws -> PayResult? {
        // render-tds: an auto-submitting form (explicit action) posting the creq
        // to the ACS. The ACS's own channel/OTP forms carry no action — their JS
        // posts back to this same creq URL — so it's the fallback action.
        guard let address = URL(string: threeDsUrl) else { throw PayError.message("Couldn't start card authentication") }
        // Bank of Maldives' own check is an app in a page, and only opens in a browser.
        if address.host == Self.ownCheckHost { return try await finishInBrowser(address, html: nil, delegate: delegate) }
        let opening = try await load(try htmlGET(threeDsUrl))
        guard let form = AcsForm.parse(opening.html, pageURL: opening.url) else {
            return try await finishInBrowser(opening.url, html: opening.html, delegate: delegate)
        }
        let acsUrl = form.action
        var page = try await postForm(form)

        // Channel picker (Mobile / Email / Authenticator). Ask the user.
        if let picker = AcsForm.parse(page.html, pageURL: acsUrl), picker.fields["destValue"] != nil {
            let options = AcsForm.channels(in: page.html)
            let chosen: String
            if options.count <= 1 {
                chosen = options.first?.value ?? "mobile"
            } else if let pick = await delegate.chooseChannel(options) {
                chosen = pick
            } else {
                return .cancelled
            }
            picker.fields["destValue"] = chosen
            picker.fields["selectChannel"] = chosen
            picker.fields["authMethod"] = "OOB"
            picker.fields["otpDest"] = ""
            picker.fields["formReqType"] = "SUBMIT"
            page = try await postForm(picker)
        }

        // OTP entry. Submit the code; a wrong/expired one re-renders the OTP page.
        for retry in [false, true] {
            guard let otpForm = AcsForm.parse(page.html, pageURL: acsUrl),
                  otpForm.fields["otpValue"] != nil else { break }
            guard let code = await delegate.enterOTP(retry: retry) else { return .cancelled }
            otpForm.fields["otpValue"] = code
            otpForm.fields["formReqType"] = "SUBMIT"
            page = try await postForm(otpForm)
        }
        if AcsForm.parse(page.html, pageURL: acsUrl)?.fields["otpValue"] != nil {
            return .failure("The bank rejected the code. Check it and try again.", unknown: false)
        }

        // On success the ACS auto-posts `cres` to the gateway, which auto-posts
        // the result back to BML. Follow both so the verdict is recorded.
        for hop in 0..<3 {
            guard let next = AcsForm.parse(page.html, pageURL: acsUrl),
                  next.fields["cres"] != nil || next.fields["order.id"] != nil else {
                // Nothing was approved yet, so there is no verdict to wait for.
                return hop == 0 ? try await finishInBrowser(page.url, html: page.html, delegate: delegate) : nil
            }
            mayCharge = true
            page = try await postForm(next)
        }
        return nil
    }

    private func finishInBrowser(_ url: URL, html: String?, delegate: BmlThreeDSDelegate) async throws -> PayResult? {
        let end = await delegate.finishCheck(CheckPage(
            url: url, html: html, cookies: session.configuration.httpCookieStorage?.cookies ?? [],
            returnHost: URL(string: pageOrigin)?.host ?? ""
        ))
        switch end {
        case .done: return nil
        case .cancelled: return .cancelled
        case .unclear: return .failure("The bank's check was closed early", unknown: true)
        case .unavailable: throw PayError.message("This card's bank asks for a check the app can't show")
        }
    }

    // MARK: - Return to merchant

    /// Load `<txn>?wait=1`, following redirects and any auto-submitting merchant
    /// forms, so the merchant (and the maldivian engine) learns it was paid.
    /// Whether it was paid after all. The bank can take a moment to record a payment.
    func turnedOutPaid(_ id: String) async -> Bool {
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            if case .ready(let now) = await fetchPayPage(transactionId: id), now.isPaid { return true }
        }
        return false
    }

    /// Where the bank sends a payer back to the merchant, found without going there:
    /// the merchant may need the session of its own site.
    func merchantReturnURL(_ id: String) async -> URL? {
        guard let request = try? htmlGET("\(pageOrigin)/\(id)?wait=1"), let bank = request.url?.host else { return nil }
        let stop = RedirectStop(leaving: bank)
        _ = try? await session.data(for: request, delegate: stop)
        return stop.target
    }

    /// Charges nothing, so it can be done again.
    func returnToMerchant(_ id: String) async -> Bool {
        for attempt in 0..<Self.returnAttempts {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 2_000_000_000) }
            if await followReturn(id) { return true }
        }
        return false
    }

    private func followReturn(_ id: String) async -> Bool {
        guard var request = try? htmlGET("\(pageOrigin)/\(id)?wait=1") else { return false }
        for hop in 0...Self.maxAutoSubmits {
            guard let (code, html, address) = try? await send(request) else { return false }
            if !(200...299).contains(code) { return false }
            if hop == Self.maxAutoSubmits || Self.autoSubmit.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)) == nil {
                return true
            }
            guard let address, let form = AcsForm.parse(html, pageURL: address) else { return true }
            guard let next = try? htmlPOSTRequest(form) else { return true }
            request = next
        }
        return true
    }

    // MARK: - Payment page

    private func loadPayPage(_ id: String) async throws -> PayPage {
        let (code, html, _) = try await send(try htmlGET("\(pageOrigin)/\(id)/paynow"))
        if code == 403 || code == 503 { throw PayError.cloudflare }
        guard (200...299).contains(code) else { throw PayError.message("Payment page failed (HTTP \(code))") }

        guard let range = html.range(of: Self.appDataPrefix),
              let end = html.range(of: "</script>", range: range.upperBound..<html.endIndex) else {
            throw PayError.message("Payment page has no app data")
        }
        let json = String(html[range.upperBound..<end.lowerBound])
        guard let data = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let txn = data["transaction"] as? [String: Any] else {
            throw PayError.message("Payment page has no transaction")
        }

        let providers = data["availableProviders"] as? [[String: Any]] ?? []
        let bmlPay = providers.contains {
            ($0["value"] as? String) == "bml_mpos" && ($0["enabled"] as? Bool ?? true)
        }
        let pomeloProviders = data["pomeloJsProviders"] as? [String] ?? []
        let pomeloKey = (data["pomeloJsKey"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let card = pomeloKey != nil && pomeloProviders.contains("mpgs")

        let merchant = data["merchant"] as? [String: Any]
        let cents = (txn["payAmount"] as? NSNumber)?.doubleValue ?? (txn["amount"] as? NSNumber)?.doubleValue ?? 0
        let sessionCookie = session.configuration.httpCookieStorage?.cookies?
            .first { $0.name == Self.payerSessionCookie }?.value

        return PayPage(
            transactionId: id,
            merchantName: (merchant?["tradingName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (merchant?["registeredName"] as? String ?? ""),
            amount: cents / 100.0,
            currency: (txn["payCurrency"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (txn["currency"] as? String ?? "MVR"),
            state: txn["state"] as? String ?? "",
            supportsBmlPay: bmlPay,
            supportsCard: card,
            pomeloKey: pomeloKey,
            payerSession: (txn["payerSession"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? sessionCookie
        )
    }

    private func rememberPayerSession(_ id: String, _ session: String) {
        guard let host = URL(string: pageOrigin)?.host else { return }
        if let cookie = HTTPCookie(properties: [
            .name: Self.payerSessionCookie, .value: session,
            .domain: host, .path: "/\(id)",
        ]) {
            self.session.configuration.httpCookieStorage?.setCookie(cookie)
        }
    }

    // MARK: - Transaction PATCHes (announce / decline history)

    private func announceBrowser(_ id: String, _ payerSession: String) async throws -> String {
        let browserId = "\(id)_\(Int(Date().timeIntervalSince1970 * 1000))"
        _ = try await patch(id, ["activeBrowserId": browserId], payerSession)
        return browserId
    }

    private struct PaymentErrorEntry { let code: String; let message: String }

    private func paymentErrors(_ id: String, _ browserId: String, _ payerSession: String) async throws -> [PaymentErrorEntry] {
        let txn = try await patch(id, ["activeBrowserId": browserId], payerSession)
        let history = txn["paymentErrorHistory"] as? [[String: Any]] ?? []
        return history.map {
            PaymentErrorEntry(
                code: $0["code"] as? String ?? "",
                message: ($0["customerVisibleDescription"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? ($0["reason"] as? String ?? "")
            )
        }
    }

    private func patch(_ id: String, _ body: [String: Any], _ payerSession: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "\(apiBase)/transactions/\(id)")!)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        req.setValue(pageOrigin, forHTTPHeaderField: "Origin")
        req.setValue("\(pageOrigin)/", forHTTPHeaderField: "Referer")
        req.setValue(payerSession, forHTTPHeaderField: "X-Payer-Session")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (code, text, _) = try await send(req)
        guard (200...299).contains(code), text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"),
              let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw PayError.message("Transaction lookup failed (HTTP \(code))")
        }
        return json
    }

    // MARK: - next-action helpers

    private func nextAction(_ pk: String, _ body: [String: Any]) async throws -> [String: Any] {
        try await postJSON("\(apiBase)/public-client/transactions/next-action", auth: pk, origin: false, body: body)
    }

    /// Only asks, so a lost reply is no reason to give up on the payment.
    private func poll(_ pk: String, _ id: String, _ payerSession: String) async -> [String: Any] {
        (try? await nextAction(pk, ["payerSession": payerSession, "action": "POLL", "transactionId": id])) ?? [:]
    }

    // MARK: - Low-level HTTP

    private func getJSON(_ url: String, auth: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await decodeJSON(req)
    }

    private func postJSON(_ url: String, auth: String, origin: Bool, body: [String: Any]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        if origin { req.setValue(pageOrigin, forHTTPHeaderField: "Origin") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await decodeJSON(req)
    }

    private func decodeJSON(_ req: URLRequest) async throws -> [String: Any] {
        let (code, text, _) = try await send(req)
        if code == 403 || code == 503 { throw PayError.cloudflare }
        if (400...499).contains(code) {
            let reply = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
            let reason = (reply?["message"] as? String).flatMap { (1...160).contains($0.count) ? $0 : nil }
            throw PayError.refused(reason ?? "The bank refused the request (HTTP \(code))")
        }
        guard (200...299).contains(code) else { throw PayError.message("The bank had a problem (HTTP \(code))") }
        if text.isEmpty { return [:] }
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw PayError.message("Unexpected response from the bank")
        }
        return json
    }

    private struct Page {
        let url: URL
        let html: String
    }

    private func load(_ request: URLRequest) async throws -> Page {
        let (code, text, url) = try await send(request)
        if code == 403 || code == 503 { throw PayError.cloudflare }
        guard (200...299).contains(code), let url = url ?? request.url else {
            throw PayError.message("The card's bank had a problem (HTTP \(code))")
        }
        return Page(url: url, html: text)
    }

    private func postForm(_ form: AcsForm) async throws -> Page {
        try await load(try htmlPOSTRequest(form))
    }

    private func htmlGET(_ url: String) throws -> URLRequest {
        guard let u = URL(string: url) else { throw PayError.message("Bad payment URL") }
        var req = URLRequest(url: u)
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        return req
    }

    private func htmlPOSTRequest(_ form: AcsForm) throws -> URLRequest {
        var req = URLRequest(url: form.action)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.httpBody = Data(form.fields.map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }
            .joined(separator: "&").utf8)
        return req
    }

    /// `URLComponents` leaves "+" as it is, which a form reads as a space.
    private static func formEncode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: formSafe) ?? ""
    }

    private static let formSafe = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*")

    /// Returns (statusCode, bodyText, finalURL). Throws `.cloudflare` only where
    /// a caller maps it; transport errors propagate.
    private func send(_ req: URLRequest) async throws -> (Int, String, URL?) {
        let (data, response) = try await session.data(for: req)
        let http = response as? HTTPURLResponse
        return (http?.statusCode ?? 0, String(decoding: data, as: UTF8.self), http?.url)
    }

    // MARK: - RSA-OAEP(SHA-1), matching the Pomelo JS WebCrypto config

    /// Parse an X.509 SubjectPublicKeyInfo PEM into a `SecKey`. Security needs a
    /// PKCS#1 `RSAPublicKey`, so strip the SPKI wrapper first.
    private static func rsaPublicKey(fromPEM pem: String) -> SecKey? {
        let b64 = pem
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines).joined()
        guard let spki = Data(base64Encoded: b64), let pkcs1 = pkcs1(fromSPKI: spki) else { return nil }
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ]
        return SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, nil)
    }

    /// Extract the `RSAPublicKey` (PKCS#1) from a SubjectPublicKeyInfo DER by
    /// walking the ASN.1: SEQUENCE { AlgorithmIdentifier, BIT STRING { key } }.
    private static func pkcs1(fromSPKI der: Data) -> Data? {
        let bytes = [UInt8](der)
        var i = 0
        func readLen() -> Int? {
            guard i < bytes.count else { return nil }
            var len = Int(bytes[i]); i += 1
            if len & 0x80 != 0 {
                let n = len & 0x7f
                guard n <= 4 else { return nil }
                len = 0
                for _ in 0..<n { guard i < bytes.count else { return nil }; len = (len << 8) | Int(bytes[i]); i += 1 }
            }
            return len
        }
        guard i < bytes.count, bytes[i] == 0x30 else { return nil }; i += 1   // outer SEQUENCE
        guard readLen() != nil else { return nil }
        guard i < bytes.count, bytes[i] == 0x30 else { return nil }; i += 1   // AlgorithmIdentifier
        guard let algLen = readLen() else { return nil }
        i += algLen                                                           // skip it
        guard i < bytes.count, bytes[i] == 0x03 else { return nil }; i += 1   // BIT STRING
        guard let bitLen = readLen(), bitLen >= 1 else { return nil }
        guard i < bytes.count, bytes[i] == 0x00 else { return nil }; i += 1   // unused-bits byte
        let end = i + bitLen - 1
        guard end <= bytes.count else { return nil }
        return Data(bytes[i..<end])
    }

    private static func encrypt(_ key: SecKey, _ value: String) throws -> String {
        var error: Unmanaged<CFError>?
        guard let cipher = SecKeyCreateEncryptedData(
            key, .rsaEncryptionOAEPSHA1, Data(value.utf8) as CFData, &error
        ) else {
            throw PayError.message("Couldn't secure the card details")
        }
        return (cipher as Data).base64EncodedString()
    }

    // MARK: - Constants

    private static let ownCheckHost = "acs.bankofmaldives.com.mv"
    private static let payerSessionCookie = "pp_payer_session"
    private static let appDataPrefix = "window.appData = "
    private static let browserUA = "Mozilla/5.0 (Android 14; Mobile; rv:150.0) Gecko/150.0 Firefox/150.0"
    private static let maxPolls = 10
    private static let returnAttempts = 3
    private static let maxAutoSubmits = 2
    private static let autoSubmit = try! NSRegularExpression(
        pattern: #"onload\s*=\s*("[^"]*|'[^']*)\.submit\(\)"#, options: .caseInsensitive)

    /// The transaction id from a bare 24-hex id or a pasted/engine payment link.
    static func transactionId(from input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let m = s.range(of: #"[0-9a-fA-F]{24}"#, options: .regularExpression) {
            return String(s[m]).lowercased()
        }
        return nil
    }
}

private extension Dictionary where Key == String, Value == Any {
    /// Append the browser-info fields `RATE_OPTIONS`/`THREEDS` carry.
    func withBrowserInfo() -> [String: Any] {
        var copy = self
        copy["javaEnabled"] = false
        copy["javascriptEnabled"] = true
        copy["language"] = "en-US"
        copy["colorDepth"] = 24
        copy["screenHeight"] = 1850
        copy["screenWidth"] = 1080
        copy["tz"] = -TimeZone.current.secondsFromGMT() / 60
        copy["userAgent"] = "Mozilla/5.0 (Android 14; Mobile)"
        return copy
    }
}

/// Stops at the first redirect that leaves a host, and keeps where it was going.
private final class RedirectStop: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let host: String
    private(set) var target: URL?

    init(leaving host: String) { self.host = host }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, url.host != host else { return request }
        target = url
        return nil
    }
}

/// One `application/x-www-form-urlencoded` form scraped from an ACS HTML page:
/// its POST target plus every `<input>` name/value. `fields` is mutable so the
/// caller can set the chosen channel and OTP before re-submitting.
final class AcsForm {
    let action: URL
    var fields: [String: String]

    private init(action: URL, fields: [String: String]) {
        self.action = action
        self.fields = fields
    }

    private static let form = try! NSRegularExpression(pattern: #"<form\b[^>]*>"#, options: .caseInsensitive)
    private static let action = try! NSRegularExpression(pattern: #"\saction\s*=\s*["']([^"']+)["']"#, options: .caseInsensitive)
    private static let input = try! NSRegularExpression(pattern: #"<input\b[^>]*>"#, options: .caseInsensitive)
    private static let name = try! NSRegularExpression(pattern: #"\sname\s*=\s*["']([^"']+)["']"#, options: .caseInsensitive)
    private static let value = try! NSRegularExpression(pattern: #"\svalue\s*=\s*(?:"([^"]*)"|'([^']*)')"#, options: .caseInsensitive)

    /// The first `<form>` and the page's inputs. It posts back to `pageURL` if it
    /// names no target (the ACS sets that by script).
    static func parse(_ html: String, pageURL: URL) -> AcsForm? {
        let whole = NSRange(html.startIndex..., in: html)
        guard let formMatch = form.firstMatch(in: html, range: whole),
              let formTag = capture(form, in: html, match: formMatch, group: 0) else { return nil }
        let named = firstCapture(action, in: formTag).map(unescape)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let act = named.isEmpty ? pageURL : URL(string: named, relativeTo: pageURL)?.absoluteURL else { return nil }

        var fields: [String: String] = [:]
        for m in input.matches(in: html, range: whole) {
            guard let tag = capture(input, in: html, match: m, group: 0),
                  let n = firstCapture(name, in: tag) else { continue }
            fields[unescape(n)] = unescape(firstCapture(value, in: tag) ?? "")
        }
        return AcsForm(action: act, fields: fields)
    }

    /// The channel radio options (`destValue` values) offered by a picker page.
    static func channels(in html: String) -> [BmlCardPayClient.Channel] {
        let whole = NSRange(html.startIndex..., in: html)
        var seen: [String] = []
        for m in input.matches(in: html, range: whole) {
            guard let tag = capture(input, in: html, match: m, group: 0),
                  firstCapture(name, in: tag) == "destValue",
                  let v = firstCapture(value, in: tag).map(unescape), !v.isEmpty, !seen.contains(v) else { continue }
            seen.append(v)
        }
        return seen.map { BmlCardPayClient.Channel(value: $0, label: label(for: $0)) }
    }

    private static func label(for value: String) -> String {
        switch value.lowercased() {
        case "mobile", "sms": return "Text message (SMS)"
        case "email": return "Email"
        case "token", "authenticator": return "Authenticator app"
        default: return value.capitalized
        }
    }

    // MARK: Regex helpers

    private static func capture(_ re: NSRegularExpression, in s: String, match: NSTextCheckingResult, group: Int) -> String? {
        guard let r = Range(match.range(at: group), in: s) else { return nil }
        return String(s[r])
    }

    private static func firstCapture(_ re: NSRegularExpression, in s: String) -> String? {
        let whole = NSRange(s.startIndex..., in: s)
        guard let m = re.firstMatch(in: s, range: whole) else { return nil }
        return (1..<m.numberOfRanges).lazy.compactMap { Range(m.range(at: $0), in: s) }.first.map { String(s[$0]) }
    }

    private static func unescape(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var rest = s[...]
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            rest = rest[amp...]
            if let end = rest.prefix(10).firstIndex(of: ";"),
               let character = entity(rest[rest.index(after: amp)..<end]) {
                out.append(character)
                rest = rest[rest.index(after: end)...]
            } else {
                out.append("&")
                rest = rest.dropFirst()
            }
        }
        return out + rest
    }

    /// Base64 values often arrive with "+" and "=" written as "&#x2B;" and "&#61;".
    private static func entity(_ name: Substring) -> Character? {
        switch name.lowercased() {
        case "amp": return "&"
        case "quot": return "\""
        case "apos": return "'"
        case "lt": return "<"
        case "gt": return ">"
        case let code where code.hasPrefix("#x"):
            return UInt32(code.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map(Character.init)
        case let code where code.hasPrefix("#"):
            return UInt32(code.dropFirst()).flatMap(Unicode.Scalar.init).map(Character.init)
        default: return nil
        }
    }
}
