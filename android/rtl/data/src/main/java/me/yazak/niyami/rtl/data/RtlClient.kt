package me.yazak.niyami.rtl.data

import android.util.Log
import java.io.IOException
import java.util.Base64
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.KSerializer
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import me.yazak.niyami.rtl.domain.BoughtTicket
import me.yazak.niyami.rtl.domain.FerrySchedules
import me.yazak.niyami.rtl.domain.FerryTracking
import me.yazak.niyami.rtl.domain.FerryTrip
import me.yazak.niyami.rtl.domain.Line
import me.yazak.niyami.rtl.domain.LineDetail
import me.yazak.niyami.rtl.domain.LinePath
import me.yazak.niyami.rtl.domain.LiveFerry
import me.yazak.niyami.rtl.domain.LiveLine
import me.yazak.niyami.rtl.domain.LngLat
import me.yazak.niyami.rtl.domain.PlacedOrder
import me.yazak.niyami.rtl.domain.Reason
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.StopBoard
import me.yazak.niyami.rtl.domain.StopCall
import me.yazak.niyami.rtl.domain.TicketOrder
import me.yazak.niyami.rtl.domain.Tickets
import me.yazak.niyami.rtl.domain.Transport
import me.yazak.niyami.rtl.domain.TransportError
import me.yazak.niyami.rtl.domain.Vehicle
import me.yazak.niyami.rtl.domain.isEmail
import me.yazak.niyami.rtl.domain.mvr
import me.yazak.niyami.rtl.domain.stopsOf
import me.yazak.niyami.rtl.domain.title
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

fun interface Http {
    /** Sends a POST when there is a body. Throws an [IOException] for anything but success. */
    suspend fun send(url: String, body: String?, timeout: Long): String

    /** The same, as a PUT. */
    suspend fun put(url: String, body: String, timeout: Long): String = send(url, body, timeout)

    /** A file. Throws an [IOException] for anything but success. */
    suspend fun bytes(url: String, timeout: Long): ByteArray = throw IOException("No files here")
}

class OkHttp : Http {
    private val client = OkHttpClient()

    override suspend fun send(url: String, body: String?, timeout: Long): String {
        val request = Request.Builder().url(url)
        if (body != null) request.post(json(body))
        return send(request.build(), timeout)
    }

    override suspend fun bytes(url: String, timeout: Long) = read(Request.Builder().url(url).build(), timeout) { it.body.bytes() }

    override suspend fun put(url: String, body: String, timeout: Long) =
        send(Request.Builder().url(url).put(json(body)).build(), timeout)

    private fun json(body: String) = body.toRequestBody("application/json".toMediaType())

    private suspend fun send(request: Request, timeout: Long) = read(request, timeout) { it.body.string() }

    private suspend fun <T> read(request: Request, timeout: Long, take: (Response) -> T): T {
        val call = client.newCall(request)
        call.timeout().timeout(timeout, TimeUnit.MILLISECONDS)
        return suspendCancellableCoroutine { waiting ->
            waiting.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = fail(e)

                private fun fail(error: Throwable) {
                    // The address of a ticket ends in its booking.
                    Log.w("Transport", "${call.request().url.encodedPath.replace(Regex("(/export/\\w+/).*"), "$1")}: $error")
                    waiting.resumeWithException(error)
                }

                override fun onResponse(call: Call, response: Response) {
                    val text = runCatching {
                        response.use {
                            if (!it.isSuccessful) throw IOException("Status ${it.code}")
                            take(it)
                        }
                    }
                    text.fold({ waiting.resume(it) }, { fail(it) })
                }
            })
        }
    }
}

internal const val BOOKING_URL = "https://bo.rtl.mv:4455/maldives/api/booking"
private const val FERRY_TRACKING_URL = "https://bo.rtl.mv:4455/maldives/api/gps-engine-sb/eta/speedboat/byschedule"

private class Checkout(val products: String, val booking: String, val payment: String)

