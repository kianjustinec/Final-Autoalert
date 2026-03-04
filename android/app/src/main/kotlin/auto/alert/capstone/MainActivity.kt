package auto.alert.capstone

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.InputStreamReader

class MainActivity : FlutterActivity() {
    private val channelName = "auto.alert.capstone/app_check"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getDebugTokenProp" -> {
                        try {
                            val token = getSystemProp("debug.firebase.appcheck.debug_token")
                            result.success(token)
                        } catch (e: Exception) {
                            result.error("getprop_error", e.localizedMessage, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getSystemProp(key: String): String {
        // Avoid using hidden android.os.SystemProperties API; shell out to getprop instead.
        val proc = Runtime.getRuntime().exec(arrayOf("getprop", key))
        proc.inputStream.use { input ->
            BufferedReader(InputStreamReader(input)).use { reader ->
                val line = reader.readLine()
                return line?.trim().orEmpty()
            }
        }
    }
}
