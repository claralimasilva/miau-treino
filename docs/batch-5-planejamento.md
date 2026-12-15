# Batch 5 — Ilustrações de exercícios e atualização web

- [ ] Reutilizar apenas artes aprovadas pela proprietária, gatinhos estáticos em WebP/PNG transparente, sem fundo incorporado, mantendo proporções e estética Miau.
- [ ] Catálogo inicial: agachamento, sumô, agachamento isométrico, adutora, abdutora (corrigir posição das pernas), leg press, flexora sentada, esteira, bicicleta interna e externa, remada, peck deck/crucifixo voador. Diferenciar movimentos e máquinas; validar imagens com a proprietária antes de integrar.
- [ ] Mapear assets por identificador canônico e aliases, não por índice nem comparação frágil do nome; exercícios personalizados/sem arte mantêm a patinha. Usar arte na execução e descanso quando aplicável, sem alterar dados históricos.
- [ ] Otimizar tamanho, contraste e acessibilidade; testar Android/web, nomes personalizados, fallback e ausência de assets.
- [ ] PWA: verificar versão/commit publicado, avisar discretamente quando nova versão estiver disponível; permitir aplicar atualização por ação explícita após salvar sessão, sem interromper treino, preservar offline e não cachear autenticação.
- [ ] Validar atualização, cache e rollback em Chrome/Safari, web app instalado e múltiplas abas.
- [ ] Tests CI e revisão visual real.

## Estado
Planejamento apenas. Não implementar nem mesclar sem autorização da proprietária.

## Progresso
- [x] Mapeamento de aliases para chaves canônicas e fallback por manifesto de assets, integrado à execução e descanso.
- [x] Aviso de versão web preparada e ação de atualização manual, com proteção de treino, sincronização e outras abas.
- [x] Testes de mapeamento e autorização de ativação do worker.
- [ ] Artes estáticas aprovadas: não estavam no repositório nem foram localizadas entre os arquivos consultados. Não substituir por imagens não aprovadas. Nomear os arquivos como `assets/images/gatos/exercicio-<chave>.webp` (ou PNG); as chaves estão em `lib/exercise_illustration.dart`. O diretório já consta no pubspec.
- [ ] CI e validação física Chrome/Safari, atualização de uma versão antiga, modo offline, múltiplas abas e revisão visual das artes.
