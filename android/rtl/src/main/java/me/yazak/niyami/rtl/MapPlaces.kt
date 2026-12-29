package me.yazak.niyami.rtl

import android.content.Context
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression.get
import org.maplibre.android.style.expressions.Expression.interpolate
import org.maplibre.android.style.expressions.Expression.linear
import org.maplibre.android.style.expressions.Expression.raw
import org.maplibre.android.style.expressions.Expression.stop
import org.maplibre.android.style.expressions.Expression.zoom
import org.maplibre.android.style.layers.PropertyFactory as P
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.sources.VectorSource

/** Shops, landmarks and other places from OpenStreetMap. Free to use, without a key. */
private const val PLACES_URL = "https://tiles.openfreemap.org/planet"
private const val PLACES = "places"
private val FONTS = arrayOf("Montserrat Medium", "Open Sans Bold", "Noto Sans Regular", "Noto Sans CJK JP Regular")

/** The [icon] is on a grid of 24 by 24. */
private class Kind(val id: String, val classes: List<String>, val color: String, val icon: String)

/** Worth showing from further away, as people find their way by them. */
private val LANDMARKS = listOf(
    Kind(
        "health",
        listOf("hospital"),
        "#c8372d",
        "M12 4v16M4 12h16",
    ),
    Kind(
        "ferry",
        listOf("ferry_terminal", "harbor"),
        "#2f6fb5",
        "M12 22V8M5 12H2a10 10 0 0 0 20 0h-3M12 8a3 3 0 1 0 0-6 3 3 0 0 0 0 6",
    ),
    Kind(
        "mosque",
        listOf("place_of_worship"),
        "#3b7f76",
        "M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z",
    ),
    Kind(
        "school",
        listOf("school", "college", "kindergarten", "library"),
        "#8a6a3b",
        "M21.4 10.9a1 1 0 0 0 0-1.8L12.8 5.2a2 2 0 0 0-1.7 0L2.6 9.1a1 1 0 0 0 0 1.8l8.6 3.9a2 2 0 0 0 1.7 0ZM22 10v6M6 12.5V16a6 3 0 0 0 12 0v-3.5",
    ),
    Kind(
        "park",
        listOf("park", "garden", "playground", "water_park"),
        "#3f8a4a",
        "M12 22v-6M17 14l3 3.3a1 1 0 0 1-.7 1.7H4.7a1 1 0 0 1-.7-1.7L7 14h-.3a1 1 0 0 1-.7-1.7L9 9h-.2A1 1 0 0 1 8 7.3L12 3l4 4.3a1 1 0 0 1-.8 1.7H15l3 3.3a1 1 0 0 1-.7 1.7Z",
    ),
    Kind(
        "sight",
        listOf("attraction", "museum", "monument", "castle", "art_gallery", "stadium", "cinema"),
        "#8b5aa8",
        "M12 2.5l2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.4 6.1 20.5l1.2-6.5L2.5 9.4l6.6-.9Z",
    ),
    Kind(
        "civic",
        listOf("town_hall", "police", "fire_station", "post", "cemetery"),
        "#66707a",
        "M3 22h18M6 18v-7M10 18v-7M14 18v-7M18 18v-7M12 2l8 5H4Z",
    ),
)

private val BUSINESSES = listOf(
    Kind(
        "food",
        listOf("restaurant", "fast_food"),
        "#c56a1e",
        "M3 2v7c0 1.1.9 2 2 2h4a2 2 0 0 0 2-2V2M7 2v20M21 15V2a5 5 0 0 0-5 5v6c0 1.1.9 2 2 2h3Zm0 0v7",
    ),
    Kind(
        "cafe",
        listOf("cafe", "bakery", "ice_cream"),
        "#a8692f",
        "M10 2v2M14 2v2M6 2v2M17 9v8a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4V9a1 1 0 0 1 1-1h14a4 4 0 1 1 0 8h-1",
    ),
    Kind(
        "pharmacy",
        listOf("pharmacy", "doctors", "dentist"),
        "#c8372d",
        "M12 4v16M4 12h16",
    ),
    Kind(
        "bank",
        listOf("bank", "atm"),
        "#4d7a57",
        "M3 22h18M6 18v-7M10 18v-7M14 18v-7M18 18v-7M12 2l8 5H4Z",
    ),
    Kind(
        "lodging",
        listOf("lodging"),
        "#5a64b0",
        "M2 4v16M2 8h18a2 2 0 0 1 2 2v10M2 17h20M6 8v9",
    ),
    Kind(
        "shop",
        listOf("shop", "grocery", "clothing_store", "hairdresser", "laundry", "car", "fuel", "alcohol_shop", "music", "sports_centre"),
        "#3d7ea6",
        "M16 10a4 4 0 0 1-8 0M3.1 6h17.8M3.4 5.5A2 2 0 0 0 3 6.7V20a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6.7a2 2 0 0 0-.4-1.2l-2-2.7A2 2 0 0 0 17 2H7a2 2 0 0 0-1.6.8Z",
    ),
)

/** Adds places under the layer [below]. They give way to the names of stops. */
fun addPlaces(context: Context, style: Style, below: String) {
    for (kind in LANDMARKS + BUSINESSES) style.addImage("place-${kind.id}", placeIcon(context, kind.color, kind.icon))
    style.addSource(VectorSource(PLACES, PLACES_URL))

    fun add(id: String, kinds: List<Kind>, from: Float, most: String) {
        val icons = kinds.joinToString { """${text(it.classes)}, "place-${it.id}"""" }
        val classes = text(kinds.flatMap { it.classes })
        val layer = SymbolLayer(id, PLACES)
            .withSourceLayer("poi")
            .withFilter(
                raw(
                    """["all", ["has", "name"], ["!=", $ENGLISH_NAME, ""],
                    ["in", ["get", "class"], ["literal", $classes]], ["<=", ["get", "rank"], $most]]""",
                ),
            )
            .withProperties(
                P.iconImage(raw("""["match", ["get", "class"], $icons, ""]""")),
                P.iconSize(interpolate(linear(), zoom(), stop(13, 0.75f), stop(17, 1.1f))),
                P.iconPadding(4f),
                P.symbolSortKey(get("rank")),
                P.textField(raw(ENGLISH_NAME)),
                P.textFont(FONTS),
                P.textSize(interpolate(linear(), zoom(), stop(13, 10f), stop(17, 12f))),
                P.textVariableAnchor(arrayOf("top", "left", "right")),
                P.textRadialOffset(0.95f),
                P.textJustify("auto"),
                P.textMaxWidth(8f),
                // An icon alone still helps where the name doesn't fit.
                P.textOptional(true),
                P.textColor("#868c98"),
                P.textHaloColor("#ffffff"),
                P.textHaloWidth(1.25f),
            )
        layer.minZoom = from
        style.addLayerBelow(layer, below)
    }
    add("businesses", BUSINESSES, 15.25f, """["step", ["zoom"], 15, 16, 60, 17, 10000]""")
    add("landmarks", LANDMARKS, 13f, """["step", ["zoom"], 5, 14.5, 15, 15.5, 10000]""")
}

private fun text(items: List<String>) = JsonArray(items.map(::JsonPrimitive)).toString()
