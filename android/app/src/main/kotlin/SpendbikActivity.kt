package com.example.expense_tracker

import android.Manifest
import android.app.AlarmManager
import android.app.DownloadManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Environment
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.dart.DartExecutor
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Главное окно Spendbik.
 * Умеет: принимать файлы через «Поделиться», открывать выбор файла,
 * сжимать фото, открывать сохранённые файлы и планировать уведомления.
 */
class SpendbikActivity : FlutterActivity() {
    private val channelName = "spendbik/files"
    private val pickCode = 4711
    private val notifPermCode = 4712
    private var channel: MethodChannel? = null
    private var pendingShared: Map<String, Any>? = null
    private var pickResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel = ch
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "takeShared" -> {
                        result.success(pendingShared)
                        pendingShared = null
                    }
                    "pickFile" -> startPick(
                        result,
                        call.argument<List<String>>("mimes") ?: listOf("application/pdf", "image/*")
                    )
                    "compressJpeg" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val maxSide = call.argument<Int>("maxSide") ?: 1600
                        val quality = call.argument<Int>("quality") ?: 80
                        result.success(if (bytes == null) null else compressJpeg(bytes, maxSide, quality))
                    }
                    "openFile" -> {
                        val path = call.argument<String>("path")
                        val mime = call.argument<String>("mime") ?: "*/*"
                        result.success(if (path == null) false else openFile(path, mime))
                    }
                    "startUpdateDownload" -> {
                        result.success(
                            SpendbikUpdate.start(
                                this,
                                call.argument<String>("url") ?: "",
                                call.argument<String>("version") ?: "",
                                call.argument<String>("title") ?: "Spendbik",
                                call.argument<String>("doneTitle") ?: "Spendbik",
                                call.argument<String>("doneText") ?: "",
                                call.argument<String>("failText") ?: ""
                            )
                        )
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        result.success(if (path == null) "error" else installApk(path))
                    }
                    "requestNotifications" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notifPermCode)
                        }
                        result.success(true)
                    }
                    "schedule" -> {
                        val id = call.argument<Int>("id") ?: 1
                        val title = call.argument<String>("title") ?: ""
                        val text = call.argument<String>("text") ?: ""
                        val at = call.argument<Number>("at")?.toLong() ?: 0L
                        SpendbikNotify.save(this, id, title, text, at)
                        SpendbikNotify.arm(this, id, at)
                        result.success(true)
                    }
                    "scheduleBackgroundScan" -> {
                        SpendbikScanWorker.schedule(this)
                        result.success(true)
                    }
                    "cancel" -> {
                        val id = call.argument<Int>("id") ?: 1
                        SpendbikNotify.cancel(this, id)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("native", e.message, null)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShare(intent, false)
    }

    override fun onResume() {
        super.onResume()
        SpendbikUpdate.resumed = this
        // Обновление скачалось, пока приложение было свёрнуто, — открываем установщик.
        SpendbikUpdate.installIfReady(this)
    }

    override fun onPause() {
        if (SpendbikUpdate.resumed === this) SpendbikUpdate.resumed = null
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShare(intent, true)
    }

    private fun startPick(result: MethodChannel.Result, mimes: List<String>) {
        if (pickResult != null) {
            result.error("busy", "Picker already open", null)
            return
        }
        pickResult = result
        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_MIME_TYPES, mimes.toTypedArray())
        }
        try {
            startActivityForResult(i, pickCode)
        } catch (e: Exception) {
            pickResult = null
            result.error("nopicker", e.message, null)
        }
    }

    private fun handleShare(intent: Intent?, notify: Boolean) {
        if (intent == null || intent.action != Intent.ACTION_SEND) return
        val uri: Uri? = if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
        if (uri == null) return
        val data = readUri(uri) ?: return
        pendingShared = data
        // Чтобы поворот экрана не распознал тот же файл ещё раз.
        intent.action = Intent.ACTION_MAIN
        if (notify) channel?.invokeMethod("shared", null)
    }

    private fun readUri(uri: Uri): Map<String, Any>? {
        return try {
            val mime = contentResolver.getType(uri) ?: "application/octet-stream"
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (bytes == null) null else mapOf("bytes" to bytes, "mime" to mime)
        } catch (e: Exception) {
            null
        }
    }

    /** Уменьшает фото до maxSide по длинной стороне и сохраняет в JPEG. */
    private fun compressJpeg(bytes: ByteArray, maxSide: Int, quality: Int): ByteArray? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSide) sample *= 2
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        var bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
        val longSide = maxOf(bmp.width, bmp.height)
        if (longSide > maxSide) {
            val k = maxSide.toFloat() / longSide
            val scaled = Bitmap.createScaledBitmap(
                bmp, (bmp.width * k).toInt().coerceAtLeast(1), (bmp.height * k).toInt().coerceAtLeast(1), true
            )
            if (scaled != bmp) bmp.recycle()
            bmp = scaled
        }
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, quality, out)
        bmp.recycle()
        return out.toByteArray()
    }

    /** Открывает сохранённый файл (например, PDF) во внешнем приложении. */
    /** Открыть системный установщик для скачанного обновления. */
    private fun installApk(path: String): String {
        val file = File(path)
        if (!file.exists()) return "error"
        if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
            val s = Intent(
                android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            )
            return try {
                startActivity(s)
                "permission"
            } catch (e: Exception) {
                "error"
            }
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        val i = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return try {
            startActivity(i)
            "ok"
        } catch (e: Exception) {
            "error"
        }
    }

    private fun openFile(path: String, mime: String): Boolean {
        val file = File(path)
        if (!file.exists()) return false
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        val i = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return try {
            startActivity(Intent.createChooser(i, null))
            true
        } catch (e: Exception) {
            false
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickCode) return
        val r = pickResult
        pickResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            r?.success(null)
            return
        }
        r?.success(readUri(uri))
    }
}

