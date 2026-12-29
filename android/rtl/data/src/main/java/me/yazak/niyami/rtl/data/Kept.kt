package me.yazak.niyami.rtl.data

import java.io.File
import java.io.IOException

/** Data kept on the phone, so that routes open at once and without a connection. */
interface Kept {
    data class Item(val text: String, val saved: Long)

    fun read(key: String): Item?

    fun write(key: String, item: Item)
}

class KeptFiles(private val folder: File) : Kept {
    private fun file(key: String) = File(folder, key.replace(Regex("[^a-zA-Z0-9-]"), "_") + ".json")

    override fun read(key: String): Kept.Item? = try {
        file(key).takeIf { it.exists() }?.let { Kept.Item(it.readText(), it.lastModified()) }
    } catch (_: IOException) {
        null
    }

    override fun write(key: String, item: Kept.Item) {
        try {
            folder.mkdirs()
            // Replaced in one step, so that a crash can't leave half a file.
            val next = File(folder, "${file(key).name}.new")
            next.writeText(item.text)
            next.setLastModified(item.saved)
            next.renameTo(file(key))
        } catch (_: IOException) {
            // It is loaded again next time.
        }
    }
}
