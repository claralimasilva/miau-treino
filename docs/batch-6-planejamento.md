# Batch 6 — Wear OS e Health Connect

- [ ] Fazer levantamento técnico do Wear OS (Galaxy Watch 4+ compatíveis, não Galaxy Fit/Tizen); app complementar nativo Kotlin/Compose para Wear OS em módulo separado, sem assumir que APK Android existente é compatível.
- [ ] Definir contrato versionado de mensagens e estado do treino via Wear OS Data Layer, identificadores de sessão e eventos idempotentes, reenvio/reconexão, conflitos e cancelamento; celular como autoridade inicial.
- [ ] Tela compacta de treino, exercício/série, carga/repetições/tempo, próximo exercício, marcar série, navegar sem registrar, cronômetro/descanso com vibração e finalizar com confirmação. Offline com fila local e recuperação segura.
- [ ] Health Connect no Android: permissões granulares opcionais, disponibilidade por versão, leitura somente autorizada de registros compatíveis (frequência cardíaca, atividade/calorias quando disponíveis), sem estimar dados ausentes nem duplicar treino. Avaliar Health Services no relógio para leitura em tempo real, separadamente de Health Connect.
- [ ] Galaxy Fit: não distribuir APK próprio; avaliar notificações espelhadas e dados que Samsung Health efetivamente disponibilizar ao Health Connect, sem prometer controle direto.
- [ ] Build/assinatura e distribuição separada miau-treino-watch.apk, sem quebrar workflow Android/web. Testar emulador Wear OS e aparelho físico, pareamento, rede indisponível, permissões revogadas, bateria e consistência do histórico.
- [ ] Política de privacidade, documentação e validação explícita da proprietária. Não coletar dados de saúde sem consentimento.

## Estado
Planejamento apenas. Não implementar nem mesclar sem autorização da proprietária.
