import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'fitness_connect.dart';
import 'fitness_checkin_screen.dart';
import 'fitness_consent.dart';
import 'cloud_auto.dart';
import 'platform_support.dart';
import 'fitness_session.dart';
import 'fitness_sync.dart';
import 'fitness_work.dart';
import 'miau_icon.dart';
import 'models.dart';

class FitnessScreen extends StatefulWidget {
  const FitnessScreen({
    super.key,
    this.connect = const FitnessConnect(),
    this.history = const [],
  });

  final FitnessConnect connect;
  final List<WorkoutRecord> history;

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
  List<FitnessSession>? _sessions;
  DateTime? _lastRead;
  bool _reading = false;
  String? _readError;
  int _readGeneration = 0;
  FitnessWorkStatus _workStatus = const FitnessWorkStatus();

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
    _readGeneration++;
    setState(() {
      _sessions = null;
      _lastRead = null;
      _reading = false;
      _readError = null;
    });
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
      _readGeneration++;
      _sessions = null;
      _lastRead = null;
      _reading = false;
      _readError = null;
    });
    try {
      final status = await action();
      final workStatus = isAndroidPlatform
          ? await const FitnessWork().status()
          : const FitnessWorkStatus();
      if (isAndroidPlatform && !status.exerciseGranted) {
        await FitnessConsentStore(trainingCloudClient).clear();
      }
      if (!mounted) return;
      setState(() {
        _status = status;
        _workStatus = workStatus;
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

  Future<void> _allowBackground() => _run(
    () async {
      final status = await widget.connect.requestBackgroundPermission();
      try {
        await refreshFitnessWork(scan: false);
      } catch (_) {
        // Authorization remains valid even if scheduling must retry.
      }
      return status;
    },
    message: (status) => status.backgroundGranted
        ? 'Leitura em segundo plano autorizada.'
        : 'Permissão não concedida. A leitura manual continua disponível.',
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
      () async {
        if (isAndroidPlatform) {
          await FitnessConsentStore(trainingCloudClient).clear();
        }
        return widget.connect.revokePermissions();
      },
      message: (status) => status.exerciseGranted
          ? 'A permissão continua ativa. Revogue-a na Conexão Saúde.'
          : 'Permissão de leitura removida.',
    );
  }

  Future<void> _openSettings() => _run(() async {
    await widget.connect.openSettings();
    return widget.connect.status();
  });

  Future<void> _readSessions() async {
    if (_reading || _busy || _status?.exerciseGranted != true) return;
    final generation = ++_readGeneration;
    setState(() {
      _reading = true;
      _sessions = null;
      _lastRead = null;
      _readError = null;
    });
    try {
      final sessions = await widget.connect.readRecentSessions();
      if (isAndroidPlatform) {
        try {
          final workStatus = await refreshFitnessWork(history: widget.history);
          if (mounted && generation == _readGeneration) {
            setState(() => _workStatus = workStatus);
          }
        } catch (_) {
          // Manual reading remains available when cloud or background work fails.
        }
      }
      final status = await widget.connect.status();
      if (!mounted || generation != _readGeneration) return;
      setState(() {
        _status = status;
        if (status.exerciseGranted) {
          _sessions = sessions;
          _lastRead = DateTime.now();
        } else {
          _readError = 'Permissão removida. Conecte novamente.';
        }
      });
    } catch (_) {
      if (!mounted || generation != _readGeneration) return;
      setState(() {
        _readError = 'Não foi possível ler os treinos. Verifique a conexão.';
        // Fail closed if the permission disappeared during reading.
        _status = null;
      });
    } finally {
      if (mounted && generation == _readGeneration) {
        setState(() => _reading = false);
      }
    }
  }

  Future<void> _checkinSettings([FitnessSession? session]) async {
    if (_status?.exerciseGranted != true || _busy || _reading) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FitnessCheckinScreen(
          connect: widget.connect,
          session: session,
          history: widget.history,
        ),
      ),
    );
  }

  String _dateLabel(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final date = MaterialLocalizations.of(context).formatShortDate(local);
    return '$date · ${TimeOfDay.fromDateTime(local).format(context)}';
  }

  Widget _sessionCard(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Treinos do Samsung Health',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text('Sessões concluídas dos últimos 7 dias. Somente leitura.'),
          if (_workStatus.active) ...[
            Text('Fila local: ${_workStatus.pending} sessão(ões) detectada(s)'),
            if (_workStatus.lastScan case final lastScan?)
              Text('Última detecção: ${_dateLabel(context, lastScan)}'),
          ],
          if (_lastRead case final last?)
            Text('Última consulta: ${_dateLabel(context, last)}'),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _reading ? null : _readSessions,
            icon: const Icon(Icons.sync_rounded),
            label: const Text('Sincronizar agora'),
          ),
          if (_reading) const LinearProgressIndicator(),
          if (_sessions case final sessions?)
            if (sessions.isEmpty)
              const Text('Nenhum treino encontrado no período.')
            else ...[
              Text('${sessions.length} treino(s) encontrado(s)'),
              for (final session in sessions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const MiauIcon(Icons.fitness_center_rounded),
                  title: Text(session.label),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _checkinSettings(session),
                  subtitle: Text(
                    '${_dateLabel(context, session.start)} · '
                    '${session.duration.inMinutes} min\n${session.sourceLabel}',
                  ),
                ),
            ],
          const Text(
            'A origem indica o aplicativo que forneceu o registro, '
            'não comprova atividade nem identifica o relógio.',
          ),
        ],
      ),
    ),
  );

  String _connectionLabel(FitnessStatus status) =>
      switch (status.availability) {
        FitnessAvailability.unsupported => 'Dispositivo incompatível',
        FitnessAvailability.providerRequired =>
          'Instalação ou atualização necessária',
        FitnessAvailability.available =>
          status.exerciseGranted ? 'Leitura autorizada' : 'Não conectado',
      };

  String _backgroundLabel(FitnessStatus status) {
    if (!status.backgroundAvailable) return 'Temporariamente indisponível';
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
                      'A autorização não confirma que o Samsung Health já enviou treinos. '
                      'Nesta atualização, a sincronização fitness em segundo plano está pausada. '
                      'Use a leitura de treinos nesta tela.',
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
                      if (available &&
                          status.exerciseGranted &&
                          status.backgroundAvailable &&
                          !status.backgroundGranted)
                        TextButton(
                          onPressed: _allowBackground,
                          child: const Text(
                            'Autorizar leitura em segundo plano',
                          ),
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
                    if (_readError case final error?) Text(error),
                    TextButton.icon(
                      onPressed: _busy ? null : _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Verificar conexão'),
                    ),
                  ],
                ),
              ),
            ),
            if (status?.exerciseGranted == true) ...[
              Card(
                child: ListTile(
                  leading: const MiauIcon(Icons.groups_rounded),
                  title: const Text('Check-ins do GymCats'),
                  subtitle: const Text(
                    'Prévia, modo de publicação e grupos autorizados',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _reading ? null : () => _checkinSettings(),
                ),
              ),
              _sessionCard(context),
            ],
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
                      'Os detalhes dos treinos consultados ficam nesta tela. '
                      'Quando autorizado, a fila local guarda apenas identificadores derivados. '
                      'Somente check-ins expressamente autorizados são enviados ao GymCats. '
                      'O histórico individual e os backups não recebem dados brutos de saúde.',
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
