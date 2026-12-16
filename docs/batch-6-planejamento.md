# Batch 6 — Controle de séries pelo smartwatch

## Objetivo
Controlar o treino em andamento no celular pelo relógio, principalmente concluir séries. Sem monitoramento de saúde ou integração Health Connect.

## Planejamento — aguardar confirmação do relógio
- [ ] Confirmar modelo exato, sistema operacional, possibilidade de instalar APKs/aplicativos próprios e recursos de comunicação com o celular (Bluetooth ou protocolo suportado). Modelo em avaliação: M66 Pro; compatibilidade ainda não confirmada.
- [ ] Se aceitar aplicativos próprios, criar app complementar mínimo para o relógio, com exercício atual, série atual/total, repetições/carga ou duração e botão de concluir série. Se for Android/Wear OS compatível, distribuir APK separado; adaptar o transporte ao sistema efetivo.
- [ ] Sincronizar o treino em andamento com o app do celular, que permanece autoridade sobre a sessão e o histórico. Usar identificação de sessão/comando, confirmação e prevenção de registros duplicados, inclusive após reconexão.
- [ ] Exibir descanso e, quando suportado, vibrar ao término; permitir navegar entre exercícios sem registrar séries automaticamente.
- [ ] Se não aceitar aplicativos próprios, investigar comandos Bluetooth de mídia ou protocolo documentado do fabricante, apenas se compatível e sem interferir com reprodução de música. Não prometer que funcionará em relógios genéricos.
- [ ] Testar em aparelho real, com conexão interrompida e reconexão; preservar o aplicativo Android/web e dados existentes.

**Fora do escopo:** Health Connect, Health Services, frequência cardíaca, calorias e outras métricas de saúde.

**PR de acompanhamento em draft.** Aguardar confirmação da proprietária sobre instalação de apps no relógio antes de implementar. Não mesclar.
