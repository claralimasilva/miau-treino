# Batch 3 — Validação de segurança e estabilidade

## Auditoria da infraestrutura (15/12/2026)
- Consulta de metadados somente leitura: `public.miau_backups` tem RLS habilitada. SELECT/INSERT/UPDATE/DELETE são restritos a authenticated e auth.uid() = user_id; UPDATE também tem WITH CHECK.
- Trigger miau_backup_revision: BEFORE INSERT e UPDATE.
- Edge function delete-miau-account: ACTIVE, verify_jwt=true. Não foi chamada com dados reais.
- Advisor de segurança: proteção contra senhas vazadas desabilitada. Avaliar disponibilidade no plano e habilitar na configuração de Auth do projeto compartilhado: https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection . Nenhuma mudança de configuração/schema realizada.
- O cliente usa chave publishable, armazenamento seguro Android e sessão web em memória. O backup não contém tokens.
- Releases assinadas e checksum SHA-256; comparação do arquivo baixado com o asset da mesma release antes de abrir instalador. Android também valida a assinatura da atualização.
- A fila local evita gravações simultâneas no mesmo processo; o journal recupera restauração parcial. SharedPreferences não é uma base transacional entre processos/abas; não garante recuperação de falhas físicas do armazenamento. Evitar editar simultaneamente duas abas com dados locais do mesmo navegador.

## Matriz de testes reais — ainda não executados
Usar contas de teste A e B, backups fictícios e cópia local antes de testar. Não excluir a conta real.

| Plataforma | Cenário | Esperado | Observado/evidência |
|---|---|---|---|
| APK + web | Cadastro, código/link, reenvio, login/logout | Conta correta, erros claros | Pendente |
| APK + web | Contas A/B, troca após backup | Bloqueio de envio cruzado; RLS recusa outro proprietário | Pendente |
| Dois APKs + web | Sync inicial, edição independente, conflito e exclusão vs edição | Preservar alterações; confirmação de conflito | Pendente |
| APK + web | Interrupção de rede, 401, 409, resposta tardia, retry | Histórico preservado, sessão expirada pede login | Pendente |
| APK + web | Sync semanal, backup apagado, treino ativo | Não recriar automaticamente nem restaurar durante treino | Pendente |
| APK + web | Exportar/importar JSON legado e atual | IDs, séries e conquistas preservados, inválidos recusados | Pendente |
| APK + web | Interromper restauração e reabrir | Recuperar estado anterior | Pendente |
| APK + web | Finalizar treino com falha de espaço, repetir | Progresso mantido; sem sessão duplicada | Pendente |
| APK | Kill/reboot, descanso, sessão curta e retomada | Retomar progresso e timer, oferecer salvar/descartar | Pendente |
| Android 13+ e 14+ | Som, vibração, toque e alarme exato; permissões negadas | Avisos conforme permissões; sem alarme duplicado | Pendente |
| APK | Horário habitual, dias, fuso e reboot | Lembrete 1h antes, somente nos dias escolhidos | Pendente |
| APK | Widgets (4 tamanhos, temas, claro/escuro) | Atualiza próximo treino após edição/restore | Pendente |
| APK | Atualizar release anterior para atual, checksum inválido, cancelar | Só instalar APK íntegro, manter dados | Pendente |
| Chrome/Safari | PWA, offline, atualização com treino ativo, instalação | Sem reload forçado; comportamento conforme navegador | Pendente |

## CI
Executar Flutter analyze/test, Android unit tests e build web. Os testes simulados são regressões, não evidências de teste em aparelho. Registrar versão, data, resultado e reprodução ao preencher a matriz.

## Pendências
Revisão de advisories de dependências Dart/Gradle e licenças com ferramentas de CI; avaliar proteção contra senhas vazadas; testes de duas contas e aparelhos reais. Não declarar o batch concluído até validar esses cenários.
