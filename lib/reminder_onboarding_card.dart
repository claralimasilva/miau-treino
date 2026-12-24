import 'package:flutter/foundation.dart' as foundation;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ReminderOnboardingCard extends StatelessWidget {
  const ReminderOnboardingCard({
    super.key,
    required this.hasAccount,
    required this.onOpen,
    required this.onDismiss,
  });

  final bool hasAccount;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.notifications_outlined),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Lembretes de treino',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Dispensar aviso de lembretes',
                onPressed: onDismiss,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          Text(
            hasAccount
                ? 'Confira ou ative os lembretes web em Ajustes > Treino e notificações para receber o aviso antes do treino. Você poderá responder ao lembrete quando essa opção for liberada para sua conta. No iPhone, abra o app instalado na tela inicial.'
                : 'Crie ou entre na Conta Miau para receber lembretes web antes do treino e responder a eles quando essa opção for liberada para sua conta. A conta continua opcional. No iPhone, abra o app instalado na tela inicial.',
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: onOpen,
            child: Text(hasAccount ? 'Abrir ajustes' : 'Acessar Conta Miau'),
          ),
        ],
      ),
    ),
  );
}

class ReminderOnboardingNotice extends StatefulWidget {
  const ReminderOnboardingNotice({
    super.key,
    required this.accountRevision,
    required this.readOwner,
    required this.readRegistered,
    required this.onOpenAccount,
    required this.onOpenReminderSettings,
  });

  final foundation.ValueListenable<int> accountRevision;
  final Future<String?> Function() readOwner;
  final Future<bool> Function(String owner) readRegistered;
  final VoidCallback onOpenAccount;
  final VoidCallback onOpenReminderSettings;

  @override
  State<ReminderOnboardingNotice> createState() =>
      _ReminderOnboardingNoticeState();
}

class _ReminderOnboardingNoticeState extends State<ReminderOnboardingNotice> {
  String? _dismissKey;
  SharedPreferences? _prefs;
  bool _hasAccount = false;
  int _generation = 0;
  final _dismissedHere = <String>{};

  @override
  void initState() {
    super.initState();
    widget.accountRevision.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    widget.accountRevision.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final generation = ++_generation;
    if (_dismissKey != null) setState(() => _dismissKey = null);
    try {
      final owner = await widget.readOwner();
      final key = 'miau_reminder_notice_v1:${owner ?? "visitor"}';
      final prefs = await SharedPreferences.getInstance();
      if (!mounted ||
          generation != _generation ||
          prefs.getBool(key) == true ||
          _dismissedHere.contains(key)) {
        return;
      }
      var registered = false;
      if (owner != null) {
        try {
          registered = await widget
              .readRegistered(owner)
              .timeout(const Duration(seconds: 3));
        } catch (_) {
          // The CTA is safe even if the browser-local status is unavailable.
        }
      }
      if (!mounted ||
          generation != _generation ||
          registered ||
          prefs.getBool(key) == true ||
          _dismissedHere.contains(key)) {
        return;
      }
      setState(() {
        _dismissKey = key;
        _prefs = prefs;
        _hasAccount = owner != null;
      });
    } catch (_) {
      // Optional notice must not block home or guess the account state.
    }
  }

  Future<void> _dismiss() async {
    final key = _dismissKey;
    final prefs = _prefs;
    if (key == null || prefs == null) return;
    _dismissedHere.add(key);
    setState(() => _dismissKey = null);
    try {
      await prefs.setBool(key, true);
    } catch (_) {
      // Keep it hidden in this view even if persistence is unavailable.
    }
  }

  @override
  Widget build(BuildContext context) => _dismissKey == null
      ? const SizedBox.shrink()
      : ReminderOnboardingCard(
          hasAccount: _hasAccount,
          onOpen: _hasAccount
              ? widget.onOpenReminderSettings
              : widget.onOpenAccount,
          onDismiss: _dismiss,
        );
}
