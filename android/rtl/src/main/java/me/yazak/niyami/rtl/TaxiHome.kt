package me.yazak.niyami.rtl

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import me.yazak.niyami.rtl.domain.LinePath
import me.yazak.niyami.rtl.domain.LngLat
import me.yazak.niyami.rtl.domain.MALE_CITY
import me.yazak.niyami.rtl.domain.Matcher
import me.yazak.niyami.rtl.domain.Service
import me.yazak.niyami.rtl.domain.Stop
import me.yazak.niyami.rtl.domain.Vehicle
import me.yazak.niyami.rtl.domain.stopName
import me.yazak.niyami.support.BOTTOM_BAR
import me.yazak.niyami.support.HomeStyle
import me.yazak.niyami.support.Theme
import me.yazak.niyami.taxi.data.TaxiPlace
import me.yazak.niyami.taxi.data.TaxiPoint
import me.yazak.niyami.taxi.data.TripStage
import me.yazak.niyami.taxi.logic.isNearTaxis
import me.yazak.niyami.taxi.ui.TaxiModel
import me.yazak.niyami.taxi.ui.TaxiPanel

private const val TAXI_COLOR = "#1da5f2"

internal fun LngLat.toTaxi() = TaxiPoint(lat, lng)

private fun TaxiPoint.toMap() = LngLat(lng, lat)

/** Looks for the bus stops where taxis drive, which can be found before Malé Taxi's own search answers. */
internal fun taxiPlaces(stops: List<Stop>): (String) -> List<TaxiPlace> {
    val places = stops.filter { it.service == Service.BUS && isNearTaxis(it.point.toTaxi()) }
        .map { TaxiPlace(stopName(it.service, it.name).name, it.point.toTaxi()) }
        .distinctBy { it.name }
    return { typed -> Matcher(typed).let { matcher -> places.filter { matcher.matches(it.name) } } }
}

/** The trip that is planned or under way, on the same map as the buses. Without one it shows [here], or else Malé. */
internal fun taxiScene(taxi: TaxiModel, here: LngLat?): MapScene {
    val trip = taxi.trip
    val places = trip?.places ?: taxi.search?.places ?: taxi.places.filterNotNull()
    val points = places.map { it.point.toMap() }
    val road = taxi.route?.points?.map { it.toMap() }?.takeIf { taxi.chosen == places }
    val driver = trip?.taxi?.toMap()?.takeIf { trip.stage in TripStage.ASSIGNED..TripStage.STARTED }
    return MapScene(
        stops = places.map { MapStop(null, it.name, it.point.toMap()) },
        path = when {
            points.size < 2 -> null
            road != null -> LinePath(listOf(road), isApproximate = false)
            else -> LinePath(listOf(points), isApproximate = true)
        },
        color = TAXI_COLOR,
        selected = taxi.tapped?.point?.toMap(),
        vehicles = listOfNotNull(driver?.let { MapVehicle(Vehicle("taxi", it), TAXI_COLOR) }),
        taxi = true,
        focus = when {
            // Moving the map would take it away from what is being tapped.
            taxi.onMap -> null
            trip != null -> Focus("taxi ${trip.id} ${trip.stage} ${driver != null}", points + listOfNotNull(driver))
            points.isNotEmpty() -> Focus("taxi $points ${road != null}", points + road.orEmpty())
            here != null && isNearTaxis(here.toTaxi()) -> Focus("taxi me", listOf(here), around = true)
            else -> Focus("taxi male", listOf(MALE_CITY), around = true)
        },
    )
}

/** Where the trip is put together and followed, over the map. A part of the map always stays in view. */
@Composable
internal fun TaxiHome(taxi: TaxiModel, arrival: () -> Float, top: Dp, onCovered: (Dp) -> Unit, credit: @Composable () -> Unit) =
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val keyboard = with(density) { WindowInsets.ime.getBottom(density).toDp() }
        val foot = if (keyboard > 0.dp) 8.dp else BOTTOM_BAR + 8.dp
        val room = maxHeight - top - foot
        Column(
            Modifier
                .align(Alignment.BottomCenter)
                .onSizeChanged { onCovered(with(density) { it.height.toDp() }) }
                .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal))
                .padding(start = 12.dp, end = 12.dp, bottom = foot)
                .widthIn(max = 520.dp)
                .graphicsLayer { alpha = ((arrival() - .6f) / .4f).coerceIn(0f, 1f) },
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (keyboard == 0.dp) credit()
            Surface(
                Modifier.fillMaxWidth().heightIn(max = minOf(room * 0.62f, room - keyboard - 16.dp).coerceAtLeast(160.dp)),
                shape = RoundedCornerShape(Theme.cardRadius),
                color = HomeStyle.page,
                border = BorderStroke(1.dp, HomeStyle.line),
            ) { TaxiPanel(taxi) }
        }
    }
