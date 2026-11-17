package app.fitted.fitted

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Besides hosting the app, takes what other apps share into Fitted (a link as text, or a picture)
 * and hands it to the Dart side over the "fitted/share" channel, which opens it as a look.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var shared: HashMap<String, Any?>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fitted/share")
        ch.setMethodCallHandler { call, result ->
            if (call.method == "take") {
                result.success(shared)
                shared = null
            } else {
                result.notImplemented()
            }
        }
        channel = ch
        read(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        read(intent)
        if (shared != null) channel?.invokeMethod("shared", null)
    }

    private fun read(intent: Intent?) {
        if (intent == null || intent.action != Intent.ACTION_SEND) return
        val text: String? = intent.getStringExtra(Intent.EXTRA_TEXT)
        var picture: ByteArray? = null
        @Suppress("DEPRECATION")
        val uri: Uri? = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        if (uri != null) {
            try {
                contentResolver.openInputStream(uri)?.use { input ->
                    val bytes = input.readBytes()
                    // a photo, not a video: anything huge is left alone
                    if (bytes.size <= 40 * 1024 * 1024) picture = bytes
                }
            } catch (e: Exception) {
                // a picture the sharing app no longer lets us read: the link (if any) still works
            }
        }
        if (text != null || picture != null) {
            shared = hashMapOf("text" to text, "picture" to picture)
        }
    }
}
