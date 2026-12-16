package com.clara.miautreino

import android.content.Context
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** Runs a short-lived Dart engine without an Activity. No credential crosses this channel. */
internal object FitnessBackgroundRunner {
    suspend fun deliver(context: Context, lease: FitnessWork.Lease): Boolean =
        withContext(Dispatchers.Main) {
            if (!FitnessWork.canDeliver(context, lease)) return@withContext true
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)
            val engine = FlutterEngine(context)
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
            val done = CompletableDeferred<Boolean>()
            val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "com.clara.miautreino/fitness_background")
            channel.setMethodCallHandler { call, result ->
                if (call.method == "finish") {
                    result.success(null)
                    done.complete(call.argument<Boolean>("success") == true)
                } else {
                    scope.launch {
                        try {
                            if (!FitnessWork.canDeliver(context, lease)) {
                                result.error("fitness_background_stopped", null, null)
                                return@launch
                            }
                            when (call.method) {
                                "begin" -> result.success(mapOf(
                                    "owner" to lease.owner,
                                    "activated" to lease.activated,
                                    "expires" to lease.expires,
                                ))
                                "guard" -> result.success(true)
                                "records" -> result.success(FitnessWork.backgroundRecords(context, lease))
                                "confirm" -> {
                                    val hash = call.argument<String>("hash") ?: throw IllegalArgumentException()
                                    FitnessWork.confirm(context, lease.owner, hash, lease)
                                    result.success(null)
                                }
                                else -> result.notImplemented()
                            }
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (_: Exception) {
                            result.error("fitness_background_failed", null, null)
                        }
                    }
                }
            }
            try {
                engine.dartExecutor.executeDartEntrypoint(
                    DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "fitnessBackgroundMain"),
                )
                withTimeoutOrNull(120_000L) { done.await() } ?: false
            } finally {
                channel.setMethodCallHandler(null)
                scope.cancel()
                engine.destroy()
            }
        }
}
