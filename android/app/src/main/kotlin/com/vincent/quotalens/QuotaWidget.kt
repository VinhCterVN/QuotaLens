package com.vincent.quotalens

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlin.math.max

class SmallQuotaWidget : QuotaWidget(WidgetSize.SMALL)
class MediumQuotaWidget : QuotaWidget(WidgetSize.MEDIUM)
class LargeQuotaWidget : QuotaWidget(WidgetSize.LARGE)

enum class WidgetSize { SMALL, MEDIUM, LARGE }

open class QuotaWidget(private val size: WidgetSize) : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        update(context, manager, ids, size)
    }

    companion object {
        private const val PREFS = "quotalens.launcher"
        private const val SNAPSHOT = "snapshot"
        private val sizes = listOf(
            SmallQuotaWidget::class.java to WidgetSize.SMALL,
            MediumQuotaWidget::class.java to WidgetSize.MEDIUM,
            LargeQuotaWidget::class.java to WidgetSize.LARGE,
        )

        fun save(context: Context, data: JSONObject) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(SNAPSHOT, data.toString()).apply()
            val manager = AppWidgetManager.getInstance(context)
            for ((provider, size) in sizes) {
                val ids = manager.getAppWidgetIds(ComponentName(context, provider))
                if (ids.isNotEmpty()) update(context, manager, ids, size)
            }
        }

        private fun update(context: Context, manager: AppWidgetManager, ids: IntArray, size: WidgetSize) {
            val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(SNAPSHOT, null)
            val snapshot = runCatching { JSONObject(raw ?: "{}") }.getOrDefault(JSONObject())
            val dark = when (snapshot.optString("theme")) {
                "dark" -> true
                "light" -> false
                else -> context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
                    Configuration.UI_MODE_NIGHT_YES
            }
            val readings = snapshot.optJSONArray("readings") ?: JSONArray()
            val items = (0 until readings.length()).mapNotNull(readings::optJSONObject)
            val sessions = items.filter { it.optString("bucket") == "session" }
            val first = sessions.firstOrNull() ?: items.firstOrNull()
            val now = System.currentTimeMillis()
            val surface = if (dark) 0xff1e1e1c.toInt() else Color.WHITE
            val text = if (dark) 0xfff5f3ee.toInt() else 0xff20201e.toInt()
            val muted = if (dark) 0xffb5b3ac.toInt() else 0xff575651.toInt()
            val track = if (dark) 0xff30302d.toInt() else 0xffe9e6dd.toInt()
            val accent = when (snapshot.optInt("accent")) {
                1 -> if (dark) 0xff5edac7.toInt() else 0xff006b5f.toInt()
                2 -> if (dark) 0xff9ecaff.toInt() else 0xff1d619d.toInt()
                else -> if (dark) 0xffe89578.toInt() else 0xff99462a.toInt()
            }
            val views = RemoteViews(context.packageName, R.layout.quota_widget)
            views.setInt(R.id.widget_container, "setBackgroundResource",
                if (dark) R.drawable.quota_widget_dark else R.drawable.quota_widget_light)
            views.setTextColor(R.id.widget_title, text)
            views.setTextColor(R.id.widget_caption, muted)
            views.setTextColor(R.id.widget_value, accent)
            val sample = snapshot.optBoolean("sample")
            val synced = parseDate(snapshot.optString("lastSync"))
            val fromCompanion = first?.optString("source") == "companion"
            val recorded = parseDate(first?.optString("recordedAt"))
            val stale = recorded != null && now - recorded > 86_400_000L
            val subtitle = when {
                sample -> "Sample Data"
                stale -> "Stale reading"
                fromCompanion && synced != null -> "Checked ${max(0, (now - synced) / 60000)}m ago"
                fromCompanion -> "Cached quota"
                else -> "Manual reading"
            }
            views.setTextViewText(R.id.widget_title,
                if (size == WidgetSize.MEDIUM) "QuotaLens" else first?.optString("label") ?: "QuotaLens")
            views.setViewVisibility(R.id.widget_value, if (size == WidgetSize.MEDIUM) View.GONE else View.VISIBLE)
            val primary = remaining(first, now)
            views.setTextViewText(R.id.widget_value, primary?.let { "$it%" } ?: "—%")
            views.setTextColor(R.id.widget_value, quotaColor(primary, dark, muted))
            val reset = parseDate(first?.optString("resetsAt"))
            val resetLabel = when {
                first == null -> "Open QuotaLens to add a reading"
                reset == null -> subtitle
                reset <= now -> if (fromCompanion) "Reset pending verification" else "Reset window passed"
                else -> {
                    val remaining = (reset - now) / 60000
                    val countdown = if (remaining >= 60) "${remaining / 60}h ${remaining % 60}m" else "${max(1, remaining)}m"
                    "$subtitle · Reset $countdown"
                }
            }
            views.setTextViewText(R.id.widget_caption, resetLabel)
            views.removeAllViews(R.id.widget_rows)
            val shown = if (size == WidgetSize.MEDIUM) sessions.ifEmpty { items }.take(3)
                else if (size == WidgetSize.LARGE) items.filter {
                    it != first && it.optString("service") == first?.optString("service")
                }.take(2) else emptyList()
            for (item in shown) {
                val row = RemoteViews(context.packageName, R.layout.quota_widget_row)
                val percent = remaining(item, now)
                val display = if (size == WidgetSize.MEDIUM) item.optString("label") else item.optString("bucketLabel", "Weekly")
                row.setTextViewText(R.id.widget_row_label, display)
                row.setTextColor(R.id.widget_row_label, text)
                row.setTextViewText(R.id.widget_row_value, percent?.let { "$it%" } ?: "—%")
                val indicator = quotaColor(percent, dark, muted)
                row.setTextColor(R.id.widget_row_value, indicator)
                row.setImageViewBitmap(R.id.widget_row_meter, meter(percent, indicator, track))
                views.addView(R.id.widget_rows, row)
            }
            val showChart = size == WidgetSize.LARGE && (snapshot.optJSONArray("trend")?.length() ?: 0) > 1
            views.setViewVisibility(R.id.widget_chart, if (showChart) View.VISIBLE else View.GONE)
            if (showChart) {
                views.setImageViewBitmap(R.id.widget_chart, trend(snapshot.getJSONArray("trend"), accent, surface))
            }
            views.setOnClickPendingIntent(R.id.widget_container, PendingIntent.getActivity(
                context, 0, Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            ))
            val showRefresh = snapshot.optBoolean("paired") && size != WidgetSize.SMALL
            views.setViewVisibility(R.id.widget_refresh, if (showRefresh) View.VISIBLE else View.GONE)
            views.setTextColor(R.id.widget_refresh, accent)
            if (showRefresh) views.setOnClickPendingIntent(R.id.widget_refresh, PendingIntent.getBroadcast(
                context, 611, Intent(context, QuotaRefreshReceiver::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            ))
            manager.updateAppWidget(ids, views)
        }

        private fun remaining(reading: JSONObject?, now: Long): Int? {
            if (reading == null || parseDate(reading.optString("resetsAt"))?.let { it <= now } == true) return null
            return reading.optInt("remaining", -1).takeIf { it in 0..100 }
        }

        private fun quotaColor(percent: Int?, dark: Boolean, muted: Int): Int = when {
            percent == null -> muted
            percent < 20 -> if (dark) 0xffffb3af.toInt() else 0xffaa3436.toInt()
            percent <= 50 -> if (dark) 0xffffb86b.toInt() else 0xff8a5200.toInt()
            else -> if (dark) 0xff6fdba8.toInt() else 0xff1f6e4e.toInt()
        }

        private fun parseDate(value: String?): Long? {
            if (value.isNullOrBlank()) return null
            return runCatching {
                SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }.parse(value.take(19))?.time
            }.getOrNull()
        }

        private fun meter(percent: Int?, color: Int, track: Int): Bitmap {
            val bitmap = Bitmap.createBitmap(200, 12, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val brush = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = track }
            canvas.drawRoundRect(0f, 2f, 200f, 10f, 5f, 5f, brush)
            if (percent != null && percent > 0) {
                brush.color = color
                canvas.drawRoundRect(0f, 2f, percent * 2f, 10f, 5f, 5f, brush)
            }
            return bitmap
        }

        private fun trend(values: JSONArray, accent: Int, surface: Int): Bitmap {
            val bitmap = Bitmap.createBitmap(400, 100, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(surface)
            val brush = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = accent
                strokeWidth = 3f
                strokeCap = Paint.Cap.ROUND
            }
            val step = 376f / (values.length() - 1)
            for (index in 1 until values.length()) {
                canvas.drawLine(
                    12f + (index - 1) * step, 92f - values.optInt(index - 1) * .84f,
                    12f + index * step, 92f - values.optInt(index) * .84f, brush,
                )
            }
            return bitmap
        }
    }
}
