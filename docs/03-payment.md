# Payment

---

## 1. Confirm the Booking

`POST https://book.maldivian.aero/plnext/MaldivianAero/BookTripPlan.action;jsessionid=<id>?X-Accept-Charset=iso-8859-1`

Sent as a real form submission, because the reply moves on to another site. It can only be sent once per booking.

| Field | Value |
|---|---|
| `REC_LOC` | `business.PAYMENT.recLoc` |
| `PAYMENT_TYPE` / `DELIVERY_TYPE` | `EXT` / `ETCKT` |
| `ACTION` | `BOOK` |
| `SERVICE_PRICING_MODE` | `UPDATE_PRICE_BOOK` |
| `CALLING_PAGE` / `PLTG_FROMPAGE` | `PURC` / `purc` |
| `PLTG_FROM_PURC`, `DIRECT_RETRIEVE` | `TRUE`, `true` |
| `REGISTER_START_OVER`, `HOTEL_HBP`, `DO_NOT_APPLY_BOOKING_FEE` | `false` |
| `MERCHANT_URL`, `CONFIRMATION_URL`, `CANCELLATION_URL`, `KEEPALIVESESSION_URL`, `backToSearchUrl` | From `business.PAYMENT.externalPaymentBean.externalPaymentURLMap` |

If another engine page comes back instead of the payment, the booking was refused. Its errors say why.

---

## 2. Checkout Page

The reply auto-submits to `POST https://maldivian.aero/EXTMPI/payment.action`. Its fields are signed (`ENC`, `CHECKSUM`), so they can't be built by hand.

That page shows the terms and a countdown that cancels the booking. With `#terms_agree` ticked, submitting `#form-submit` (the form itself, not a button) runs the page's script, which first tells the airline:

`POST /EXTMPI/ack.action?ACTION=BANK&STATUS=OK&ORDER_ID=…&APPNONCE=…`

and then goes to:

```
https://transaction.merchants.bankofmaldives.com.mv/<transactionId>
```

`<transactionId>` is a normal 24-hex BML transaction. It is **card only**, with no BML Pay. See [Merchant Card Payment](../bmlapi/16-card-payment.md).

While open, the page keeps the order alive with `GET /EXTMPI/ack.action?ACTION=KEEP_ALIVE…`, about every 6 seconds.

### The code from the bank

For Bank of Maldives cards, `next-action` answers with a `3dsUrl` on `acs.bankofmaldives.com.mv/challenge/start/…`. It is an app in a page that only opens in a browser, so the iOS app shows it (`BankCheckView`) and takes over again when it returns to the payment page.

---

## 3. Return to Maldivian

`GET https://transaction.merchants.bankofmaldives.com.mv/<transactionId>?wait=1`

As with [other BML merchants](../bmlapi/16-card-payment.md#7-return-to-the-merchant), a paid transaction redirects back to the merchant, which is how the merchant learns it was paid. For Maldivian that is `maldivian.aero/EXTMPI/response.action?OrderID=…`, which goes on to `BookTripPlan.action` with `STATUS=OK&ACTION=BOOK` and the engine's confirmation page, a `pageId` containing `CONF`. It has to run in the browser that holds the airline's session.

The iOS app reads that address from the bank's redirect without following it, and opens it in the engine's WebView. `confirmationUrl` is the fallback.

---

&nbsp;

---

**Related:** [BML Merchant Card Payment](../bmlapi/16-card-payment.md) · App side: [Book Flight](../thijooree/30-maldivian-booking.md)

[← Booking](02-booking.md)
