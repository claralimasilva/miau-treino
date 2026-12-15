# Batch 5 — Atualização segura da PWA

## Implementado
- [x] Aviso de nova versão web preparada em Hoje e verificação manual em Ajustes.
- [x] Atualização explícita após gravações, sem interromper treino/sincronização; recusa de ativação com outras abas abertas.
- [x] Cache estático versionado e isolamento de API/autenticação.
- [x] Testes do worker e correção do callback JavaScript externo no Flutter Web.
- [x] Infraestrutura opcional de aliases e fallback de ilustrações, mantendo a patinha sem novos assets.

## Validação
- [ ] Aprovação das verificações automatizadas.
- [ ] Teste em navegador e PWA instalada, inclusive offline e múltiplas abas.

## Adiado
As artes de exercícios não fazem parte da entrega deste batch, por decisão da mantenedora. Acompanhar na issue #116. Nenhuma imagem nova será adicionada nesta etapa; o app continua usando a patinha na ausência de arte.

## Atualizador Android — limite da API do GitHub
- [x] Manifesto público version.json gerado por release, cópia no GitHub Pages e asset direto de release.
- [x] Consulta estática HTTPS, cache de 5 minutos e backoff persistente por endpoint; sem chamadas à REST API pelo APK.
- [x] Apenas releases estáveis publicadas com APK e checksum; validação de URL exata, preservando SHA-256 e instalador.
- [x] Deploy web publica metadados da release realmente existente, fora do cache offline; refresh solicitado após publicar APK.
- [ ] CI, publicação real do manifesto e teste no celular. A versão antiga ainda usa a API até instalar a nova.