/** RTL's checkout for each service it sells without seats or passenger IDs. */
private val CHECKOUTS = mapOf(
    Service.BUS to Checkout("/v1/bus/productdetails", "/v2/bus/bookticket", "/v2/bus/payment"),
    Service.HARBOUR_FERRY to
        Checkout("/v1/vessel/productdetails", "/v1/vessel/bookticket", "/v1/vessel/payment"),
)

/** RTL's code for a purchase made on the web, which is the checkout used here. */
private const val WEB_DEVICE = 1

private const val SECOND = 1000L
private const val MINUTE = 60 * SECOND
private const val HOUR = 60 * MINUTE
private const val SHAPE_TIME = 24 * HOUR
private const val ATOLL_TIME = HOUR
private const val ATOLL_GRACE = 24 * HOUR
private const val SCHEDULE_TIME = 6 * HOUR

/** Ferry timetables rarely change, and take RTL several seconds. */
private const val SCHEDULE_GRACE = 7 * 24 * HOUR

/** RTL only sends departures that are still to come, so these are kept briefly. */
private const val TIMETABLE_TIME = 2 * MINUTE
private const val TIMETABLE_GRACE = 10 * MINUTE
private const val TICKET_TIME = 5 * MINUTE
private const val LIVE_FERRY_TIME = 30 * SECOND
private const val LIVE_TIME = 8 * SECOND

/** Just under the 2 seconds between refreshes, so that each one gets new positions. */
private const val POSITION_TIME = 1500L
private const val ARRIVAL_TIME = 6 * SECOND
private const val ARRIVAL_GRACE = 10 * SECOND
private const val ARRIVALS_WAIT = SECOND

/** After a failed refresh, wait before asking RTL again. */
private const val RETRY_TIME = MINUTE
private const val TIMEOUT = 15 * SECOND

/** RTL usually answers live requests in 0.1 seconds. When it hangs, move on. */
private const val LIVE_TIMEOUT = 5 * SECOND

/** How many times to download a timetable while looking for two that agree. */
private const val TIMETABLE_READS = 4


