# Miau Treino Web na Vercel

## Implantação paralela (#145)

- Projeto: `miau-treino` na equipe Vercel miau-apps; domínio pretendido `miau-treino.vercel.app`.
- Build Flutter 3.50.3 na raiz (`/`), ícones e cache offline existentes. GitHub Pages permanece publicado e não redireciona.
- O endereço antigo e o novo são origens diferentes: o navegador não transfere armazenamento, sessão, cache nem permissões automaticamente. Antes da migração, sincronize e confirme o backup na nuvem ou exporte um backup local pelos Ajustes. Na nova origem, entre com a mesma conta e restaure, ou importe o arquivo. Não apague a instalação antiga até verificar treinos e histórico. Quem não tem conta pode usar exportação/importação.
- Links GymCats antigos continuam válidos. Os novos links na origem Vercel também são aceitos, mas a geração permanece na origem antiga até o aceite.
- Revalidar instalação iOS, notificações, política CORS de Web Push, atualização e cache na origem nova. Renovar inscrições de push com consentimento quando necessário.
- Não ativar OAuth Google nesta etapa. Após confirmar o domínio e o App Link Android, registrar preferencialmente um cliente OAuth público com callbacks exatos: portal Android `https://miau-conta.vercel.app/callback/miau-treino` e Web `https://miau-treino.vercel.app/`. A configuração deve usar PKCE e state; não compartilhar tokens entre plataformas. Revisar RLS, RPCs e Edge Functions antes de ativar. Se o provedor exigir dois clientes, a identidade Supabase continua a mesma.
- Validar preview e produção antes de trocar links oficiais no README e desativar Pages. Nenhuma configuração Supabase global é alterada neste PR.
