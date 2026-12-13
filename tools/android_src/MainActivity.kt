package com.shriahgroup.shriah_erp

import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Same as the web app's WaShare plugin: sends a file (invoice picture / PDF) straight into a WhatsApp chat, attached. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shriah/wa_share").setMethodCallHandler { call, result ->
            if (call.method != "share") { result.notImplemented(); return@setMethodCallHandler }
            try {
                val src = File(call.argument<String>("path") ?: "")
                val mime = call.argument<String>("mime") ?: "application/octet-stream"
                val text = call.argument<String>("text") ?: ""
                val phone = call.argument<String>("phone") ?: ""
                val dir = File(cacheDir, "wa-share").apply { mkdirs() }
                val f = File(dir, src.name.replace(Regex("[^\\w.\\-]"), "_"))
                src.copyTo(f, overwrite = true)
                val uri = FileProvider.getUriForFile(this, "$packageName.washare", f)
                fun base(): Intent = Intent(Intent.ACTION_SEND).apply {
                    type = mime
                    putExtra(Intent.EXTRA_STREAM, uri)
                    if (text.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                var used: String? = null
                for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
                    val i = base().setPackage(pkg)
                    if (phone.isNotEmpty()) i.putExtra("jid", "$phone@s.whatsapp.net")
                    try { startActivity(i); used = pkg; break } catch (_: ActivityNotFoundException) { }
                }
                if (used == null) {
                    startActivity(Intent.createChooser(base(), "Share invoice"))
                    used = "chooser"
                }
                result.success(used)
            } catch (e: Exception) {
                result.error("share_failed", e.message ?: "Share failed", null)
            }
        }
    }
}