/** RTL public transport data (rtl.mv), the only data source. The app talks to RTL directly. */
class RtlClient(
    private val http: Http,
    private val kept: Kept,
    private val pdf: PdfReader,
    /** Loading continues here when the screen that asked is closed. Needs a supervisor job. */
    private val scope: CoroutineScope,
    private val now: () -> Long = System::currentTimeMillis,
) : Transport {
    private class Entry {
        val lock = Mutex()
        var checkedKept = false
        var value: Any? = null
        var loaded = false
        var expires = 0L
        var loading: Deferred<Any?>? = null
    }

    private val entries = mutableMapOf<String, Entry>()
    private val timetableTurn = Mutex()

    private suspend fun <T> load(
        path: String,
        body: JsonObject? = null,
        timeout: Long = TIMEOUT,
        read: (JsonElement) -> T,
    ): T {
        val url = if (path.startsWith("https:")) path else BOOKING_URL + path
        val text = try {
            http.send(url, body?.toString(), timeout)
        } catch (error: IOException) {
            throw TransportError(Reason.OFFLINE, error)
        }
        return try {
            // Live positions are asked for by the screen, which should not wait for this.
            withContext(Dispatchers.Default) { read(Json.parseToJsonElement(text)) }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            throw TransportError(Reason.UNEXPECTED, error)
        }
    }

    /**
     * Keeps a value for [time]. For [grace] after that, the old one is returned at once while
     * a new one loads. [whenStale] makes the last one usable during an outage. With a [keep]
     * serializer it is also kept on the phone.
     */
    @Suppress("UNCHECKED_CAST")
    private suspend fun <T> cached(
        key: String,
        time: Long,
        grace: Long = 0,
        whenStale: ((T) -> T)? = null,
        keep: KSerializer<T>? = null,
        load: suspend () -> T,
    ): T {
        val entry = synchronized(entries) { entries.getOrPut(key) { Entry() } }
        val loading = entry.lock.withLock {
            if (keep != null && !entry.checkedKept) restore(key, entry, time, keep)
            val late = now() - entry.expires
            if (entry.loaded && late < 0) return entry.value as T
            // Everyone who asks while it loads gets the same answer.
            val loading = entry.loading ?: scope.async {
                val result = runCatching { load() }
                entry.lock.withLock {
                    entry.loading = null
                    result.onSuccess {
                        entry.value = it
                        entry.loaded = true
                        entry.expires = now() + time
                        if (keep != null) kept.write(key, Kept.Item(Json.encodeToString(keep, it), now()))
                    }.onFailure {
                        if (whenStale == null || !entry.loaded || it is CancellationException) throw it
                        entry.value = whenStale(entry.value as T)
                        entry.expires = now() + RETRY_TIME
                    }
                    entry.value
                }
            }.also { entry.loading = it }
            if (entry.loaded && late < grace) return entry.value as T
            loading
        }
        return loading.await() as T
    }

    private suspend fun <T> restore(key: String, entry: Entry, time: Long, serializer: KSerializer<T>) {
        entry.checkedKept = true
        val (item, value) = withContext(Dispatchers.Default) {
            val item = kept.read(key) ?: return@withContext null
            // A newer version of the app can store something else.
            runCatching { Json.decodeFromString(serializer, item.text) }.getOrNull()?.let { item to it }
        } ?: return
        entry.value = value
        entry.loaded = true
        entry.expires = item.saved + time
    }

    /**
     * All routes. [anyAge] is for uses without departures, which can start from what was
     * kept on the phone.
     */
    override suspend fun lines(anyAge: Boolean): List<Line> = coroutineScope {
        val grace = if (anyAge) Long.MAX_VALUE else TIMETABLE_GRACE
        val lines = ListSerializer(Line.serializer())
        listOf(
            async {
                cached("bus", TIMETABLE_TIME, grace, ::withoutDepartures, lines) {
                    load("/v2/bus/routedetails", read = ::readBuses)
                }
            },
            async {
                cached("harbour-ferry", TIMETABLE_TIME, grace, ::withoutDepartures, lines) {
                    load("/v1/vessel/routedetails", read = ::readHarbourFerries)
                }
            },
            async {
                cached("atoll-ferry", ATOLL_TIME, maxOf(grace, ATOLL_GRACE), { it }, lines) { loadAtollFerries() }
            },
        ).awaitAll().flatten()
    }

    private suspend fun loadAtollFerries(): List<Line> = coroutineScope {
        val colors = async {
            try {
                load("/v1/boatTracking/allRoutes", read = ::readFerryColors)
            } catch (_: TransportError) {
                emptyMap()
            }
        }
        val lines = load("/v1/ferries/backofficeinfo", read = ::readAtollFerries)
        lines.map { it.copy(color = colors.await()[it.number] ?: it.color) }
    }

    private suspend fun findLine(id: String, anyAge: Boolean = true) =
        lines(anyAge).find { it.id == id } ?: throw TransportError(Reason.NO_ROUTE)

    override suspend fun line(id: String): LineDetail {
        val line = findLine(id, anyAge = false)
        val road = if (line.service == Service.BUS) {
            try {
                val shape = ListSerializer(ListSerializer(LngLat.serializer()))
                cached("shape:$id", SHAPE_TIME, whenStale = { it }, keep = shape) {
                    load("/v2/bus/roadshape", routeCode(line), read = ::readShape)
                }
            } catch (_: TransportError) {
                emptyList()
            }
        } else {
            emptyList()
        }
        val path = if (road.isEmpty()) {
            LinePath(listOf(line.stops.map { it.point }), isApproximate = true)
        } else {
            LinePath(road, isApproximate = false)
        }
        return LineDetail(line, path)
    }

    /** Live buses and arrivals for one bus route. */
    override suspend fun live(id: String): LiveLine = coroutineScope {
        val body = routeCode(findLine(id))
        val arrivals = async {
            // The buses are still worth showing without these. Stops show scheduled times meanwhile.
            withTimeoutOrNull(ARRIVALS_WAIT) {
                try {
                    cached("arrivals:$id", ARRIVAL_TIME, ARRIVAL_GRACE) {
                        load("/v1/bus/eta", body, LIVE_TIMEOUT, ::readArrivals)
                    }
                } catch (_: TransportError) {
                    null
                }
            }
        }
        // Old positions would be misleading, so there is no fallback to them.
        val vehicles = positions(id, body)
        LiveLine(vehicles, arrivals.await().orEmpty())
    }

    private suspend fun positions(id: String, body: JsonObject) = cached("positions:$id", POSITION_TIME) {
        try {
            // The endpoint RTL's own app uses.
            load("/v3/bus/livedata", body, LIVE_TIMEOUT, ::readVehicles)
        } catch (_: TransportError) {
            // The one its website uses.
            load("/v1/bus/livecoordinates", body, LIVE_TIMEOUT, ::readVehicles)
        }
    }

    /** Live buses on several routes. A route that can't be read is left out. */
    override suspend fun buses(ids: Collection<String>): Map<String, List<Vehicle>> = coroutineScope {
        lines().filter { it.service == Service.BUS && it.id in ids }
            .map { line ->
                async {
                    try {
                        line.id to positions(line.id, routeCode(line))
                    } catch (_: TransportError) {
                        null
                    }
                }
            }
            .awaitAll().filterNotNull().toMap()
    }

    /** Ticket types sold for a line. Empty when RTL only sells them on its site. */
    override suspend fun tickets(id: String): Tickets {
        val line = findLine(id)
        val checkout = CHECKOUTS[line.service] ?: return Tickets(0, emptyList())
        val body = buildJsonObject {
            put("routeCode", line.code)
            put("deviceType", WEB_DEVICE)
        }
        return cached("tickets:$id", TICKET_TIME) { load(checkout.products, body, read = ::readTickets) }
    }

    /**
     * Orders tickets and returns the payment page's address.
     *
     * This makes a real order with RTL, so it is never retried. Nothing is charged
     * until the passenger pays on that page.
     */
    override suspend fun buy(order: TicketOrder): PlacedOrder {
        val line = findLine(order.lineId)
        val tickets = tickets(order.lineId)
        val checkout = CHECKOUTS[line.service]
        val ticket = tickets.types.find { it.code == order.ticketType }
        if (checkout == null || ticket == null) throw TransportError(Reason.NOT_SOLD)
        if (order.count !in 1..tickets.maxTickets) {
            throw TransportError(Reason.TICKET_COUNT, most = tickets.maxTickets)
        }
        if (!isEmail(order.email)) throw TransportError(Reason.EMAIL)
        val byDistance = ticket.fares.isNotEmpty()
        if (byDistance && ticket.fares.none { it.from == order.from && it.to == order.to }) {
            throw TransportError(Reason.JOURNEY)
        }

        val booking = buildJsonObject {
            put("routeCode", line.code)
            put("productCode", order.ticketType)
            put("ticketCount", order.count)
            put("email", order.email)
            put("deviceType", WEB_DEVICE)
            if (byDistance) {
                put("sourceCode", order.from)
                put("destinationCode", order.to)
            }
        }
        val bookingId = load(checkout.booking, booking, read = ::readBookingId)
        // What RTL's site sends for a guest: a new card that is not saved.
        val payment = buildJsonObject {
            put("bookingId", bookingId)
            put("tokenize", 0)
            put("cardId", JsonNull)
            put("paymentType", 1)
        }
        val url = load(checkout.payment, payment, read = ::readPaymentUrl)
        val fare = if (byDistance) ticket.fares.first { it.from == order.from && it.to == order.to }.fare else ticket.fare
        val bought = BoughtTicket(
            id = bookingId.content,
            service = line.service,
            number = line.number,
            color = line.color,
            title = line.title(),
            detail = "${order.count} × ${ticket.name}",
            price = fare?.let { mvr(it * order.count) },
            boughtAt = System.currentTimeMillis(),
        )
        return PlacedOrder(bookingId.content, url, bought)
    }

    /**
     * Weekly timetables for atoll ferries. RTL only publishes them as PDFs.
     *
     * A zone that can't be read is reported instead of guessed at.
     */
    override suspend fun ferrySchedules(): FerrySchedules {
        val lines = lines().filter { it.service == Service.ATOLL_FERRY }
        val areas = lines.associate { it.zoneCode.orEmpty() to it.area }
        val trips = MapSerializer(String.serializer(), ListSerializer(FerryTrip.serializer()))
        val timetables = areas.keys.associateWith { zone ->
            try {
                cached("schedule:$zone", SCHEDULE_TIME, SCHEDULE_GRACE, { it }, trips) {
                    // RTL prints wrong times when asked for several at once.
                    timetableTurn.withLock { loadTimetable(zone) }
                }
            } catch (_: TransportError) {
                null
            }
        }
        return FerrySchedules(
            byLine = lines.mapNotNull { line ->
                val found = timetables[line.zoneCode.orEmpty()]?.get(line.number)
                if (found.isNullOrEmpty()) null else line.id to found
            }.toMap(),
            unavailableAreas = areas.filterKeys { timetables[it] == null }.values.toList(),
        )
    }

    /**
     * Downloads a zone's timetable until every route has read the same twice.
     *
     * RTL sometimes prints a wrong time or date in one download, and it can look
     * plausible, so a single download can't be trusted.
     */
    private suspend fun loadTimetable(zone: String): Map<String, List<FerryTrip>> {
        val readings = mutableListOf<Map<String, List<FerryTrip>>>()
        repeat(TIMETABLE_READS) {
            readings += load("/v2/ferryTrip/allSchedules/$zone") { data ->
                // RTL encodes the file twice.
                val once = Base64.getMimeDecoder().decode(data.jsonObject.getValue("content").jsonPrimitive.content)
                readTimetable(pdf.read(Base64.getMimeDecoder().decode(once)))
            }
            val agreed = readings.flatMap { it.entries }
                .filter { (route, trips) -> readings.count { it[route] == trips } > 1 }
                .associate { it.key to it.value }
            if (readings.all { agreed.keys.containsAll(it.keys) }) return agreed
        }
        throw TransportError(Reason.TIMETABLE)
    }

    /** Atoll ferries RTL is tracking now. */
    override suspend fun liveFerries(): List<LiveFerry> = cached("live-ferries", LIVE_FERRY_TIME) {
        load("/v1/boatTracking/liveSchedules", read = ::readLiveFerries)
    }

    override suspend fun track(ferry: LiveFerry): FerryTracking = cached("live-ferry:${ferry.id}", LIVE_TIME) {
        load(FERRY_TRACKING_URL, buildJsonObject { put("scheduleId", ferry.id) }, read = ::readFerryTracking)
    }

    /** One stop, with the departures left today on each route that calls there. */
    override suspend fun stop(id: String): StopBoard {
        val lines = lines(anyAge = false)
        val stop = stopsOf(lines).find { it.id == id } ?: throw TransportError(Reason.NO_STOP)
        val calls = lines.mapNotNull { line ->
            // A circular route can call twice, for example at both ends of its trip.
            val here = line.stops.filter { it.id == id }
            if (here.isEmpty()) null else StopCall(line, here.flatMap { it.departures }.distinct())
        }
        return StopBoard(stop, calls)
    }

    private fun routeCode(line: Line) = buildJsonObject { put("routeCode", line.code) }
}

private fun withoutDepartures(lines: List<Line>) =
    lines.map { line -> line.copy(stops = line.stops.map { it.copy(departures = emptyList()) }) }
