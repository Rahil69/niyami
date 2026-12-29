# Maldivian API Documentation

---

## Overview

Maldivian has no public booking API. A booking crosses three sites:

| Host | What it is | Used for |
|---|---|---|
| `maldivian.aero` | The airline's website | Airport and route list, flight search form, checkout page |
| `book.maldivian.aero` | Amadeus booking engine (`/plnext/MaldivianAero/`) | Flights, fares, passengers, booking |
| `transaction.merchants.bankofmaldives.com.mv` | BML Merchant Services | Payment ([Merchant Card Payment](../bmlapi/16-card-payment.md)) |

The engine puts everything a page shows into a JSON object inside that page, and moves on with plain form posts. Past the search there is no HTML to scrape.

---

## Base URLs

```
https://maldivian.aero/
https://book.maldivian.aero/plnext/MaldivianAero/
```

---

## Authentication Model

No account or login. What identifies a booking:

| Value | Where it comes from | How it's sent |
|---|---|---|
| Session cookies | Set by the sites | `Cookie` |
| `sessionId` | In the engine's page source | `;jsessionid=<sessionId>` in every action's path |
| `pageTicket` | `pageData.pageTicket` of the latest reply | `PAGE_TICKET` field. **Each post must quote the latest one** |
| Common fields | `requestParameters` in the first engine page | Sent with every post: `LANGUAGE`, `COUNTRY_SITE`, `SITE`, `BOOKING_FLOW`, `TRIP_FLOW`, `EXTERNAL_ID`, `OFFICE_ID` |

---

## A real browser is required

- The search form needs a **Cloudflare Turnstile** token.
- The booking engine runs its own browser-check script.

So the requests are made from inside the sites' pages, in a WebView the user never sees. Only the home page's route list is fetched with OkHttp.

| Symptom | Cause |
|---|---|
| Turnstile error `600010`, repeated | Seen when the WebView sent a desktop browser `User-Agent` while its `Sec-CH-UA` headers said Android WebView. Keep WebView's **own** User-Agent |
| Home page never finishes loading | Seen with an intercepting proxy (HTTP Toolkit) connected on the phone. Disconnect it to test the search |

---

## Booking Flow

```
maldivian.aero                      GET  /                          routes, search form, Turnstile
                                    POST /override.action           → auto-submitting form ──┐
book.maldivian.aero                 POST Override.action            ←────────────────────────┘
                                         → FPOW (flights)  or  FDCT (no flights that day)
                                    POST AjaxCall.action?UID=FARE   → price of the chosen flights
                                    POST AddElementsTravellerInformation.action      → ALPI
                                    POST AddElementsAPIS.action                      → APIS
                                    POST AddElementsDynamicCatalogFromAPIS.action    → DFSR
                                    POST AddDynamicCatalogSelectionToTripPlan.action → PURC
                                         ── the seats are held from here ──
                                    POST BookTripPlan.action        → auto-submitting form ──┐
maldivian.aero                      POST /EXTMPI/payment.action     ←────────────────────────┘
                                         terms + "Proceed to Payment"
BML                                 GET  /<transactionId>           card payment
                                    GET  /<transactionId>?wait=1    → back to Maldivian → confirmation
```

---

## Engine Pages

| `pageId` | Page |
|---|---|
| `FPOW` | Flights and fares |
| `FDCT` | Calendar of other dates, sent when the chosen date has no flights |
| `GERR` | Error page. Code `9200` in `errorList.globalErrors` means that nothing flies on that date |
| `ALPI` | Passenger names and contact |
| `APIS` | Travel documents |
| `DFSR` | Special requests |
| `PURC` | Review and payment |
| `CONF` | Confirmation (name taken from the engine's code) |

---

## Page Format

A full page carries this in an inline script; background posts return the same as JSON:

```json
"pageDefinitionConfig": {
  "pageId": "FPOW",
  "pageData": {
    "pageTicket": "…",
    "business": { … },
    "forms": { … },
    "errorList": { "globalErrors": { "E": [ { "code": "…", "message": "…" } ] } }
  }
}
```

Errors are in `globalErrors.E` and `globalErrors.F`. Messages can contain HTML. A post that fails usually answers HTTP 200 with the **same** `pageId` and an error.

---

## Documents

| # | File | Description |
|---|---|---|
| 1 | [Search](01-search.md) | Routes, search form, reading flights and fares |
| 2 | [Booking](02-booking.md) | Fare check, passenger names, travel documents, special requests |
| 3 | [Payment](03-payment.md) | Handing over to BML and returning to Maldivian |

---

## Captures

Booking captures contain passport numbers, dates of birth and contact details. Keep them in `docs/maldivianapi/tmp/` or `docs/maldivian/`, which git ignores.

---

&nbsp;

---

> **Next →** [Search](01-search.md)
