// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'fitness_connect.dart';
import 'fitness_consent.dart';
import 'fitness_session.dart';
import 'fitness_publish.dart';
import 'models.dart';
import 'fitness_sync.dart';
import 'gymiau_client.dart';
import 'miau_icon.dart';

class FitnessCheckinPreview extends StatelessWidget {
  const FitnessCheckinPreview({super.key, this.session});
  final FitnessSession? session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = session;
    final local = data?.start.toUtc().subtract(const Duration(hours: 3));
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const MiauIcon(Icons.pets_rounded, size: 36),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'GymCats · Check-in',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              data?.label ?? 'Modalidade do exercício',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              data == null
                  ? 'Duração do exercício'
                  : '${data.duration.inMinutes} min',
            ),
            Text(
              local == null
                  ? 'Data do exercício'
                  : MaterialLocalizations.of(context).formatShortDate(local),
            ),
            const SizedBox(height: 12),
            const Text('Origem: Samsung Health'),
            const Text(
              'Registro importado, não verificado de forma independente.',
            ),
          ],
        ),
      ),
    );
  }
}

class FitnessCheckinScreen extends StatefulWidget {
  const FitnessCheckinScreen({
    super.key,
    required this.connect,
    this.session,
    this.history = const [],
  });

  final FitnessConnect connect;
  final FitnessSession? session;
  final List<WorkoutRecord> history;

  @override
  State<FitnessCheckinScreen> createState() => _FitnessCheckinScreenState();
}

