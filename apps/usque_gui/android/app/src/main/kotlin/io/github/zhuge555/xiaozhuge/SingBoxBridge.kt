package io.github.zhuge555.xiaozhuge

import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.nekohasekai.libbox.Libbox

/**
 * Dart <-> sing-box bridge. Core is libbox.aar (SagerNet/sing-box
 * v1.12.12, built via `make lib_android`) in android/app/libs/.
 * start/stop drive SingBoxVpnService, which owns the TUN and the
 * libbox PlatformInterface implementation.
 */
object SingBoxBridge {
    private const val CHANNEL = "io.github.zhuge555.xiaozhuge/singbox"

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "coreAvailable" -> result.success(true)
                        "coreVersion" -> result.success(Libbox.version())
                        "running" -> result.success(SingBoxVpnService.running)
                        "start" -> start(
                            context,
                            call.argument<String>("config") ?: "",
                            result,
                        )
                        "stop" -> {
                            context.startService(
                                Intent(context, SingBoxVpnService::class.java)
                                    .setAction(SingBoxVpnService.ACTION_STOP),
                            )
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("SINGBOX_ERROR", e.message, null)
                }
            }
    }

    private fun start(context: Context, config: String, result: MethodChannel.Result) {
        if (VpnService.prepare(context) != null) {
            result.error("VPN_PERMISSION", "VPN permission not granted", null)
            return
        }
        SingBoxVpnService.lastError = null
        val intent = Intent(context, SingBoxVpnService::class.java)
            .setAction(SingBoxVpnService.ACTION_START)
            .putExtra(SingBoxVpnService.EXTRA_CONFIG, config)
        context.startForegroundService(intent)
        // BoxService.start() runs on a service thread; poll briefly so
        // Dart gets the real outcome instead of a blind success.
        Thread {
            val deadline = System.currentTimeMillis() + 15_000
            while (System.currentTimeMillis() < deadline) {
                if (SingBoxVpnService.running) {
                    postResult(result) { it.success(null) }
                    return@Thread
                }
                SingBoxVpnService.lastError?.let { error ->
                    postResult(result) { it.error("SINGBOX_START", error, null) }
                    return@Thread
                }
                Thread.sleep(200)
            }
            postResult(result) {
                it.error("SINGBOX_TIMEOUT", "sing-box start timed out", null)
            }
        }.start()
    }

    private fun postResult(result: MethodChannel.Result, block: (MethodChannel.Result) -> Unit) {
        Handler(Looper.getMainLooper()).post { block(result) }
    }
}
