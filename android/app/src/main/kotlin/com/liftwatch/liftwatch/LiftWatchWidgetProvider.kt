package com.liftwatch.liftwatch

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Color
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Home-screen (and, where Android allows it, lock-screen) widget.
 *
 * The Flutter side (lib/lockscreen/widget_bridge.dart) writes a
 * WidgetSnapshot into home_widget's SharedPreferences and calls
 * HomeWidget.updateWidget(androidName = "LiftWatchWidgetProvider").
 */
class LiftWatchWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            appWidgetManager.updateAppWidget(widgetId, buildViews(context, widgetData))
        }
    }

    private fun buildViews(context: Context, data: SharedPreferences): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.liftwatch_widget)
        val lifter = data.getString("lifter_name", null)

        if (lifter.isNullOrEmpty()) {
            views.setTextViewText(R.id.widget_out, "–")
            views.setTextViewText(R.id.widget_out_label, "")
            views.setTextViewText(R.id.widget_lifter, "LiftWatch")
            views.setTextViewText(R.id.widget_next, "Open the app and pick your lifter")
            views.setViewVisibility(R.id.widget_now_row, View.GONE)
            views.setViewVisibility(R.id.widget_need, View.GONE)
        } else {
            val out = (data.all["lifters_out"] as? Number)?.toInt() ?: -1
            val estimated = data.getBoolean("estimated", false)
            val (big, label) = when {
                out < 0 -> "✓" to "DONE"
                out == 0 -> "UP" to "LIFTING"
                out == 1 -> "1" to "ON DECK"
                out == 2 -> "2" to "IN THE HOLE"
                else -> "${if (estimated) "~" else ""}$out" to "OUT"
            }
            views.setTextViewText(R.id.widget_out, big)
            views.setTextViewText(R.id.widget_out_label, label)
            views.setTextColor(R.id.widget_out, outColor(out))
            views.setTextColor(R.id.widget_out_label, outColor(out))
            views.setTextViewText(R.id.widget_lifter, lifter)
            val wait = data.getString("wait_label", "") ?: ""
            val next = data.getString("next_label", "") ?: ""
            views.setTextViewText(R.id.widget_next, if (wait.isEmpty()) next else "$next · $wait")

            val nowName = data.getString("now_name", "") ?: ""
            val nowLabel = data.getString("now_label", "") ?: ""
            views.setViewVisibility(R.id.widget_now_row, if (nowName.isEmpty()) View.GONE else View.VISIBLE)
            views.setTextViewText(R.id.widget_now, "Now: $nowName  $nowLabel")
            val lights = data.getString("lights", "---") ?: "---"
            listOf(R.id.widget_light_left, R.id.widget_light_head, R.id.widget_light_right)
                .forEachIndexed { i, id -> views.setTextColor(id, lightColor(lights.getOrNull(i))) }

            val need = data.getString("need_label", "") ?: ""
            views.setViewVisibility(R.id.widget_need, if (need.isEmpty()) View.GONE else View.VISIBLE)
            views.setTextViewText(R.id.widget_need, need)
        }

        views.setOnClickPendingIntent(
            R.id.widget_root,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
        )
        return views
    }

    private fun outColor(out: Int): Int = when {
        out < 0 -> Color.parseColor("#666C82")
        out == 0 -> Color.parseColor("#3DDC97")
        out == 1 -> Color.parseColor("#FFD23F")
        out == 2 -> Color.parseColor("#FF9F43")
        else -> Color.parseColor("#3DDBFF")
    }

    private fun lightColor(c: Char?): Int = when (c) {
        'W' -> Color.WHITE
        'R' -> Color.parseColor("#FF3B30")
        else -> Color.parseColor("#33FFFFFF")
    }
}
