package me.yazak.niyami.rtl

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.format.TextStyle
import java.util.Locale
import me.yazak.niyami.rtl.R
import me.yazak.niyami.rtl.domain.FerryTrip
import me.yazak.niyami.rtl.domain.Now
import me.yazak.niyami.rtl.domain.PassengerProblem
import me.yazak.niyami.rtl.domain.PassengerProblem.Kind
import me.yazak.niyami.rtl.domain.Reason
import me.yazak.niyami.rtl.domain.Sailing
import me.yazak.niyami.rtl.domain.TransportError
import me.yazak.niyami.rtl.domain.WEEK
import me.yazak.niyami.rtl.domain.runningDays

// Puts what the domain says into words. The words themselves are in strings.xml.

/** The language of the words, so that dates are never in another one. */
@Composable
private fun locale(): Locale = Locale.forLanguageTag(stringResource(R.string.language))

@Composable
fun DayOfWeek.shortName(): String = getDisplayName(TextStyle.SHORT, locale())

@Composable
fun DayOfWeek.longName(): String = getDisplayName(TextStyle.FULL, locale())

@Composable
fun formatDate(date: LocalDate): String = date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(locale()))

@Composable
fun waitText(wait: Int): String = when {
    wait == 0 -> stringResource(R.string.now)
    wait < 60 -> stringResource(R.string.minutes, wait)
    wait % 60 == 0 -> stringResource(R.string.hours, wait / 60)
    else -> stringResource(R.string.hours_minutes, wait / 60, wait % 60)
}

/** How long until it leaves, or which day. */
@Composable
fun Sailing.whenText(now: Now): String = when (daysAhead) {
    0 -> waitText(wait(now))
    1 -> stringResource(R.string.tomorrow)
    else -> date.dayOfWeek.shortName()
}

@Composable
fun daysText(trips: List<FerryTrip>): String {
    val running = runningDays(trips)
    return when (running.size) {
        7 -> stringResource(R.string.every_day)
        6 -> stringResource(R.string.every_day_except, (WEEK - running.toSet()).first().longName())
        else -> running.map { it.shortName() }.joinToString()
    }
}

@Composable
fun TransportError.text(): String = when (reason) {
    Reason.OFFLINE -> stringResource(R.string.error_offline)
    Reason.UNEXPECTED -> stringResource(R.string.error_unexpected)
    Reason.NO_ROUTE -> stringResource(R.string.error_no_route)
    Reason.NO_STOP -> stringResource(R.string.error_no_stop)
    Reason.NOT_SOLD -> stringResource(R.string.error_not_sold)
    Reason.TICKET_COUNT -> stringResource(R.string.error_ticket_count, most ?: 1)
    Reason.EMAIL -> stringResource(R.string.error_email)
    Reason.JOURNEY -> stringResource(R.string.error_journey)
    Reason.TIMETABLE -> stringResource(R.string.error_timetable)
    Reason.PASSENGERS -> stringResource(R.string.error_passengers)
    Reason.SEATS_TAKEN -> stringResource(R.string.error_seats_taken)
    Reason.NO_WEB_PAGE -> stringResource(R.string.error_no_webview)
}

@Composable
fun PassengerProblem.text(): String = when (kind) {
    Kind.ID_NOT_VALID -> stringResource(R.string.problem_id_not_valid)
    Kind.NAME_NOT_ON_ID -> stringResource(R.string.problem_name_not_on_id)
    Kind.WRONG_BIRTH_DATE -> stringResource(R.string.problem_wrong_birth_date)
    Kind.ADDRESS -> stringResource(R.string.problem_address)
    Kind.OTHER_AGE -> stringResource(R.string.problem_other_age)
    Kind.REFUSED -> stringResource(R.string.problem_refused)
    Kind.NAME_LETTERS -> stringResource(R.string.problem_name_letters)
    Kind.ID_FORMAT ->
        if (detail == null) stringResource(R.string.problem_id_format) else stringResource(R.string.problem_id_format_of, detail.orEmpty())
    Kind.SAME_ID -> stringResource(R.string.problem_same_id, detail.orEmpty())
    Kind.NO_BIRTH_DATE -> stringResource(R.string.problem_no_birth_date)
    Kind.TOO_OLD -> stringResource(R.string.problem_too_old, detail.orEmpty())
}
