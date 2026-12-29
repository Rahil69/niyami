package me.yazak.niyami.rtl.data

import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec
import me.yazak.niyami.rtl.domain.Service

// RTL's site sends these to every visitor. They only shape the address, and protect nothing.
private const val KEY = "87AYUB\$%87R23+oppKOrhu%A"
private const val START = "mtccscsoft@11042"

/** Where RTL's site gets the PDF of a booking, for a guest too. */
internal fun ticketAddress(service: Service, id: String): String {
    val kind = when (service) {
        Service.BUS -> "busbookingticket"
        Service.HARBOUR_FERRY -> "vesselbookingticket"
        Service.ATOLL_FERRY -> "ferriesticket"
    }
    val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
    cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(KEY.toByteArray(), "AES"), IvParameterSpec(START.toByteArray()))
    val base64 = Base64.getEncoder()
    val hidden = base64.encodeToString(base64.encode(cipher.doFinal(id.toByteArray())))
    return "$BOOKING_URL/v1/export/$kind/$hidden"
}
