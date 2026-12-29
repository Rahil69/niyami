# Booking

All paths are under `https://book.maldivian.aero/plnext/MaldivianAero/` and take
`application/x-www-form-urlencoded`. Every post also sends `PAGE_TICKET` and the common fields
(see [Authentication Model](README.md#authentication-model)).

The site additionally sends `DIGITAL_DATA` and calls `PushAnalyticsAction`. Both are analytics and can be left out.

---

## 1. Fare Check

`POST AjaxCall.action;jsessionid=<id>?UID=FARE&UI_ACTION=ajax`

| Field | Value |
|---|---|
| `TRIP_TYPE`, `PRICING_TYPE` | From `business.Search` |
| `RECOMMENDATION_ID_1`, `FLIGHT_ID_1` | Chosen offer and outbound flight |
| `FLIGHT_ID_2` | Return flight |
| `RECOMMENDATION_ID_2` | Return offer, only when each leg is priced separately |
| `IS_MILES_MODE` | `false` |

The reply's `data` has a new `pageTicket`, `business.Price.totalAmount` (`amount`, `currency.code`) and the cabin at `business.ListItineraryView.listItineraryElem[0].cabin`.

## 2. Passenger Page → `ALPI`

`POST AddElementsTravellerInformation.action;jsessionid=<id>`

| Field | Value |
|---|---|
| `FROM_PAX` | `false` |
| `TYPE` | `AIR_TRIP_FARE` |
| `CABIN` | From the fare check |

`business.TravellerList.Travellers[]` lists who needs details: `Id`, `Type.code` (`ADT`…), `Type.singularLabel`, and `Infants[]` for an infant travelling with that adult.

`IdentityInformation.Apis.<KIND>RequirementAttributes` says what each person must give, as `MANDATORY`, `OPTIONAL` or `DISABLED`. The kinds are `NATN`, `IDEN`, `PSPT` and `VISA`.

---

## 3. Names and Contact → `APIS`

`POST AddElementsAPIS.action;jsessionid=<id>?X-Accept-Charset=iso-8859-1`

`<n>` is the traveller's `Id`.

| Field | Value |
|---|---|
| `TYPE` / `FROM_PAX` | `AIR_TRIP_FARE` / `TRUE` |
| `TRAVELLER_TYPE_<n>` | `ADT`… |
| `TITLE_<n>` | `MR`, `MRS`, `MS`, `MSTR`, `MISS` |
| `FIRST_NAME_<n>`, `LAST_NAME_<n>` | Latin letters |
| `NATIONALITY_<n>` | ISO alpha-2 |
| `APIS_PR_TDOC_<n>_GLOBAL_DEFAULT_1` | `PSPT_BK_GLOBAL_DEFAULT_1` |
| `APIS_CHECK_VIEW` | `NATN` or `IDEN`, whichever is asked for |
| `CONTACT_POINT_EMAIL_1` | Email; the ticket is sent here |
| `CONTACT_POINT_MOBILE_1_OC` / `CONTACT_POINT_MOBILE` | Dial code / number |
| `NEWS_SUBSCRIPTION` | `false` |
| `gotoServices`, `gotoApis` | `on` |
| `SKIP_INSURANCE_CALL` | `TRUE` |

Infants use the adult's `<n>` with an `INFANT_` prefix, plus `HAS_INFANT_<n>=TRUE`. Children and infants may also need a birth date here (`DATE_OF_BIRTH_<n>`, `yyyyMMdd0000`). These come from the engine's code, not from a capture.

**Names can't be changed after this step.** A correction needs a new search.

---

## 4. Travel Documents → `DFSR`

`POST AddElementsDynamicCatalogFromAPIS.action;jsessionid=<id>?X-Accept-Charset=iso-8859-1`

Sends `TYPE`, `FROM_PAX`, `gotoServices`, `gotoApis` and `SKIP_INSURANCE_CALL` as above, plus `FROM_APIS=TRUE` and `TRAVELLER_NUMBER=<count>`.

Each person's fields are named `IDENTITY_DOCUMENT_<NAME>_<n>_PSPT_BK_GLOBAL_DEFAULT_1`. The suffix comes from `PSPTRequirementSuffix`.

| `<NAME>` | Value |
|---|---|
| `FIRST_NAME`, `LAST_NAME` | As before |
| `DATE_OF_BIRTH`, `EXPIRY_DATE` | `yyyyMMdd0000`, and again split into `Day_…`, `Month_…`, `Year_…` |
| `GENDER` | `M` / `F` |
| `NATIONALITY`, `ISSUING_COUNTRY` | ISO alpha-2 |
| `TYPE` | `P` passport, `I` identity card |
| `NUMBER` | Document number |

---

## 5. Special Requests → `PURC`

`POST AddDynamicCatalogSelectionToTripPlan.action;jsessionid=<id>?X-Accept-Charset=iso-8859-1`

Skips the page without choosing anything:

| Field | Value |
|---|---|
| `TRANSACTION_ID` | `RequestAdditionalInformation` |
| `CONFIRM_SERVICE_SELECTION` | `TRUE` |
| `ACTION` | `BOOK` |

**Real seats are held from here**, under the reference at `business.PAYMENT.recLoc`. Don't go this far just to test.

---

&nbsp;

---

[← Search](01-search.md) &nbsp;&nbsp;&nbsp; **Next →** [Payment](03-payment.md)
