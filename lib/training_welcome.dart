// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'app_settings.dart';
import 'cloud_auto.dart';
import 'cloud_panel.dart';
import 'miau_icon.dart';
import 'training_store.dart';
import 'workout_rating.dart';

class TrainingWelcomeScreen extends StatefulWidget {
  const TrainingWelcomeScreen({super.key, required this.store});

  final TrainingStore store;

  @override
  State<TrainingWelcomeScreen> createState() => _TrainingWelcomeScreenState();
}

class _TrainingWelcomeScreenState extends State<TrainingWelcomeScreen> {
  late final _name = TextEditingController(text: widget.store.userName);
  late GenderPreference _gender = widget.store.gender;
  bool _busy = false;
  bool _checking = true;
  bool _profile = false;
  bool _offerNotifications = false;
  bool _notificationsEnabled = false;
  bool _requestingNotifications = false;
  bool _notificationDenied = false;
  String? _accountId;
  String? _accountName;

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  Future<void> _loadAccount() async {
    try {
      if (trainingCloudClient.userId == null) {
        await trainingCloudClient.readSession().timeout(
          const Duration(seconds: 3),
        );
      }
    } catch (_) {
      // Local use is still available.
    }
    await _loadNotifications();
    if (mounted) _readAccount();
  }

  Future<void> _loadNotifications() async {
    var offer = false;
    try {
      offer = await AppSettings().shouldOfferNotifications().timeout(
        const Duration(seconds: 2),
      );
    } catch (_) {
      // Optional setup must never block local use.
    }
    if (mounted) setState(() => _offerNotifications = offer);
  }

  Future<void> _activateNotifications() async {
    if (_busy || _requestingNotifications || _notificationsEnabled) return;
    setState(() => _requestingNotifications = true);
    var granted = false;
    try {
      granted = await AppSettings().setNotificationsEnabled(true);
    } catch (_) {
      // Permission setup is optional; the Welcome still works.
    }
    if (!mounted) return;
    setState(() {
      _requestingNotifications = false;
      _notificationsEnabled = granted;
      _notificationDenied = !granted;
    });
  }

  List<Widget> _notificationControls() => [
    if (_offerNotifications ||
        _notificationsEnabled ||
        _notificationDenied) ...[
      const SizedBox(height: 16),
      const Text('Receba avisos do treino e do fim do descanso.'),
      const SizedBox(height: 8),
      if (_notificationsEnabled)
        const Text('Notificações ativadas.')
      else if (_notificationDenied)
        const Text('Você pode ativar notificações depois nos Ajustes.')
      else
        OutlinedButton.icon(
          onPressed: _busy || _requestingNotifications
              ? null
              : _activateNotifications,
          icon: const Icon(Icons.notifications_outlined),
          label: const Text('Ativar notificações'),
        ),
    ],
  ];

  void _readAccount() {
    final cloud = trainingCloudClient;
    final user = cloud.session?['user'];
    final metadata = user is Map ? user['user_metadata'] : null;
    String? name;
    if (metadata is Map) {
      for (final key in ['full_name', 'name', 'display_name']) {
        final value = metadata[key];
        if (value is String && value.trim().isNotEmpty) {
          name = value.trim();
          break;
        }
      }
    }
    setState(() {
      _accountId = cloud.userId;
      _accountName = _accountId == null ? null : name;
      _checking = false;
      _profile = _accountId != null;
      _gender = widget.store.gender;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _finish({required bool skipName}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_accountId != trainingCloudClient.userId) {
        if (mounted) _readAccount();
        throw StateError('A conta mudou.');
      }
      if (widget.store.shouldAskForGender) {
        await widget.store.saveGender(_gender);
      }
      if (_accountId != trainingCloudClient.userId) {
        if (mounted) _readAccount();
        throw StateError('A conta mudou.');
      }
      if (_accountId != null) {
        final name = _accountName;
        if (name != null && name != widget.store.userName) {
          await widget.store.saveUserName(name);
        } else if (widget.store.shouldAskForName) {
          await widget.store.saveUserName(widget.store.userName ?? '');
        }
      } else if (widget.store.shouldAskForName) {
        await widget.store.saveUserName(skipName ? '' : _name.text);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível salvar. Tente novamente.'),
        ),
      );
    }
  }

