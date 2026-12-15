# Batches 5 e 6 — planejamento, não implementar nem mesclar sem autorização

## Batch 5 — Ilustrações de exercícios e atualização web
- [ ] Reutilizar apenas artes aprovadas pela proprietária, gatinhos estáticos em WebP/PNG transparente, sem fundo incorporado, mantendo proporções e estética Miau.
- [ ] Catálogo inicial: agachamento, sumô, agachamento isométrico, adutora, abdutora (corrigir posição das pernas), leg press, flexora sentada, esteira, bicicleta interna e externa, remada, peck deck/crucifixo voador. Diferenciar movimentos e máquinas; validar imagens com a proprietária antes de integrar.
- [ ] Mapear assets por identificador canônico e aliases, não por índice nem comparação frágil do nome; exercícios personalizados/sem arte mantêm a patinha. Usar arte na execução e descanso quando aplicável, sem alterar dados históricos.
- [ ] Otimizar tamanho, contraste e acessibilidade; testar Android/web, nomes personalizados, fallback e ausência de assets.
- [ ] PWA: verificar versão/commit publicado, avisar discretamente quando nova versão estiver disponível; permitir aplicar atualização por ação explícita após salvar sessão, sem interromper treino, preservar offline e não cachear autenticação.
- [ ] Validar atualização, cache e rollback em Chrome/Safari, web app instalado e múltiplas abas.
- [ ] Tests CI e revisão visual real.

## Batch 6 — Wear OS e Health Connect
- [ ] Fazer levantamento técnico do Wear OS (Galaxy Watch 4+ compatíveis, não Galaxy Fit/Tizen); app complementar nativo Kotlin/Compose para Wear OS em módulo separado, sem assumir que APK Android existente é compatível.
- [ ] Definir contrato versionado de mensagens e estado do treino via Wear OS Data Layer, identificadores de sessão e eventos idempotentes, reenvio/reconexão, conflitos e cancelamento; celular como autoridade inicial.
- [ ] Tela compacta de treino, exercício/série, carga/repetições/tempo, próximo exercício, marcar série, navegar sem registrar, cronômetro/descanso com vibração e finalizar com confirmação. Offline com fila local e recuperação segura.
- [ ] Health Connect no Android: permissões granulares opcionais, disponibilidade por versão, leitura somente autorizada de registros compatíveis (frequência cardíaca, atividade/calorias quando disponíveis), sem estimar dados ausentes nem duplicar treino. Avaliar Health Services no relógio para leitura em tempo real, separadamente de Health Connect.
- [ ] Galaxy Fit: não distribuir APK próprio; avaliar notificações espelhadas e dados que Samsung Health efetivamente disponibilizar ao Health Connect, sem prometer controle direto.
- [ ] Build/assinatura e distribuição separada miau-treino-watch.apk, sem quebrar workflow Android/web. Testar emulador Wear OS e aparelho físico, pareamento, rede indisponível, permissões revogadas, bateria e consistência do histórico.
- [ ] Política de privacidade, documentação e validação explícita da proprietária. Não coletar dados de saúde sem consentimento.

## Estado
Apenas planejamento para controle no GitHub. Não há APK Wear OS nem assets novos neste PR. Não mesclar os batches 5 e 6 como implementação concluída.
