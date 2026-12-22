package com.vincent.quotalens

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class QuotaSyncJob : JobService() {
    private val handler = Handler(Looper.getMainLooper())
    private var active: JobParameters? = null
    private var queued: JobParameters? = null
    private var engine: FlutterEngine? = null
    private val timeout = Runnable { finish(false) }

    override fun onStartJob(params: JobParameters): Boolean {
        if (active != null) {
            if (queued != null) return false
            queued = params
            return true
        }
        active = params
        handler.post(::startRuntime)
        return true
    }

    private fun startRuntime() {
        if (active == null) return
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)
            val runtime = FlutterEngine(applicationContext)
            engine = runtime
            MethodChannel(runtime.dartExecutor.binaryMessenger, "dev.quotalens/launcher")
                                .setMethodCallHandler { call, result ->
                    if (WebProfiles.handle(call, result, runtime)) return@setMethodCallHandler
                    when (call.method) {
                        "update" -> {
                            val data = call.arguments as? Map<*, *>
                            if (data != null) QuotaWidget.save(this, JSONObject(data))
                            result.success(null)
                        }
                        "notificationsAllowed" -> result.success(QuotaNative.notificationsAllowed(this))
                        "notify" -> {
                            QuotaNative.notify(this, call.argument<String>("id").orEmpty(),
                                call.argument<String>("title").orEmpty(), call.argument<String>("body").orEmpty())
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }
            MethodChannel(runtime.dartExecutor.binaryMessenger, "dev.quotalens/job")
                .setMethodCallHandler { call, result ->
                    if (call.method == "complete") {
                        result.success(null)
                        handler.post { if (engine === runtime) finish(call.arguments == true) }
                    } else result.notImplemented()
                }
            handler.postDelayed(timeout, 120_000)
            runtime.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundQuotaSync")
            )
        } catch (_: Exception) {
            finish(false)
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (queued == params) queued = null
        if (active == params) {
            releaseRuntime()
            advance()
        }
        return false
    }

    private fun finish(retry: Boolean) {
        val current = active ?: return
        releaseRuntime()
        jobFinished(current, retry)
        advance()
    }

    private fun releaseRuntime() {
        active = null
        handler.removeCallbacks(timeout)
        engine?.destroy()
        engine = null
    }

    private fun advance() {
        val next = queued ?: return
        queued = null
        onStartJob(next)
    }

    companion object {
        private const val PERIODIC = 6101
        private const val IMMEDIATE = 6102

        fun schedule(context: Context, enabled: Boolean, minutes: Int) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (!enabled) {
                scheduler.cancel(PERIODIC)
                scheduler.cancel(IMMEDIATE)
                return
            }
            val period = minutes.coerceIn(15, 240) * 60_000L
            if (scheduler.getPendingJob(PERIODIC)?.intervalMillis == period) return
            scheduler.schedule(info(context, PERIODIC).setPersisted(true).setPeriodic(period).build())
        }

        fun refresh(context: Context) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (scheduler.getPendingJob(IMMEDIATE) != null) return
            scheduler.schedule(info(context, IMMEDIATE).setMinimumLatency(1_000).build())
        }

        private fun info(context: Context, id: Int) =
            JobInfo.Builder(id, ComponentName(context, QuotaSyncJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
    }
}

class QuotaRefreshReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
                // Also fires when a quota window resets, so expired numbers disappear.
        QuotaWidget.updateAll(context)
        if (QuotaWidget.connected(context)) QuotaSyncJob.refresh(context)
    }
}

object QuotaNative {
    private const val CHANNEL = "quota_updates"

    fun notificationsAllowed(context: Context): Boolean =
        context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    @Suppress("DEPRECATION")
    fun notify(context: Context, id: String, title: String, body: String) {
        if (id.isEmpty() || !notificationsAllowed(context)) return
        val manager = context.getSystemService(NotificationManager::class.java)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Quota updates", NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, CHANNEL)
        } else Notification.Builder(context)
        val pending = PendingIntent.getActivity(context, 610, Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        manager.notify(id.hashCode(), builder
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title).setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(pending).setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .build())
    }
}
