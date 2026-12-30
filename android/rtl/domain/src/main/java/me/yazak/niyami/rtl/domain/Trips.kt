package me.yazak.niyami.rtl.domain

/** Buses let people off at some stops, but nobody on. */
fun isDropOffOnly(stopName: String) = stopName.contains("drop-off only", ignoreCase = true)

/** Three characters that stand for a place. They only help the eye: RTL's stops have no codes. */
fun shortCode(name: String): String {
    val words = name.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
    val code = if (words.size >= 3) words.take(3).joinToString("") { it.take(1) } else words.joinToString("").take(3)
    return code.uppercase()
}
