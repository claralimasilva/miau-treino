# Batch 14 — Gymiau: Integrações fitness e check-ins automáticos

Checklist e critérios de aceite: issue #131.

Integração opcional Samsung Health via Android Health Connect, leitura de sessões autorizadas, sincronização periódica e ao abrir o app, check-in manual ou automático mediante consentimento separado, seleção de grupos, deduplicação e privacidade. Sem publicação retroativa automática, sem dados brutos de saúde na nuvem por padrão, sem promessa de sincronização instantânea.

Depende dos Batches 12 e 13. Atualizar branch com main antes de iniciar. Etapa 14.1 iniciada após merge do Batch 13.

Referências: https://developer.samsung.com/health/health-connect-faq.html e https://developer.android.com/codelabs/health-connect.

## 14.1 — Ponte nativa

- SDK AndroidX Health Connect 1.1.0, Android 8 (API 26) mínimo para o APK, provedor de saúde disponível a partir do Android 9. Android 8 mantém treino offline; Android 7 deixa de ser compatível com este build (revisar antes do merge).
- Consulta de disponibilidade, concessão real de READ_EXERCISE, detecção de recurso de leitura em segundo plano e revogação. Não solicita permissão em segundo plano nesta etapa.
- Tela de justificativa Android e alias para Android 14+. A política pública deverá ser alinhada à implementação final antes de distribuição.
- Sem leitura de sessões, persistência, envio ao Supabase ou tarefas periódicas nesta etapa.
- Testes de estado Dart; CI Android e teste físico pendentes. A integração visual virá na etapa 14.2.
