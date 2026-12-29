package me.yazak.niyami.rtl

import android.content.Context
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import me.yazak.niyami.engine.BmlCardPayClient
import me.yazak.niyami.rtl.data.FerryBooker
import me.yazak.niyami.rtl.data.Http
import me.yazak.niyami.rtl.data.KeptFiles
import me.yazak.niyami.rtl.data.OkHttp
import me.yazak.niyami.rtl.data.PdfBoxReader
import me.yazak.niyami.rtl.data.PhoneChoices
import me.yazak.niyami.rtl.data.PdfTicketReader
import me.yazak.niyami.rtl.data.PhoneLocations
import me.yazak.niyami.rtl.data.PhoneWallet
import me.yazak.niyami.rtl.data.RtlClient
import me.yazak.niyami.rtl.domain.Choices
import me.yazak.niyami.rtl.domain.FerryBooking
import me.yazak.niyami.rtl.domain.Locations
import me.yazak.niyami.rtl.domain.Transport
import me.yazak.niyami.rtl.domain.Wallet

/** Joins the layers. This is the only place in the module that knows how the data is made. */
class RtlServices private constructor(context: Context) {
    private val http = makeHttp()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    val transport: Transport = RtlClient(
        http = http,
        kept = KeptFiles(File(context.filesDir, "rtl")),
        pdf = PdfBoxReader(context),
        scope = scope,
    )
    val ferries: FerryBooking = FerryBooker(http, scope)
    val wallet: Wallet = PhoneWallet(File(context.filesDir, ticketFolder), http, PdfTicketReader(context), scope)
    val choices: Choices = PhoneChoices(context)
    val locations: Locations = PhoneLocations(context)

    fun bank(): BmlCardPayClient = makeBank()

    companion object {
        /** Tests replace these before anything is opened, so that they can never order or pay for a ticket. */
        var makeHttp: () -> Http = ::OkHttp

        var ticketFolder = "rtl-tickets"

        var makeBank: () -> BmlCardPayClient = { BmlCardPayClient() }

        private var made: RtlServices? = null

        /** One for the whole app, so that every screen shares what is loaded. */
        @Synchronized
        fun get(context: Context) = made ?: RtlServices(context.applicationContext).also { made = it }
    }
}
