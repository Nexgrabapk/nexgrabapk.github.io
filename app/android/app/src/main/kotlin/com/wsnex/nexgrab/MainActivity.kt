package com.wsnex.nexgrab

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Doosri apps se share kiya hua link (Share -> NexGrab) Flutter tak pohanchata hai.
class MainActivity : FlutterActivity() {
    private var sharedText: String? = null
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nexgrab/share")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getShared" -> {
                    result.success(sharedText)
                    sharedText = null
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        readIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readIntent(intent)
        val text = sharedText
        if (text != null) {
            channel?.invokeMethod("shared", text)
            sharedText = null
        }
    }

    private fun readIntent(i: Intent?) {
        if (i == null) return
        if (i.action == Intent.ACTION_SEND && (i.type ?: "").startsWith("text/")) {
            sharedText = i.getStringExtra(Intent.EXTRA_TEXT)
        }
    }
}
