package edu.sdpei.JWSystem

import android.content.Context
import android.content.SharedPreferences
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

object ScheduleWidgetDayResolver {
    data class ResolvedDay(
        val displayDate: Calendar,
        val week: Int,
        val items: List<JSONObject>,
    )

    private fun newIsoFormatter(): SimpleDateFormat =
        SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
            isLenient = false
        }

    fun refreshIfNeeded(context: Context, prefs: SharedPreferences): Boolean {
        if ((prefs.getString("widget_display_mode", "schedule") ?: "schedule") != "schedule") {
            return false
        }

        val now = Calendar.getInstance()
        val savedDate = parseIsoDate(prefs.getString("schedule_date_iso", null)) ?: return false
        if (isSameDay(savedDate, now)) {
            return false
        }

        val resolved = resolveDayFromCache(prefs, now) ?: return false

        val formatter = newIsoFormatter()
        val array = JSONArray()
        resolved.items.forEach { array.put(it) }
        prefs.edit()
            .putString("today_schedule", array.toString())
            .putString(
                "today_date",
                "${resolved.displayDate.get(Calendar.MONTH) + 1}月${resolved.displayDate.get(Calendar.DAY_OF_MONTH)}日",
            )
            .putString("schedule_date_iso", formatter.format(resolved.displayDate.time))
            .putString("widget_current_week", resolved.week.toString())
            .putString("current_week", "第${resolved.week}周")
            .putString("widget_week_anchor_date", formatter.format(resolved.displayDate.time))
            .apply()
        return true
    }

    /** 从本地 `week_schedule` 缓存解析任意目标日期（今天/明天）的课程与周次。 */
    fun resolveDayFromCache(
        prefs: SharedPreferences,
        targetDate: Calendar,
    ): ResolvedDay? {
        val weekJson = prefs.getString("week_schedule", null) ?: return null
        val allItems = parseItems(weekJson)
        if (allItems.isEmpty()) return null

        val savedDate = parseIsoDate(prefs.getString("schedule_date_iso", null))
        val anchorWeek = prefs.getString("widget_current_week", "0")?.toIntOrNull() ?: 0
        val anchorDate = parseIsoDate(prefs.getString("widget_week_anchor_date", null))
            ?: savedDate
            ?: targetDate
        val startDay = prefs.getString("schedule_start_day", null)

        val week = resolveWeek(
            targetDate = targetDate,
            anchorWeek = anchorWeek,
            anchorDate = anchorDate,
            startDay = startDay,
        )
        val dayIndex = calendarToDayIndex(targetDate)
        val items = itemsForDay(allItems, dayIndex, week)
        val displayDate = (targetDate.clone() as Calendar).apply { normalizeDay(this) }
        return ResolvedDay(displayDate = displayDate, week = week, items = items)
    }

    private fun parseItems(weekJson: String): List<JSONObject> {
        return try {
            val array = JSONArray(weekJson)
            buildList(array.length()) {
                for (i in 0 until array.length()) {
                    add(array.getJSONObject(i))
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun itemsForDay(
        allItems: List<JSONObject>,
        dayIndex: Int,
        currentWeek: Int,
    ): List<JSONObject> {
        return allItems.filter { item ->
            item.optInt("dayIndex") == dayIndex && isInCurrentWeek(item, currentWeek)
        }.sortedBy { it.optInt("startUnit") }
    }

    /** 完整支持 `weeks` 明确周次数组（单双周/调课/自定义周）与 `weekStart..weekEnd` 区间。 */
    private fun isInCurrentWeek(item: JSONObject, currentWeek: Int): Boolean {
        if (currentWeek <= 0) return true
        val weeksArray = item.optJSONArray("weeks")
        if (weeksArray != null) {
            for (i in 0 until weeksArray.length()) {
                if (weeksArray.optInt(i) == currentWeek) return true
            }
            return false
        }
        val weekStart = item.optInt("weekStart", 0)
        val weekEnd = item.optInt("weekEnd", 0)
        if (weekStart > 0 && weekEnd > 0) {
            return currentWeek in weekStart..weekEnd
        }
        return true
    }

    private fun resolveWeek(
        targetDate: Calendar,
        anchorWeek: Int,
        anchorDate: Calendar,
        startDay: String?,
    ): Int {
        weekFromStartDay(startDay, targetDate)?.let { return it }
        return resolveWeekForDate(anchorWeek, anchorDate, targetDate)
    }

    private fun weekFromStartDay(startDay: String?, targetDate: Calendar): Int? {
        if (startDay.isNullOrBlank()) return null
        return try {
            val start = newIsoFormatter().parse(startDay) ?: return null
            val startCal = Calendar.getInstance().apply {
                time = start
                normalizeDay(this)
            }
            val targetDay = (targetDate.clone() as Calendar).apply { normalizeDay(this) }
            val diffDays = ((targetDay.timeInMillis - startCal.timeInMillis) / (24L * 60L * 60L * 1000L)).toInt()
            if (diffDays < 0) 1 else diffDays / 7 + 1
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveWeekForDate(anchorWeek: Int, anchorDate: Calendar, targetDate: Calendar): Int {
        if (anchorWeek <= 0) return anchorWeek
        if (isSameDay(anchorDate, targetDate)) return anchorWeek

        val anchorDay = (anchorDate.clone() as Calendar).apply { normalizeDay(this) }
        val targetDay = (targetDate.clone() as Calendar).apply { normalizeDay(this) }
        val diffMillis = targetDay.timeInMillis - anchorDay.timeInMillis
        val diffDays = (diffMillis / (24L * 60L * 60L * 1000L)).toInt()
        if (diffDays <= 0) return anchorWeek

        // 跨越周一边界时自动进周（例如周日切到下周一）
        val anchorDayIdx = calendarToDayIndex(anchorDay)
        return anchorWeek + (anchorDayIdx + diffDays) / 7
    }

    private fun calendarToDayIndex(cal: Calendar): Int {
        return when (cal.get(Calendar.DAY_OF_WEEK)) {
            Calendar.SUNDAY -> 6
            else -> cal.get(Calendar.DAY_OF_WEEK) - 2
        }
    }

    fun parseIsoDate(raw: String?): Calendar? {
        if (raw.isNullOrBlank()) return null
        return try {
            val date = newIsoFormatter().parse(raw) ?: return null
            Calendar.getInstance().apply { time = date }
        } catch (_: Exception) {
            null
        }
    }

    fun isSameDay(left: Calendar, right: Calendar): Boolean {
        return left.get(Calendar.YEAR) == right.get(Calendar.YEAR) &&
            left.get(Calendar.DAY_OF_YEAR) == right.get(Calendar.DAY_OF_YEAR)
    }

    private fun normalizeDay(cal: Calendar) {
        cal.set(Calendar.HOUR_OF_DAY, 0)
        cal.set(Calendar.MINUTE, 0)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
    }

    fun prefs(context: Context): SharedPreferences = HomeWidgetPlugin.getData(context)
}
