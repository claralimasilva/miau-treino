import 'dart:async';

import 'package:flutter/material.dart';

import 'fitness_connect.dart';
import 'miau_icon.dart';

class FitnessScreen extends StatefulWidget {
  const FitnessScreen({super.key, this.connect = const FitnessConnect()});

  final FitnessConnect connect;

  @override
  State<FitnessScreen> createState() => _FitnessScreenState();
}

class _FitnessScreenState extends State<FitnessScreen>
    with WidgetsBindingObserver {
  FitnessStatus? _status;
  bool _busy = false;
  bool _refreshPending = false;
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_busy) {
      _refreshPending = true;
    } else {
      unawaited(_refresh());
    }
  }

  Future<void> _refresh() => _run(widget.connect.status);

  Future<void> _run(
    Future<FitnessStatus> Function() action, {
    String? Function(FitnessStatus)? message,
  }) async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
      // Do not display a stale authorization as a current connection.
      _status = null;
    });
    try {
      final status = await action();
      if (!mounted) return;
      setState(() {
        _status = status;
        _message = message?.call(status);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error =
            'Não foi possível consultar a Conexão Saúde. '
            'Confira o aplicativo e tente novamente.';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_refreshPending) {
          _refreshPending = false;
          unawaited(_refresh());
        }
      }
    }
  }

  Future<void> _connect() => _run(
    widget.connect.requestExercisePermission,
    message: (status) => status.exerciseGranted
        ? 'Permissão de leitura concedida.'
        : 'Permissão não concedida. Você pode tentar novamente.',
  );

  Future<void> _disconnect() async {
    if (_busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Desconectar Conexão Saúde?'),
        content: const Text(
          'O Miau Treino deixará de ter acesso às sessões de exercício. '
          'Seus dados do Samsung Health não serão apagados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true || _busy) return;
    await _run(
      widget.connect.revokePermissions,
      message: (status) => status.exerciseGranted
          ? 'A permissão continua ativa. Revogue-a na Conexão Saúde.'
          : 'Permissão de leitura removida.',
    );
  }

  Future<void> _openSettings() => _run(() async {
    await widget.connect.openSettings();
    return widget.connect.status();
  });

  String _connectionLabel(FitnessStatus status) =>
      switch (status.availability) {
        FitnessAvailability.unsupported => 'Dispositivo incompatível',
        FitnessAvailability.providerRequired =>
          'Instalação ou atualização necessária',
        FitnessAvailability.available =>
          status.exerciseGranted ? 'Leitura autorizada' : 'Não conectado',
      };

  String _backgroundLabel(FitnessStatus status) {
    if (!status.backgroundAvailable) return 'Indisponível neste dispositivo';
    return status.backgroundGranted ? 'Permissão concedida' : 'Não autorizado';
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final available = status?.availability == FitnessAvailability.available;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Integrações fitness')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const MiauIcon(Icons.favorite_border_rounded, size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Samsung Health',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Conecte pelo Android Conexão Saúde (Health Connect). '
                      'A autorização não confirma que o Samsung Health já enviou treinos.',
                    ),
                    const SizedBox(height: 16),
                    if (_busy)
                      const LinearProgressIndicator()
                    else if (status != null) ...[
                      Text(
                        _connectionLabel(status),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (available)
                        Text(
                          'Leitura em segundo plano: ${_backgroundLabel(status)}.',
                        ),
                      if (status.availability ==
                          FitnessAvailability.providerRequired)
                        const Text(
                          'Instale ou atualize a Conexão Saúde pela Play Store '
                          'ou pelas configurações do Android.',
                        ),
                      if (status.availability ==
                          FitnessAvailability.unsupported)
                        const Text(
                          'A integração exige Android 9 ou posterior '
                          'com suporte à Conexão Saúde.',
                        ),
                      const SizedBox(height: 12),
                      if (available)
                        if (status.exerciseGranted)
                          OutlinedButton.icon(
                            onPressed: _disconnect,
                            icon: const Icon(Icons.link_off_rounded),
                            label: const Text('Desconectar'),
                          )
                        else
                          FilledButton.icon(
                            onPressed: _connect,
                            icon: const Icon(Icons.link_rounded),
                            label: const Text('Conectar'),
                          ),
                      if (status.availability !=
                          FitnessAvailability.unsupported)
                        TextButton.icon(
                          onPressed: _openSettings,
                          icon: const Icon(Icons.settings_outlined),
                          label: const Text('Abrir Conexão Saúde'),
                        ),
                    ],
                    if (_error case final error?)
                      Text(
                        error,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    if (_message case final message?) Text(message),
                    TextButton.icon(
                      onPressed: _busy ? null : _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Verificar conexão'),
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Como conectar', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    const Text(
                      '1. Abra o Samsung Health e procure Conexão Saúde nas configurações.\n'
                      '2. Autorize o Samsung Health a compartilhar exercícios.\n'
                      '3. Volte ao Miau Treino e toque em Conectar.',
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Dados e privacidade',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'A conexão é opcional e solicita somente a leitura de '
                      'sessões de exercício. Não solicita passos, frequência '
                      'cardíaca, sono nem rotas. Desconecte quando desejar.',
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Importação e check-ins automáticos ainda não disponíveis. '
                      'Nenhum treino é lido, sincronizado ou publicado nesta etapa.',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
