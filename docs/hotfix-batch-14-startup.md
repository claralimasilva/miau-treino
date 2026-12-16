# Hotfix de inicialização após Batch 14

Relato de fechamento imediato do APK após atualização. v1.0.46 introduziu Health Connect e WorkManager; v1.0.47 incluiu Batch 14.5, main já contém Batch 15. Não há logcat do aparelho, portanto causa ainda não confirmada.

Hipótese: WorkManager inicia por ContentProvider antes de Flutter e não é capturado pelo catch Dart. Remover temporariamente a dependência e worker, retirar consultas fitness automáticas do ciclo da Home, bloquear autorização de segundo plano no bridge, manter leitura explícita e consentimento armazenado. Não mudar dados de treino, histórico, armazenamento seguro, package ID ou assinatura. O código antigo permanece no histórico Git; não reativar até reproduzir e corrigir.

Validação necessária: APK atualizado sobre instalação existente (sem limpar dados), abrir/fechar, verificar fichas e histórico, widgets, login, leitura manual fitness. Se persistir, obter stack trace AndroidRuntime/FATAL EXCEPTION via adb logcat ou relatório de erro do Android; não solicitar desinstalação. CI unitária não comprova abertura em aparelho real.

Referência: https://developer.android.com/develop/background-work/background-tasks/persistent/configuration/custom-configuration
