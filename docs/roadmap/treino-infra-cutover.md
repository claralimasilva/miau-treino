# Miau Treino: validação antes de trocar o endereço Web

A ordem do ciclo é infraestrutura (Vercel, Conta Miau, paridade APK/PWA), widgets do Batch 15, barra fixa e minirreprodutor do Batch 16, e interações/layout do Gymiau. Este PR cobre apenas as correções de infraestrutura. Issues: #145, #134.

## Verificar no preview e antes do corte

- Manter Pages ativo: https://claralimasilva.github.io/miau-treino/. Ele mantém dados locais e o manifesto usado pelo atualizador Android. Não redirecionar a origem antiga.
- Verificar que a raiz na Vercel carrega com base `/`, registra o worker no escopo certo e reabre offline após o primeiro carregamento. Checar instalação em Safari/iPhone em dispositivo real.
- Verificar que `/version.json` na Vercel responde com o mesmo manifesto de Pages, sem exigir cadastro e sem servir um snapshot antigo após uma release. A Vercel encaminha essa rota exata; o fallback do APK assinado não muda.
- Como visitante, terminar o exercício em andamento, exportar em Ajustes → Backup em arquivo na origem antiga e importar o JSON na nova. Confirmar fichas e histórico antes de limpar a origem antiga. O navegador não compartilha armazenamento ou sessão entre endereços.
- Validar login Google no endereço definitivo e retorno no APK, depois atualizar a página, recuperar senha, fazer logout e conferir o isolamento dos backups com contas de teste. Não iniciar o login Google em Pages ou preview: o estado de autorização fica guardado na origem inicial. O acesso por e-mail continua independente.
- Testar convites existentes nos dois endereços. Instalação de PWA e build Web não provam entrega de push, widgets nativos ou alarmes exatos no iPhone.

O README aponta para Vercel e mantém o endereço anterior visível para migrar. Não redirecionar nem desligar Pages depois da troca do link. Não habilitar Web Push nem alterar o Supabase para executar estes testes.