class _FitnessCheckinScreenState extends State<FitnessCheckinScreen>
    with WidgetsBindingObserver {
  final _cloud = trainingCloudClient;
  final _selected = <String>{};
  List<GymiauGroup> _groups = const [];
  String? _user;
  bool _busy = false;
  bool _automatic = false;
  bool _ready = false;
  bool _saved = false;
  bool _permissionValid = false;
  String? _message;
  FitnessConsentStore get _store => FitnessConsentStore(_cloud);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _load();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _ready = false;
      _permissionValid = false;
      _saved = false;
      _message = null;
      _selected.clear();
      _groups = const [];
      _user = null;
      _automatic = false;
    });
    if (trainingCloudBusy) {
      setState(() {
        _busy = false;
        _message = 'Conta ocupada. Tente novamente.';
      });
      return;
    }
    trainingCloudBusy = true;
    try {
      final status = await widget.connect.status();
      if (!status.exerciseGranted) {
        await _store.clear();
        throw const CloudFailure('Autorize a leitura de exercícios primeiro.');
      }
      await _cloud.readSession();
      final user = _cloud.userId;
      if (user == null) {
        throw const CloudFailure('Entre na Conta Miau pelo GymCats.');
      }
      final state = await GymiauClient(_cloud).load(user);
      final consent = await _store.load(user);
      if (_cloud.userId != user) throw const CloudFailure('A conta mudou.');
      if (state.name == null || state.groups.isEmpty) {
        throw const CloudFailure('Entre em pelo menos um grupo do GymCats.');
      }
      if (!mounted) return;
      setState(() {
        _user = user;
        _permissionValid = true;
        _groups = state.groups;
        _selected.addAll(
          consent?.destinations(state.groups.map((g) => g.id).toSet()) ??
              const <String>{},
        );
        _automatic =
            consent?.mode == FitnessCheckinMode.automatic &&
            _selected.isNotEmpty;
        _saved =
            consent != null &&
            _selected.isNotEmpty &&
            _selected.length == consent.groups.length;
        _ready = true;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _message = error is CloudFailure
              ? error.message
              : 'Não foi possível carregar os grupos.',
        );
      }
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || !_ready || _selected.isEmpty || trainingCloudBusy) return;
    final user = _user;
    if (user == null || _cloud.userId != user) {
      await _load();
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _saved = false;
    });
    trainingCloudBusy = true;
    try {
      if (!(await widget.connect.status()).exerciseGranted) {
        await _store.clear();
        if (mounted) {
          setState(() {
            _permissionValid = false;
            _ready = false;
          });
        }
        throw const CloudFailure('Permissão removida. Conecte novamente.');
      }
      final state = await GymiauClient(_cloud).load(user);
      final current = state.groups.map((g) => g.id).toSet();
      if (!current.containsAll(_selected)) {
        if (mounted) {
          setState(() {
            _groups = state.groups;
            _selected.retainAll(current);
          });
        }
        throw const CloudFailure('Os grupos mudaram. Revise a seleção.');
      }
      await _store.save(
        FitnessConsent(
          user: user,
          mode: _automatic
              ? FitnessCheckinMode.automatic
              : FitnessCheckinMode.manual,
          activatedAt: DateTime.now().toUtc(),
          groups: Set.of(_selected),
        ),
      );
      try {
        await refreshFitnessWork(cloudLockHeld: true);
      } catch (_) {
        // Consent is saved; local detection can retry on foreground entry.
      }
      if (mounted) {
        setState(() {
          _saved = true;
          _message =
              'Preferências salvas neste aparelho. Nenhuma publicação enviada.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message = error is CloudFailure
              ? error.message
              : 'Não foi possível salvar as preferências.',
        );
      }
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revoke() async {
    if (_busy || trainingCloudBusy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    trainingCloudBusy = true;
    try {
      await _store.clear();
      if (mounted) {
        setState(() {
          _automatic = false;
          _selected.clear();
          _saved = false;
          _message = 'Autorização de publicação removida.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'Não foi possível remover a autorização. Tente novamente.',
        );
      }
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _publish() async {
    final user = _user;
    final session = widget.session;
    if (_busy ||
        !_ready ||
        user == null ||
        session == null ||
        trainingCloudBusy) {
      return;
    }
    if (possiblySameWorkout(session, widget.history)) {
      setState(
        () => _message =
            'Já existe um treino local semelhante. Compartilhe o treino pelo histórico para evitar duplicação.',
      );
      return;
    }
    final groups = Set<String>.of(_selected);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Publicar este check-in?'),
        content: Text(
          'Compartilhar modalidade, duração e data em ${groups.length} grupo(s) selecionado(s).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Publicar'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        trainingCloudBusy ||
        _cloud.userId != user) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    trainingCloudBusy = true;
    try {
      final consent = await _store.load(user);
      if (consent == null || !_saved || !consent.groups.containsAll(groups)) {
        throw const CloudFailure('Salve a autorização e os grupos primeiro.');
      }
      final receipt = await publishFitnessSession(
        cloud: _cloud,
        connect: widget.connect,
        consent: consent,
        session: session,
        groups: groups,
        automatic: false,
      );
      if (mounted) {
        setState(
          () => _message = receipt.deleted
              ? 'Este check-in foi excluído anteriormente.'
              : receipt.published
              ? 'Check-in publicado.'
              : 'Envio não confirmado.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _message = error is CloudFailure
              ? error.message
              : 'Não foi possível publicar. Tente novamente.',
        );
      }
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changed(VoidCallback change) => setState(() {
    change();
    _saved = false;
    _message = null;
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Check-ins do GymCats')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(
            widget.session == null
                ? 'Modelo do card'
                : 'Prévia do seu check-in',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          FitnessCheckinPreview(
            session: _permissionValid && !_busy ? widget.session : null,
          ),
          const SizedBox(height: 12),
          const Text(
            'A publicação compartilha modalidade, duração e data com os grupos escolhidos. '
            'Nenhum outro dado de saúde será incluído.',
          ),
          const SizedBox(height: 8),
          if (_busy) const LinearProgressIndicator(),
          if (_ready) ...[
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    title: const Text('Publicar automaticamente'),
                    subtitle: const Text(
                      'Desativado por padrão. Se desligado, cada check-in exige confirmação.',
                    ),
                    value: _automatic,
                    onChanged: _busy
                        ? null
                        : (value) => _changed(() => _automatic = value),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text('Grupos autorizados'),
                  ),
                  for (final group in _groups)
                    CheckboxListTile(
                      title: Text(group.name),
                      value: _selected.contains(group.id),
                      onChanged: _busy
                          ? null
                          : (value) => _changed(() {
                              if (value == true) {
                                _selected.add(group.id);
                              } else {
                                _selected.remove(group.id);
                              }
                            }),
                    ),
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Somente grupos marcados. Treinos anteriores à autorização '
                      'não serão publicados automaticamente. Novos grupos não serão incluídos por padrão.',
                    ),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: _busy || _saved || _selected.isEmpty ? null : _save,
              child: const Text('Salvar autorização'),
            ),
            if (widget.session != null)
              FilledButton.tonal(
                onPressed: _busy || !_saved || _selected.isEmpty
                    ? null
                    : _publish,
                child: const Text('Publicar este check-in'),
              ),
          ] else
            OutlinedButton(
              onPressed: _busy ? null : _load,
              child: const Text('Carregar grupos'),
            ),
          TextButton(
            onPressed: _busy ? null : _revoke,
            child: const Text('Revogar autorização de publicação'),
          ),
          if (_message case final message?) Text(message),
          const SizedBox(height: 8),
          const Text(
            'A autorização fica neste aparelho. Check-ins automáticos são enviados '
            'ao abrir o app ou em segundo plano, se autorizado e com sessão válida. '
            'O Android e o Samsung Health podem atrasar o envio; abra o app para sincronizar novamente.',
          ),
        ],
      ),
    ),
  );
}
