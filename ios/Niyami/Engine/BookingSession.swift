//
//  BookingSession.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import Foundation

/// Pairs the WebView driver with the engine identifiers that locate a booking
/// (see docs/README.md "Authentication Model") and records them after every
/// reply — including the out-of-band AjaxCall reply from the fare check, which
/// carries no pageId of its own.
///
/// Not observable: the UI reacts to `BookingViewModel`, which mirrors the state
/// the screens need. This holds the live engine state the flow reads back.
@MainActor
final class BookingSession {
    let id: String
    let driver: WebViewDriver
    let createdAt = Date()

    private(set) var pageTicket: String?
    private(set) var jsessionid: String?
    private(set) var lastPageId: String?
    private(set) var lastPage: EnginePage?

    /// The common fields (`LANGUAGE`, `SITE`, `OFFICE_ID`, …) present on the
    /// first engine page and sent with every post. Captured once and reused.
    private(set) var requestParameters: [String: String]?

    /// EXPERIMENT (option 2): the exact URL + fields of the last fare-check
    /// AjaxCall, so it can be replayed over URLSession to test a native engine.
    private(set) var lastFareAjax: (url: String, fields: [String: String])?

    /// Set once payment has been committed on this session. `BookTripPlan` can be
    /// sent only once per booking — a second attempt makes the engine reply
    /// "the system is already processing a request from you" — so a retry must
    /// start a fresh search instead of re-submitting.
    private(set) var paymentCommitted = false

    init(id: String = "default", driver: WebViewDriver) {
        self.id = id
        self.driver = driver
    }

    /// Clear booking state so a new search can't reuse a stale engine session
    /// (jsessionid / pageTicket / common params) from a previous booking.
    func reset() {
        pageTicket = nil
        jsessionid = nil
        lastPageId = nil
        lastPage = nil
        requestParameters = nil
        paymentCommitted = false
    }

    func markPaymentCommitted() { paymentCommitted = true }

    // MARK: - Recording engine replies

    /// Store the latest full page and keep the identifiers it quotes. A later
    /// post must quote this `pageTicket`.
    func remember(_ page: EnginePage) {
        pageTicket = page.pageTicket
        lastPageId = page.pageId
        lastPage = page
    }

    @discardableResult
    func read() async throws -> EnginePage {
        let page = try await driver.readPage()
        remember(page)
        return page
    }

    @discardableResult
    func capture(ids: [String], timeout: TimeInterval = 30) async throws -> EnginePage {
        let page = try await driver.waitForPage(ids: ids, timeout: timeout)
        remember(page)
        return page
    }

    // MARK: - Form steps

    /// Submit the current engine page's form and wait for the next page — the
    /// shape every booking step past the fare check follows. `PAGE_TICKET` is
    /// filled from the session when the caller omits it.
    @discardableResult
    func submitForm(
        _ fields: [String: String],
        expect ids: [String],
        timeout: TimeInterval = 30
    ) async throws -> EnginePage {
        var fields = fields
        if fields["PAGE_TICKET"] == nil { fields["PAGE_TICKET"] = pageTicket ?? "" }
        try await driver.fillAndSubmit(fields: fields)
        return try await capture(ids: ids, timeout: timeout)
    }

    // MARK: - Booking steps (navigating POSTs)

    private static let engineBase = "https://book.maldivian.aero/plnext/MaldivianAero"

    /// POST a booking action by creating and submitting a hidden form, then wait
    /// for the next engine page. The engine SPA pages have no form, so we build
    /// one: `<engineBase>/<action>;jsessionid=<id>` carrying the common request
    /// parameters, the latest PAGE_TICKET, and the step's own fields.
    @discardableResult
    func postAction(
        _ action: String,
        fields: [String: String],
        charset: Bool = false,
        expect ids: [String],
        timeout: TimeInterval = 30
    ) async throws -> EnginePage {
        let url = await actionURL(action, charset: charset)
        let all = await allFields(fields)
        try await driver.createAndSubmitForm(action: url, fields: all)
        return try await capture(ids: ids, timeout: timeout)
    }

