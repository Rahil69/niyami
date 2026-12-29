package me.yazak.niyami

import okhttp3.FormBody
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class BookingTest {
    @Test
    fun mergeKeepsProfileIdentityAndPosition() {
        val original = Passenger("existing")
        original.fields.putAll(
            mapOf("FIRST_NAME" to "Sample", "LAST_NAME" to "Test", "NUMBER" to "A123")
        )
        val other = Passenger("other")
        val updated = Passenger("new")
        updated.fields.putAll(
            mapOf(
                "FIRST_NAME" to " sample ",
                "LAST_NAME" to "test",
                "NUMBER" to "a123 ",
                "email" to "new@example.org",
            )
        )
        val result = listOf(original, other).withProfile(updated)
        assertEquals(listOf("existing", "other"), result.map { it.id })
        assertEquals("new@example.org", result.first()["email"])
        assertEquals("", original["email"])
    }

    @Test
    fun autofillKeepsBookingIdentityAndExistingPhonePair() {
        val child = Passenger("7", "CHD", "Child")
        val saved = Passenger().apply { fields["FIRST_NAME"] = "Example" }
        val contact =
            Passenger().apply { fields.putAll(mapOf("dial" to "44", "mobile" to "1234567")) }
        assertTrue(saved.canSave)
        assertFalse(saved.valid)
        child.applySaved(saved, contact)
        assertEquals("7", child.id)
        assertEquals("CHD", child.type)
        assertEquals("44", contact["dial"])
        assertEquals("1234567", contact["mobile"])
        saved.fields["mobile"] = "7654321"
        child.applySaved(saved, contact)
        assertEquals("960", contact["dial"])
        assertEquals("7654321", contact["mobile"])
    }

    @Test
    fun parsesSortedOffersWithNumericIdsAndCurrencyFallback() {
        val fares =
            JSONObject(
                    """{
          "Availability":{"currencyBean":{"code":"MVR"},"recommendationList":[
            {"recoId":7,"recoAmount":{"totalAmount":"1687.25"},"bounds":[{"flightGroupList":[{"flightId":45,"numberOfSeatsLeft":9}]}]},
            {"recoId":"2","recoAmount":{"totalAmount":120,"currency":{"code":"USD"}}},
            {"recoId":"invalid","recoAmount":{}}
          ]}
        }"""
                )
                .offers()
        assertEquals(
            listOf(Fare("2", "", 120.0, "USD", ""), Fare("7", "45", 1687.25, "MVR", "9")),
            fares,
        )
        assertTrue(JSONObject().offers().isEmpty())
    }

    @Test
    fun validatesPassengerAndExportsEngineFieldsOnly() {
        val child = Passenger("4", "CHD", "Child")
        assertFalse(child.valid)
        child.fields.putAll(
            mapOf(
                "FIRST_NAME" to "Amin",
                "LAST_NAME" to "Test",
                "NUMBER" to "A1234",
                "DATE_OF_BIRTH" to "2020-05-06",
                "email" to "test@example.org",
            )
        )
        assertTrue(child.valid)
        val names = mutableMapOf<String, String>()
        val docs = mutableMapOf<String, String>()
        child.appendTo(names, docs)
        assertEquals("202005060000", names["DATE_OF_BIRTH_4"])
        assertEquals("CHD", names["TRAVELLER_TYPE_4"])
        assertEquals("A1234", docs["IDENTITY_DOCUMENT_NUMBER_4_PSPT_BK_GLOBAL_DEFAULT_1"])
        assertEquals(9, docs.size)
        assertFalse(docs.values.contains("test@example.org"))
        child.fields["FIRST_NAME"] = "1234"
        assertFalse(child.valid)
    }

    @Test
    fun adultBirthDateIsOnlyInDocuments() {
        val names = mutableMapOf<String, String>()
        val docs = mutableMapOf<String, String>()
        Passenger("1").appendTo(names, docs)
        assertFalse(names.containsKey("DATE_OF_BIRTH_1"))
        assertTrue(docs.containsKey("IDENTITY_DOCUMENT_DATE_OF_BIRTH_1_PSPT_BK_GLOBAL_DEFAULT_1"))
    }

    @Test
    fun preservesSignedFieldsAndAcceptsTermsOnlyOnTermsStep() {
        val url = "https://maldivian.aero/EXTMPI/payment.action"
        val html =
            """<form action="/EXTMPI/payment.action"><input name="ENC" value="a&amp;b+c="><input id="terms_agree" name="terms_agree"></form>"""
        val signed = paymentForm(html, url, false).body as FormBody
        assertEquals("a&b+c=", signed.value(0))
        assertEquals("", signed.value(1))
        val terms = paymentForm(html, url, true).body as FormBody
        assertEquals("on", terms.value(1))
    }

    @Test
    fun rejectsForeignPaymentDestinations() {
        val html =
            """<form action="https://maldivian.aero.example.org/EXTMPI/payment.action"></form>"""
        assertThrows(IllegalStateException::class.java) {
            paymentForm(html, "https://maldivian.aero/", false)
        }
        val id = "1234567890abcdef01234567"
        val host = "transaction.merchants.bankofmaldives.com.mv"
        assertEquals(id, transactionId("https://$host/$id/paynow".toHttpUrl()))
        assertNull(transactionId("http://$host/$id".toHttpUrl()))
        assertNull(transactionId("https://$host.example.org/$id".toHttpUrl()))
        assertNull(transactionId("https://$host/invalid".toHttpUrl()))
    }
}
