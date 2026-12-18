# Recuperação da Conta Miau por código

O aplicativo solicita POST /auth/v1/recover, valida o código em /auth/v1/verify (type recovery) e usa somente o token retornado para alterar a senha em PUT /auth/v1/user. A sessão de recuperação não substitui a sessão local; o logout local do token temporário é solicitado ao terminar.

Pré-requisito compartilhado: o template Reset password do Supabase precisa incluir {{ .Token }} (mantendo os links existentes). A configuração do template não foi verificada por esta integração. Conferir no painel Auth → Email Templates → Reset password.

Testar recebimento, código inválido/expirado, reenvio, alteração e login com a nova senha. Não usar códigos de confirmação de cadastro nem registrar tokens/senhas.
