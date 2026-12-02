package ru.povarspravka.app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.Future

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "ru.povarspravka.app/backup_file"
        private const val REQUEST_JSON = 4101
        private const val MAX_BYTES = 2 * 1024 * 1024
    }

    private var channel: MethodChannel? = null
    private var pending: MethodChannel.Result? = null
    private val reader = Executors.newSingleThreadExecutor()
    private var readTask: Future<*>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler { call, result ->
                if (call.method != "pickJson") {
                    result.notImplemented()
                } else if (pending != null) {
                    result.error("busy", "Выбор файла уже открыт", null)
                } else {
                    pending = result
                    openDocument("application/json")
                }
            }
        }
    }

    private fun openDocument(mime: String) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            startActivityForResult(intent, REQUEST_JSON)
        } catch (_: ActivityNotFoundException) {
            if (mime != "*/*") openDocument("*/*")
            else finishError("unavailable", "На устройстве нет приложения для выбора файла")
        } catch (_: Exception) {
            finishError("open_failed", "Не удалось открыть выбор файла")
        }
    }

    @Deprecated("Android activity result bridge used without additional packages")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_JSON) return
        val reply = pending ?: return
        if (resultCode != Activity.RESULT_OK) {
            pending = null
            reply.success(null)
            return
        }
        val uri = data?.data
        if (uri == null) {
            finishError("read_failed", "Выбранный файл недоступен")
            return
        }
        // Read off the UI thread. Both sides enforce the same byte limit;
        // no broad storage permission or persistent URI access is required.
        readTask = reader.submit {
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    while (true) {
                        if (Thread.currentThread().isInterrupted) return@submit
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (output.size() + count > MAX_BYTES) {
                            throw BackupTooLargeException()
                        }
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                } ?: throw IllegalStateException("No input stream")
                runOnUiThread {
                    if (pending === reply) {
                        pending = null
                        reply.success(bytes)
                    }
                }
            } catch (_: BackupTooLargeException) {
                runOnUiThread {
                    if (pending === reply) finishError("too_large", "Файл слишком большой. Максимум — 2 МБ.")
                }
            } catch (_: Exception) {
                runOnUiThread {
                    if (pending === reply) finishError("read_failed", "Не удалось прочитать файл. Выберите его повторно.")
                }
            }
        }
    }

    private fun finishError(code: String, message: String) {
        val reply = pending
        pending = null
        reply?.error(code, message, null)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        readTask?.cancel(true)
        finishError("interrupted", "Выбор файла прерван. Выберите файл повторно.")
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        readTask?.cancel(true)
        reader.shutdownNow()
        finishError("interrupted", "Выбор файла прерван. Выберите файл повторно.")
        super.onDestroy()
    }

    private class BackupTooLargeException : Exception()
}
