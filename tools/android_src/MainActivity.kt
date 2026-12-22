package com.shriahgroup.shriah_erp

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.content.FileProvider
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanner
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Same as the web app's WaShare plugin: sends a file (invoice picture / PDF) straight into a WhatsApp chat, attached. */
class MainActivity : FlutterActivity() {
    private val DOC_SCAN_REQUEST = 4217
    private var docResult: MethodChannel.Result? = null
    /** ML Kit document scanner result: the page(s), cropped, straightened and cleaned, as JPEG bytes. */
    private fun onDocScanResult(resultCode: Int, data: Intent?) {
        val r = docResult ?: return
        docResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            r.error("CANCELLED", "cancelled", null)
            return
        }
        val pages = GmsDocumentScanningResult.fromActivityResultIntent(data)?.pages ?: emptyList()
        if (pages.isEmpty()) {
            r.error("EMPTY", "No page scanned", null)
            return
        }
        try {
            r.success(pages.map { p -> contentResolver.openInputStream(p.imageUri)!!.use { it.readBytes() } })
        } catch (e: Exception) {
            r.error("read_failed", e.message ?: "Could not read the scanned page", null)
        }
    }

    @Deprecated("Activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == DOC_SCAN_REQUEST) {
            onDocScanResult(resultCode, data)
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    // ---- The phone's own speech recogniser, without any popup (web SpeechPlugin.java) ----
    private var speech: SpeechRecognizer? = null
    private var speechResult: MethodChannel.Result? = null
    private lateinit var speechChannel: MethodChannel

    private fun closeSpeech() {
        speech?.destroy()
        speech = null
    }

    private fun listen(lang: String?, result: MethodChannel.Result) {
        if (speechResult != null) { result.error("BUSY", "Already listening", null); return }
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            result.error("UNAVAILABLE", "Speech recognition is not available on this phone", null)
            return
        }
        closeSpeech()
        speechResult = result
        fun finish(send: (MethodChannel.Result) -> Unit) {
            val r = speechResult
            speechResult = null
            closeSpeech()
            if (r != null) send(r)
        }
        val rec = SpeechRecognizer.createSpeechRecognizer(this)
        speech = rec
        rec.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {
                speechChannel.invokeMethod("level", ((rmsdB + 2f) / 12f).coerceIn(0f, 1f).toDouble())
            }
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onError(error: Int) = finish {
                if (error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT) it.success(emptyList<String>())
                else it.error("ERR_$error", "Speech error $error", null)
            }
            override fun onResults(results: Bundle?) = finish {
                it.success(results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.toList() ?: emptyList<String>())
            }
            override fun onPartialResults(partialResults: Bundle?) {
                partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.let { speechChannel.invokeMethod("partial", it) }
            }
            override fun onEvent(eventType: Int, params: Bundle?) {}
        })
        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
            if (!lang.isNullOrEmpty()) putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
        }
        try {
            rec.startListening(i)
        } catch (e: Exception) {
            finish { it.error("START", "Could not start the microphone", null) }
        }
    }

    override fun onDestroy() {
        speechResult = null
        closeSpeech()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        speechChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shriah/speech")
        speechChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "listen" -> listen(call.argument<String>("lang"), result)
                "stop" -> { speech?.stopListening(); result.success(null) }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shriah/doc_scan").setMethodCallHandler { call, result ->
            if (call.method != "scan") { result.notImplemented(); return@setMethodCallHandler }
            if (docResult != null) { result.error("BUSY", "A scan is already open", null); return@setMethodCallHandler }
            val limit = (call.argument<Int>("pageLimit") ?: 6).coerceIn(1, 10)
            val options = GmsDocumentScannerOptions.Builder()
                .setGalleryImportAllowed(call.argument<Boolean>("gallery") ?: true)
                .setPageLimit(limit)
                .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_JPEG)
                .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
                .build()
            docResult = result
            val scanner: GmsDocumentScanner = GmsDocumentScanning.getClient(options)
            scanner.getStartScanIntent(this)
                .addOnSuccessListener { sender ->
                    startIntentSenderForResult(sender, DOC_SCAN_REQUEST, null, 0, 0, 0)
                }
                .addOnFailureListener { e ->
                    docResult?.error("UNAVAILABLE", "Scanner not available: ${e.message}", null)
                    docResult = null
                }
        }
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
