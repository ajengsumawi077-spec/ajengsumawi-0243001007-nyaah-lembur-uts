package com.example.nyaah_lembur

import android.net.Uri
import android.app.Activity
import android.content.Intent
import android.provider.OpenableColumns
import java.io.File
import java.util.UUID
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val paymentProofRequestCode = 8407
    private var pendingPickerResult: MethodChannel.Result? = null

    private fun finishPaymentProofPicker(uri: Uri?) {
        val result = pendingPickerResult
        pendingPickerResult = null
        if (result == null) return
        if (uri == null) {
            result.success(null)
            return
        }
        try {
            result.success(cachePaymentProof(uri))
        } catch (error: Exception) {
            result.error("FILE_READ_FAILED", error.message ?: "Berkas tidak dapat dibaca.", null)
        }
    }

    @Deprecated("Deprecated in Android; retained for FlutterActivity compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != paymentProofRequestCode) return
        finishPaymentProofPicker(if (resultCode == Activity.RESULT_OK) data?.data else null)
    }

    private fun cachePaymentProof(uri: Uri): Map<String, Any> {
        var filename = "bukti-pembayaran"
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0) filename = cursor.getString(index) ?: filename
            }
        }
        val mime = contentResolver.getType(uri) ?: "application/octet-stream"
        val suffix = filename.substringAfterLast('.', "").takeIf { it.isNotBlank() }
            ?: when (mime) {
                "image/jpeg" -> "jpg"
                "image/png" -> "png"
                "application/pdf" -> "pdf"
                else -> "dat"
            }
        val cached = File(cacheDir, "payment-proof-${UUID.randomUUID()}.$suffix")
        var total = 0L
        try {
            contentResolver.openInputStream(uri)?.use { input ->
                cached.outputStream().use { output ->
                    val buffer = ByteArray(8192)
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        total += read
                        if (total > 5L * 1024L * 1024L) {
                            throw IllegalArgumentException("Ukuran berkas maksimal 5 MB.")
                        }
                        output.write(buffer, 0, read)
                    }
                }
            } ?: throw IllegalArgumentException("Berkas tidak dapat dibuka.")
            return mapOf(
                "uri" to Uri.fromFile(cached).toString(),
                "path" to cached.absolutePath,
                "filename" to filename,
                "mime" to mime,
                "size" to total,
            )
        } catch (error: Exception) {
            cached.delete()
            throw error
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "id.nyaahlembur/payment_file_picker",
        ).setMethodCallHandler { call, result ->
            if (call.method != "pickPaymentProof") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (pendingPickerResult != null) {
                result.error("PICKER_BUSY", "Pemilih berkas masih terbuka.", null)
                return@setMethodCallHandler
            }
            pendingPickerResult = result
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/jpeg", "image/png", "application/pdf"))
            }
            startActivityForResult(intent, paymentProofRequestCode)
        }
    }
}
