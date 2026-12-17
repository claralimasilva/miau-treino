# Android OAuth — certificado de publicação

A associação Android App Links deve usar o certificado real do APK publicado, não o certificado de debug dos testes nem o SHA-256 do arquivo APK.

O workflow `Verify published APK signing certificate` baixa o release v1.0.53 com seu checksum, verifica a assinatura por apksigner e publica apenas a impressão digital pública SHA-256 do certificado no resumo da execução. Não recebe, lê nem publica a chave de assinatura.

Depois da confirmação, usar a impressão digital em `MIAU_TREINO_CERT_SHA256` no portal da Conta Miau. Verificar também que a assinatura dos releases seguintes continua compatível e testar a abertura do callback em um Android real. Não ativar a flag antes da validação das permissões OAuth.

## Resultado do APK publicado

O SHA-256 do arquivo passou e o apksigner identificou o certificado V2. Impressão digital pública cadastrada no Vercel em 17/12/2026: `6D:92:BD:55:2D:A3:90:C5:20:7A:D5:F3:82:24:CB:96:C2:82:AE:E8:BA:D3:86:DE:D6:88:6A:AF:43:E8:68:96`. A verificação automatizada foi ajustada para o formato novo de saída do apksigner. Flags de produção continuam desabilitadas. A release Android passa a aceitar a variável de repositório `MIAU_OAUTH_ENABLED` (padrão false).
