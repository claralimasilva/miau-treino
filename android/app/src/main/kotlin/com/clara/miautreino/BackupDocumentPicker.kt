package com.clara.miautreino

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.Executors

internal class BackupDocumentPicker(private val activity: Activity) {
    private companion object {
        const val EXPORT_REQUEST = 3701
        const val IMPORT_REQUEST = 3702
        const val MAX_BACKUP_BYTES = 16 * 1024 * 1024
    }

    private data class Operation(
        val request: Int,
        val result: MethodChannel.Result,
        val content: ByteArray? = null,
    )

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pending: Operation? = null
    private var closed = false

    fun bind(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.clara.miautreino/backup")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "export" -> {
                        val content = call.argument<String>("content")?.toByteArray(Charsets.UTF_8)
                        if (content == null || content.size > MAX_BACKUP_BYTES) {
                            result.error("invalid_backup", "Arquivo de backup inválido ou muito grande.", null)
                        } else {
                            launch(
                                Operation(EXPORT_REQUEST, result, content),
                                Intent(Intent.ACTION_CREATE_DOCUMENT)
                                    .addCategory(Intent.CATEGORY_OPENABLE)
                                    .setType("application/json")
                                    .putExtra(Intent.EXTRA_TITLE, "miau-treino-backup.json"),
                            )
                        }
                    }
                    "import" -> launch(
                        Operation(IMPORT_REQUEST, result),
                        Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("*/*"),
                    )
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun launch(operation: Operation, intent: Intent) {
        if (closed) {
            operation.result.error("backup_closed", "Seletor de arquivos indisponível.", null)
            return
        }
        if (pending != null) {
            operation.result.error("backup_busy", "Já existe uma operação de backup em andamento.", null)
            return
        }

        pending = operation
        try {
            activity.startActivityForResult(intent, operation.request)
        } catch (_: RuntimeException) {
            pending = null
            operation.result.error("no_picker", "Seletor de arquivos indisponível.", null)
        }
    }

    fun onActivityResult(request: Int, resultCode: Int, data: Intent?) {
        val operation = pending ?: return
        if (operation.request != request) return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            operation.result.success(null)
            return
        }

        executor.execute {
            try {
                val value: Any = if (operation.content != null) {
                    val output = activity.contentResolver.openOutputStream(uri, "wt")
                        ?: throw IOException("Destino indisponível.")
                    output.use { it.write(operation.content) }
                    true
                } else {
                    val input = activity.contentResolver.openInputStream(uri)
                        ?: throw IOException("Arquivo indisponível.")
                    input.use {
                        val result = ByteArrayOutputStream()
                        val buffer = ByteArray(8192)
                        var count = it.read(buffer)
                        while (count != -1) {
                            if (result.size() + count > MAX_BACKUP_BYTES) {
                                throw IOException("Arquivo de backup muito grande.")
                            }
                            result.write(buffer, 0, count)
                            count = it.read(buffer)
                        }
                        Charsets.UTF_8.newDecoder()
                            .decode(ByteBuffer.wrap(result.toByteArray())).toString()
                    }
                }
                mainHandler.post {
                    if (pending === operation) {
                        pending = null
                        operation.result.success(value)
                    }
                }
            } catch (_: IOException) {
                fail(operation)
            } catch (_: RuntimeException) {
                fail(operation)
            }
        }
    }

    private fun fail(operation: Operation) {
        mainHandler.post {
            if (pending === operation) {
                pending = null
                operation.result.error("backup_io", "Não foi possível acessar o arquivo de backup.", null)
            }
        }
    }

    fun close() {
        closed = true
        val operation = pending
        pending = null
        operation?.result?.error("backup_closed", "Operação interrompida.", null)
        executor.shutdownNow()
    }
}
