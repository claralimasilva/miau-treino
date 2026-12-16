package com.clara.miautreino

import android.app.Activity
import android.app.AlertDialog
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
import androidx.health.connect.client.permission.HealthPermission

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
                val background = intent.getBooleanExtra("background", false)
                val permissions = if (background) {
                    val client = HealthConnectClient.getOrCreate(this)
                    if (client.features.getFeatureStatus(
                            HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_IN_BACKGROUND,
                        ) != HealthConnectFeatures.FEATURE_STATUS_AVAILABLE) {
                        setResult(Activity.RESULT_CANCELED)
                        finish()
                        return
                    }
                    setOf(HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND)
                } else setOf(FitnessBridge.exercisePermission)
                launcher.launch(permissions)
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
                    "sono ou rotas. A leitura em segundo plano exige autorização separada. " +
                    "A fila local guarda somente identificadores derivados, sem envio à nuvem nesta etapa. " +
                    "Você pode retirar a permissão a qualquer momento na Conexão Saúde.",
            )
            .setPositiveButton("Fechar") { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .show()
    }
}
