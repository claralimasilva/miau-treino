package com.clara.miautreino

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.health.connect.client.PermissionController

// Isolated Activity keeps existing FlutterActivity, widget and document flows unchanged.
class FitnessPermissionActivity : ComponentActivity() {
    private val launcher = registerForActivityResult(
        PermissionController.createRequestPermissionResultContract(),
    ) {
        setResult(Activity.RESULT_OK)
        finish()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            try {
                launcher.launch(setOf(FitnessBridge.exercisePermission))
            } catch (_: Exception) {
                setResult(Activity.RESULT_CANCELED)
                finish()
            }
        }
    }
}

class FitnessRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AlertDialog.Builder(this)
            .setTitle("Miau Treino • Privacidade")
            .setMessage(
                "A integração com a Conexão Saúde é opcional. A permissão de leitura é " +
                    "limitada a sessões de exercício. Não solicitamos passos, frequência cardíaca, " +
                    "sono ou rotas. Nesta etapa, nenhum exercício é importado ou publicado. " +
                    "Você pode retirar a permissão a qualquer momento na Conexão Saúde.",
            )
            .setPositiveButton("Fechar") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
