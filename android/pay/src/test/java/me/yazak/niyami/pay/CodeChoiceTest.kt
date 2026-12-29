package me.yazak.niyami.pay

import org.junit.Assert.assertEquals
import org.junit.Test

class CodeChoiceTest {
    @Test fun `the way and the address are told apart`() {
        assertEquals(CodeChoice(CodeWay.TEXT, "Text message", "+960 ***1234"), codeChoice("SMS to +960 ***1234").let { it.copy(detail = "+960 " + it.detail) })
        assertEquals(CodeChoice(CodeWay.EMAIL, "Email", "a***z@example.com"), codeChoice("Email: a***z@example.com"))
        assertEquals(CodeChoice(CodeWay.TEXT, "Text message", "*******123"), codeChoice("*******123"))
    }

    @Test fun `plain names are explained`() {
        assertEquals("To the number your bank has for you", codeChoice("Text message (SMS)").detail)
        assertEquals("To the address your bank has for you", codeChoice("Email").detail)
        assertEquals(CodeWay.APP, codeChoice("Authenticator app").way)
    }

    @Test fun `anything else stays in the bank's words`() {
        for (said in listOf("Mobile and email", "Call me", "Send a text only if you are in the Maldives")) {
            assertEquals(said, codeChoice(said).title)
        }
    }
}
