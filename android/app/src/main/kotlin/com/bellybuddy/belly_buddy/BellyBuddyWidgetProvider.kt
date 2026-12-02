package com.bellybuddy.belly_buddy

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import java.util.Calendar
import java.util.Locale

/**
 * The 2×2 home-screen widget: the Buddy by time and streak, the flame with
 * the count, „+" opens „Eintragen", the rest opens Home. Reads what the app
 * stored (lib/services/home_widget/home_widget_data.dart) and applies the
 * same rules as widgetLitAt / widgetStreakAt / widgetBuddyAt there.
 */
class BellyBuddyWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val now = Calendar.getInstance()
        val facts = Facts.load(widgetData)
        val today = dayKey(now)
        val yesterday = dayKey((now.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, -1) })
        val lit = facts.countedDay == today
        val streak = if (facts.countedDay == today || facts.countedDay == yesterday) facts.streak else 0
        val buddy = WidgetBuddy.at(lit, minuteOf(now), facts)

        val views = RemoteViews(context.packageName, R.layout.belly_buddy_widget).apply {
            setImageViewResource(R.id.widget_buddy, buddy.drawable)
            setContentDescription(R.id.widget_buddy, context.getString(buddy.label))
            setInt(
                R.id.widget_flame,
                "setColorFilter",
                context.getColor(if (lit) R.color.widget_flame_lit else R.color.widget_flame_ember),
            )
            setTextViewText(R.id.widget_streak, streak.toString())
            setContentDescription(
                R.id.widget_streak_row,
                context.resources.getQuantityString(R.plurals.widget_streak_days, streak, streak),
            )
            setOnClickPendingIntent(R.id.widget_root, openApp(context, HOME_URI))
            setOnClickPendingIntent(R.id.widget_plus, openApp(context, LOG_URI))
        }
        appWidgetManager.updateAppWidget(appWidgetIds, views)
        scheduleNextChange(context, nextChange(facts, now))
    }

    /** A VIEW intent for [uri] to the app: Flutter hands it to the router. */
    private fun openApp(context: Context, uri: String): PendingIntent = PendingIntent.getActivity(
        context,
        uri.hashCode(),
        Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.parse(uri)),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    /** The last widget is gone: no more redraws. */
    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        context.getSystemService(AlarmManager::class.java)?.cancel(redraw(context))
    }

    /** Redraws every widget of this provider at [at] (inexact: no alarm permission needed). */
    private fun scheduleNextChange(context: Context, at: Calendar) {
        context.getSystemService(AlarmManager::class.java)?.set(AlarmManager.RTC, at.timeInMillis, redraw(context))
    }

    /** The update broadcast for all of this provider's widgets (the ids as of now). */
    private fun redraw(context: Context): PendingIntent {
        val ids = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, BellyBuddyWidgetProvider::class.java))
        val intent = Intent(context, BellyBuddyWidgetProvider::class.java)
            .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        return PendingIntent.getBroadcast(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** What the app stored; the keys mirror HomeWidgetData's store keys. */
    data class Facts(val streak: Int, val countedDay: String?, val awakeFrom: Int, val nightFrom: Int) {
        companion object {
            fun load(prefs: SharedPreferences) = Facts(
                streak = prefs.getInt("streak", 0),
                countedDay = prefs.getString("countedDay", null)?.takeIf { it.isNotEmpty() },
                awakeFrom = prefs.getInt("awakeFrom", 600),
                nightFrom = prefs.getInt("nightFrom", 1320),
            )
        }
    }

    enum class WidgetBuddy(val drawable: Int, val label: Int) {
        HUNGRY(R.drawable.widget_buddy_hungry, R.string.widget_buddy_hungry),
        CONTENT(R.drawable.widget_buddy_content, R.string.widget_buddy_content),
        ASLEEP(R.drawable.widget_buddy_asleep, R.string.widget_buddy_asleep);

        companion object {
            fun at(lit: Boolean, minute: Int, facts: Facts) = when {
                lit -> CONTENT
                minute >= facts.awakeFrom && minute < facts.nightFrom -> HUNGRY
                else -> ASLEEP
            }
        }
    }

    companion object {
        const val HOME_URI = "bellybuddy://widget/home"
        const val LOG_URI = "bellybuddy://widget/log"

        private fun minuteOf(c: Calendar) = c.get(Calendar.HOUR_OF_DAY) * 60 + c.get(Calendar.MINUTE)

        private fun dayKey(c: Calendar) = String.format(
            Locale.ROOT,
            "%04d-%02d-%02d",
            c.get(Calendar.YEAR),
            c.get(Calendar.MONTH) + 1,
            c.get(Calendar.DAY_OF_MONTH),
        )

        /**
         * The first of today's wake-up or night mark after [now], else tomorrow
         * 00:00 — set on the wall clock (a DST day is 23 or 25 hours long) and
         * never at or before [now], so the alarm can't fire in a loop.
         */
        fun nextChange(facts: Facts, now: Calendar): Calendar {
            fun at(dayOffset: Int, minute: Int) = (now.clone() as Calendar).apply {
                add(Calendar.DAY_OF_MONTH, dayOffset)
                set(Calendar.HOUR_OF_DAY, minute / 60)
                set(Calendar.MINUTE, minute % 60)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val next = listOf(facts.awakeFrom, facts.nightFrom).sorted()
                .map { at(0, it) }
                .firstOrNull { it.after(now) }
                ?: at(1, 0)
            val earliest = (now.clone() as Calendar).apply { add(Calendar.MINUTE, 1) }
            return if (next.after(earliest)) next else earliest
        }
    }
}
