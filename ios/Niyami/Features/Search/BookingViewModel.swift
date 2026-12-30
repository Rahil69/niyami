//
//  BookingViewModel.swift
//  Niyami
//
//  Created by Yazak on 23-12-26.
//

import Foundation
import Observation
import UIKit

/// Drives the hidden WebView and exposes native data to the SwiftUI screens.
/// The WebView is only revealed (via `webViewVisible`) for a Turnstile tap or
/// the BML payment page.
@MainActor
@Observable
final class BookingViewModel {
    let session: BookingSession

    enum Phase: Equatable { case loading, ready, searching, error(String) }

    /// Native navigation steps past the search form.
    enum Route: Hashable { case results, passengers, review, payment, confirmation }

    private(set) var phase: Phase = .loading
    private(set) var origins: [Airport] = []
    private(set) var results: [FareOption] = []
    private(set) var lastPageId = ""
    var showVerification = false
    /// Live readout of the Turnstile page while the check is shown.
    private(set) var verifyHint = ""
    var path: [Route] = []

    // Form selections (bound to the search screen).
    var tripType: TripType = .oneWay
    var originCode = ""
    var destinationCode = ""
    var departDate = Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now
    var returnDate = Calendar.current.date(byAdding: .day, value: 10, to: .now) ?? .now
    /// Until the traveller actually opens the picker, the tiles prompt "Departure"
    /// / "Return" rather than showing the default date as if it were chosen.
    var departPicked = false
    var returnPicked = false
    /// Set once the traveller picks a return date themselves — after that, changing
    /// the departure date no longer re-defaults the return to match it.
    var returnManual = false
    var passengers = PassengerCounts()
    var nationality = "MV"

    // Booking state (populated once a fare is chosen).
    var travellers: [TravellerInput] = []
    var contact = ContactInfo()
    var rememberDetails = false
    var acceptedTerms = false
    private(set) var selectedFare: FareOption?
    private(set) var summary: BookingSummary?
    private(set) var booking = false
    private(set) var bookingError: String?
    var showPayment = false
    private(set) var confirmationCode: String?
    private var cabin = ""

    // Native card payment (Option B). The card fields are bound to the card
    // screen and held only in memory; they are RSA-encrypted before leaving the
    // device by `BmlCardPayClient` and never logged or persisted.
    private(set) var payPage: BmlCardPayClient.PayPage?
    var cardNumber = ""
    var cardExpiry = ""   // "MM/YY"
    var cardCVV = ""
    var cardName = ""
    /// Non-nil presents the 3-D Secure channel picker (SMS / email / app).
    var pendingChannels: [BmlCardPayClient.Channel]?
    /// Presents the OTP entry sheet; `otpRetry` after a rejected code.
    var showOTP = false
    var otpRetry = false
    var otpCode = ""
    private var cardClient = BmlCardPayClient()
    private var channelContinuation: CheckedContinuation<String?, Never>?
    private var otpContinuation: CheckedContinuation<String?, Never>?

    /// Live engine state, shown in the search screen's diagnostics row.
    private(set) var debug = "—"

    /// The engine WebView is only revealed for a Turnstile tap or the BML page.
    var webViewVisible: Bool { showVerification || showPayment }

    private var searchTask: Task<Void, Never>?
    private var payTask: Task<Void, Never>?
    private var airportByCode: [String: Airport] = [:]
    private var routes: [String: [String]] = [:]

    /// The engine URL that releases the in-progress payment hold, captured from
    /// the PURC page before `BookTripPlan` commits it. Used to cancel an
    /// abandoned payment so it doesn't block the next attempt with "a payment
    /// transaction is already in progress". Nil once released or paid.
    private var pendingCancellationURL: URL?

    /// Errors specific to the payment hand-off that need a tailored message.
    private enum PaymentFlowError: Error { case alreadyInProgress }

