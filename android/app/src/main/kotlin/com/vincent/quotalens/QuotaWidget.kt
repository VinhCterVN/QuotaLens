package com.vincent.quotalens

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Bundle
import android.os.SystemClock
import android.text.format.DateFormat
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.util.Date

class StripQuotaWidget : QuotaWidget()
class SmallQuotaWidget : QuotaWidget()
class MediumQuotaWidget : QuotaWidget()
class LargeQuotaWidget : QuotaWidget()

/** Every widget draws the layout that fits its current size, so any of them can be resized. */
open class QuotaWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = updateAll(context)

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        updateAll(context)

    companion object {
        private const val PREFS = "quotalens.launcher"
        private const val SNAPSHOT = "snapshot"
        private const val DAY = 86_400_000L
        private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

        // Fallback sizes until the launcher reports real ones.
        private val providers = listOf(
            Triple(StripQuotaWidget::class.java, 230, 50),
            Triple(SmallQuotaWidget::class.java, 140, 140),
            Triple(MediumQuotaWidget::class.java, 300, 130),
            Triple(LargeQuotaWidget::class.java, 300, 300),
        )

        fun save(context: Context, data: JSONObject) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(SNAPSHOT, data.toString()).apply()
            updateAll(context)
        }

        fun connected(context: Context) = snapshot(context).optBoolean("connected")

        private fun snapshot(context: Context): JSONObject = runCatching {
            JSONObject(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(SNAPSHOT, null) ?: "{}")
        }.getOrDefault(JSONObject())

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val placed = providers.associateWith { manager.getAppWidgetIds(ComponentName(context, it.first)) }
            if (placed.values.all { it.isEmpty() }) return
                        val data = snapshot(context)
            val light = Renderer(context, data, false)
            val dark = Renderer(context, data, true)
            val portrait = context.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
            for ((provider, ids) in placed) for ((index, id) in ids.sorted().withIndex()) {
                val options = manager.getAppWidgetOptions(id)
                fun size(key: String, fallback: Int) = options.getInt(key).takeIf { it > 0 } ?: fallback
                val width = size(if (portrait) AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH
                    else AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, provider.second)
                val height = size(if (portrait) AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT
                    else AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, provider.third)
                manager.updateAppWidget(id, when (data.optString("theme")) {
                    "light" -> light.render(width, height, index)
                    "dark" -> dark.render(width, height, index)
                    // Carries both; the launcher shows the one that matches the phone, even while
                    // this app is not running.
                    else -> RemoteViews(context.packageName, R.layout.quota_widget_auto).apply {
                        removeAllViews(R.id.widget_light)
                        addView(R.id.widget_light, light.render(width, height, index))
                        removeAllViews(R.id.widget_dark)
                        addView(R.id.widget_dark, dark.render(width, height, index))
                    }
                })
            }
            light.nextReset()?.let { reset ->
                context.getSystemService(AlarmManager::class.java).set(AlarmManager.RTC, reset + 2_000,
                    PendingIntent.getBroadcast(context, 612, Intent(context, QuotaRefreshReceiver::class.java), FLAGS))
            }
        }
    }

    private class Window(json: JSONObject, now: Long) {
        val reset = json.optLong("resetsAt").takeIf { it > 0 }
        val percent = json.optInt("remaining", -1)
            .takeIf { it in 0..100 && (reset == null || reset > now) }
        val stale = now - json.optLong("recordedAt") > DAY
    }

    private class Account(json: JSONObject, now: Long) {
        val service: String = json.optString("service")
        val name: String = json.optString("name")
        val label: String = json.optString("label")
        val expired = json.optBoolean("expired")
        val session = json.optJSONObject("session")?.let { Window(it, now) }
        val weekly = json.optJSONObject("weekly")?.let { Window(it, now) }
        val main = session ?: weekly
        val trend = json.optJSONArray("trend")?.let { list -> List(list.length()) { list.optInt(it) } }.orEmpty()
    }

    private class Renderer(
        private val context: Context,
        private val snapshot: JSONObject,
        private val dark: Boolean,
    ) {
        private val now = System.currentTimeMillis()
        private val accounts = snapshot.optJSONArray("accounts")
            ?.let { list -> (0 until list.length()).mapNotNull(list::optJSONObject).map { Account(it, now) } }.orEmpty()
        
        private val text = pick(0xfff5f3ee, 0xff20201e)
        private val muted = pick(0xffb5b3ac, 0xff575651)
        private val track = pick(0xff30302d, 0xffe9e6dd)
        private val resetColor = pick(0xff9ecaff, 0xff1d619d)
        private val critical = pick(0xffffb3af, 0xffaa3436)
        private val accent = when (snapshot.optInt("accent")) {
            1 -> pick(0xff5edac7, 0xff006b5f)
            2 -> pick(0xff9ecaff, 0xff1d619d)
            else -> pick(0xffe89578, 0xff99462a)
        }
        private val scale = context.resources.displayMetrics.density
        private val logos = mutableMapOf<String, Bitmap?>()

        private fun pick(night: Long, day: Long) = (if (dark) night else day).toInt()

        private fun color(percent: Int?) = when {
            percent == null -> muted
            percent < 20 -> critical
            percent <= 50 -> pick(0xffffb86b, 0xff8a5200)
            else -> pick(0xff6fdba8, 0xff1f6e4e)
        }

        fun nextReset(): Long? = accounts.flatMap { listOf(it.session?.reset, it.weekly?.reset) }
            .filterNotNull().filter { it > now }.minOrNull()

        fun render(width: Int, height: Int, index: Int): RemoteViews {
            val views = when {
                accounts.isEmpty() -> list(width, height)
                height < 90 -> strip(width, index)
                width < 180 -> ring(width, height, accounts[index % accounts.size])
                else -> list(width, height)
            }
            views.setInt(R.id.widget_container, "setBackgroundResource",
                if (dark) R.drawable.quota_widget_dark else R.drawable.quota_widget_light)
            views.setOnClickPendingIntent(R.id.widget_container, PendingIntent.getActivity(
                context, 0, Intent(context, MainActivity::class.java), FLAGS))
            return views
        }

        private fun layout(id: Int) = RemoteViews(context.packageName, id)

        private fun strip(width: Int, index: Int): RemoteViews {
            val views = layout(R.layout.quota_widget_strip)
            views.removeAllViews(R.id.widget_container)
            val room = (width / 95).coerceAtLeast(1)
            val shown = if (room == 1) listOf(accounts[index % accounts.size]) else accounts.take(room)
            for (account in shown) {
                val cell = layout(R.layout.quota_widget_cell)
                val percent = account.main?.percent
                logo(cell, account)
                cell.setTextViewText(R.id.widget_value, percentText(percent))
                cell.setTextColor(R.id.widget_value, color(percent))
                reset(cell, account)
                views.addView(R.id.widget_container, cell)
            }
            return views
        }

        private fun ring(width: Int, height: Int, account: Account): RemoteViews {
            val views = layout(R.layout.quota_widget_ring)
            val percent = account.main?.percent
            logo(views, account)
            views.setTextViewText(R.id.widget_title, title(account))
            views.setTextColor(R.id.widget_title, text)
            val size = (minOf(width - 24, height - 70).coerceIn(48, 200) * scale).toInt()
            views.setImageViewBitmap(R.id.widget_ring, ringBitmap(percent, size))
            views.setContentDescription(R.id.widget_ring,
                if (percent == null) "Quota unavailable" else "$percent% left")
            reset(views, account)
            return views
        }

        private fun list(width: Int, height: Int): RemoteViews {
            val views = layout(R.layout.quota_widget_list)
            views.setTextColor(R.id.widget_title, text)
            views.setTextColor(R.id.widget_caption, muted)
            val checked = snapshot.optLong("checkedAt")
            views.setTextViewText(R.id.widget_caption, when {
                accounts.isEmpty() -> "Open to set up"
                snapshot.optBoolean("sample") -> "Sample data"
                checked == 0L -> "Manual"
                now - checked > DAY -> "Checked over a day ago"
                else -> "Checked " + DateFormat.getTimeFormat(context).format(Date(checked))
            })
            val refresh = snapshot.optBoolean("connected")
            views.setViewVisibility(R.id.widget_refresh, if (refresh) View.VISIBLE else View.GONE)
            views.setInt(R.id.widget_refresh, "setColorFilter", accent)
            if (refresh) views.setOnClickPendingIntent(R.id.widget_refresh, PendingIntent.getBroadcast(
                context, 611, Intent(context, QuotaRefreshReceiver::class.java), FLAGS))

            views.removeAllViews(R.id.widget_rows)
            val room = height - 24 - 28
            val full = width >= 220 && accounts.size * 46 <= room
            val shown = accounts.take((room / if (full) 46 else 26).coerceAtLeast(1))
            for (account in shown) views.addView(R.id.widget_rows, if (full) row(account) else compactRow(account))
            val left = room - shown.size * (if (full) 46 else 26) - 8
            val charted = accounts.firstOrNull { it.trend.size > 1 }
            val chart = left >= 48 && charted != null
            views.setViewVisibility(R.id.widget_chart, if (chart) View.VISIBLE else View.GONE)
            if (chart) views.setImageViewBitmap(R.id.widget_chart, trend(charted,
                ((width - 24) * scale).toInt().coerceIn(200, 1200), (left * scale).toInt().coerceIn(60, 600)))
            return views
        }

        private fun row(account: Account): RemoteViews {
            val row = layout(R.layout.quota_widget_row)
            logo(row, account)
            row.setTextViewText(R.id.widget_title, title(account))
            row.setTextColor(R.id.widget_title, text)
            row.setTextViewText(R.id.widget_session_label, "Session")
            row.setTextViewText(R.id.widget_weekly_label, "Week")
            row.setTextColor(R.id.widget_session_label, muted)
            row.setTextColor(R.id.widget_weekly_label, muted)
            meter(row, R.id.widget_session_meter, R.id.widget_session, account.session?.percent)
            meter(row, R.id.widget_weekly_meter, R.id.widget_weekly, account.weekly?.percent)
            reset(row, account)
            return row
        }

        private fun compactRow(account: Account): RemoteViews {
            val row = layout(R.layout.quota_widget_row_compact)
            logo(row, account)
            row.setTextViewText(R.id.widget_title, title(account))
            row.setTextColor(R.id.widget_title, text)
            meter(row, R.id.widget_session_meter, R.id.widget_session, account.main?.percent)
            return row
        }

                /** The logo already names the provider, so duplicates show only their label. */
        private fun title(account: Account) =
            if (account.label.isNotEmpty() && accounts.count { it.service == account.service } > 1)
                                account.label else account.name

        private fun percentText(percent: Int?) = percent?.let { "$it%" } ?: "—"

        /** Counts down live within a day; longer waits and problems use plain text. */
        private fun reset(views: RemoteViews, account: Account) {
            val window = account.main
            val left = window?.reset?.minus(now)
            val live = !account.expired && window?.stale != true && left != null && left in 1 until DAY
            views.setViewVisibility(R.id.widget_timer, if (live) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.widget_reset, if (live) View.GONE else View.VISIBLE)
            if (live) {
                views.setTextColor(R.id.widget_timer, resetColor)
                views.setChronometerCountDown(R.id.widget_timer, true)
                views.setChronometer(R.id.widget_timer, SystemClock.elapsedRealtime() + left, null, true)
                return
            }
            views.setTextColor(R.id.widget_reset, if (account.expired) critical else muted)
            views.setTextViewText(R.id.widget_reset, when {
                account.expired -> "Sign in"
                window == null -> "No reading"
                window.stale -> "Stale"
                left == null -> "No reset time"
                left <= 0 -> "Reset passed"
                else -> "${left / DAY}d ${left % DAY / 3_600_000}h"
            })
        }

        private fun logo(views: RemoteViews, account: Account) {
            val bitmap = logos.getOrPut(account.service) {
                runCatching {
                    context.assets.open("flutter_assets/assets/logos/${account.service}.png").use {
                        BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = 2 })
                    }
                }.getOrNull()
            } ?: return
            views.setImageViewBitmap(R.id.widget_logo, bitmap)
            // The OpenAI mark is one color and follows the theme.
            if (account.service == "chatgpt") views.setInt(R.id.widget_logo, "setColorFilter", text)
        }

        private fun meter(views: RemoteViews, bar: Int, value: Int, percent: Int?) {
            views.setTextViewText(value, percentText(percent))
            views.setTextColor(value, color(percent))
            views.setImageViewBitmap(bar, canvas(200, 16) { brush ->
                brush.color = track
                drawRoundRect(0f, 0f, 200f, 16f, 8f, 8f, brush)
                if (percent != null && percent > 0) {
                    brush.color = color(percent)
                    drawRoundRect(0f, 0f, maxOf(16f, percent * 2f), 16f, 8f, 8f, brush)
                }
            })
        }

        private fun ringBitmap(percent: Int?, size: Int) = canvas(size, size) { brush ->
            val stroke = size * .09f
            val edge = stroke / 2
            brush.style = Paint.Style.STROKE
            brush.strokeWidth = stroke
            brush.strokeCap = Paint.Cap.ROUND
            brush.color = track
            drawArc(edge, edge, size - edge, size - edge, 0f, 360f, false, brush)
            if (percent != null && percent > 0) {
                brush.color = color(percent)
                drawArc(edge, edge, size - edge, size - edge, -90f, percent * 3.6f, false, brush)
            }
            brush.style = Paint.Style.FILL
            brush.color = text
            brush.textAlign = Paint.Align.CENTER
            brush.textSize = size * .27f
            brush.typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            drawText(percentText(percent), size / 2f, size / 2f - (brush.ascent() + brush.descent()) / 2, brush)
        }

        private fun trend(account: Account, width: Int, height: Int) = canvas(width, height) { brush ->
            val values = account.trend
            val pad = 4 * scale
            val top = 16 * scale
            brush.color = muted
            brush.textSize = 10 * scale
            drawText("${account.name} trend · ${title(account)}".removeSuffix(" · ${account.name}"), 0f, 10 * scale, brush)
            fun y(value: Int) = top + (height - top - pad) * (1 - value / 100f)
            brush.color = track
            brush.strokeWidth = scale
            for (line in listOf(0, 50, 100)) drawLine(0f, y(line), width.toFloat(), y(line), brush)
            brush.color = accent
            brush.strokeWidth = 2.5f * scale
            brush.strokeCap = Paint.Cap.ROUND
            val step = (width - 2 * pad) / (values.size - 1)
            for (i in 1 until values.size) {
                drawLine(pad + (i - 1) * step, y(values[i - 1]), pad + i * step, y(values[i]), brush)
            }
        }

        private fun canvas(width: Int, height: Int, draw: Canvas.(Paint) -> Unit): Bitmap =
            Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                .also { Canvas(it).draw(Paint(Paint.ANTI_ALIAS_FLAG)) }
    }
}
