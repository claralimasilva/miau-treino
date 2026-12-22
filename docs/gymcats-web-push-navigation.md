# GymCats: notificações no iPhone/Web e navegação ao grupo

Este batch é separado do #163 para permitir a publicação dos ajustes de treino sem esperar a integração Web Push. Começar após o #163, revalidar a base main e preservar o dispatcher Android já instalado.

## Interface e abertura da notificação

- Android e PWA: ao tocar um aviso social, inclusive com o app aberto em outra aba, abrir o GymCats e o grupo correspondente. Resolver identificador opaco do aviso pela conta autenticada/associação ao grupo; não colocar título privado, dados do grupo ou IDs de terceiros no payload do push. Se perdeu acesso, aviso expirou ou conta mudou, abrir fallback seguro da central sem expor dados nem redirecionar para grupo errado.
- Cold/warm start, múltiplos cliques, alternância de aba, login/logout e conexão lenta: ticket curto, one-use, account scoped. Android preserva owner/device/event key e flags atuais. Não concluir ação em nome da pessoa ao tocar.
- No Web/iPhone, disponibilizar permissão de notificação social do GymCats no sino/ajustes do app, separada de lembretes de treino, com status claro e orientação para instalar no início em iOS 16.4+. Não pedir repetidamente a permissão, nem desativar notificações de treino quando usuário desativar apenas o GymCats.

## Web Push social

- Reusar transporte ServiceWorker/VAPID existente somente após confirmar isolamento e contrato. O Web Push de lembretes atual não despacha atividades GymCats; uma assinatura do browser pode servir os dois tipos, mas consentimento, registro e revogação devem ser independentes e app/account-scoped. Não compartilhar tabela de dispositivos sem restrição por app.
- Registro server-side autenticado com validação de app, titular/dispositivo, endpoint HTTPS permitido, esquema/limites, expiração, revogação e isolamento da sessão; armazenamento privado de subscription, jobs e credenciais. O backend nunca confia no grupo fornecido pelo cliente. Manter registros e preferências Android existentes.
- Eventos públicos/privados conforme visibilidade de grupo e participação, com deduplicação por evento/dispositivo, cutoff de ativação (não reenviar histórico), retry limitado e filas restritas ao serviço. Gate de ativação inicialmente desligado; nada de push real/sintético sem necessidade. As notificações web não devem vir de polling do app.
- Payload mínimo, ticket de aviso e de inscrição social, validade e tipo; service worker confere consentimento local, conta e expiração, dedupe e clique abre/foca PWA do mesmo origin. Link externo ou arbitrário é rejeitado. Sem chaves administrativas ou credenciais no app.

## Aceite

- Testes de contrato do servidor e de navegação Android/PWA: app fechado (normalmente, sem force-stop), outra aba, grupos removidos/membership revogada, conta antiga, permissão negada, inscrição expirada, dois tipos de notificação independentes, deduplicação e ausência de replay.
- Verificações locais/CI agrupadas: Android/web, privacidade e RLS. Não criar builds intermediários nem ativar em produção antes de validar a configuração. A mantenedora não exige teste físico artificial de push; não declarar entrega física sem evidência.