  Future<void> _account() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Sua Conta Miau')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Use a mesma conta dos outros aplicativos Miau. Se você já tem um backup, pode restaurá-lo aqui.',
                    ),
                    const SizedBox(height: 16),
                    CloudPanel(
                      store: widget.store,
                      onboarding: true,
                      onRestored: () async {},
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Voltar ao Welcome'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _loadNotifications();
    if (mounted) _readAccount();
  }

  Widget _feature(IconData icon, String title, String description) => Card(
    child: ListTile(
      leading: MiauIcon(icon, size: 32),
      title: Text(title),
      subtitle: Text(description),
    ),
  );

  List<Widget> _intro(ThemeData theme) => [
    Center(
      child: Image.asset(
        'assets/images/miau-treino-logo.webp',
        height: 80,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      ),
    ),
    const SizedBox(height: 16),
    Text(
      'Boas-vindas ao Miau Treino!',
      textAlign: TextAlign.center,
      style: theme.textTheme.headlineSmall,
    ),
    const SizedBox(height: 8),
    const Text(
      'Seu companheiro de treino, do primeiro exercício à próxima conquista.',
      textAlign: TextAlign.center,
    ),
    const SizedBox(height: 16),
    _feature(
      Icons.fitness_center_rounded,
      'Seus treinos',
      'Monte fichas e acompanhe séries, cargas e descansos.',
    ),
    _feature(
      Icons.insights_rounded,
      'Sua evolução',
      'Registre o histórico e acompanhe seus resultados.',
    ),
    _feature(
      Icons.groups_rounded,
      'GymCats',
      'Participe de grupos, compartilhe treinos e acompanhe seus amigos.',
    ),
    ..._notificationControls(),
  ];

  List<Widget> _profileFields(ThemeData theme) => [
    Text('Seu perfil', style: theme.textTheme.headlineSmall),
    if (_accountId != null) ...[
      const SizedBox(height: 12),
      Text(
        _accountName == null ? 'Conta Miau conectada' : 'Olá, $_accountName!',
      ),
    ],
    if (_accountId == null && widget.store.shouldAskForName) ...[
      const SizedBox(height: 24),
      const Text('Como podemos chamar você?'),
      const SizedBox(height: 8),
      TextField(
        controller: _name,
        enabled: !_busy,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => FocusScope.of(context).unfocus(),
        decoration: const InputDecoration(
          labelText: 'Nome',
          prefixIcon: Icon(Icons.person_rounded),
        ),
      ),
    ],
    if (widget.store.shouldAskForGender) ...[
      const SizedBox(height: 24),
      const Text('Como você se identifica?'),
      const SizedBox(height: 6),
      const Text('Usado para personalizar a linguagem do aplicativo.'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final option in GenderPreference.values)
            ChoiceChip(
              label: Text(option.label),
              selected: _gender == option,
              onSelected: _busy
                  ? null
                  : (selected) {
                      if (selected) setState(() => _gender = option);
                    },
            ),
        ],
      ),
    ],
    ..._notificationControls(),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Miau Treino'),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: SingleChildScrollView(
                      key: ValueKey(_profile),
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _profile
                            ? _profileFields(theme)
                            : _intro(theme),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_checking) ...[
                          const LinearProgressIndicator(),
                          const SizedBox(height: 8),
                          const Text(
                            'Verificando conta…',
                            textAlign: TextAlign.center,
                          ),
                        ],
                        if (!_profile) ...[
                          FilledButton.icon(
                            onPressed: _busy || _checking ? null : _account,
                            icon: const Icon(Icons.cloud_outlined),
                            label: const Text('Acessar Conta Miau'),
                          ),
                          TextButton(
                            onPressed: _busy || _checking
                                ? null
                                : () => setState(() => _profile = true),
                            child: const Text('Continuar sem conta'),
                          ),
                        ] else ...[
                          FilledButton(
                            onPressed: _busy
                                ? null
                                : () => _finish(skipName: false),
                            child: const Text('Continuar'),
                          ),
                          if (_accountId == null)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _finish(skipName: true),
                              child: const Text('Agora não'),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