/** Запланированные уведомления: текст хранится в SharedPreferences, будильник — в AlarmManager. */
object SpendbikNotify {
    private const val PREFS = "spendbik_notify"
    private const val CHANNEL = "spendbik_summary"
    const val EXTRA_ID = "spendbik_notify_id"

    fun save(ctx: Context, id: Int, title: String, text: String, at: Long) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("t$id", title)
            .putString("x$id", text)
            .putLong("a$id", at)
            .apply()
    }

    private fun pending(ctx: Context, id: Int): PendingIntent {
        val i = Intent(ctx, SpendbikNotifyReceiver::class.java).putExtra(EXTRA_ID, id)
        return PendingIntent.getBroadcast(
            ctx, id, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun arm(ctx: Context, id: Int, at: Long) {
        if (at <= System.currentTimeMillis()) return
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(ctx, id))
    }

    fun cancel(ctx: Context, id: Int) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(pending(ctx, id))
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .remove("t$id").remove("x$id").remove("a$id").apply()
    }

    /** После перезагрузки телефона будильники пропадают — ставим заново. */
    fun rearmAll(ctx: Context) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        for (key in p.all.keys) {
            if (!key.startsWith("a")) continue
            val id = key.substring(1).toIntOrNull() ?: continue
            arm(ctx, id, p.getLong(key, 0L))
        }
    }

    /** Показать уведомление сразу (из фоновой работы). */
    fun showNow(ctx: Context, id: Int, title: String, text: String) {
        save(ctx, id, title, text, 0L)
        show(ctx, id)
    }

    fun show(ctx: Context, id: Int) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val title = p.getString("t$id", null) ?: return
        val text = p.getString("x$id", "") ?: ""
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Spendbik", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val open = PendingIntent.getActivity(
            ctx, id,
            Intent(ctx, SpendbikActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val b = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(ctx, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(ctx)
        }
        val n = b.setSmallIcon(R.mipmap.ic_launcher_monochrome)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        try {
            nm.notify(id, n)
        } catch (e: SecurityException) {
            // Нет разрешения на уведомления — просто молчим.
        }
    }
}

class SpendbikNotifyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        SpendbikNotify.show(context, intent.getIntExtra(SpendbikNotify.EXTRA_ID, 1))
    }
}

class SpendbikBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) SpendbikNotify.rearmAll(context)
    }
}

/**
 * Фоновое распознавание очереди чеков. Запускается Android, когда есть интернет,
 * даже если приложение закрыто. Внутри поднимает Flutter без экрана и вызывает
 * Dart-функцию backgroundMain из main.dart.
 */
class SpendbikScanWorker(ctx: Context, params: WorkerParameters) : Worker(ctx, params) {
    companion object {
        fun schedule(ctx: Context) {
            val req = OneTimeWorkRequestBuilder<SpendbikScanWorker>()
                .setConstraints(
                    Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
                )
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 10, TimeUnit.MINUTES)
                .build()
            WorkManager.getInstance(ctx)
                .enqueueUniqueWork("spendbik_scan", ExistingWorkPolicy.APPEND_OR_REPLACE, req)
        }
    }

    override fun doWork(): Result {
        val latch = CountDownLatch(1)
        var outcome = "retry"
        var engine: io.flutter.embedding.engine.FlutterEngine? = null
        val main = Handler(Looper.getMainLooper())
        main.post {
            try {
                val loader = FlutterInjector.instance().flutterLoader()
                loader.startInitialization(applicationContext)
                loader.ensureInitializationComplete(applicationContext, null)
                val e = io.flutter.embedding.engine.FlutterEngine(applicationContext)
                engine = e
                MethodChannel(e.dartExecutor.binaryMessenger, "spendbik/bg")
                    .setMethodCallHandler { call, result ->
                        when (call.method) {
                            "notify" -> {
                                SpendbikNotify.showNow(
                                    applicationContext,
                                    call.argument<Int>("id") ?: 3,
                                    call.argument<String>("title") ?: "",
                                    call.argument<String>("text") ?: ""
                                )
                                result.success(true)
                            }
                            "done" -> {
                                outcome = call.argument<String>("outcome") ?: "success"
                                result.success(true)
                                latch.countDown()
                            }
                            else -> result.notImplemented()
                        }
                    }
                e.dartExecutor.executeDartEntrypoint(
                    DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "backgroundMain")
                )
            } catch (ex: Exception) {
                latch.countDown()
            }
        }
        latch.await(8, TimeUnit.MINUTES)
        main.post { engine?.destroy() }
        return when (outcome) {
            "success" -> Result.success()
            "failure" -> Result.failure()
            else -> Result.retry()
        }
    }
}


