//
//  BookingViewModel+Lookup.swift
//  Niyami
//
//  Created by Yazak on 31-12-26.
//

import Foundation

/// Finding a flight that was booked before, with Maldivian's Manage Booking form.
/// It's on the same page as the search form and has the same check.
extension BookingViewModel {
    enum Lookup: Equatable {
        case idle, looking
        /// The site wants a tap, so its page has to be seen.
        case needsCheck
        case found
        case failed(String)
    }

    private struct LookupError: Error { let message: String }

    func findBooking(reference: String, lastName: String) {
        guard path.isEmpty, phase != .searching, !booking, !showPayment else {
            lookup = .failed("Finish or leave the flight you're booking first.")
            return
        }
        lookup = .looking
        lookupTask?.cancel()
        lookupTask = Task {
            do {
                let page = try await retrieve(reference: reference, lastName: lastName)
                let trips = FlightTrips.read(page.business)
                guard !trips.isEmpty else {
                    #if DEBUG
                    // Names only, never what's in the booking.
                    if page.pageId == "RTPL", let business = page.business { print("Unread booking:", FlightTrips.outline(business)) }
                    #endif
                    throw LookupError(message: page.pageId == "RTPL"
                        ? "Maldivian found the booking, but the app couldn't read its flights."
                        : Self.said(page) ?? "Maldivian has no booking with that reference and last name.")
                }
                TicketStore.shared.addFlights(trips.map { trip in
                    Ticket(origin: trip.origin, destination: trip.destination,
                           cityFrom: cityName(trip.origin), cityTo: cityName(trip.destination),
                           airline: (["Maldivian"] + trip.numbers.prefix(1)).joined(separator: " "),
                           reference: reference, date: trip.departs, priceText: "")
                })
                lookup = .found
            } catch let error as LookupError {
                lookup = .failed(error.message)
            } catch {
                // Whoever cancelled it has moved on already.
                if Task.isCancelled { return }
                lookup = .failed("Couldn't reach Maldivian. Check your connection and try again.")
            }
            showVerification = false
            session.reset()
            // Don't leave the booking open in the browser.
            await reloadSearchForm()
        }
    }

    func cancelLookup() {
        lookupTask?.cancel()
        lookupTask = nil
        lookup = .idle
    }

    private func retrieve(reference: String, lastName: String) async throws -> EnginePage {
        let fields = ["bookref2": reference, "lastname2": lastName]
        // As the search does: quietly, then with fresh cookies, then with the page in view.
        for isFresh in [false, true] {
            if isFresh { await session.driver.clearBrowsingData() }
            await reloadSearchForm()
            try await session.driver.fill(fields: fields, formSelector: "#ibe-myb")
            for _ in 0..<8 {
                try Task.checkCancellation()
                if await isChecked() {
                    try await session.driver.fillAndRequestSubmit(fields: fields, formSelector: "#ibe-myb")
                    return try await answer(timeout: 60)
                }
                try await Task.sleep(for: .seconds(1))
            }
        }
        await reloadSearchForm()
        try await session.driver.fill(fields: fields, formSelector: "#ibe-myb")
        _ = try? await session.driver.evaluateJSON(##"document.querySelector('a[href="#form-myb"]')?.click(); return "{}";"##)
        verifyHint = "Tap the red button on the page below. Your booking loads by itself."
        showVerification = true
        lookup = .needsCheck
        return try await answer(timeout: 180)
    }

    private func isChecked() async -> Bool {
        let js = #"return JSON.stringify({ v: !!document.querySelector('#ibe-myb [name="cf-turnstile-response"]')?.value });"#
        return (try? await session.driver.evaluateJSON(js))?["v"]?.bool ?? false
    }

    /// The first page the airline ends up on, after the site's own redirects.
    private func answer(timeout: TimeInterval) async throws -> EnginePage {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            try await Task.sleep(for: .seconds(1))
            if let page = try? await session.driver.readPage(), page.pageId != "UNKNOWN" { return page }
        }
        throw LookupError(message: "Maldivian didn't answer. Try again in a moment.")
    }

    /// The airline's own words for what went wrong.
    private static func said(_ page: EnginePage) -> String? {
        let errors = page.errors?["globalErrors"]
        let said = ["E", "F", "W"].flatMap { errors?[$0]?.array ?? [] }
            .compactMap { $0["localizedMessage"]?.string ?? $0["message"]?.string }
            .map { $0.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return said.map { "Maldivian says: \($0)" }
    }
}
