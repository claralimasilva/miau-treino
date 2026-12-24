package com.clara.miautreino

import java.time.LocalDate
import java.time.LocalTime
import java.util.Calendar
import java.time.ZonedDateTime

internal fun workoutPlanEffectiveDay(
    now: ZonedDateTime, previousMinute: Int?, minute: Int?,
    previousDays: Set<Int>, days: Set<Int>,
    hasTomorrowRevision: Boolean = false,
): LocalDate {
    val current = now.hour * 60 + now.minute
    val day = now.toLocalDate()
    val weekday = day.dayOfWeek.value
    return if (hasTomorrowRevision || weekday in previousDays && (previousMinute ?: 1440) <= current ||
        weekday in days && (minute ?: 1440) <= current) {
        day.plusDays(1)
    } else {
        day
    }
}

internal const val WORKOUT_REMINDER_HOUR = 3_600_000L

internal fun nextWorkoutReminderAt(
    now: Calendar,
    minuteOfDay: Int,
    days: Set<Int> = (1..7).toSet(),
    skip: (LocalDate) -> Boolean = { false },
): Long {
    require(days.isNotEmpty() && days.all { it in 1..7 })
    val current = now.toInstant().atZone(now.timeZone.toZoneId())
    var day = current.toLocalDate()
    val time = LocalTime.of(minuteOfDay / 60, minuteOfDay % 60)
    while (true) {
        val workout = day.atTime(time).atZone(current.zone)
        val deadline = workout.toInstant().toEpochMilli() - WORKOUT_REMINDER_HOUR
        if (deadline > now.timeInMillis && day.dayOfWeek.value in days && !skip(day)) return deadline
        day = day.plusDays(1)
    }
}


// A correction is final for an old action. An already-corrected action must
// not dismiss a newer notice for that date. Only duplicate absences may dismiss.
internal fun applyWorkoutSkip(
    previous: Boolean?,
    save: () -> Unit,
    dismiss: () -> Unit,
    confirm: () -> Unit,
) {
    if (previous == false) return
    if (previous == null) save()
    dismiss()
    if (previous == null) confirm()
}
