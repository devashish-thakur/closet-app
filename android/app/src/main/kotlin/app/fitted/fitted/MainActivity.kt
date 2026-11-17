package app.fitted.fitted

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Besides hosting the app, takes what other apps share into Fitted (a link as text, or a picture)
 * and hands it to the Dart side over the "fitted/share" channel, which opens it as a look.
 *
 * The activity is singleTask, so a share always reaches the one running app (never a second copy
 * with its own view of the closet). A shared picture is read off the main thread (it may still be
 * downloading from a cloud photo library). Each share is handed over once: reopening the app from
 * the recent-apps list does not import it again.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var shared: HashMap<String, Any?>? = null
    private val main = Handler(Looper.getMainLooper())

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
        setIntent(intent)
        read(intent)
    }

    private fun read(intent: Intent?) {
        if (intent == null || intent.action != Intent.ACTION_SEND) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        if (intent.getBooleanExtra(HANDLED, false)) return
        intent.putExtra(HANDLED, true)
        val text: String? = intent.getStringExtra(Intent.EXTRA_TEXT)
        @Suppress("DEPRECATION")
        val uri: Uri? = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        Thread {
            var picture: ByteArray? = null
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
                main.post {
                    shared = hashMapOf("text" to text, "picture" to picture)
                    channel?.invokeMethod("shared", null)
                }
            }
        }.start()
    }

    companion object {
        private const val HANDLED = "app.fitted.share.handled"
    }
}
