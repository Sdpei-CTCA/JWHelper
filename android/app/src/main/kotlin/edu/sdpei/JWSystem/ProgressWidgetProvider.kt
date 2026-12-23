package edu.sdpei.JWSystem

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import kotlin.math.roundToInt

class ProgressWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val gpa = widgetData.getString("gpa", "--") ?: "--"
        val majorExtra = widgetData.getString("major_extra_credits", "--") ?: "--"
        val earned = widgetData.getString("earned_credits", "--") ?: "--"
        val required = widgetData.getString("required_credits", "--") ?: "--"

        val earnedNum = earned.toDoubleOrNull()
        val requiredNum = required.toDoubleOrNull()
        val progressPercent = if (earnedNum != null && requiredNum != null && requiredNum > 0.0) {
            ((earnedNum / requiredNum) * 100.0).roundToInt().coerceIn(0, 100)
        } else {
            0
        }
        val percentLabel = if (earnedNum != null && requiredNum != null && requiredNum > 0.0) {
            "已完成 $progressPercent%"
        } else {
            "完成 --"
        }

        val pendingIntent = HomeWidgetLaunchIntent.getActivity(
            context,
            MainActivity::class.java,
            Uri.parse("jwhelper://progress?homeWidget=1"),
        )

        val views = RemoteViews(context.packageName, R.layout.widget_progress).apply {
            setTextViewText(R.id.tv_gpa, gpa)
            setTextViewText(R.id.tv_major_extra, majorExtra)
            setTextViewText(R.id.tv_earned, earned)
            setTextViewText(R.id.tv_required, required)
            setTextViewText(R.id.tv_progress_percent, percentLabel)
            setProgressBar(R.id.pb_credits, 100, progressPercent, false)
            setOnClickPendingIntent(android.R.id.background, pendingIntent)
        }

        appWidgetIds.forEach { widgetId ->
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
