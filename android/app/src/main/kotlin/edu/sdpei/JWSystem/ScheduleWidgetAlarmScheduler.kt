package edu.sdpei.JWSystem

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import org.json.JSONArray
import java.util.Calendar

/**
 * 省电单链闹钟调度器：
 * 只根据今日实际课程计算「下一次状态切换时刻」（开课切换上课中 / 下课切换下一节 / 次日零点切天），
 * 仅注册 1 条精确闹钟并在触发后接力下一条，避免无课节次空唤醒 CPU。
 */
object ScheduleWidgetAlarmScheduler {
    fun actionRefresh(context: Context): String =
        "${context.packageName}.action.SCHEDULE_WIDGET_REFRESH"

    private const val REQUEST_CODE_NEXT = 9100
    private const val LEGACY_MAX_ALARMS = 24

    fun schedule(context: Context, prefs: SharedPreferences) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return

        if ((prefs.getString("widget_display_mode", "schedule") ?: "schedule") != "schedule") {
            cancelAll(context)
            return
        }

        val nextTriggerAt = resolveNextTriggerMillis(prefs)
        val pendingIntent = refreshPendingIntent(context, REQUEST_CODE_NEXT)
        alarmManager.cancel(pendingIntent)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    nextTriggerAt,
                    pendingIntent,
                )
            } else {
                alarmManager.setExact(AlarmManager.RTC_WAKEUP, nextTriggerAt, pendingIntent)
            }
        } catch (_: SecurityException) {
            prefs.edit().putBoolean("widget_exact_alarm_denied", true).apply()
            alarmManager.set(AlarmManager.RTC_WAKEUP, nextTriggerAt, pendingIntent)
        }
    }

    fun cancelAll(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        for (index in 0 until LEGACY_MAX_ALARMS) {
            val pendingIntent = refreshPendingIntent(context, REQUEST_CODE_NEXT + index)
            alarmManager.cancel(pendingIntent)
            pendingIntent.cancel()
        }
    }

    fun refreshPendingIntent(context: Context, requestCode: Int = REQUEST_CODE_NEXT): PendingIntent {
        val intent = Intent(context, ScheduleWidgetRefreshReceiver::class.java).apply {
            action = actionRefresh(context)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(context, requestCode, intent, flags)
    }

    private fun resolveNextTriggerMillis(prefs: SharedPreferences): Long {
        val nowCal = Calendar.getInstance()
        val nowMillis = nowCal.timeInMillis
        val campus = prefs.getString("widget_campus", "济南") ?: "济南"
        val midnight = ScheduleWidgetTimeTable.nextMidnightMillis(nowCal)
        val savedDate = ScheduleWidgetDayResolver.parseIsoDate(prefs.getString("schedule_date_iso", null))

        // 仅当缓存对应今天时，才按今日真实课表计算开课/下课切换点；否则直接等跨天刷新。
        if (savedDate != null && !ScheduleWidgetDayResolver.isSameDay(savedDate, nowCal)) {
            return midnight
        }

        val transitions = mutableListOf<Long>()
        val jsonString = prefs.getString("today_schedule", "[]") ?: "[]"
        try {
            val array = JSONArray(jsonString)
            for (i in 0 until array.length()) {
                val obj = array.getJSONObject(i)
                val startUnit = obj.optInt("startUnit", 0)
                val endUnit = obj.optInt("endUnit", 0)

                ScheduleWidgetTimeTable.periodStartMinutes(startUnit, campus)?.let { startMin ->
                    val startMillis = millisToday(nowCal, startMin)
                    if (startMillis > nowMillis + 1_000L) {
                        transitions.add(startMillis)
                    }
                    // 课前 30 分钟内进入倒计时显示时顺带刷新一次
                    val preMillis = startMillis - 30 * 60 * 1000L
                    if (preMillis > nowMillis + 1_000L) {
                        transitions.add(preMillis)
                    }
                }
                ScheduleWidgetTimeTable.periodEndMillisToday(endUnit, campus, nowCal)?.let { endMillis ->
                    if (endMillis > nowMillis + 1_000L) {
                        transitions.add(endMillis)
                    }
                }
            }
        } catch (_: Exception) {
            // Fall back to midnight transition.
        }

        transitions.add(midnight)
        return transitions.minOrNull() ?: midnight
    }

    private fun millisToday(now: Calendar, minutesFromMidnight: Int): Long {
        val trigger = now.clone() as Calendar
        trigger.set(Calendar.HOUR_OF_DAY, minutesFromMidnight / 60)
        trigger.set(Calendar.MINUTE, minutesFromMidnight % 60)
        trigger.set(Calendar.SECOND, 5)
        trigger.set(Calendar.MILLISECOND, 0)
        return trigger.timeInMillis
    }
}
