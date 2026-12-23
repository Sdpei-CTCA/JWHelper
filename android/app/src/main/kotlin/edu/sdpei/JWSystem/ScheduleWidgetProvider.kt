package edu.sdpei.JWSystem

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

class ScheduleWidgetProvider : HomeWidgetProvider() {

    private data class ExamItem(
        val courseName: String,
        val time: String,
        val location: String,
    )

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        ScheduleWidgetDayResolver.refreshIfNeeded(context, widgetData)
        updateWidgets(context, appWidgetManager, appWidgetIds, widgetData)
        ScheduleWidgetAlarmScheduler.schedule(context, widgetData)
    }

    override fun onEnabled(context: Context) {
        val prefs = ScheduleWidgetDayResolver.prefs(context)
        ScheduleWidgetAlarmScheduler.schedule(context, prefs)
    }

    override fun onDisabled(context: Context) {
        ScheduleWidgetAlarmScheduler.cancelAll(context)
    }

    companion object {
        private val weekDayLabels = arrayOf("", "周日", "周一", "周二", "周三", "周四", "周五", "周六")

        fun updateWidgets(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetIds: IntArray,
            widgetData: SharedPreferences,
        ) {
            val views = buildRemoteViews(context, widgetData)
            appWidgetIds.forEach { widgetId ->
                appWidgetManager.updateAppWidget(widgetId, views)
            }
        }

        private fun buildRemoteViews(context: Context, widgetData: SharedPreferences): RemoteViews {
            val campus = widgetData.getString("widget_campus", "济南") ?: "济南"
            return RemoteViews(context.packageName, R.layout.widget_schedule).apply {
                setOnClickPendingIntent(
                    R.id.iv_refresh,
                    ScheduleWidgetAlarmScheduler.refreshPendingIntent(context, 9199),
                )

                val displayMode = widgetData.getString("widget_display_mode", "schedule") ?: "schedule"
                val exams = parseUpcomingExams(widgetData.getString("upcoming_exams", "[]"))

                if (displayMode == "exam" && exams.isNotEmpty()) {
                    setTextViewText(R.id.tv_date_num, "考试周")
                    setViewVisibility(R.id.tv_weekday, View.GONE)
                    setViewVisibility(R.id.tv_week_badge, View.VISIBLE)
                    setTextViewText(R.id.tv_week_badge, "共${exams.size}场")
                    setTextViewText(R.id.tv_summary_badge, "祝考试顺利")
                    setCurCardStyle(this, isLive = false)
                    setTextViewText(R.id.tv_cur_label, "即将考试")
                    setTextViewText(R.id.tv_next_label, "下一场")
                    bindExamColumn(this, exams.getOrNull(0), R.id.tv_cur_name, R.id.tv_cur_info, R.id.tv_cur_time, "无考试")
                    bindExamColumn(this, exams.getOrNull(1), R.id.tv_next_name, R.id.tv_next_info, R.id.tv_next_time, "无更多考试")
                    setDeepLink(this, context, "exam")
                    return@apply
                }

                val nowCal = Calendar.getInstance()
                val nowMinutes = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
                val scheduleCal = ScheduleWidgetDayResolver.parseIsoDate(
                    widgetData.getString("schedule_date_iso", null),
                ) ?: nowCal
                val date = widgetData.getString(
                    "today_date",
                    "${scheduleCal.get(Calendar.MONTH) + 1}月${scheduleCal.get(Calendar.DAY_OF_MONTH)}日",
                ) ?: "1月1日"
                val weekLabel = widgetData.getString("current_week", "") ?: ""
                val jsonString = widgetData.getString("today_schedule", "[]")
                val isDisplayToday = ScheduleWidgetDayResolver.isSameDay(scheduleCal, nowCal)

                val dateNum = date.replace("月", ".").replace("日", "")
                val weekDayStr = weekDayLabels[scheduleCal.get(Calendar.DAY_OF_WEEK)]

                setViewVisibility(R.id.tv_weekday, View.VISIBLE)
                setTextViewText(R.id.tv_date_num, dateNum)
                setTextViewText(R.id.tv_weekday, weekDayStr)
                if (weekLabel.isNotBlank()) {
                    setViewVisibility(R.id.tv_week_badge, View.VISIBLE)
                    setTextViewText(R.id.tv_week_badge, weekLabel)
                } else {
                    setViewVisibility(R.id.tv_week_badge, View.GONE)
                }
                setDeepLink(this, context, "schedule")

                try {
                    val allItems = parseCourses(jsonString)

                    var currentIdx = -1
                    if (isDisplayToday) {
                        for (i in allItems.indices) {
                            if (!isClassPassed(allItems[i].optInt("endUnit"), campus, nowMinutes)) {
                                currentIdx = i
                                break
                            }
                        }
                    } else if (allItems.isNotEmpty()) {
                        currentIdx = 0
                    }

                    if (currentIdx != -1) {
                        val curr = allItems[currentIdx]
                        val remaining = allItems.size - currentIdx
                        val startUnit = curr.optInt("startUnit")
                        val endUnit = curr.optInt("endUnit")
                        val startMin = ScheduleWidgetTimeTable.periodStartMinutes(startUnit, campus)
                        val endMin = ScheduleWidgetTimeTable.endMinutesForUnit(endUnit, campus)
                        val isInClass = isDisplayToday && startMin != null && nowMinutes in startMin until endMin

                        setCurCardStyle(this, isLive = isInClass)
                        setTextViewText(
                            R.id.tv_summary_badge,
                            if (isDisplayToday) "共${allItems.size}节 · 剩${remaining}节" else "共${allItems.size}节",
                        )

                        val curLabel = when {
                            isInClass -> "上课中 · 第${startUnit}-${endUnit}节"
                            isDisplayToday && startMin != null && startMin > nowMinutes && (startMin - nowMinutes) <= 60 ->
                                "${startMin - nowMinutes}分钟后 · 第${startUnit}-${endUnit}节"
                            else -> "接下来 · 第${startUnit}-${endUnit}节"
                        }
                        setTextViewText(R.id.tv_cur_label, curLabel)
                        bindCourseColumn(this, curr, campus, R.id.tv_cur_name, R.id.tv_cur_info, R.id.tv_cur_time)

                        if (currentIdx + 1 < allItems.size) {
                            val next = allItems[currentIdx + 1]
                            val ns = next.optInt("startUnit")
                            val ne = next.optInt("endUnit")
                            setTextViewText(R.id.tv_next_label, "下一节 · 第${ns}-${ne}节")
                            bindCourseColumn(this, next, campus, R.id.tv_next_name, R.id.tv_next_info, R.id.tv_next_time)
                        } else {
                            setTextViewText(R.id.tv_next_label, "接下来")
                            setTextViewText(R.id.tv_next_name, "之后无课")
                            setTextViewText(R.id.tv_next_info, "上完这节就轻松啦")
                            setTextViewText(R.id.tv_next_time, "")
                        }
                    } else if (isDisplayToday) {
                        // 今日课程已结束或今日无课：自动从本地缓存预告明日课程
                        setCurCardStyle(this, isLive = false)
                        val tomorrow = (nowCal.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, 1) }
                        val tomorrowResolved = ScheduleWidgetDayResolver.resolveDayFromCache(widgetData, tomorrow)
                        val tomorrowItems = tomorrowResolved?.items ?: emptyList()

                        if (tomorrowItems.isNotEmpty()) {
                            val tmrWeekDay = weekDayLabels[tomorrow.get(Calendar.DAY_OF_WEEK)]
                            setTextViewText(
                                R.id.tv_summary_badge,
                                if (allItems.isNotEmpty()) "今日已结 · 明日$tmrWeekDay" else "今日无课 · 明日$tmrWeekDay",
                            )
                            val first = tomorrowItems[0]
                            setTextViewText(
                                R.id.tv_cur_label,
                                "明日第${first.optInt("startUnit")}-${first.optInt("endUnit")}节",
                            )
                            bindCourseColumn(this, first, campus, R.id.tv_cur_name, R.id.tv_cur_info, R.id.tv_cur_time)

                            if (tomorrowItems.size > 1) {
                                val second = tomorrowItems[1]
                                setTextViewText(
                                    R.id.tv_next_label,
                                    "明日第${second.optInt("startUnit")}-${second.optInt("endUnit")}节",
                                )
                                bindCourseColumn(this, second, campus, R.id.tv_next_name, R.id.tv_next_info, R.id.tv_next_time)
                            } else {
                                setTextViewText(R.id.tv_next_label, "明日其余时段")
                                setTextViewText(R.id.tv_next_name, "无更多课程")
                                setTextViewText(R.id.tv_next_info, "明日共 1 节课")
                                setTextViewText(R.id.tv_next_time, "")
                            }
                        } else if (allItems.isNotEmpty()) {
                            setTextViewText(R.id.tv_summary_badge, "今日共${allItems.size}节 · 已全部结束")
                            setTextViewText(R.id.tv_cur_label, "今日状态")
                            setTextViewText(R.id.tv_cur_name, "今日课程已结束")
                            setTextViewText(R.id.tv_cur_info, "明日暂无课程")
                            setTextViewText(R.id.tv_cur_time, "")
                            setTextViewText(R.id.tv_next_label, "接下来")
                            setTextViewText(R.id.tv_next_name, "好好休息吧")
                            setTextViewText(R.id.tv_next_info, "")
                            setTextViewText(R.id.tv_next_time, "")
                        } else {
                            setTextViewText(R.id.tv_summary_badge, "今日无课")
                            setTextViewText(R.id.tv_cur_label, "今日状态")
                            setTextViewText(R.id.tv_cur_name, "今天没有课")
                            setTextViewText(R.id.tv_cur_info, "好好休息吧")
                            setTextViewText(R.id.tv_cur_time, "")
                            setTextViewText(R.id.tv_next_label, "明日预告")
                            setTextViewText(R.id.tv_next_name, "明日也无课")
                            setTextViewText(R.id.tv_next_info, "")
                            setTextViewText(R.id.tv_next_time, "")
                        }
                    } else {
                        setCurCardStyle(this, isLive = false)
                        setTextViewText(R.id.tv_summary_badge, "无课程")
                        setTextViewText(R.id.tv_cur_label, "状态")
                        setTextViewText(R.id.tv_cur_name, "无课程")
                        setTextViewText(R.id.tv_cur_info, "当日暂无课程安排")
                        setTextViewText(R.id.tv_cur_time, "")
                        setTextViewText(R.id.tv_next_label, "接下来")
                        setTextViewText(R.id.tv_next_name, "无课程")
                        setTextViewText(R.id.tv_next_info, "")
                        setTextViewText(R.id.tv_next_time, "")
                    }
                } catch (_: Exception) {
                    setCurCardStyle(this, isLive = false)
                    setTextViewText(R.id.tv_cur_name, "加载失败")
                }
            }
        }

        private fun setCurCardStyle(views: RemoteViews, isLive: Boolean) {
            views.setInt(
                R.id.ll_cur_card,
                "setBackgroundResource",
                if (isLive) R.drawable.widget_inner_card_active else R.drawable.widget_inner_card,
            )
            views.setImageViewResource(
                R.id.iv_cur_bar,
                if (isLive) R.drawable.widget_bar_live else R.drawable.widget_bar_current,
            )
        }

        private fun parseCourses(jsonString: String?): List<JSONObject> {
            if (jsonString.isNullOrBlank()) return emptyList()
            val jsonArray = JSONArray(jsonString)
            val allItems = ArrayList<JSONObject>(jsonArray.length())
            for (i in 0 until jsonArray.length()) {
                allItems.add(jsonArray.getJSONObject(i))
            }
            allItems.sortBy { it.optInt("startUnit") }
            return allItems
        }

        private fun bindCourseColumn(
            views: RemoteViews,
            item: JSONObject,
            campus: String,
            nameId: Int,
            infoId: Int,
            timeId: Int,
        ) {
            views.setTextViewText(nameId, item.optString("name"))
            val classroom = item.optString("classroom").trim()
            val teacher = item.optString("teacher").trim()
            val info = listOfNotNull(
                classroom.takeIf { it.isNotEmpty() }?.let { "@$it" },
                teacher.takeIf { it.isNotEmpty() },
            ).joinToString(" · ")
            views.setTextViewText(infoId, info)
            views.setTextViewText(
                timeId,
                ScheduleWidgetTimeTable.formatTimeRange(
                    item.optInt("startUnit"),
                    item.optInt("endUnit"),
                    campus,
                ),
            )
        }

        private fun isClassPassed(end: Int, campus: String, currentMinutes: Int): Boolean {
            val endMinutes = ScheduleWidgetTimeTable.endMinutesForUnit(end, campus)
            return currentMinutes >= endMinutes
        }

        private fun parseUpcomingExams(jsonString: String?): List<ExamItem> {
            if (jsonString.isNullOrBlank()) return emptyList()
            return try {
                val jsonArray = JSONArray(jsonString)
                val result = ArrayList<ExamItem>(jsonArray.length())
                for (i in 0 until jsonArray.length()) {
                    val obj = jsonArray.getJSONObject(i)
                    result.add(
                        ExamItem(
                            courseName = obj.optString("courseName"),
                            time = obj.optString("time"),
                            location = obj.optString("location"),
                        ),
                    )
                }
                result
            } catch (_: Exception) {
                emptyList()
            }
        }

        private fun bindExamColumn(
            views: RemoteViews,
            exam: ExamItem?,
            nameId: Int,
            infoId: Int,
            timeId: Int,
            emptyName: String,
        ) {
            if (exam != null) {
                views.setTextViewText(nameId, exam.courseName)
                views.setTextViewText(infoId, exam.location)
                views.setTextViewText(timeId, exam.time)
            } else {
                views.setTextViewText(nameId, emptyName)
                views.setTextViewText(infoId, "")
                views.setTextViewText(timeId, "")
            }
        }

        private fun setDeepLink(views: RemoteViews, context: Context, host: String) {
            val pendingIntent = HomeWidgetLaunchIntent.getActivity(
                context,
                MainActivity::class.java,
                Uri.parse("jwhelper://$host?homeWidget=1"),
            )
            views.setOnClickPendingIntent(android.R.id.background, pendingIntent)
        }
    }
}
