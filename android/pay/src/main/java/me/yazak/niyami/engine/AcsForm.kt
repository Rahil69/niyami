package me.yazak.niyami.engine

import org.jsoup.Jsoup

/** A form read from an issuer's 3-D Secure page: where it posts, and its inputs. */
class AcsForm(val action: String, val fields: Map<String, String>) {
    fun with(vararg changes: Pair<String, String>) = AcsForm(action, fields + changes)

    companion object {
        /** The first form with all the page's inputs. It posts to [pageUrl] if it names no target. */
        fun parse(html: String, pageUrl: String): AcsForm? {
            val page = Jsoup.parse(html, pageUrl)
            val form = page.selectFirst("form") ?: return null
            val action = if (form.attr("action").isBlank()) pageUrl else form.absUrl("action")
            return AcsForm(action, page.select("input[name]").associate { it.attr("name") to it.attr("value") })
        }

        /** The page's fields and buttons by name, without any values, to explain a failure. */
        fun outline(html: String): String {
            val page = Jsoup.parse(html)
            val fields = page.select("input,select,button,iframe").take(15)
                .joinToString(",") { "${it.tagName()}:${it.attr("type")}:${it.attr("name").ifEmpty { it.id() }.take(24)}" }
            return "forms ${page.select("form").size}, scripts ${page.select("script").size}, $fields"
        }

        /** The channels a picker page offers for the one-time code. */
        fun channels(html: String): List<BmlCardPayClient.Channel> = Jsoup.parse(html)
            .select("input[name=destValue]")
            .map { it.attr("value") }
            .filter { it.isNotEmpty() }
            .distinct()
            .map { BmlCardPayClient.Channel(it, label(it)) }

        private fun label(value: String) = when (value.lowercase()) {
            "mobile", "sms" -> "Text message (SMS)"
            "email" -> "Email"
            "token", "authenticator" -> "Authenticator app"
            else -> value.replaceFirstChar(Char::uppercase)
        }
    }
}
