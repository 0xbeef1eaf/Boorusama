package com.degenk.boorusama

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity: FlutterFragmentActivity() {
    private var imageTranslationChannel: ImageTranslationChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MediaScannerChannel(applicationContext, messenger).register()
        CacheDocumentsChannel(this, messenger).register()
        WebViewCookieChannel(messenger).register()
        imageTranslationChannel?.dispose()
        imageTranslationChannel = ImageTranslationChannel(messenger).apply {
            register()
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        imageTranslationChannel?.dispose()
        imageTranslationChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