    /// Like `postAction`, but resolves on a URL (the payment hand-off) instead of
    /// an engine pageId.
    @discardableResult
    func postActionAwaitingURL(
        _ action: String,
        fields: [String: String],
        charset: Bool = false,
        host pattern: String,
        timeout: TimeInterval = 60
    ) async throws -> String {
        let url = await actionURL(action, charset: charset)
        let all = await allFields(fields)
        try await driver.createAndSubmitForm(action: url, fields: all)
        return try await driver.waitForURL(containing: pattern, timeout: timeout)
    }

    /// POST an action and return immediately (no engine pageId to wait for —
    /// the reply navigates off to another site, e.g. BookTripPlan → EXTMPI).
    func postActionNavigate(_ action: String, fields: [String: String], charset: Bool = false) async throws {
        let url = await actionURL(action, charset: charset)
        let all = await allFields(fields)
        try await driver.createAndSubmitForm(action: url, fields: all)
    }

    private func actionURL(_ action: String, charset: Bool) async -> String {
        var jsid = jsessionid
        if jsid == nil { jsid = await driver.cookieJSESSIONID() }
        var url = "\(Self.engineBase)/\(action);jsessionid=\(jsid ?? "")"
        if charset { url += "?X-Accept-Charset=iso-8859-1" }
        return url
    }

    /// The common fields every post carries, plus the latest PAGE_TICKET, merged
    /// with the step's own fields.
    private func allFields(_ fields: [String: String]) async -> [String: String] {
        if requestParameters == nil {
            let context = try? await driver.readEngineContext()
            requestParameters = context?.requestParameters
        }
        // A post with an empty PAGE_TICKET is silently dropped by the engine (the
        // next page comes back formless). SPA pages sometimes report their pageId
        // before `pageData.pageTicket` lands in the DOM, so if the ticket is
        // missing, re-read the page until it appears before posting.
        if (pageTicket ?? "").isEmpty { await settleTicket() }
        var all = requestParameters ?? [:]
        all["PAGE_TICKET"] = pageTicket ?? ""
        for (key, value) in fields { all[key] = value }
        return all
    }

