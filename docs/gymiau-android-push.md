# Alertas do GymCats em segundo plano

No app, a comunidade se chama GymCats. Os IDs técnicos de rotas, banco e
canal Android mantêm o prefixo histórico `gymiau` para preservar compatibilidade.

Este batch não ativa nem envia alertas por si só. O sino do GymCats é a fonte
dos avisos. Android sem Firebase configurado mantém o fluxo anterior. A PWA,
o alarme de descanso e as preferências existentes não mudam.

## Preparar e validar

1. Registrar o aplicativo Android `com.clara.miautreino` no projeto FCM
   Miau Apps, atualmente com ID `miauboxd`. Não basta copiar a configuração Android de outro
   pacote. Na release assinada, guardar somente esses quatro campos como objeto JSON no
   segredo `GYMIAU_FCM_ANDROID_CONFIG` do GitHub Actions (nunca o arquivo com outros apps).
   Em builds locais, os mesmos valores podem ser configurados no ambiente de compilação:
   `GYMIAU_FCM_APP_ID`, `GYMIAU_FCM_SENDER_ID`, `GYMIAU_FCM_API_KEY` e
   `GYMIAU_FCM_PROJECT_ID`. Usar somente os valores do aplicativo registrado.
2. Em banco de teste com o batch 19.01, validar registro autenticado, isolamento
   de contas, opt-out, expiração, publicação excluída, usuário removido do
   grupo, reprocessamento e token inválido. Aplicar o SQL de registro e fila
   só depois de verificar o estado da guarda OAuth; a migração deve falhar
   por inteiro se a guarda estiver diferente. Não coloque credenciais no SQL.
3. Implantar a Edge Function `gymiau-android-push` sem verificação JWT no
   gateway **apenas** para o cron privado. Ela exige o token próprio de
   despacho e é bloqueada até `GYMIAU_ANDROID_PUSH_ENABLED=true`. Definir
   `GYMIAU_ANDROID_PUSH_DISPATCH_TOKEN` de 32 bytes hex e
   `GYMIAU_FCM_SERVICE_ACCOUNT` nos segredos da Edge, nunca no app nem no
   GitHub. A conta de serviço só precisa permissão de envio no projeto alvo.
   Se o projeto Supabase compartilhado já tiver a conta do Firebase Miau Apps
   configurada, `GYMIAU_FCM_USE_MIAU_APPS_ACCOUNT=true` autoriza reutilizar o
   segredo `MIAU_FIREBASE_SERVICE_ACCOUNT` internamente, sem copiar sua chave.
   A credencial dedicada, se existir, tem prioridade. Ambos os caminhos exigem
   que o projeto Firebase seja `miauboxd`.
   A verificação autenticada `X-Miau-Check: readiness` testa somente o OAuth
   do Google e funciona com o envio desligado. Não consulta a fila nem envia
   avisos; a aceitação do envio ainda deve ser testada no dispositivo.
4. Após homologação e autorização da ativação, agendar uma chamada por minuto
   em Supabase Cron com credencial no Vault, nunca no texto público do job.
   Configurar cada build/release Android que deverá oferecer o recurso.
5. Em dois logins de teste, ativar pelo sino e testar comentário, reação e
   nova publicação com o app aberto, alternado e tela travada, incluindo
   retornar ao app sem repetir a notificação. Depois desabilitar, sair da conta
   e testar revogação de acesso. **Forçar parada** não é um caso de entrega:
   reabrir o app uma vez para o Android permitir novamente.

FCM envia apenas tipo, destinatário, registro do dispositivo, identificador do
aviso e validade. Nenhum nome, comentário ou legenda sai no payload. A chave
de envio e os tokens de registro não devem ser impressos nos logs.
