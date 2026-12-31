# Search

---

## 1. Airports and Routes

`GET https://maldivian.aero/`

No token needed. The home page has the full network in one script call:

```js
ibe.init({"MLE": ["Male (MLE)", "MV"], …}, {"MLE": "GAN,HAQ,…", …});
```

The first object maps an airport code to its name and country. The second maps an origin to its comma-separated destinations.

The site takes bookings up to **361 days** ahead and up to **9 passengers**. Each infant needs an adult.

---

## 2. Search Form

`POST https://maldivian.aero/override.action`

Sent by the home page's own form (`#ibe-search`) once its Turnstile check has issued a token.

| Field | Value |
|---|---|
| `tid` | Trip type: radio `#tid_ow` (one-way) or `#tid_sb` (return) |
| `seldcity1` / `selacity1` | Origin / destination code |
| `selddate1` | Departure date, `dd-MMM-yyyy` (`10-Jan-2027`) |
| `seladate1` | Return date (return trips; not sent in the one-way capture) |
| `seladults` / `selchildren` / `selinfants` | Counts: 12+, 2–11, under 2 |
| `selnationality` | ISO 3166 alpha-2 |
| `cf-turnstile-response` | Turnstile token |
| `EMBEDDED_TRANSACTION`, `ENC_TIME`, `webq`, `weba` | Filled by the page |

The page is ready to search when `ibe.ready` is true and `cf-turnstile-response` has a value. The form reports a bad field with `alert()`.

The reply is a page that auto-submits `redirect_form` to the engine:

`POST https://book.maldivian.aero/plnext/MaldivianAero/Override.action`

with `EMBEDDED_TRANSACTION`, `ENC`, `ENCT`, `LANGUAGE` and `SITE`. `ENC` is the encrypted search, so this step can't be built by hand.

---

## 3. Result

| `pageId` | Meaning |
|---|---|
| `FPOW` | Flights found |
| `FDCT` | No flights on that date; the page is a calendar of other dates. The app doesn't read it |

### `FPOW` — `business.Availability`

| Path | Description |
|---|---|
| `proposedBounds[leg].proposedFlightsGroup[]` | Flights per leg (0 outbound, 1 return) |
| `….proposedBoundId` | Flight id, sent back as `FLIGHT_ID_n` |
| `….segments[]` | `airline.code`, `flightNumber`, `beginLocation` / `endLocation` `.locationCode`, `beginDate` / `endDate`, `nbrOfStops` |
| `fareFamilyList[]` | `ffCode` → `ffName` |
| `fareFamilyComparisonTables[leg].BAGS.<ffCode>.label` | Baggage allowance |
| `recommendationList[]` | Priced offers |
| `….recoId` | Offer id, sent back as `RECOMMENDATION_ID_n` |
| `….recoAmount.totalAmount` | Total for all passengers |
| `….bounds[leg].flightGroupList[]` | Flights sold at that price: `flightId`, `numberOfSeatsLeft`, `status` (`SOLDOUT`) |
| `….bounds[leg].boundAmount.totalAmount` | Price of that leg |
| `currencyBean.code` | Currency |

Dates look like `Jan 10, 2027, 12:35:00 AM` and are local to each airport. The space before AM/PM can be a narrow no-break space (U+202F).

`business.Search` gives `tripType` (`O` one-way, `R` return) and `pricingType`. With `C`, each leg has its own offer and price; otherwise one offer covers the whole trip.

---

&nbsp;

---

[← README](README.md) &nbsp;&nbsp;&nbsp; **Next →** [Booking](02-booking.md)

## 4. Finding a Booking

`POST https://maldivian.aero/override.action`

Sent by the home page's `#ibe-myb` form, with its own Turnstile token.

| Field | Value |
|---|---|
| `bookref2` | Booking reference |
| `lastname2` | Last name on the booking |
| `EMBEDDED_TRANSACTION` | `RetrievePNR` |
| `cf-turnstile-response`, `ENC_TIME`, `webq`, `weba` | Filled by the page |

It goes on to the engine's `Override.action`, as a search does.

| `pageId` | Meaning |
|---|---|
| `RTPL` | The booking. What `business` holds hasn't been captured; the app looks for flights shaped like the search's `segments[]` |
| `TLIST` | Not found. `errorList.globalErrors.E[].message` says why (code `8104`) |