    /// Re-read the current engine page until it exposes a non-empty pageTicket
    /// (or the timeout passes). Keeps the latest ticket/pageId recorded.
    private func settleTicket(timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let page = try? await driver.readPage() {
                remember(page)
                if !page.pageTicket.isEmpty { return }
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
    }

    // MARK: - Fare check (the AjaxCall step)

    /// Run the fare check and record its reply: resolve the jsessionid, assemble
    /// the fields, issue the AjaxCall, then model the priced-no-errors reply as
    /// the ALPI passenger page.
    ///
    /// One-way: pass only `recoId`/`flightId`. A return priced as one round-trip
    /// recommendation passes `returnFlightId` and leaves `returnRecoId` nil.
    /// Pass `returnRecoId` only when each leg is priced separately.
    @discardableResult
    func fareCheck(
        recoId: String,
        flightId: String,
        returnFlightId: String? = nil,
        returnRecoId: String? = nil
    ) async throws -> EnginePage {
        let current = try await driver.readPage()
        let context = try await driver.readEngineContext()

        if requestParameters == nil, let parameters = context.requestParameters {
            requestParameters = parameters
        }

        // Prefer the jsessionid scraped from the CURRENT engine page: it always
        // matches the FPOW we're pricing. The cookie can be stale/ambiguous
        // after a booking detour, and `jsessionid` may hold an old value.
        var jsid = context.jsessionid
        if jsid == nil { jsid = await driver.cookieJSESSIONID() }
        if jsid == nil { jsid = jsessionid }
        if let jsid { jsessionid = jsid }

        let fields = fareFields(
            recoId: recoId,
            flightId: flightId,
            returnFlightId: returnFlightId,
            returnRecoId: returnRecoId,
            requestParameters: context.requestParameters ?? requestParameters ?? [:],
            current: current
        )

        lastFareAjax = ("\(Self.engineBase)/AjaxCall.action;jsessionid=\(jsid ?? "")?UID=FARE&UI_ACTION=ajax", fields)
        let reply = try await driver.ajaxCall(uid: "FARE", jsessionid: jsid ?? "", fields: fields)
        return recordFareReply(reply, current: current)
    }

    /// Assemble the fare-check form body. TRIP_TYPE/PRICING_TYPE come from
    /// `business.Search`; the common fields from `requestParameters`;
    /// PAGE_TICKET from the live page, falling back to the session.
    private func fareFields(
        recoId: String,
        flightId: String,
        returnFlightId: String?,
        returnRecoId: String?,
        requestParameters: [String: String],
        current: EnginePage
    ) -> [String: String] {
        var fields = requestParameters
        fields["TRIP_TYPE"] = current.business?["Search"]?["tripType"]?.string ?? ""
        fields["PRICING_TYPE"] = current.business?["Search"]?["pricingType"]?.string ?? ""
        fields["RECOMMENDATION_ID_1"] = recoId
        fields["FLIGHT_ID_1"] = flightId
        fields["IS_MILES_MODE"] = "false"
        fields["PAGE_TICKET"] = current.pageTicket.isEmpty ? (pageTicket ?? "") : current.pageTicket
        if let returnFlightId { fields["FLIGHT_ID_2"] = returnFlightId }
        // A single round-trip reco (returnRecoId == recoId) must not send
        // RECOMMENDATION_ID_2, or the engine answers 4002 (database error).
        if let returnRecoId, returnRecoId != recoId {
            fields["RECOMMENDATION_ID_2"] = returnRecoId
        }
        return fields
    }

    /// Fold an AjaxCall reply into the session state. The reply carries no
    /// pageId (basefacts.PAGE stays FPOW); a priced reply with no errors is a
    /// successful fare check, which the app models as ALPI.
    @discardableResult
    func recordFareReply(_ reply: AjaxReply, current: EnginePage) -> EnginePage {
        let data = reply.data
        if let sessionId = reply.sessionId { jsessionid = sessionId }

        let globalErrors = data["errorList"]?["globalErrors"]
        let errorCount = (globalErrors?["E"]?.array?.count ?? 0) + (globalErrors?["F"]?.array?.count ?? 0)
        let priced = !(data["business"]?["Price"]?.isNull ?? true)

        let pageId: String
        if errorCount == 0 && priced {
            pageId = "ALPI"
        } else {
            pageId = data["basefacts"]?["PAGE"]?.string ?? current.pageId
        }

        let page = EnginePage(
            pageId: pageId,
            pageTicket: data["pageTicket"]?.string ?? current.pageTicket,
            business: data["business"],
            errors: data["errorList"],
            url: driver.currentURL
        )
        remember(page)
        return page
    }

    // MARK: - Native fare check (option 2 experiment)

    /// Fare check issued over `URLSession` instead of the WebView. Identical
    /// field assembly to `fareCheck`; only the transport differs. Replays the
    /// WebView's Cloudflare/Incapsula clearance (UA + cookies) — proven to be
    /// accepted by the engine. Read-only (pricing): holds nothing, charges
    /// nothing.
    @discardableResult
    func nativeFareCheck(
        recoId: String,
        flightId: String,
        returnFlightId: String? = nil,
        returnRecoId: String? = nil
    ) async throws -> EnginePage {
        let current = try await driver.readPage()
        let context = try await driver.readEngineContext()
        if requestParameters == nil, let parameters = context.requestParameters {
            requestParameters = parameters
        }

        var jsid = context.jsessionid
        if jsid == nil { jsid = await driver.cookieJSESSIONID() }
        if jsid == nil { jsid = jsessionid }
        if let jsid { jsessionid = jsid }

        let fields = fareFields(
            recoId: recoId,
            flightId: flightId,
            returnFlightId: returnFlightId,
            returnRecoId: returnRecoId,
            requestParameters: context.requestParameters ?? requestParameters ?? [:],
            current: current
        )
        let url = "\(Self.engineBase)/AjaxCall.action;jsessionid=\(jsid ?? "")?UID=FARE&UI_ACTION=ajax"
        lastFareAjax = (url, fields)

        guard let ua = await driver.userAgent() else { throw WebViewDriverError.unexpectedJSResult }
        let client = NativeEngineProbe(userAgent: ua, cookies: await driver.engineCookies())
        let raw = await client.postRaw(url, fields: fields, asXHR: true)

        // Only a JSON body is a real reply; HTML means a stale session or a block.
        guard raw.error == nil,
              let data = raw.body.data(using: .utf8),
              let json = try? JSONValue(data: data),
              json.object != nil else {
            throw WebViewDriverError.ajaxNotJSON(
                status: raw.status, url: url, bodyStart: String(raw.body.prefix(300)))
        }
        let reply = AjaxReply(
            status: raw.status,
            rawText: raw.body,
            data: json["data"] ?? .object([:]),
            sessionId: json["sessionId"]?.string
        )
        return recordFareReply(reply, current: current)
    }

    /// `postAction` over URLSession instead of the WebView. POSTs the same form
    /// (common params + PAGE_TICKET + step fields), parses the engine page out of
    /// the HTML reply, records it, and checks the pageId is one of `expect`.
    /// Cookies are re-seeded from the (stable) WebView jar each call; the only
    /// state that must flow between steps is PAGE_TICKET, carried in `remember`.
    @discardableResult
    func nativePostAction(
        _ action: String,
        fields: [String: String],
        charset: Bool = false,
        expect ids: [String],
        timeout: TimeInterval = 30
    ) async throws -> EnginePage {
        let url = await actionURL(action, charset: charset)
        let all = await allFields(fields)
        guard let ua = await driver.userAgent() else { throw WebViewDriverError.unexpectedJSResult }
        let client = NativeEngineProbe(userAgent: ua, cookies: await driver.engineCookies())
        let raw = await client.postRaw(url, fields: all)

        guard raw.error == nil, let page = NativeEngineProbe.parseEnginePage(html: raw.body, url: url) else {
            throw WebViewDriverError.pageTimeout(
                allowed: ids.joined(separator: "/"),
                timeoutMs: Int(timeout * 1000),
                diagnostic: "post \(action) status=\(raw.status) \(raw.error ?? "") ctype=\(raw.contentType) \(raw.bytes)B: \(String(raw.body.prefix(400)))"
            )
        }
        remember(page)
        guard ids.isEmpty || ids.contains(where: { page.pageId == $0 || page.pageId.contains($0) }) else {
            throw WebViewDriverError.pageTimeout(
                allowed: ids.joined(separator: "/"),
                timeoutMs: Int(timeout * 1000),
                diagnostic: "native post \(action) → pageId=\(page.pageId)"
            )
        }
        return page
    }

    /// Native (URLSession) BookTripPlan → EXTMPI → BML hand-off. Returns the
    /// captured BML transaction URL. See `NativePaymentHandoff`.
    func nativeReachBmlGateway(bookFields: [String: String], bmlHost: String) async throws -> String {
        let url = await actionURL("BookTripPlan.action", charset: true)
        let all = await allFields(bookFields)
        guard let ua = await driver.userAgent() else { throw WebViewDriverError.unexpectedJSResult }
        let handoff = NativePaymentHandoff(userAgent: ua, cookies: await driver.engineCookies())
        return try await handoff.reachGateway(bookURL: url, bookFields: all, bmlHost: bmlHost)
    }

    // MARK: - Payment hand-off (human-in-the-loop)

    /// Submit the booking confirmation form (BookTripPlan) and wait for the
    /// hand-off to the BML payment host. The caller builds the field table from
    /// `lastPage.business.PAYMENT`; the UI then reveals the WebView.
    @discardableResult
    func beginPayment(
        _ fields: [String: String],
        host pattern: String = "transaction.merchants.bankofmaldives.com.mv",
        timeout: TimeInterval = 60
    ) async throws -> String {
        var fields = fields
        if fields["PAGE_TICKET"] == nil { fields["PAGE_TICKET"] = pageTicket ?? "" }
        try await driver.fillAndSubmit(fields: fields)
        return try await driver.waitForURL(containing: pattern, timeout: timeout)
    }

    /// After the user pays in the visible WebView, the BML return redirects back
    /// to the engine's confirmation page — a pageId containing CONF.
    @discardableResult
    func awaitConfirmation(timeout: TimeInterval = 300) async throws -> EnginePage {
        let page = try await driver.waitForPage(
            where: { $0.contains("CONF") }, timeout: timeout, label: "*CONF*"
        )
        remember(page)
        return page
    }
}
