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

That page shows the terms and a countdown. Ticking `#terms_agree` and submitting `#form-submit` leads to:

```
https://transaction.merchants.bankofmaldives.com.mv/<transactionId>
```

`<transactionId>` is a normal 24-hex BML transaction. It is **card only**, with no BML Pay. See [Merchant Card Payment](../bmlapi/16-card-payment.md).

While open, the page keeps the order alive with `GET /EXTMPI/ack.action`.

---

## 3. Return to Maldivian

`GET https://transaction.merchants.bankofmaldives.com.mv/<transactionId>?wait=1`

As with [other BML merchants](../bmlapi/16-card-payment.md#7-return-to-the-merchant), a paid transaction redirects back to the merchant, which is how the merchant learns it was paid. For Maldivian this should end on the engine's confirmation page, a `pageId` containing `CONF`.

The capture stops at BML's payment page, so the redirects in between aren't documented.

---

&nbsp;

---

**Related:** [BML Merchant Card Payment](../bmlapi/16-card-payment.md) · App side: [Book Flight](../thijooree/30-maldivian-booking.md)

[← Booking](02-booking.md)
