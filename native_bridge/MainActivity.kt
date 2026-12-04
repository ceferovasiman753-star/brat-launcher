import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val runtimeChannelName = "asiman.core/runtime"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, runtimeChannelName).setMethodCallHandler { call, result ->
            val nativeLibDir = applicationInfo.nativeLibraryDir
            val coreTranslator = File(nativeLibDir, "libasiman_translator.so")
            val coreRuntime = File(nativeLibDir, "libasiman_runtime.so")

            when (call.method) {
                "getCoreInfo" -> {
                    val present = coreTranslator.exists() && coreRuntime.exists()
                    result.success(
                        mapOf(
                            "nativeLibDir" to nativeLibDir,
                            "corePresent" to present
                        )
                    )
                }
                "executeBinary" -> {
                    val binaryPath = call.argument<String>("binaryPath") ?: ""
                    val optimizeMemory = call.argument<Boolean>("optimizeMemory") ?: true

                    if (!coreTranslator.exists() || !coreRuntime.exists()) {
                        result.success(
                            mapOf(
                                "started" to false,
                                "message" to "Нативные библиотеки ядра (libasiman_translator.so, libasiman_runtime.so) не добавлены в эту сборку.\n" +
                                    "Чтобы Асиман Runner запускал компьютерные программы автономно, при сборке в GitHub Actions укажи секрет ASIMAN_CORE_URL с архивом библиотек ядра."
                            )
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val pb = ProcessBuilder(coreTranslator.absolutePath, coreRuntime.absolutePath, binaryPath)
                        pb.environment().putAll(
                            mapOf(
                                "ASIMAN_CORE_DIR" to nativeLibDir,
                                "ASIMAN_LOW_RAM" to if (optimizeMemory) "1" else "0"
                            )
                        )
                        pb.redirectErrorStream(true)
                        val process = pb.start()
                        result.success(
                            mapOf(
                                "started" to true,
                                "message" to "Процесс запущен в автономной среде Асиман Core (PID: ${process.hashCode()})."
                            )
                        )
                    } catch (e: Exception) {
                        result.success(
                            mapOf(
                                "started" to false,
                                "message" to "Ошибка запуска ядра Асиман: ${e.message}"
                            )
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
