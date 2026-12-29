package me.yazak.niyami

import android.content.Context
import androidx.compose.runtime.mutableStateListOf
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import org.json.JSONArray
import org.json.JSONObject

/** A flight that was paid for. It is [confirmed] once the airline has issued it. */
data class FlightTicket(
    val from: String,
    val to: String,
    val cityFrom: String,
    val cityTo: String,
    val airline: String,
    val reference: String,
    val date: LocalDate,
    val price: String,
    val confirmed: Boolean,
) {
    val day: String
        get() = date.format(DateTimeFormatter.ofPattern("d MMM yyyy"))
}

/** The booked flights, newest first. A reference opens the booking, so they are kept encrypted. */
class FlightTickets(context: Context, fileName: String = "flights") {
    val all = mutableStateListOf<FlightTicket>()
    private val file = SealedFile(context, fileName)

    fun load() {
        val kept = file.read() ?: return
        all.addAll(
            JSONArray(kept).objects().map {
                FlightTicket(
                    it.getString("from"),
                    it.getString("to"),
                    it.getString("cityFrom"),
                    it.getString("cityTo"),
                    it.getString("airline"),
                    it.getString("reference"),
                    LocalDate.parse(it.getString("date")),
                    it.getString("price"),
                    it.getBoolean("confirmed"),
                )
            }
        )
    }

    fun add(ticket: FlightTicket) {
        // Shown even when it can't be written, as it has been paid for.
        all.add(0, ticket)
        file.write(
            JSONArray(
                    all.map {
                        JSONObject()
                            .put("from", it.from)
                            .put("to", it.to)
                            .put("cityFrom", it.cityFrom)
                            .put("cityTo", it.cityTo)
                            .put("airline", it.airline)
                            .put("reference", it.reference)
                            .put("date", it.date.toString())
                            .put("price", it.price)
                            .put("confirmed", it.confirmed)
                    }
                )
                .toString()
        )
    }
}
