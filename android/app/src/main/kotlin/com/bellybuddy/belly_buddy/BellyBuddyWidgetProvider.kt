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
        val look = Look.of(widgetData, now)
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.belly_buddy_widget)
            views.setImageViewResource(R.id.widget_buddy, look.buddyDrawable)
            views.setContentDescription(R.id.widget_buddy, context.getString(look.buddyLabel))
            views.setInt(
                R.id.widget_flame,
                "setColorFilter",
                context.getColor(if (look.lit) R.color.widget_flame_lit else R.color.widget_flame_ember),
            )
            views.setTextViewText(R.id.widget_streak, look.streak.toString())
            views.setContentDescription(
                R.id.widget_streak_row,
                context.resources.getQuantityString(R.plurals.widget_streak_days, look.streak, look.streak),
            )
            views.setOnClickPendingIntent(
                R.id.widget_root,
                openApp(context, HOME_URI),
            )
            views.setOnClickPendingIntent(
                R.id.widget_plus,
                openApp(context, LOG_URI),
            )
            appWidgetManager.updateAppWidget(id, views)
        }
        scheduleNextChange(context, look.facts, now)
    }

    /** A VIEW intent for [uri] to the app: Flutter hands it to the router. */
    private fun openApp(context: Context, uri: String): PendingIntent = PendingIntent.getActivity(
        context,
        uri.hashCode(),
        Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.parse(uri)),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    /** Redraws at the next wake-up, night or midnight (inexact: no permission needed). */
    private fun scheduleNextChange(context: Context, facts: Facts, now: Calendar) {
        val next = nextChange(facts, now)
        val ids = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, BellyBuddyWidgetProvider::class.java))
        val intent = Intent(context, BellyBuddyWidgetProvider::class.java)
            .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        val pending = PendingIntent.getBroadcast(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        context.getSystemService(AlarmManager::class.java)
            ?.set(AlarmManager.RTC, next.timeInMillis, pending)
    }

    data class Facts(val streak: Int, val countedDay: String?, val awakeFrom: Int, val nightFrom: Int)

    data class Look(
        val facts: Facts,
        val lit: Boolean,
        val streak: Int,
        val buddyDrawable: Int,
        val buddyLabel: Int,
    ) {
        companion object {
            fun of(prefs: SharedPreferences, now: Calendar): Look {
                val all = prefs.all
                val day = all["countedDay"] as? String
                val facts = Facts(
                    streak = (all["streak"] as? Number)?.toInt() ?: 0,
                    countedDay = if (day.isNullOrEmpty()) null else day,
                    awakeFrom = (all["awakeFrom"] as? Number)?.toInt() ?: 600,
                    nightFrom = (all["nightFrom"] as? Number)?.toInt() ?: 1320,
                )
                val today = key(now)
                val yesterday = key((now.clone() as Calendar).apply { add(Calendar.DAY_OF_MONTH, -1) })
                val lit = facts.countedDay == today
                val streak = if (facts.countedDay == today || facts.countedDay == yesterday) facts.streak else 0
                val minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
                val (drawable, label) = when {
                    lit -> R.drawable.widget_buddy_content to R.string.widget_buddy_content
                    minute >= facts.awakeFrom && minute < facts.nightFrom ->
                        R.drawable.widget_buddy_hungry to R.string.widget_buddy_hungry
                    else -> R.drawable.widget_buddy_asleep to R.string.widget_buddy_asleep
                }
                return Look(facts, lit, streak, drawable, label)
            }

            private fun key(c: Calendar) = String.format(
                Locale.ROOT,
                "%04d-%02d-%02d",
                c.get(Calendar.YEAR),
                c.get(Calendar.MONTH) + 1,
                c.get(Calendar.DAY_OF_MONTH),
            )
        }
    }

    companion object {
        const val HOME_URI = "bellybuddy://widget/home"
        const val LOG_URI = "bellybuddy://widget/log"

        /** The first of today's/tomorrow's wake-up, night or midnight after [now]. */
        fun nextChange(facts: Facts, now: Calendar): Calendar {
            val midnight = (now.clone() as Calendar).apply {
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            return listOf(0, 1).flatMap { dayOffset ->
                listOf(0, facts.awakeFrom, facts.nightFrom).map { minute ->
                    (midnight.clone() as Calendar).apply {
                        add(Calendar.DAY_OF_MONTH, dayOffset)
                        add(Calendar.MINUTE, minute)
                    }
                }
            }.filter { it.after(now) }.minByOrNull { it.timeInMillis }!!
        }
    }
}
