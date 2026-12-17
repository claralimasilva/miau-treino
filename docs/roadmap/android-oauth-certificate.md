# Android OAuth — certificado de publicação

A associação Android App Links deve usar o certificado real do APK publicado, não o certificado de debug dos testes nem o SHA-256 do arquivo APK.

O workflow `Verify published APK signing certificate` baixa o release v1.0.53 com seu checksum, verifica a assinatura por apksigner e publica apenas a impressão digital pública SHA-256 do certificado no resumo da execução. Não recebe, lê nem publica a chave de assinatura.

Depois da confirmação, usar a impressão digital em `MIAU_TREINO_CERT_SHA256` no portal da Conta Miau. Verificar também que a assinatura dos releases seguintes continua compatível e testar a abertura do callback em um Android real. Não ativar a flag antes da validação das permissões OAuth.
