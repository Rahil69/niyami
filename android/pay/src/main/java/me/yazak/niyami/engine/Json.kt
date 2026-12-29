package me.yazak.niyami.engine

import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import java.math.BigDecimal

// Lets the engine's blobs be walked the way its own JS does:
// `business["Search"]["tripType"].string`. Every step is null-safe.

fun parseJson(text: String): JsonElement? = try {
    Json.parseToJsonElement(text)
} catch (_: SerializationException) {
    null
}

operator fun JsonElement?.get(key: String): JsonElement? = (this as? JsonObject)?.get(key)

operator fun JsonElement?.get(index: Int): JsonElement? = (this as? JsonArray)?.getOrNull(index)

private val JsonElement?.primitive: JsonPrimitive?
    get() = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }

/** The value, only if it is a JSON string. */
val JsonElement?.string: String? get() = primitive?.takeIf { it.isString }?.content

/** The value, only if it is a JSON number. */
val JsonElement?.number: Double? get() = primitive?.takeIf { !it.isString }?.doubleOrNull

val JsonElement?.int: Int? get() = number?.toInt()

val JsonElement?.bool: Boolean? get() = primitive?.takeIf { !it.isString }?.booleanOrNull

val JsonElement?.array: List<JsonElement>? get() = this as? JsonArray

val JsonElement?.obj: Map<String, JsonElement>? get() = this as? JsonObject

/** True for a missing value as well as a JSON null. */
val JsonElement?.isNull: Boolean get() = this == null || this is JsonNull

/** Any scalar as text; engine ids and amounts arrive as either strings or numbers. */
val JsonElement?.text: String?
    get() {
        val value = primitive ?: return null
        if (value.isString || value.booleanOrNull != null) return value.content
        val number = value.content.toBigDecimalOrNull() ?: return null
        // 12.0 and 1.2e1 are the id "12".
        return if (number.isWhole()) number.toBigInteger().toString() else number.toPlainString()
    }

private fun BigDecimal.isWhole() = signum() == 0 || stripTrailingZeros().scale() <= 0

/** A flat object as form fields; nested values are dropped. */
val JsonElement?.textMap: Map<String, String>?
    get() = obj?.let { map ->
        buildMap { for ((key, value) in map) value.text?.let { put(key, it) } }
    }
