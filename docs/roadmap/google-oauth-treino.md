# Login Google — Miau Treino

Cliente público 093ea7f5-4a7c-493a-9030-93d99788a374, método none e callbacks confirmados no projeto miau-apps em 17/12/2026.

- Android: https://miau-conta.vercel.app/callback/miau-treino
- Web: https://miau-treino.vercel.app/
- MIAU_OAUTH_ENABLED=false por padrão; ativar apenas após aceite de segurança.
- Portal deve reconhecer ambos os callbacks, publicar página de retorno e assetlinks com SHA-256 de assinatura verificado.
- Confirmar regras por client_id e app_id em backup, GymCats (RPC/Edge/Storage), web push, fitness e exclusão de conta. Não liberar acesso global.
- Testar Google, conta existente, cancelamento, expiração, refresh, restauração, troca de conta e logout.
- Manter login por e-mail e uso offline. Não publicar segredos.