    private static let dateFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd-MMM-yyyy" // e.g. 10-Jan-2027
        return formatter
    }()

    private static let docDateFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd" // engine wants yyyyMMdd0000
        return formatter
    }()

    init(session: BookingSession) {
        self.session = session
    }

    func clearBookingError() { bookingError = nil }

    /// Autofill one traveller from a saved passenger, keeping its engine identity.
    /// Also fills the booking contact from the saved passenger when it has one.
    func applySaved(_ saved: SavedPassenger, toTravellerID id: String) {
        guard let i = travellers.firstIndex(where: { $0.engineId == id }) else { return }
        travellers[i].apply(saved)
        if !saved.email.isEmpty { contact.email = saved.email }
        if !saved.mobile.isEmpty {
            contact.mobileDialCode = saved.mobileDialCode
            contact.mobile = saved.mobile
        }
    }

    var destinations: [Airport] {
        (routes[originCode] ?? []).compactMap { airportByCode[$0] }.sorted { $0.name < $1.name }
    }

    func airportName(_ code: String) -> String { airportByCode[code]?.name ?? code }

    /// Round-trip booking isn't wired yet (needs the return flight/reco ids,
    /// which the results parse doesn't capture). Search still shows both.
    var canBook: Bool { tripType == .oneWay }

    // MARK: - Bootstrap

    /// Load the home page and read the airport/route catalog. The Turnstile
    /// token isn't needed until search, so we don't block on it here.
    func bootstrap() async {
        phase = .loading
        do {
            try await session.driver.load(URL(string: "https://maldivian.aero/")!)
            try await loadCatalog()
            phase = .ready
        } catch {
            phase = .error("Couldn't load Maldivian: \(error.localizedDescription)")
        }
    }

    /// Clear all stored cookies/cache (the sticky Cloudflare clearance) and
    /// reload. Use when the device stays Turnstile-challenged across launches.
    func resetBrowser() async {
        session.reset()
        await session.driver.clearBrowsingData()
        await bootstrap()
    }

    /// The home page carries the whole network in one call:
    /// `ibe.init({CODE: ["Name (CODE)", "CC"], …}, {ORIGIN: "A,B,C", …})`.
    private func loadCatalog() async throws {
        guard let catalog = try await session.driver.evaluateJSON(Self.catalogJS) else { return }

        var byCode: [String: Airport] = [:]
        for (code, value) in catalog["airports"]?.object ?? [:] {
            byCode[code] = Airport(
                code: code,
                name: value[0]?.string ?? code,
                country: value[1]?.string ?? ""
            )
        }
        var routeMap: [String: [String]] = [:]
        for (origin, value) in catalog["routes"]?.object ?? [:] {
            if let csv = value.string {
                routeMap[origin] = csv.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            }
        }

        airportByCode = byCode
        routes = routeMap
        origins = routeMap.keys.compactMap { byCode[$0] }.sorted { $0.name < $1.name }

        if originCode.isEmpty {
            originCode = byCode["MLE"] != nil ? "MLE" : (origins.first?.code ?? "")
        }
        if destinationCode.isEmpty { destinationCode = destinations.first?.code ?? "" }
    }

    // MARK: - Search

    /// Start a search as a cancellable task so the Cancel button can abort a
    /// pending verification wait instead of leaving the spinner running.
    func startSearch() {
        searchTask?.cancel()
        searchTask = Task { await search() }
    }

    /// Abort an in-flight search (e.g. the user backs out of the Turnstile
    /// check) and return to the form.
    func cancelSearch() {
        searchTask?.cancel()
        searchTask = nil
        showVerification = false
        phase = .ready
    }

    /// Run the payment flow as a cancellable task (so a stuck payment page can be
    /// backed out of instead of leaving the spinner running).
    func startPayment() {
        payTask?.cancel()
        payTask = Task { await payOnSite() }
    }

    /// Back out of a stuck/abandoned payment. If a hold was committed this
    /// session, release it with the engine so it doesn't block the next attempt
    /// ("a payment transaction is already in progress"). A hold orphaned by an
    /// app restart can't be reached here — it must expire or be cancelled in
    /// Manage Booking on maldivian.aero.
    func cancelPayment() {
        payTask?.cancel()
        payTask = nil
        showPayment = false
        booking = false
        Task { await releasePaymentHold() }
    }

    /// Navigate the engine's cancellation URL to free the held seats/payment.
    /// Best-effort: only works while this session is still alive.
    private func releasePaymentHold() async {
        guard let url = pendingCancellationURL else { return }
        pendingCancellationURL = nil
        try? await session.driver.load(url)
    }

    /// The engine URL that cancels the in-progress payment, read from the PURC
    /// page's payment bean (same map `confirmFields()` posts as `CANCELLATION_URL`).
    private func paymentCancellationURL() -> URL? {
        let map = session.lastPage?.business?["PAYMENT"]?["externalPaymentBean"]?["externalPaymentURLMap"]
        guard let s = map?["cancellationUrl"]?.string, let u = URL(string: s) else { return nil }
        return u
    }

    /// Copy the current (revealed) WebView's URL/title/body to the clipboard so a
    /// stuck payment page can be reported. A debugging aid during bring-up.
    func copyWebViewDebug() async {
        let info = try? await session.driver.evaluateJSON(#"""
            return JSON.stringify({
              url: location.href,
              title: document.title,
              forms: document.forms.length,
              hasTerms: !!document.querySelector('#terms_agree'),
              hasSubmit: !!document.querySelector('#form-submit'),
              buttons: Array.from(document.querySelectorAll('button, input[type=submit], a.btn')).map(b => (b.innerText || b.value || '').trim()).filter(Boolean).slice(0, 10).join(' | '),
              body: ((document.body && document.body.innerText) || '').replace(/\s+/g, ' ').trim().slice(0, 400)
            });
        """#)
        var text = "payment page\nurl: \(info?["url"]?.string ?? "?")\ntitle: \(info?["title"]?.string ?? "?")"
        text += "\nforms=\(info?["forms"]?.int ?? -1) terms=\(info?["hasTerms"]?.bool ?? false) submit=\(info?["hasSubmit"]?.bool ?? false)"
        if let b = info?["buttons"]?.string, !b.isEmpty { text += "\nbuttons: \(b)" }
        if let body = info?["body"]?.string, !body.isEmpty { text += "\nbody: \(body)" }
        UIPasteboard.general.string = text
        bookingError = text + "\n\n(copied to clipboard)"
    }

    // MARK: - Native-URLSession experiment (option 2)

    /// Toggles the experimental native-engine probe (and its menu entry).
    static let nativeExperimentEnabled = true

    /// When on, engine steps that have a native (URLSession) path use it instead
    /// of the WebView — now the default path (fare check + passenger chain). The
    /// ⋯ menu toggle can switch back to the WebView as a fallback.
    var useNativeEngine = true

    /// Replay the WebView's Cloudflare clearance from `URLSession` against a few
    /// engine URLs and report whether Cloudflare lets it through or re-challenges.
    /// Read-only — never posts a booking step. Result is shown + copied so it can
    /// be reported. This answers whether option 2 (fully native engine) is viable.
    func runNativeProbe() async {
        guard let ua = await session.driver.userAgent() else {
            bookingError = "Native probe: couldn't read the WebView User-Agent."
            return
        }
        let cookies = await session.driver.engineCookies()
        let probe = NativeEngineProbe(userAgent: ua, cookies: cookies)

        // The page the WebView is already on (so the host has issued clearance)
        // and the Cloudflare-gated engine host root. Both read-only GETs.
        var targets = ["https://book.maldivian.aero/"]
        let current = session.driver.currentURL
        if current.hasPrefix("http") { targets.insert(current, at: 0) }

        var lines = ["native probe",
                     "UA: \(ua.prefix(60))…",
                     "cookies: \(cookies.map(\.name).joined(separator: ", "))",
                     ""]
        func label(_ r: NativeEngineProbe.Result) -> [String] {
            let mark: String
            switch r.kind {
            case .challenge: mark = "⛔️ CHALLENGE"
            case .engine:    mark = "✅ ENGINE"
            case .marketing: mark = "➖ marketing"
            case .other:     mark = "❔ other"
            }
            return ["\(mark) \(r.status) \(r.url)",
                    "   \(r.contentType) \(r.bytes)B — \(r.snippet)"]
        }

        for target in targets {
            lines += label(await probe.get(target))
        }

        // The real write-path test: replay the last fare-check AjaxCall (a POST)
        // over URLSession. Read-only (just prices), so safe to run for real.
        if let fare = session.lastFareAjax {
            lines.append("")
            lines.append("POST fare AjaxCall:")
            lines += label(await probe.post(fare.url, fields: fare.fields))
        } else {
            lines.append("")
            lines.append("(no fare check yet — pick a flight first to test the POST path)")
        }
        let text = lines.joined(separator: "\n")
        UIPasteboard.general.string = text
        bookingError = text + "\n\n(copied to clipboard)"
    }

    func search() async {
        guard !originCode.isEmpty, !destinationCode.isEmpty else { return }
        phase = .searching
        bookingError = nil
        results = []
        session.reset() // drop any stale engine session from a prior booking

        // A previous search navigated the WebView into the engine, so make sure
        // we're back on the home page with the search form before driving it.
        await ensureSearchForm()

        // First try silently on the current page.
        if let page = await attemptSilentSearch() { finishSearch(page); return }
        if Task.isCancelled { phase = .ready; return }

        // No silent token means a stale, flagged Cloudflare clearance cookie is
        // being resent (the manual "Reset browser" fixes exactly this). So clear
        // it, reload a fresh page, and try silently again — no browser shown.
        debug += " · no token · resetting…"
        await session.driver.clearBrowsingData()
        await reloadSearchForm()
        if let page = await attemptSilentSearch() { finishSearch(page); return }
        if Task.isCancelled { phase = .ready; return }

        // Still challenged after a fresh cookie — genuinely hard-blocked (device
        // fingerprint / IP). Last resort: reveal the pre-filled form so the user
        // can tap the site's Search button and solve a visible check.
        await reloadSearchForm()
        await driveForm()
        showVerification = true
        for _ in 0..<90 { // ~180s at 2s per tick
            if let page = try? await session.driver.waitForPage(ids: ["FPOW", "FDCT"], timeout: 2) {
                showVerification = false
                finishSearch(page)
                return
            }
            if Task.isCancelled { break }
            await updateVerifyHint()
        }
        showVerification = false

        // Manual cancel (the Cancel button cancels this task) — not an error.
        if Task.isCancelled { phase = .ready; return }

        let reached = (try? await session.driver.readPage().pageId) ?? "?"
        phase = .ready
        bookingError = "Didn't reach flights (engine=\(reached)).\n\(debug)"
    }

    /// Drive the form, wait (browser hidden) for the managed Turnstile token to
    /// appear on its own, then bare-submit and return the flights page — the
    /// fully-silent path. Returns nil if no token appears or no flights page
    /// loads, so the caller can reset and retry.
    private func attemptSilentSearch() async -> EnginePage? {
        let snapshot = await driveForm()
        debug = "set dep=\(snapshot?["dep"]?.string ?? "?") arr=\(snapshot?["arr"]?.string ?? "?") date=\(snapshot?["date"]?.string ?? "?")"

        verifyHint = "Checking…"
        var gotToken = false
        for _ in 0..<6 {
            if Task.isCancelled { return nil }
            if await tokenPresent() { gotToken = true; break }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        guard gotToken else { return nil }

        debug += " · token=true · submitting…"
        try? await session.driver.fillAndSubmit(fields: [:], formSelector: "#ibe-search")
        return try? await session.driver.waitForPage(ids: ["FPOW", "FDCT"], timeout: 60)
    }

    /// Always reload the home page and wait for its search form + jQuery. Unlike
    /// `ensureSearchForm`, this reloads even when a form is already present —
    /// used after clearing cookies so Cloudflare re-negotiates fresh.
    private func reloadSearchForm() async {
        try? await session.driver.load(URL(string: "https://maldivian.aero/")!)
        for _ in 0..<20 {
            if await searchFormReady() { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    private func searchFields() -> [String: String] {
        var fields: [String: String] = [
            "tid": tripType.tid,
            "seldcity1": originCode,
            "selacity1": destinationCode,
            "selddate1": Self.dateFormat.string(from: departDate),
            "seladults": String(passengers.adults),
            "selchildren": String(passengers.children),
            "selinfants": String(passengers.infants),
            "selnationality": nationality.uppercased(),
        ]
        if tripType == .round {
            fields["seladate1"] = Self.dateFormat.string(from: returnDate)
        }
        return fields
    }

    /// Reload the home page if its search form isn't present (a prior booking
    /// navigated the WebView away). Waits for the form and jQuery/Select2.
    private func ensureSearchForm() async {
        if await searchFormReady() { return }
        try? await session.driver.load(URL(string: "https://maldivian.aero/")!)
        for _ in 0..<20 {
            if await searchFormReady() { return }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    private func searchFormReady() async -> Bool {
        let js = #"return JSON.stringify({ r: !!(document.querySelector('#ibe-search') && window.jQuery) });"#
        return (try? await session.driver.evaluateJSON(js))?["r"]?.bool ?? false
    }

    /// Drive the site's own widgets so its validation and submit handler run
    /// exactly as for a real user: Select2 dropdowns (set the <select> + fire
    /// jQuery change), the readonly date inputs, the trip-type radio, pax.
    @discardableResult
    private func driveForm() async -> JSONValue? {
        try? await session.driver.evaluateJSON(Self.driveFormJS, [
            "origin": originCode,
            "dest": destinationCode,
            "depart": Self.dateFormat.string(from: departDate),
            "ret": tripType == .round ? Self.dateFormat.string(from: returnDate) : "",
            "tidRadio": tripType == .round ? "#tid_sb" : "#tid_ow",
            "nationality": nationality.uppercased(),
            "adults": String(passengers.adults),
            "children": String(passengers.children),
            "infants": String(passengers.infants),
        ])
    }

    /// Probe the revealed page: is a Turnstile widget present, did a token
    /// appear, what URL are we on? Shown in the verification banner so a
    /// "no checkbox" state is visible rather than a silent hang.
    private func updateVerifyHint() async {
        let js = #"""
          const boxes = document.querySelectorAll(
            'iframe[src*="challenges.cloudflare.com"], .cf-turnstile'
          );
          const tok = document.querySelector('[name="cf-turnstile-response"]');
          return JSON.stringify({
            host: location.host,
            widget: boxes.length,
            token: !!(tok && tok.value)
          });
        """#
        guard let p = try? await session.driver.evaluateJSON(js) else { return }
        let widget = p["widget"]?.int ?? 0
        let token = p["token"]?.bool ?? false
        if token {
            verifyHint = "Check done — loading flights…"
        } else if widget > 0 {
            verifyHint = "Complete the check on the page — results load automatically."
        } else {
            verifyHint = "Tap the red Search button on the page below to start."
        }
    }

    private func tokenPresent() async -> Bool {
        let js = #"""
          const t = document.querySelector('[name="cf-turnstile-response"]');
          return JSON.stringify({ v: !!(t && t.value) });
        """#
        return (try? await session.driver.evaluateJSON(js))?["v"]?.bool ?? false
    }

    private func finishSearch(_ page: EnginePage) {
        session.remember(page)
        lastPageId = page.pageId
        results = parseResults(page)
        if results.isEmpty {
            // Diagnose: is Availability empty (sold out / no flights) or shaped
            // differently than we parse?
            let av = page.business?["Availability"]
            let keys = av?.object?.keys.sorted().joined(separator: ",") ?? "nil"
            let recos = av?["recommendationList"]?.array?.count ?? -1
            let bounds = av?["proposedBounds"]?.array?.count ?? -1
            debug = "Availability keys=[\(keys)]\nrecos=\(recos) bounds=\(bounds)"
        }
        path = [.results]
        phase = .ready
    }

    /// Flatten `business.Availability.recommendationList` into native fare rows.
    private func parseResults(_ page: EnginePage) -> [FareOption] {
        guard let availability = page.business?["Availability"] else { return [] }
        let fallbackCurrency = availability["currencyBean"]?["code"]?.string ?? ""
        let label = "\(originCode) → \(destinationCode)"

        let recommendations = availability["recommendationList"]?.array ?? []
        let options: [FareOption] = recommendations.compactMap { reco in
            guard let recoId = reco["recoId"]?.coercedString else { return nil }
            let amount = reco["recoAmount"]?["totalAmount"]?.double
                ?? Double(reco["recoAmount"]?["totalAmount"]?.coercedString ?? "")
                ?? 0
            let outbound = reco["bounds"]?[0]?["flightGroupList"]?[0]
            return FareOption(
                recoId: recoId,
                flightId: outbound?["flightId"]?.coercedString,
                amount: amount,
                currency: reco["recoAmount"]?["currency"]?["code"]?.string ?? fallbackCurrency,
                routeLabel: label,
                seatsLeft: outbound?["numberOfSeatsLeft"]?.int,
                origin: originCode,
                destination: destinationCode,
                cityFrom: airportByCode[originCode]?.name ?? originCode,
                cityTo: airportByCode[destinationCode]?.name ?? destinationCode
            )
        }
        return options.sorted { $0.amount < $1.amount }
    }

    // MARK: - Booking: fare check (pre-seat-hold, safe)

    /// Price the chosen flight (AjaxCall FARE → ALPI), then read who needs
    /// details so the passenger form can be built.
    func selectFare(_ option: FareOption) async {
        guard let flightId = option.flightId else { return }
        selectedFare = option
        booking = true
        bookingError = nil
        do {
            let alpi = useNativeEngine
                ? try await session.nativeFareCheck(recoId: option.recoId, flightId: flightId)
                : try await session.fareCheck(recoId: option.recoId, flightId: flightId)
            cabin = alpi.business?["ListItineraryView"]?["listItineraryElem"]?[0]?["cabin"]?.string ?? ""
            travellers = parseTravellers(alpi)
            if travellers.isEmpty { travellers = defaultTravellers() }
            booking = false
            path.append(.passengers)
        } catch let e as WebViewDriverError {
            booking = false
            if case .ajaxNotJSON = e {
                // Engine session expired — refresh the results so the user can
                // re-pick against a live session instead of seeing an error.
                bookingError = "Those results had expired — refreshed them. Please pick your flight again."
                await search()
            } else {
                bookingError = "Fare check failed: \(e)"
            }
        } catch {
            booking = false
            bookingError = "Fare check failed: \(error.localizedDescription)"
        }
    }

    private func parseTravellers(_ page: EnginePage) -> [TravellerInput] {
        guard let list = page.business?["TravellerList"]?["Travellers"]?.array else { return [] }
        return list.compactMap { traveller in
            guard let id = traveller["Id"]?.coercedString else { return nil }
            return TravellerInput(
                engineId: id,
                typeCode: traveller["Type"]?["code"]?.string ?? "ADT",
                label: traveller["Type"]?["singularLabel"]?.string ?? "Passenger"
            )
        }
    }

    /// Fall back to one input per searched passenger if the engine list is
    /// shaped differently than expected.
    private func defaultTravellers() -> [TravellerInput] {
        var out: [TravellerInput] = []
        var n = 1
        for _ in 0..<passengers.adults { out.append(TravellerInput(engineId: "\(n)", typeCode: "ADT", label: "Adult")); n += 1 }
        for _ in 0..<passengers.children { out.append(TravellerInput(engineId: "\(n)", typeCode: "CHD", label: "Child")); n += 1 }
        for _ in 0..<passengers.infants { out.append(TravellerInput(engineId: "\(n)", typeCode: "INF", label: "Infant")); n += 1 }
        return out
    }

    // MARK: - Booking: passenger details (pre-seat-hold, safe)

    /// Submit the passenger pages in sequence (ALPI → APIS → DFSR → PURC). The
    /// expected next-pageId sets are loose because the docs disagree on the
    /// exact ALPI/APIS/DFSR ordering — accept any plausible forward page and
    /// stop at PURC (the review page), before seats are held.
    /// A `postAction` that uses the native (URLSession) engine when the
    /// experiment toggle is on, else the WebView.
    @discardableResult
    private func postStep(
        _ action: String, fields: [String: String], charset: Bool = false, expect ids: [String]
    ) async throws -> EnginePage {
        useNativeEngine
            ? try await session.nativePostAction(action, fields: fields, charset: charset, expect: ids)
            : try await session.postAction(action, fields: fields, charset: charset, expect: ids)
    }

    func submitPassengerDetails() async {
        booking = true
        bookingError = nil
        var step = "traveller-info"
        do {
            // 1. Traveller information (AddElementsTravellerInformation → ALPI).
            try await postStep(
                "AddElementsTravellerInformation.action",
                fields: ["FROM_PAX": "false", "TYPE": "AIR_TRIP_FARE", "CABIN": cabin],
                expect: ["ALPI", "APIS", "DFSR", "PURC"]
            )
            // 2. Names & contact (AddElementsAPIS → APIS).
            step = "names-contact"
            try await postStep(
                "AddElementsAPIS.action", fields: namesContactFields(), charset: true,
                expect: ["APIS", "DFSR", "PURC"]
            )
            // 3. Travel documents (AddElementsDynamicCatalogFromAPIS → DFSR).
            step = "travel-docs"
            let purc = try await postStep(
                "AddElementsDynamicCatalogFromAPIS.action", fields: travelDocFields(), charset: true,
                expect: ["DFSR", "PURC"]
            )

            summary = parseSummary(purc)
            booking = false
            path.append(.review)
        } catch {
            // Capture the live page so we can see whether these engine pages have
            // a submittable form at all (they may be SPAs needing an AjaxCall).
            let info = try? await session.driver.evaluateJSON(#"""
                const cfg = window.pageDefinitionConfig || {};
                const data = cfg.pageData || {};
                const engineErrors = []
                  .concat(data.errorList || [], data.errors || [], data.messageList || [])
                  .map(e => (e && (e.message || e.errorMessage || e.text || e.code)) || String(e))
                  .filter(Boolean);
                const visible = Array.from(
                  document.querySelectorAll('.error, .errorMessage, .error-message, [class*="error"], .alert, .validation-summary')
                ).map(n => (n.innerText || '').trim()).filter(t => t && t.length < 200);
                // Live form field names (the server re-renders this page as HTML on
                // a validation reject, so we can read the exact names it expects).
                const controls = Array.from(document.querySelectorAll('input[name], select[name], textarea[name]'));
                const docRe = /DOC|IDENTITY|DATE|EXPIRY|BIRTH|NATION|GENDER|ISSU|NUMBER|Day|Month|Year|TDOC|PSPT|TITLE|TRAVELLER/i;
                const docFields = Array.from(new Set(
                  controls.map(c => c.name).filter(n => docRe.test(n))
                ));
                // Doc fields that currently have a value, so we can see what the
                // page thinks is filled vs. empty (name=value, value truncated).
                const docFilled = Array.from(controls)
                  .filter(c => docRe.test(c.name) && (c.value || '').trim() !== '')
                  .map(c => c.name + '=' + String(c.value).slice(0, 12));
                const invalid = controls
                  .filter(c => c.getAttribute('aria-invalid') === 'true'
                    || /error|invalid/i.test(c.className)
                    || (c.closest && c.closest('[class*="error"],[class*="invalid"]')))
                  .map(c => c.name);
                return JSON.stringify({
                  pageId: cfg.pageId || '?',
                  forms: document.forms.length,
                  action: document.forms.length ? String(document.forms[0].action) : 'none',
                  names: Array.from(document.forms).map(f => f.getAttribute('name') || f.id || '?').join(','),
                  engineErrors: engineErrors.slice(0, 6).join(' | '),
                  visibleErrors: Array.from(new Set(visible)).slice(0, 6).join(' | '),
                  url: location.href,
                  title: document.title,
                  body: ((document.body && document.body.innerText) || '').replace(/\s+/g, ' ').trim().slice(0, 200),
                  docFields: docFields.slice(0, 120).join(','),
                  docFilled: docFilled.slice(0, 120).join(','),
                  invalid: Array.from(new Set(invalid)).slice(0, 30).join(',')
                });
            """#)
            booking = false
            let engineErrors = info?["engineErrors"]?.string ?? ""
            let visibleErrors = info?["visibleErrors"]?.string ?? ""
            // For a native (URLSession) step the WebView is stale, so the useful
            // detail is the diagnostic carried on the thrown error itself.
            var nativeDiag = ""
            if case let WebViewDriverError.pageTimeout(_, _, diagnostic) = error { nativeDiag = diagnostic }
            var message = "Step '\(step)' failed (\(error.localizedDescription))"
            if !nativeDiag.isEmpty { message += "\nnative: \(nativeDiag)" }
            message += "\npage=\(info?["pageId"]?.string ?? "?") forms=\(info?["forms"]?.int ?? -1)\naction=\(info?["action"]?.string ?? "?")\nnames=\(info?["names"]?.string ?? "?")"
            if let url = info?["url"]?.string, !url.isEmpty { message += "\nurl: \(url)" }
            if let title = info?["title"]?.string, !title.isEmpty { message += "\ntitle: \(title)" }
            if let body = info?["body"]?.string, !body.isEmpty { message += "\nbody: \(body)" }
            if !engineErrors.isEmpty { message += "\nengine: \(engineErrors)" }
            if !visibleErrors.isEmpty { message += "\npage says: \(visibleErrors)" }
            if let invalid = info?["invalid"]?.string, !invalid.isEmpty { message += "\ninvalid: \(invalid)" }
            if let docFields = info?["docFields"]?.string, !docFields.isEmpty { message += "\ndocFields: \(docFields)" }
            if let docFilled = info?["docFilled"]?.string, !docFilled.isEmpty { message += "\ndocFilled: \(docFilled)" }
            // The alert truncates; copy the full diagnostic so it can be pasted whole.
            UIPasteboard.general.string = message
            bookingError = message + "\n\n(Full details copied to clipboard — paste to share.)"
        }
    }

    private func namesContactFields() -> [String: String] {
        var fields: [String: String] = [
            "TYPE": "AIR_TRIP_FARE",
            "FROM_PAX": "TRUE",
            "APIS_CHECK_VIEW": "NATN",
            "CONTACT_POINT_EMAIL_1": contact.email,
            "CONTACT_POINT_MOBILE_1_OC": contact.mobileDialCode,
            "CONTACT_POINT_MOBILE": contact.mobile,
            "NEWS_SUBSCRIPTION": "false",
            "gotoServices": "on",
            "gotoApis": "on",
            "SKIP_INSURANCE_CALL": "TRUE",
        ]
        for traveller in travellers {
            let n = traveller.engineId
            fields["TRAVELLER_TYPE_\(n)"] = traveller.typeCode
            fields["TITLE_\(n)"] = traveller.title
            fields["FIRST_NAME_\(n)"] = traveller.firstName
            fields["LAST_NAME_\(n)"] = traveller.lastName
            fields["NATIONALITY_\(n)"] = traveller.nationality
            fields["APIS_PR_TDOC_\(n)_GLOBAL_DEFAULT_1"] = "PSPT_BK_GLOBAL_DEFAULT_1"
            if traveller.needsBirthDate {
                fields["DATE_OF_BIRTH_\(n)"] = Self.docDateFormat.string(from: traveller.dateOfBirth) + "0000"
            }
        }
        return fields
    }

    private func travelDocFields() -> [String: String] {
        var fields: [String: String] = [
            "TYPE": "AIR_TRIP_FARE",
            "FROM_PAX": "TRUE",
            "FROM_APIS": "TRUE",
            "TRAVELLER_NUMBER": String(travellers.count),
            "gotoServices": "on",
            "gotoApis": "on",
            "SKIP_INSURANCE_CALL": "TRUE",
        ]
        let suffix = "PSPT_BK_GLOBAL_DEFAULT_1"
        for traveller in travellers {
            let n = traveller.engineId
            func set(_ field: String, _ value: String) {
                fields["IDENTITY_DOCUMENT_\(field)_\(n)_\(suffix)"] = value
            }
            set("FIRST_NAME", traveller.firstName)
            set("LAST_NAME", traveller.lastName)
            set("DATE_OF_BIRTH", Self.docDateFormat.string(from: traveller.dateOfBirth) + "0000")
            set("EXPIRY_DATE", Self.docDateFormat.string(from: traveller.expiry) + "0000")
            set("GENDER", traveller.gender)
            set("NATIONALITY", traveller.nationality)
            set("ISSUING_COUNTRY", traveller.issuingCountry)
            set("TYPE", traveller.docType)
            set("NUMBER", traveller.docNumber)
        }
        return fields
    }

    private func parseSummary(_ page: EnginePage) -> BookingSummary {
        BookingSummary(
            recLoc: page.business?["PAYMENT"]?["recLoc"]?.coercedString ?? "",
            priceText: selectedFare?.priceText ?? ""
        )
    }

    // MARK: - Booking: official payment hand-off

    /// Entry from Review. Holds the seats (skip special requests → PURC), then
    /// drives the engine to the Bank of Maldives gateway and pays natively
    /// (Option B). If the BML link isn't ready, Cloudflare blocks it, or the
    /// merchant doesn't take cards, it falls back to the airline's web pages
    /// (Option A). Nothing charges until the user enters a card and taps Pay.
    ///
    /// NOTE: an earlier revision avoided posting `BookTripPlan` ourselves and
    /// instead revealed the review page for the user to continue — doing it
    /// programmatically had broken the external-payment setup (engine error
    /// 4685-1004). The current code posts `BookTripPlan` itself again; if it
    /// sticks on PURC on a clean (no pending-hold) run, that regression is the
    /// first suspect and driving PURC's own CONTINUE is the likely fix.
    func payOnSite() async {
        // BookTripPlan can be sent only once per booking. If this session already
        // committed a payment, a retry must start a fresh search — resubmitting
        // makes the engine reply "already processing a request from you".
        guard !session.paymentCommitted else {
            bookingError = "This booking was already sent for payment. Check your Maldivian trip list for a held/confirmed booking, then start a new search to try again."
            return
        }
        booking = true
        bookingError = nil
        do {
            // Skip special requests → PURC review. SEATS ARE HELD FROM HERE.
            try await postStep(
                "AddDynamicCatalogSelectionToTripPlan.action",
                fields: ["TRANSACTION_ID": "RequestAdditionalInformation",
                         "CONFIRM_SERVICE_SELECTION": "TRUE",
                         "ACTION": "BOOK"],
                charset: true,
                expect: ["PURC"]
            )
        } catch {
            booking = false
            bookingError = "Couldn't hold the seats for payment. Try again."
            return
        }

        await beginCardPayment()
    }

    /// Drive the engine to the Bank of Maldives gateway, then pay natively.
    ///
    /// The BML transaction only comes into existence after BookTripPlan → the
    /// EXTMPI terms page → a terms submit. EXTMPI is on maldivian.aero (Turnstile),
    /// so it runs in the hidden WebView — we tick its terms and submit it silently,
    /// never showing the browser. The instant the page redirects to the BML host we
    /// capture the transaction id and hand off to the native client (the BML gateway
    /// is Cloudflare-fronted and won't render under the WebView's UA anyway).
    private func beginCardPayment() async {
        booking = true
        bookingError = nil
        let bmlHost = "transaction.merchants.bankofmaldives.com.mv"
        let transactionURL: String
        do {
            // Capture the cancellation URL from the PURC page before BookTripPlan
            // commits the hold, so an abandoned payment can be released.
            pendingCancellationURL = paymentCancellationURL()
            // BookTripPlan → auto-submits to maldivian.aero/EXTMPI/payment.action.
            // Mark it committed first: it can be sent only once per booking.
            session.markPaymentCommitted()
            if useNativeEngine {
                // Native (URLSession) hand-off: BookTripPlan → EXTMPI → BML, no WebView.
                transactionURL = try await session.nativeReachBmlGateway(bookFields: confirmFields(), bmlHost: bmlHost)
            } else {
                try await session.postActionNavigate("BookTripPlan.action", fields: confirmFields(), charset: true)
                transactionURL = try await reachBmlGateway(host: bmlHost)
            }
            showPayment = false
        } catch PaymentFlowError.alreadyInProgress, NativePaymentHandoff.HandoffError.paymentInProgress {
            showPayment = false
            booking = false
            bookingError = "A previous payment for this booking is still pending with Bank of Maldives. Wait a few minutes for it to expire, or cancel it in Manage Booking on maldivian.aero, then start a new search (ref \(summary?.recLoc ?? "—"))."
            return
        } catch {
            showPayment = false
            booking = false
            var detail = ""
            if case let NativePaymentHandoff.HandoffError.parseFailed(stage, status, bodyStart) = error {
                detail = "\n[native \(stage) status=\(status): \(bodyStart)]"
            } else if case let NativePaymentHandoff.HandoffError.noRedirect(stage) = error {
                detail = "\n[native no redirect at \(stage)]"
            } else if case let NativePaymentHandoff.HandoffError.transport(message) = error {
                detail = "\n[native transport: \(message)]"
            }
            bookingError = "Couldn't reach the payment page. Your seats may be held — check with Maldivian (ref \(summary?.recLoc ?? "—")).\(detail)"
            return
        }

        guard let id = BmlCardPayClient.transactionId(from: transactionURL) else {
            booking = false
            bookingError = "Couldn't read the payment reference from Bank of Maldives."
            return
        }

        // Hand the id to the native client (own URLSession + browser UA).
        cardClient = BmlCardPayClient()
        switch await cardClient.fetchPayPage(transactionId: id) {
        case .ready(let page):
            payPage = page
            if page.isPaid {
                booking = false
                confirmationCode = page.transactionId
                await finalizeAfterCardPayment()
            } else if page.supportsCard {
                resetCardFields()
                booking = false
                path.append(.payment)          // native card screen — no browser
            } else {
                booking = false
                bookingError = "This booking doesn't accept in-app card payment. Seats are held — pay on Maldivian's website (ref \(summary?.recLoc ?? "—"))."
            }
        case .blocked:
            booking = false
            bookingError = "Bank of Maldives blocked the in-app connection (security check). Seats are held — pay on Maldivian's website (ref \(summary?.recLoc ?? "—"))."
        case .error(let message):
            booking = false
            bookingError = "Couldn't open the payment: \(message)"
        }
    }

    // MARK: - Native card payment (Option B)

    private func resetCardFields() {
        cardNumber = ""; cardExpiry = ""; cardCVV = ""; cardName = ""; otpCode = ""
    }

    private func buildCard() -> BmlCardPayClient.Card? {
        let pan = cardNumber.filter(\.isNumber)
        let exp = cardExpiry.filter(\.isNumber)      // MMYY
        let cvv = cardCVV.filter(\.isNumber)
        let name = cardName.trimmingCharacters(in: .whitespaces)
        guard pan.count >= 12, exp.count == 4, cvv.count >= 3, !name.isEmpty else { return nil }
        return BmlCardPayClient.Card(
            pan: pan,
            expiryMonth: String(exp.prefix(2)),
            expiryYear: String(exp.suffix(2)),
            cvv: cvv,
            holderName: name
        )
    }

    var cardFormValid: Bool { buildCard() != nil }

    /// Run the native card payment. On success, drives the engine to its
    /// confirmation; on a Cloudflare wall, falls back to the web pages.
    func payByCard() async {
        guard let page = payPage else { return }
        guard let card = buildCard() else { bookingError = "Check the card details and try again."; return }
        booking = true
        bookingError = nil
        let result = await cardClient.pay(page: page, card: card, delegate: self)
        booking = false
        switch result {
        case .success:
            await finalizeAfterCardPayment()
        case .cloudflareBlocked:
            // The native path hit a Cloudflare challenge. The web portal can't
            // help either (the BML gateway won't render in the WebView), so tell
            // the user to finish on Maldivian's site with their held booking.
            bookingError = "Bank of Maldives blocked the connection (security check). Your seats are held — complete payment on Maldivian's website (ref \(summary?.recLoc ?? "—"))."
        case .failure(let message):
            bookingError = message
        case .cancelled:
            break
        }
    }

    /// After BML confirms the card payment, load the engine's confirmation URL in
    /// the (session-holding) WebView so the booking is finalised, then show the
    /// native confirmation. The payment already succeeded, so we surface the
    /// booking reference even if the engine's CONF page is slow to appear.
    private func finalizeAfterCardPayment() async {
        pendingCancellationURL = nil   // paid — don't cancel the booking
        let map = session.lastPage?.business?["PAYMENT"]?["externalPaymentBean"]?["externalPaymentURLMap"]
        if let confirmURL = map?["confirmationUrl"]?.string, let url = URL(string: confirmURL) {
            try? await session.driver.load(url)
            if let conf = try? await session.driver.waitForPage(where: { $0.contains("CONF") }, timeout: 60, label: "*CONF*") {
                session.remember(conf)
                confirmationCode = conf.business?["PAYMENT"]?["recLoc"]?.coercedString ?? summary?.recLoc
            }
        }
        if confirmationCode == nil { confirmationCode = payPage?.transactionId ?? summary?.recLoc }
        saveTicket()
        path.append(.confirmation)
    }

    /// Save the booked flight to the wallet so it shows on the home.
    private func saveTicket() {
        guard let fare = selectedFare else { return }
        TicketStore.shared.add(Ticket(
            origin: fare.origin, destination: fare.destination,
            cityFrom: fare.cityFrom, cityTo: fare.cityTo, airline: fare.airline,
            reference: confirmationCode ?? summary?.recLoc ?? "—",
            date: departDate, priceText: fare.priceText
        ))
    }

    /// Resolve the channel picker from the UI.
    func submitChannel(_ value: String?) {
        pendingChannels = nil
        channelContinuation?.resume(returning: value)
        channelContinuation = nil
    }

    /// Resolve the OTP sheet from the UI.
    func submitOTP(_ code: String?) {
        showOTP = false
        otpContinuation?.resume(returning: code)
        otpContinuation = nil
    }

    /// While the payment page is visible, try to tick + submit the EXTMPI terms
    /// so the user doesn't have to. Harmless if the page differs — they can tap
    /// it themselves on the visible page.
    /// Reach the BML gateway without showing the browser. Submit the EXTMPI terms
    /// headlessly in the hidden WebView and intercept the navigation to the BML
    /// host — cancelling it so the un-loadable BML page never renders — to capture
    /// the transaction URL. Only if we're still stuck on the Maldivian terms page
    /// after a grace window do we reveal it as a last resort (user taps Pay).
    private func reachBmlGateway(host: String) async throws -> String {
        let submit = Task { [weak self] in await self?.submitExtmpiTermsHeadlessly() }
        defer { submit.cancel() }

        // Interleave short intercept windows with checks so we can react to the
        // terms submit coming back as an error (a stale hold → "a payment
        // transaction is already in progress") instead of blocking for 300s, and
        // only reveal the page as a last resort if we're still stuck.
        let start = Date()
        let deadline = start.addingTimeInterval(300)
        var revealed = false
        while Date() < deadline {
            if let url = await session.driver.interceptNavigation(toHost: host, timeout: 8) {
                return url
            }
            // A navigation to BML may have committed in the gap between windows.
            if session.driver.currentURL.contains(host) { return session.driver.currentURL }

            // Did the terms submit bounce back with the in-progress error?
            if await webViewShowsPaymentInProgress() { throw PaymentFlowError.alreadyInProgress }

            if !revealed, Date().timeIntervalSince(start) > 30 {
                let url = session.driver.currentURL
                if url.contains("PURC") || url.contains("AddDynamicCatalogSelectionToTripPlan") {
                    // BookTripPlan didn't advance us off the review page. The
                    // usual cause is a still-pending payment from an earlier
                    // attempt. Don't reveal PURC — its CONTINUE would re-send
                    // BookTripPlan and double up. Surface it instead.
                    throw PaymentFlowError.alreadyInProgress
                } else if url.contains("EXTMPI") || url.contains("BookTripPlan")
                            || url.contains("maldivian.aero") || url.contains("book.maldivian") {
                    // Stuck on the terms / auto-redirect hand-off page the hidden
                    // WebView won't advance (its auto-submit/countdown JS is
                    // throttled offscreen). Reveal it once: now visible, its JS
                    // runs and the user can tap through.
                    showPayment = true
                    revealed = true
                }
            }
        }
        throw WebViewDriverError.urlTimeout(pattern: host, ms: 300_000)
    }

    /// True when the current page shows the engine's "payment already in
    /// progress" / "already processing a request" error (a stale hold blocking
    /// this booking).
    private func webViewShowsPaymentInProgress() async -> Bool {
        let info = try? await session.driver.evaluateJSON(#"""
            return JSON.stringify({ body: ((document.body && document.body.innerText) || '').toLowerCase() });
        """#)
        guard let body = info?["body"]?.string else { return false }
        return body.contains("already in progress") || body.contains("already processing")
    }

    /// Advance the hidden WebView from BookTripPlan all the way to the BML
    /// redirect, without showing the browser. Two stages, both of which the page
    /// is *supposed* to do itself but doesn't always in a WKWebView:
    ///   1. The BookTripPlan reply is a form that auto-submits to
    ///      `.../EXTMPI/payment.action`. If it stalls, submit it.
    ///   2. The EXTMPI page shows terms + a countdown: tick `#terms_agree` and
    ///      submit `#form-submit` once it's enabled, which redirects to BML.
    /// A per-URL guard stops us resubmitting the same form in a loop.
    private func submitExtmpiTermsHeadlessly() async {
        var advancedFrom = ""
        for _ in 0..<40 {
            let r = try? await session.driver.evaluateJSON(#"""
                const t = document.querySelector('#terms_agree');
                const b = document.querySelector('#form-submit');
                const f = (b && b.form) || (t && t.form) || document.forms[0];
                if (!f) return JSON.stringify({ state: 'noform' });
                if (t) {
                    if (!t.checked) {
                        t.checked = true;
                        t.dispatchEvent(new Event('change', { bubbles: true }));
                        t.dispatchEvent(new Event('click', { bubbles: true }));
                    }
                    // The submit is gated by a client-side countdown. A hidden,
                    // offscreen WKWebView throttles/pauses its timers, so the
                    // countdown may never tick down and the button stays disabled
                    // forever. Force it enabled instead of waiting for it.
                    if (b) {
                        b.disabled = false;
                        b.removeAttribute('disabled');
                        b.removeAttribute('aria-disabled');
                    }
                    return JSON.stringify({ state: 'terms-ready' });
                }
                // No terms checkbox. Only auto-submit the EXTMPI → payment.action
                // redirect form; never submit the PURC review page's own forms
                // (it has 2 forms and no terms too, and its CONTINUE re-sends
                // BookTripPlan → "a payment transaction is already in progress").
                const action = String(f.action || '');
                if (/EXTMPI|payment\.action/i.test(action)) {
                    return JSON.stringify({ state: 'redirect', action });
                }
                return JSON.stringify({ state: 'other', action });
            """#)
            switch r?["state"]?.string {
            case "terms-ready":
                try? await Task.sleep(nanoseconds: 700_000_000)
                _ = try? await session.driver.evaluateJSON(#"""
                    const b = document.querySelector('#form-submit');
                    const f = (b && b.form) || document.forms[0];
                    // Submit the form itself rather than clicking the button: the
                    // button's onclick may still be guarded by the countdown, but
                    // the form's hidden fields (ENC, CHECKSUM) are already present,
                    // so posting it directly reaches BML without the browser.
                    if (f) {
                        try { f.requestSubmit ? f.requestSubmit() : f.submit(); }
                        catch (e) { f.submit(); }
                    } else if (b) {
                        b.click();
                    }
                    return JSON.stringify({ submitted: true });
                """#)
                return   // the BML redirect that follows is caught by interceptNavigation
            case "redirect":
                // Submit the stalled auto-redirect form once per URL.
                let here = session.driver.currentURL
                if here != advancedFrom {
                    advancedFrom = here
                    _ = try? await session.driver.evaluateJSON(#"""
                        const f = document.forms[0];
                        // requestSubmit() throws when the form has no submit button
                        // (the BookTripPlan → EXTMPI redirect form has none), so
                        // fall back to submit(), which posts the signed hidden
                        // fields directly.
                        if (f) {
                            try { f.requestSubmit ? f.requestSubmit() : f.submit(); }
                            catch (e) { f.submit(); }
                        }
                        return JSON.stringify({ submitted: true });
                    """#)
                }
            default:
                break   // noform / terms-wait → keep polling
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    private func confirmFields() -> [String: String] {
        let payment = session.lastPage?.business?["PAYMENT"]
        let urls = payment?["externalPaymentBean"]?["externalPaymentURLMap"]
        func url(_ key: String) -> String { urls?[key]?.string ?? "" }
        return [
            "REC_LOC": payment?["recLoc"]?.coercedString ?? summary?.recLoc ?? "",
            "PAYMENT_TYPE": "EXT",
            "DELIVERY_TYPE": "ETCKT",
            "ACTION": "BOOK",
            "SERVICE_PRICING_MODE": "UPDATE_PRICE_BOOK",
            "CALLING_PAGE": "PURC",
            "PLTG_FROMPAGE": "purc",
            "PLTG_FROM_PURC": "TRUE",
            "DIRECT_RETRIEVE": "true",
            "REGISTER_START_OVER": "false",
            "HOTEL_HBP": "false",
            "DO_NOT_APPLY_BOOKING_FEE": "false",
            // The URL map keys are camelCase; the POST field names are the
            // engine's UPPER_SNAKE names.
            "MERCHANT_URL": url("merchantUrl"),
            "CONFIRMATION_URL": url("confirmationUrl"),
            "CANCELLATION_URL": url("cancellationUrl"),
            "KEEPALIVESESSION_URL": url("keepAliveSessionUrl"),
            "backToSearchUrl": url("backToSearchUrl"),
        ]
    }

    // Drive the home search form through its real widgets (Select2 selects fire
    // jQuery `change`; the date inputs are readonly text; tid is a radio).
    private static let driveFormJS = #"""
      const $ = window.jQuery;
      const radio = document.querySelector(tidRadio);
      if (radio) radio.click();
      const dep = document.getElementById('seldcity1');
      const arr = document.getElementById('selacity1');
      if (dep) { dep.value = origin; if ($) $(dep).trigger('change'); }
      if (arr) { arr.value = dest; if ($) $(arr).trigger('change'); }
      const nat = document.getElementById('selnationality');
      if (nat) { nat.value = nationality; if ($) $(nat).trigger('change'); }
      // Passenger counts are Bootstrap TouchSpin inputs — set value + change.
      const pax = { seladults: adults, selchildren: children, selinfants: infants };
      for (const id in pax) {
        const el = document.getElementById(id);
        if (el) { el.value = pax[id]; if ($) $(el).trigger('change'); }
      }
      const d1 = document.getElementById('selddate1');
      if (d1) { d1.value = depart; if ($) $(d1).trigger('change'); }
      if (ret) {
        const d2 = document.getElementById('seladate1');
        if (d2) { d2.value = ret; if ($) $(d2).trigger('change'); }
      }
      return JSON.stringify({
        dep: dep ? dep.value : '',
        arr: arr ? arr.value : '',
        date: d1 ? d1.value : ''
      });
    """#

    // Find `ibe.init(` and brace-walk its two object-literal arguments.
    private static let catalogJS = #"""
      const html = document.documentElement.outerHTML;
      const at = html.indexOf('ibe.init(');
      if (at === -1) return null;
      function walk(start) {
        const braceStart = html.indexOf('{', start);
        if (braceStart === -1) return null;
        let depth = 0, inStr = false, esc = false;
        for (let i = braceStart; i < html.length; i++) {
          const ch = html[i];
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
            if (depth === 0) return { text: html.slice(braceStart, i + 1), end: i + 1 };
          }
        }
        return null;
      }
      const a = walk(at);
      if (!a) return null;
      const b = walk(a.end);
      if (!b) return null;
      try {
        return JSON.stringify({ airports: JSON.parse(a.text), routes: JSON.parse(b.text) });
      } catch (e) { return null; }
    """#
}

// MARK: - 3-D Secure interaction (BmlThreeDSDelegate)

extension BookingViewModel: BmlThreeDSDelegate {
    /// Present the channel picker and suspend until the user chooses (or cancels).
    func chooseChannel(_ options: [BmlCardPayClient.Channel]) async -> String? {
        await withCheckedContinuation { continuation in
            channelContinuation = continuation
            pendingChannels = options
        }
    }

    /// Present the OTP sheet and suspend until the user submits (or cancels).
    func enterOTP(retry: Bool) async -> String? {
        await withCheckedContinuation { continuation in
            otpContinuation = continuation
            otpRetry = retry
            otpCode = ""
            showOTP = true
        }
    }
}
