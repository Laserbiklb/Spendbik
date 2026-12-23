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
import android.media.ExifInterface
import android.graphics.Matrix
import java.io.ByteArrayInputStream
import java.util.concurrent.Executors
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
                        if (bytes == null) {
                            result.success(null)
                        } else {
                            // сжатие большого фото занимает время — не в главном потоке
                            SpendbikImages.async({ SpendbikImages.compressJpeg(bytes, maxSide, quality) }) {
                                result.success(it)
                            }
                        }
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
                        SpendbikNotify.saveRepeat(
                            this, id,
                            call.argument<Int>("repeatDays") ?: 0,
                            call.argument<String>("repeatTitle") ?: title,
                            call.argument<String>("repeatText") ?: text
                        )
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
        // Окно пересоздано (поворот, возврат после выгрузки из памяти) или открыто
        // из списка недавних — старый «Поделиться» уже обработан, второй раз не берём.
        val fromHistory = ((intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !fromHistory) handleShare(intent)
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
        handleShare(intent)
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

    private fun handleShare(intent: Intent?) {
        if (intent == null || intent.action != Intent.ACTION_SEND) return
        val uri: Uri? = if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
        if (uri == null) return
        // Чтобы поворот экрана не распознал тот же файл ещё раз.
        intent.action = Intent.ACTION_MAIN
        // Большой файл читаем не в главном потоке, иначе окно «замирает».
        SpendbikImages.async({ readUri(uri) }) { data ->
            if (data == null) return@async
            pendingShared = data
            // Flutter забирает файл сам при старте (takeShared); уже открытому окну — сигнал
            channel?.invokeMethod("shared", null)
        }
    }

    private fun readUri(uri: Uri): Map<String, Any>? {
        return try {
            val mime = contentResolver.getType(uri) ?: "application/octet-stream"
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (bytes == null) null else mapOf("bytes" to bytes, "mime" to mime)
        } catch (e: Exception) {
            null
        } catch (e: OutOfMemoryError) {
            null
        }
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
        SpendbikImages.async({ readUri(uri) }) { r?.success(it) }
    }
}

/** Работа с фото: сжатие (с учётом поворота из EXIF) и фоновый поток. */
object SpendbikImages {
    private val pool = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** Выполнить [work] в фоновом потоке, а [done] — снова в главном. */
    fun <T> async(work: () -> T?, done: (T?) -> Unit) {
        pool.execute {
            val v = try {
                work()
            } catch (e: Throwable) {
                null
            }
            main.post { done(v) }
        }
    }

    /** Насколько повернуть фото, чтобы оно стояло ровно (камера пишет это в EXIF). */
    private fun rotation(bytes: ByteArray): Int {
        if (Build.VERSION.SDK_INT >= 24) {
            try {
                return when (ExifInterface(ByteArrayInputStream(bytes)).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL
                )) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270
                    else -> 0
                }
            } catch (e: Exception) {
            }
        }
        return 0
    }

    /** Уменьшает фото до maxSide по длинной стороне и сохраняет в JPEG. */
    fun compressJpeg(bytes: ByteArray, maxSide: Int, quality: Int): ByteArray? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSide) sample *= 2
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        var bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts) ?: return null
        val longSide = maxOf(bmp.width, bmp.height)
        val k = if (longSide > maxSide) maxSide.toFloat() / longSide else 1f
        val rot = rotation(bytes)
        if (k < 1f || rot != 0) {
            // JPEG без EXIF после сжатия: поворот применяем к самой картинке
            val m = Matrix()
            if (k < 1f) m.postScale(k, k)
            if (rot != 0) m.postRotate(rot.toFloat())
            val turned = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
            if (turned != bmp) bmp.recycle()
            bmp = turned
        }
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, quality, out)
        bmp.recycle()
        return out.toByteArray()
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

    /** Повтор через [days] дней (0 — не повторять) с общим текстом. */
    fun saveRepeat(ctx: Context, id: Int, days: Int, title: String, text: String) {
        val e = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        if (days > 0) {
            e.putInt("r$id", days).putString("rt$id", title).putString("rx$id", text)
        } else {
            e.remove("r$id").remove("rt$id").remove("rx$id")
        }
        e.apply()
    }

    /**
     * Уведомление показано. Если оно повторяется (итог недели), ставим следующее —
     * на случай, если приложение не откроют всю неделю. Текст общий: точные цифры
     * посчитает само приложение, когда его откроют.
     */
    fun rearmRepeat(ctx: Context, id: Int) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val days = p.getInt("r$id", 0)
        if (days <= 0) return
        val step = days * 24L * 60 * 60 * 1000
        var at = p.getLong("a$id", 0L)
        if (at <= 0L) return
        while (at <= System.currentTimeMillis()) at += step
        save(ctx, id, p.getString("rt$id", "") ?: "", p.getString("rx$id", "") ?: "", at)
        arm(ctx, id, at)
    }

    fun cancel(ctx: Context, id: Int) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        am.cancel(pending(ctx, id))
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .remove("t$id").remove("x$id").remove("a$id")
            .remove("r$id").remove("rt$id").remove("rx$id").apply()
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

    /** Можно ли сейчас показывать уведомления (не выключены ли они в настройках). */
    fun enabled(ctx: Context): Boolean {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return if (Build.VERSION.SDK_INT >= 24) nm.areNotificationsEnabled() else true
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
        val id = intent.getIntExtra(SpendbikNotify.EXTRA_ID, 1)
        SpendbikNotify.show(context, id)
        SpendbikNotify.rearmRepeat(context, id)
    }
}

class SpendbikBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        // будильники в прошлом (телефон был выключен) сдвигаем на следующий раз
        val p = context.getSharedPreferences("spendbik_notify", Context.MODE_PRIVATE)
        for (key in p.all.keys) {
            if (!key.startsWith("r") || key.startsWith("rt") || key.startsWith("rx")) continue
            val id = key.substring(1).toIntOrNull() ?: continue
            if (p.getLong("a$id", 0L) <= System.currentTimeMillis()) SpendbikNotify.rearmRepeat(context, id)
        }
        SpendbikNotify.rearmAll(context)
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
        // Окно приложения открыто — оно само распознаёт очередь (иначе чек уйдёт дважды).
        // При сворачивании приложение снова попросит фоновую работу.
        if (SpendbikUpdate.resumed != null) return Result.success()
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
                            "compressJpeg" -> {
                                val bytes = call.argument<ByteArray>("bytes")
                                val maxSide = call.argument<Int>("maxSide") ?: 1600
                                val quality = call.argument<Int>("quality") ?: 80
                                if (bytes == null) {
                                    result.success(null)
                                } else {
                                    SpendbikImages.async({ SpendbikImages.compressJpeg(bytes, maxSide, quality) }) {
                                        result.success(it)
                                    }
                                }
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
            val p = act.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val dm = act.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            // Повторное нажатие «Установить»: та же версия уже качается — вторую загрузку не начинаем.
            val oldId = p.getLong("id", -1L)
            if (oldId != -1L) {
                val st = status(dm, oldId)
                val active = st == DownloadManager.STATUS_PENDING || st == DownloadManager.STATUS_RUNNING ||
                    st == DownloadManager.STATUS_PAUSED
                if (active && p.getString("version", "") == version) return if (SpendbikNotify.enabled(act)) "ok" else "ok-silent"
                // другая версия или старая загрузка оборвалась — убираем её
                try {
                    dm.remove(oldId)
                } catch (e: Exception) {
                }
            }
            val dir = act.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: return "error"
            dir.mkdirs()
            dir.listFiles()?.forEach { if (it.name.endsWith(".apk")) it.delete() }
            val file = File(dir, "Spendbik-$version.apk")
            val req = DownloadManager.Request(Uri.parse(url))
                .setTitle(title)
                .setMimeType("application/vnd.android.package-archive")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
                .setDestinationUri(Uri.fromFile(file))
            val id = dm.enqueue(req)
            p.edit()
                .putLong("id", id)
                .putString("version", version)
                .putString("path", file.absolutePath)
                .putString("doneTitle", doneTitle)
                .putString("doneText", doneText)
                .putString("failText", failText)
                .putBoolean("ready", false)
                .apply()
            // Уведомления выключены — «нажмите, чтобы установить» не придёт;
            // окно скажет вернуться в приложение самому.
            if (SpendbikNotify.enabled(act)) "ok" else "ok-silent"
        } catch (e: Exception) {
            "error"
        }
    }

    /** Статус загрузки в DownloadManager (-1 — такой загрузки нет). */
    private fun status(dm: DownloadManager, id: Long): Int {
        return try {
            dm.query(DownloadManager.Query().setFilterById(id))?.use { c ->
                if (c.moveToFirst()) c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)) else -1
            } ?: -1
        } catch (e: Exception) {
            -1
        }
    }

    /** Где DownloadManager на самом деле сохранил файл (может отличаться от заказанного). */
    private fun localPath(dm: DownloadManager, id: Long): String? {
        return try {
            dm.query(DownloadManager.Query().setFilterById(id))?.use { c ->
                if (!c.moveToFirst()) return@use null
                val u = c.getString(c.getColumnIndexOrThrow(DownloadManager.COLUMN_LOCAL_URI)) ?: return@use null
                Uri.parse(u).path
            }
        } catch (e: Exception) {
            null
        }
    }

    /** Номер сборки (versionCode) файла APK, null — файл не читается. */
    private fun apkCode(ctx: Context, f: File): Long? {
        return try {
            val info = ctx.packageManager.getPackageArchiveInfo(f.absolutePath, 0) ?: return null
            if (info.packageName != ctx.packageName) return null
            if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
        } catch (e: Exception) {
            null
        }
    }

    private fun installedCode(ctx: Context): Long {
        return try {
            val info = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
            if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
        } catch (e: Exception) {
            0L
        }
    }

    /** Удалить скачанные APK, которые уже не новее установленной версии. */
    fun cleanupOld(ctx: Context) {
        try {
            val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (p.getLong("id", -1L) != -1L) return // идёт загрузка или ждёт установки
            val dir = ctx.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: return
            val mine = installedCode(ctx)
            dir.listFiles()?.forEach {
                if (!it.name.endsWith(".apk")) return@forEach
                val code = apkCode(ctx, it)
                if (code == null || code <= mine) it.delete()
            }
        } catch (e: Exception) {
        }
    }

    fun onComplete(ctx: Context, id: Long) {
        val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (p.getLong("id", -1L) != id) return
        val dm = ctx.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        val st = status(dm, id)
        // Сигнал пришёл, а загрузка ещё не закончилась (бывает при отмене или на некоторых
        // телефонах) — ждём настоящего окончания.
        if (st != DownloadManager.STATUS_SUCCESSFUL && st != DownloadManager.STATUS_FAILED && st != -1) return
        // загрузку отменили в шторке — молча забываем о ней
        if (st == -1) {
            p.edit().putLong("id", -1L).apply()
            return
        }
        val ok = st == DownloadManager.STATUS_SUCCESSFUL
        val path = localPath(dm, id) ?: p.getString("path", null)
        if (!ok || path == null || !File(path).exists()) {
            p.edit().putLong("id", -1L).apply()
            notify(ctx, p.getString("doneTitle", "Spendbik") ?: "Spendbik", p.getString("failText", "") ?: "", null)
            return
        }
        p.edit().putBoolean("ready", true).putString("path", path).apply()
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
        val id = p.getLong("id", -1L)
        if (!p.getBoolean("ready", false)) {
            if (id == -1L) {
                cleanupOld(act)
                return
            }
            // Сигнал об окончании мог потеряться (телефон перезагрузили, приложение
            // выгрузили) — спрашиваем DownloadManager сами.
            val dm = act.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            when (status(dm, id)) {
                DownloadManager.STATUS_SUCCESSFUL -> {
                    val lp = localPath(dm, id)
                    val e = p.edit().putBoolean("ready", true)
                    if (lp != null) e.putString("path", lp)
                    e.apply()
                }
                DownloadManager.STATUS_FAILED, -1 -> {
                    p.edit().putLong("id", -1L).apply()
                    return
                }
                else -> return // ещё качается
            }
        }
        val path = p.getString("path", null) ?: return
        val f = File(path)
        p.edit().putBoolean("ready", false).putLong("id", -1L).apply()
        val nm = act.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!f.exists()) return
        // Обновление уже установлено (например, через уведомление) — второй раз
        // установщик не открываем, файл удаляем.
        val code = apkCode(act, f)
        if (code == null || code <= installedCode(act)) {
            nm.cancel(NOTIF_ID)
            f.delete()
            return
        }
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
