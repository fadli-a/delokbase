package com.delokbase.app

import android.graphics.BitmapFactory
import com.google.firebase.Firebase
import com.google.firebase.ai.InferenceMode
import com.google.firebase.ai.OnDeviceConfig
import com.google.firebase.ai.OnDeviceModelStatus
import com.google.firebase.ai.ai
import com.google.firebase.ai.type.PublicPreviewAPI
import com.google.firebase.ai.type.content
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(PublicPreviewAPI::class)
class MainActivity : FlutterActivity() {
    private val aiScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "delokbase/hybrid_ai")
            .setMethodCallHandler { call, result ->
                if (call.method != "isAvailable" && call.method != "generate") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                aiScope.launch {
                    try {
                        val modelName = requireNotNull(call.argument<String>("model"))
                        val model = Firebase.ai().generativeModel(
                            modelName = modelName,
                            onDeviceConfig = OnDeviceConfig(mode = InferenceMode.ONLY_ON_DEVICE)
                        )
                        if (call.method == "isAvailable") {
                            result.success(model.onDeviceExtension?.checkStatus() == OnDeviceModelStatus.AVAILABLE)
                        } else {
                            val prompt = requireNotNull(call.argument<String>("prompt"))
                            val bytes = call.argument<ByteArray>("photo")
                            val text = withContext(Dispatchers.Default) {
                                val bitmap = bytes?.let { data ->
                                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                                    BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
                                    val options = BitmapFactory.Options()
                                    while (maxOf(bounds.outWidth, bounds.outHeight) / options.inSampleSize > 2048) {
                                        options.inSampleSize *= 2
                                    }
                                    requireNotNull(BitmapFactory.decodeByteArray(data, 0, data.size, options))
                                }
                                try {
                                    model.generateContent(content {
                                        bitmap?.let { image(it) }
                                        text(prompt)
                                    }).text
                                } finally {
                                    bitmap?.recycle()
                                }
                            }
                            result.success(mapOf("text" to text, "runtime" to "gemini-nano"))
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        result.error("local_inference", e.localizedMessage, null)
                    }
                }
            }
    }

    override fun onDestroy() {
        aiScope.cancel()
        super.onDestroy()
    }
}
