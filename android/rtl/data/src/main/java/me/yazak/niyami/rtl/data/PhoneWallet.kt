package me.yazak.niyami.rtl.data

import android.util.Log
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import me.yazak.niyami.rtl.domain.BoughtTicket
import me.yazak.niyami.rtl.domain.Wallet

private const val TIMEOUT = 20_000L

/** RTL can need a moment to make the ticket after a payment. */
private val WAITS = listOf(0L, 2_000L, 4_000L, 8_000L)
private const val DAY = 24 * 60 * 60 * 1000L

/** Keeps each ticket in the app's own folder, as RTL's PDF and what was read from it. */
class PhoneWallet(
    private val folder: File,
    private val http: Http,
    private val reader: TicketReader,
    private val scope: CoroutineScope,
    private val waits: List<Long> = WAITS,
    private val now: () -> Long = System::currentTimeMillis,
) : Wallet {
    private val json = Json { ignoreUnknownKeys = true }
    override val tickets = MutableStateFlow(load())
    override val fetching = MutableStateFlow(emptySet<String>())

    private fun file(id: String, kind: String) = File(folder, id.replace(Regex("[^a-zA-Z0-9-]"), "_") + ".$kind")

    private fun load(): List<BoughtTicket> = folder.listFiles { it.extension == "json" }.orEmpty().mapNotNull {
        runCatching { json.decodeFromString<BoughtTicket>(it.readText()) }.getOrNull()
    }.sortedByDescending { it.boughtAt }

    @Synchronized
    private fun keep(ticket: BoughtTicket) {
        write(file(ticket.id, "json"), json.encodeToString(ticket).toByteArray())
        tickets.update { all -> (all.filter { it.id != ticket.id } + ticket).sortedByDescending { it.boughtAt } }
    }

    /** Replaced in one step, so that a crash can't leave half a ticket. */
    private fun write(file: File, bytes: ByteArray) {
        folder.mkdirs()
        val next = File(folder, "${file.name}.new")
        next.writeBytes(bytes)
        if (!next.renameTo(file)) throw IOException("Could not keep the ticket")
    }

    private fun find(id: String) = tickets.value.find { it.id == id }

    override fun ordered(ticket: BoughtTicket) {
        tickets.value.filter { !it.paid && it.boughtAt < now() - DAY }.forEach { remove(it.id) }
        keep(ticket)
    }

    override fun paid(id: String) {
        val ticket = find(id) ?: return
        if (!ticket.paid) keep(ticket.copy(paid = true))
        fetch(id)
    }

    override fun fetch(id: String) {
        val ticket = find(id) ?: return
        if (ticket.passes.isNotEmpty()) return
        synchronized(this) {
            if (id in fetching.value) return
            fetching.update { it + id }
        }
        scope.launch {
            try {
                for (wait in waits) {
                    delay(wait)
                    val pdf = try {
                        http.bytes(ticketAddress(ticket.service, id), TIMEOUT)
                    } catch (_: IOException) {
                        continue
                    }
                    if (!isPdf(pdf)) continue
                    write(file(id, "pdf"), pdf)
                    val passes = read(pdf)?.let(::passesOf).orEmpty()
                    // It could have been removed meanwhile.
                    find(id)?.let { keep(it.copy(passes = passes)) }
                    break
                }
            } catch (error: IOException) {
                Log.w("Transport", "The ticket was not kept: $error")
            } finally {
                fetching.update { it - id }
            }
        }
    }

    private fun isPdf(bytes: ByteArray) = bytes.size > 4 && String(bytes, 0, 4, Charsets.US_ASCII) == "%PDF"

    private fun read(pdf: ByteArray) = try {
        reader.read(pdf)
    } catch (error: Exception) {
        // The PDF itself can still be shown.
        Log.w("Transport", "The ticket was not read: ${error.javaClass.simpleName}")
        null
    }

    override fun remove(id: String) {
        file(id, "json").delete()
        file(id, "pdf").delete()
        tickets.update { all -> all.filter { it.id != id } }
    }

    override fun document(id: String) = file(id, "pdf").takeIf { it.exists() }
}
