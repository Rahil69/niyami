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
        case failure(String)
        /// A Cloudflare wall blocked a native step — the caller should fall back
        /// to revealing the BML web portal (Option A).
        case cloudflareBlocked
        /// The user cancelled (channel pick or OTP entry).
        case cancelled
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
    }

    // MARK: HTTP

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = HTTPCookieStorage()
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
        } catch {
            return .error(error.localizedDescription)
        }
    }

    /// Run the whole card payment. `otp`/channel interaction goes through
    /// `delegate`. Returns a `PayResult`; on `.cloudflareBlocked` the caller
    /// reveals the web portal instead.
    func pay(page: PayPage, card: Card, delegate: BmlThreeDSDelegate) async -> PayResult {
        do {
            return try await runPayment(page: page, card: card, delegate: delegate)
        } catch PayError.cloudflare {
            return .cloudflareBlocked
        } catch let PayError.message(text) {
            return .failure(text)
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failure(error.localizedDescription)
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
        let creds = try await getJSON("\(Self.apiBase)/public-client/credentials/\(id)", auth: pk)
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
        let bin = try await postJSON("\(Self.apiBase)/public-client/bin-lookup/\(id)", auth: pk,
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

        var action = try await nextAction(pk, cardFields.merging(["action": "RATE_OPTIONS"]) { _, b in b }.withBrowserInfo())
        let resolved: Set<String> = ["WAIT", "POLL", "TRANSACTION_CONFIRMED", "TRANSACTION_FAILED"]
        if !resolved.contains(action["action"] as? String ?? ""),
           (action["3dsUrl"] as? String ?? "").isEmpty {
            action = try await nextAction(pk, cardFields.merging(["action": "THREEDS"]) { _, b in b }.withBrowserInfo())
        }

        var threeDsUrl: String?
        for attempt in 0...Self.maxPolls {
            switch action["action"] as? String {
            case "TRANSACTION_CONFIRMED": return await confirmed(id)
            case "TRANSACTION_FAILED": return .failure("The bank declined the payment")
            default: break
            }
            if let url = action["3dsUrl"] as? String, !url.isEmpty { threeDsUrl = url; break }
            if attempt == Self.maxPolls { return .failure("Timed out waiting for the bank") }
            try await Task.sleep(nanoseconds: Self.pollNanos)
            action = try await poll(pk, id, payerSession)
        }

        // 4. 3-D Secure challenge.
        if let stop = try await runThreeDS(threeDsUrl!, delegate: delegate) { return stop }

        // 5. Wait for the gateway verdict to reach BML.
        for _ in 0..<(Self.maxPolls * 2) {
            switch (try await poll(pk, id, payerSession))["action"] as? String {
            case "TRANSACTION_CONFIRMED": return await confirmed(id)
            case "TRANSACTION_FAILED": return .failure("The bank declined the payment")
            default: break
            }
            if let browserId, let prior = priorErrorCount,
               let errors = try? await paymentErrors(id, browserId, payerSession), errors.count > prior,
               let latest = errors.last {
                return .failure(latest.message.isEmpty ? "The bank declined the payment" : latest.message)
            }
            try await Task.sleep(nanoseconds: Self.pollNanos / 2)
        }
        return .failure("Payment status unknown — check with the merchant before retrying")
    }

    // MARK: - 3-D Secure (Wibmo ACS)

    /// Drives the ACS challenge. Returns nil on success, or a terminal result to
    /// stop the payment (cancel / rejected code).
    private func runThreeDS(_ threeDsUrl: String, delegate: BmlThreeDSDelegate) async throws -> PayResult? {
        // render-tds: an auto-submitting form (explicit action) posting the creq
        // to the ACS. The ACS's own channel/OTP forms carry no action — their JS
        // posts back to this same creq URL — so it's the fallback action.
        guard var form = AcsForm.parse(try await getText(threeDsUrl), defaultAction: nil) else {
            throw PayError.message("Couldn't start card authentication")
        }
        let acsUrl = form.action
        var html = try await postForm(form)

        // Channel picker (Mobile / Email / Authenticator). Ask the user.
        if html.contains("name=\"destValue\"") {
            guard let picker = AcsForm.parse(html, defaultAction: acsUrl) else {
                throw PayError.message("Unexpected authentication page")
            }
            let options = AcsForm.channels(in: html)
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
            html = try await postForm(picker)
        }

        // OTP entry. Submit the code; a wrong/expired one re-renders the OTP page.
        var retry = false
        for _ in 0...1 {
            guard let otpForm = AcsForm.parse(html, defaultAction: acsUrl),
                  otpForm.fields.keys.contains("otpValue") else { break }
            guard let code = await delegate.enterOTP(retry: retry) else { return .cancelled }
            otpForm.fields["otpValue"] = code
            otpForm.fields["formReqType"] = "SUBMIT"
            html = try await postForm(otpForm)
            if !Self.otpRejected(html) { break }
            retry = true
        }
        if Self.otpRejected(html) {
            return .failure("The bank rejected the code. Check it and try again.")
        }

        // On success the ACS auto-posts `cres` to the gateway, which auto-posts
        // the result back to BML. Follow both so the verdict is recorded.
        for _ in 0..<3 {
            guard let next = AcsForm.parse(html, defaultAction: acsUrl) else { return nil }
            if !next.fields.keys.contains(where: { $0 == "cres" || $0 == "order.id" }) { return nil }
            html = try await postForm(next)
        }
        return nil
    }

    private static func otpRejected(_ html: String) -> Bool {
        html.contains("name=\"otpValue\"") &&
        (html.range(of: "incorrect", options: .caseInsensitive) != nil ||
         html.range(of: "expired", options: .caseInsensitive) != nil)
    }

    // MARK: - Confirm & return to merchant

    private func confirmed(_ id: String) async -> PayResult {
        .success(merchantNotified: await returnToMerchant(id))
    }

    /// Load `<txn>?wait=1`, following redirects and any auto-submitting merchant
    /// forms, so the merchant (and the maldivian engine) learns it was paid.
    private func returnToMerchant(_ id: String) async -> Bool {
        for attempt in 0..<Self.returnAttempts {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 2_000_000_000) }
            if await followReturn(id) { return true }
        }
        return false
    }

    private func followReturn(_ id: String) async -> Bool {
        guard var request = try? htmlGET("\(Self.pageOrigin)/\(id)?wait=1") else { return false }
        for hop in 0...Self.maxAutoSubmits {
            guard let (code, html, _) = try? await send(request) else { return false }
            if !(200...299).contains(code) { return false }
            if hop == Self.maxAutoSubmits || Self.autoSubmit.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)) == nil {
                return true
            }
            guard let form = AcsForm.parse(html, defaultAction: nil) else { return true }
            guard let next = try? htmlPOSTRequest(form) else { return true }
            request = next
        }
        return true
    }

    // MARK: - Payment page

    private func loadPayPage(_ id: String) async throws -> PayPage {
        let (code, html, _) = try await send(try htmlGET("\(Self.pageOrigin)/\(id)/paynow"))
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
        guard let host = URL(string: Self.pageOrigin)?.host else { return }
        if let cookie = HTTPCookie(properties: [
            .name: Self.payerSessionCookie, .value: session,
            .domain: host, .path: "/\(id)", .secure: "TRUE",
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
        var req = URLRequest(url: URL(string: "\(Self.apiBase)/transactions/\(id)")!)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        req.setValue(Self.pageOrigin, forHTTPHeaderField: "Origin")
        req.setValue("\(Self.pageOrigin)/", forHTTPHeaderField: "Referer")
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
        try await postJSON("\(Self.apiBase)/public-client/transactions/next-action", auth: pk, origin: false, body: body)
    }

    private func poll(_ pk: String, _ id: String, _ payerSession: String) async throws -> [String: Any] {
        try await nextAction(pk, ["payerSession": payerSession, "action": "POLL", "transactionId": id])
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
        if origin { req.setValue(Self.pageOrigin, forHTTPHeaderField: "Origin") }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await decodeJSON(req)
    }

    private func decodeJSON(_ req: URLRequest) async throws -> [String: Any] {
        let (code, text, _) = try await send(req)
        if code == 403 || code == 503 { throw PayError.cloudflare }
        guard (200...299).contains(code) else { throw PayError.message("Request failed (HTTP \(code))") }
        if text.isEmpty { return [:] }
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw PayError.message("Unexpected response from the bank")
        }
        return json
    }

    private func getText(_ url: String) async throws -> String {
        let (code, text, _) = try await send(try htmlGET(url))
        if code == 403 || code == 503 { throw PayError.cloudflare }
        return text
    }

    private func postForm(_ form: AcsForm) async throws -> String {
        let (code, text, _) = try await send(try htmlPOSTRequest(form))
        if code == 403 || code == 503 { throw PayError.cloudflare }
        return text
    }

    private func htmlGET(_ url: String) throws -> URLRequest {
        guard let u = URL(string: url) else { throw PayError.message("Bad payment URL") }
        var req = URLRequest(url: u)
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        return req
    }

    private func htmlPOSTRequest(_ form: AcsForm) throws -> URLRequest {
        guard let u = URL(string: form.action) else { throw PayError.message("Bad authentication URL") }
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        var comps = URLComponents()
        comps.queryItems = form.fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = (comps.percentEncodedQuery ?? "").data(using: .utf8)
        return req
    }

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

    private static let apiBase = "https://api.merchants.bankofmaldives.com.mv"
    private static let pageOrigin = "https://transaction.merchants.bankofmaldives.com.mv"
    private static let payerSessionCookie = "pp_payer_session"
    private static let appDataPrefix = "window.appData = "
    private static let browserUA = "Mozilla/5.0 (Android 14; Mobile; rv:150.0) Gecko/150.0 Firefox/150.0"
    private static let pollNanos: UInt64 = 5_000_000_000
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

/// One `application/x-www-form-urlencoded` form scraped from an ACS HTML page:
/// its POST target plus every `<input>` name/value. `fields` is mutable so the
/// caller can set the chosen channel and OTP before re-submitting.
final class AcsForm {
    let action: String
    var fields: [String: String]

    private init(action: String, fields: [String: String]) {
        self.action = action
        self.fields = fields
    }

    private static let form = try! NSRegularExpression(pattern: #"<form\b[^>]*>"#, options: .caseInsensitive)
    private static let action = try! NSRegularExpression(pattern: #"action\s*=\s*["']([^"']+)["']"#, options: .caseInsensitive)
    private static let input = try! NSRegularExpression(pattern: #"<input\b[^>]*>"#, options: .caseInsensitive)
    private static let name = try! NSRegularExpression(pattern: #"name\s*=\s*["']([^"']+)["']"#, options: .caseInsensitive)
    private static let value = try! NSRegularExpression(pattern: #"value\s*=\s*["']([^"']*)["']"#, options: .caseInsensitive)

    /// The first `<form>` and its inputs. The form's `action` is used if present,
    /// else `defaultAction` (the ACS sets it via JS to the current creq URL).
    static func parse(_ html: String, defaultAction: String?) -> AcsForm? {
        let whole = NSRange(html.startIndex..., in: html)
        guard let formMatch = form.firstMatch(in: html, range: whole),
              let formTag = capture(form, in: html, match: formMatch, group: 0) else { return nil }
        let act = firstCapture(action, in: formTag) ?? defaultAction
        guard let act, !act.isEmpty else { return nil }

        var fields: [String: String] = [:]
        for m in input.matches(in: html, range: whole) {
            guard let tag = capture(input, in: html, match: m, group: 0),
                  let n = firstCapture(name, in: tag) else { continue }
            fields[unescape(n)] = unescape(firstCapture(value, in: tag) ?? "")
        }
        return AcsForm(action: unescape(act), fields: fields)
    }

    /// The channel radio options (`destValue` values) offered by a picker page.
    static func channels(in html: String) -> [BmlCardPayClient.Channel] {
        let whole = NSRange(html.startIndex..., in: html)
        var seen: [String] = []
        for m in input.matches(in: html, range: whole) {
            guard let tag = capture(input, in: html, match: m, group: 0),
                  firstCapture(name, in: tag) == "destValue",
                  let v = firstCapture(value, in: tag), !v.isEmpty, !seen.contains(v) else { continue }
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
        guard let m = re.firstMatch(in: s, range: whole), let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#34;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
