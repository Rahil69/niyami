package me.yazak.niyami.rtl.domain

import java.net.URI

/**
 * Whether the payment went through, once the page returns to RTL's site. Null until then.
 *
 * RTL returns to "/payment/success", or to another word there when it failed. Only RTL's
 * own site counts, as the bank's pages and RTL's server can have similar addresses on the way.
 */
fun paymentResult(url: String): Boolean? {
    val address = runCatching { URI(url) }.getOrNull() ?: return null
    if (address.scheme != "https" || address.host?.lowercase() !in RTL_SITE) return null
    val status = listOfNotNull(address.fragment, address.path).firstNotNullOfOrNull { RETURN.find(it) }
    return status?.let { it.groupValues[1] == "success" }
}

private val RTL_SITE = setOf("rtl.mv", "www.rtl.mv")
private val RETURN = Regex("""^/payment/([^/?]+)""")