/**
 * Обновление приложения: системный DownloadManager качает APK (прогресс в шторке,
 * можно свернуть приложение), по окончании сразу открывается установщик Android,
 * а если приложение свёрнуто — приходит уведомление «нажмите, чтобы установить».
 */
object SpendbikUpdate {
    private const val PREFS = "spendbik_update"
    private const val CHANNEL = "spendbik_updates"
    private const val NOTIF_ID = 9301

    @Volatile
    var resumed: android.app.Activity? = null

    fun start(
        act: android.app.Activity, url: String, version: String, title: String,
        doneTitle: String, doneText: String, failText: String
    ): String {
        if (url.isEmpty()) return "error"
        if (Build.VERSION.SDK_INT >= 26 && !act.packageManager.canRequestPackageInstalls()) {
            return try {
                act.startActivity(
                    Intent(
                        android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${act.packageName}")
                    )
                )
                "permission"
            } catch (e: Exception) {
                "error"
            }
        }
        return try {
            val dir = act.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: return "error"
            dir.mkdirs()
            dir.listFiles()?.forEach { if (it.name.endsWith(".apk")) it.delete() }
            val file = File(dir, "Spendbik-$version.apk")
            val req = DownloadManager.Request(Uri.parse(url))
                .setTitle(title)
                .setMimeType("application/vnd.android.package-archive")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
                .setDestinationUri(Uri.fromFile(file))
            val dm = act.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val id = dm.enqueue(req)
            act.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putLong("id", id)
                .putString("path", file.absolutePath)
                .putString("doneTitle", doneTitle)
                .putString("doneText", doneText)
                .putString("failText", failText)
                .putBoolean("ready", false)
                .apply()
            "ok"
        } catch (e: Exception) {
            "error"
        }
    }

    fun onComplete(ctx: Context, id: Long) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (p.getLong("id", -1L) != id) return
        val dm = ctx.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        var ok = false
        dm.query(DownloadManager.Query().setFilterById(id))?.use { c ->
            if (c.moveToFirst()) {
                val st = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                ok = st == DownloadManager.STATUS_SUCCESSFUL
            }
        }
        val path = p.getString("path", null)
        if (!ok || path == null || !File(path).exists()) {
            p.edit().putLong("id", -1L).apply()
            notify(ctx, p.getString("doneTitle", "Spendbik") ?: "Spendbik", p.getString("failText", "") ?: "", null)
            return
        }
        p.edit().putBoolean("ready", true).apply()
        val act = resumed
        if (act != null) {
            installIfReady(act)
        } else {
            notify(
                ctx,
                p.getString("doneTitle", "Spendbik") ?: "Spendbik",
                p.getString("doneText", "") ?: "",
                installIntent(ctx, File(path))
            )
        }
    }

    /** Если обновление скачано — открыть установщик (вызывается из активного окна). */
    fun installIfReady(act: android.app.Activity) {
        val p = act.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("ready", false)) return
        val path = p.getString("path", null) ?: return
        val f = File(path)
        p.edit().putBoolean("ready", false).putLong("id", -1L).apply()
        if (!f.exists()) return
        val nm = act.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(NOTIF_ID)
        try {
            act.startActivity(installIntent(act, f))
        } catch (e: Exception) {
            // нет установщика — ничего не делаем
        }
    }

    private fun installIntent(ctx: Context, f: File): Intent {
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.files", f)
        return Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
    }

    private fun notify(ctx: Context, title: String, text: String, intent: Intent?) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, title, NotificationManager.IMPORTANCE_HIGH)
            )
        }
        val target = intent ?: Intent(ctx, SpendbikActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pi = PendingIntent.getActivity(
            ctx, NOTIF_ID, target,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, CHANNEL) else {
            @Suppress("DEPRECATION")
            Notification.Builder(ctx)
        }
        val n = b.setSmallIcon(R.mipmap.ic_launcher_monochrome)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        try {
            nm.notify(NOTIF_ID, n)
        } catch (e: SecurityException) {
        }
    }
}

class SpendbikDownloadReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
        val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L)
        SpendbikUpdate.onComplete(context, id)
    }
}
