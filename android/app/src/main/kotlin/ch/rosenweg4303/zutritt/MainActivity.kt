package ch.rosenweg4303.zutritt

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    private val chipLeser by lazy { ChipLeser(this) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, ChipLeser.KANAL).setStreamHandler(chipLeser)
    }

    override fun onResume() {
        super.onResume()
        chipLeser.ein()
    }
}
