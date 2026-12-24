import 'dart:convert';
import 'dart:js_interop';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'reminder_onboarding_card.dart';

@JS('miauPushSupported')
external bool _supported();
@JS('miauPushState')
external JSPromise<JSString> _state();
@JS('miauReminderNoticeState')
external JSPromise<JSString> _noticeState(String owner);
@JS('miauPushSubscribe')
external JSPromise<JSString> _subscribe(String key);
@JS('miauPrepareReminder')
external JSPromise<JSString> _prepareReminder(String owner);
@JS('miauPushCommit')
external JSPromise<JSAny?> _commit(
  String id,
  String expires,
  String? revision,
  String owner,
  String epoch,
);
@JS('miauCancelReminder')
external JSPromise<JSAny?> _cancelReminder(String owner, String epoch);
@JS('miauPushStop')
external JSPromise<JSAny?> _stop();
@JS('miauPushStopReminder')
external JSPromise<JSAny?> _stopReminder();

Future<void> _stopOnlyReminder() async {
  try {
    await _stopReminder().toDart.timeout(const Duration(seconds: 5));
  } catch (_) {
    // Legacy workers have no social consent; fail closed locally.
    await stopWebPush();
  }
}

Future<void> stopWebPush() async {
  try {
    await _stop().toDart.timeout(const Duration(seconds: 5));
  } catch (_) {
    // Older builds and unavailable browser storage must not block logout.
  }
}

class WebReminderNotice extends StatelessWidget {
  const WebReminderNotice({
    super.key,
    required this.onOpenAccount,
    required this.onOpenReminderSettings,
  });

  final VoidCallback onOpenAccount;
  final VoidCallback onOpenReminderSettings;

  @override
  Widget build(BuildContext context) => ReminderOnboardingNotice(
    accountRevision: trainingCloudClient.accountRevision,
    readOwner: () async {
      await trainingCloudClient.readSession();
      return trainingCloudClient.userId;
    },
    readRegistered: (owner) async =>
        _supported() && (await _noticeState(owner).toDart).toDart.isNotEmpty,
    onOpenAccount: onOpenAccount,
    onOpenReminderSettings: onOpenReminderSettings,
  );
}

class WebPushSettings extends StatefulWidget {
  const WebPushSettings({super.key, required this.minute, required this.days});

  final int? minute;
  final Set<int> days;

  @override
  State<WebPushSettings> createState() => _WebPushSettingsState();
}

class _WebPushSettingsState extends State<WebPushSettings> {
  static final _url = Uri.parse('$cloudUrl/functions/v1/miau-treino-web-push');
  bool _busy = true;
  String? _key;
  String? _owner;
  String _id = '';
  String _message = 'Verificando disponibilidade…';
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant WebPushSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.minute != widget.minute ||
        oldWidget.days.length != widget.days.length ||
        !oldWidget.days.containsAll(widget.days)) {
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() => _busy = true);
    String? key;
    String? owner;
    var id = '';
    var message = 'Notificações indisponíveis neste navegador.';
    try {
      if (_supported()) {
        id = (await _state().toDart).toDart;
        final cloud = trainingCloudClient;
        await cloud.readSession();
        owner = cloud.userId;
        if (owner == null) {
          message =
              'Entre na Conta Miau e atualize este painel para ativar lembretes.';
        } else if (widget.minute == null) {
          message = 'Configure primeiro o horário habitual de treino.';
        } else {
          final response = await http
              .get(_url, headers: {'apikey': cloudKey})
              .timeout(const Duration(seconds: 10));
          if (response.statusCode != 200) {
            throw StateError('unavailable');
          }
          key = (jsonDecode(response.body) as Map)['publicKey'] as String?;
          if (key == null || key.isEmpty) throw StateError('unavailable');
          message = id.isEmpty
              ? 'Receba um aviso cerca de uma hora antes do treino, mesmo com o app fechado. No iPhone, instale o app na tela inicial.'
              : 'Lembretes ativos neste dispositivo. A entrega pode atrasar; renove a autorização quando expirar ou alterar o horário.';
        }
      } else {
        message =
            'No iPhone/iPad, instale o app na tela inicial (iOS 16.4 ou superior) e abra pelo ícone.';
      }
    } catch (_) {
      message = 'Serviço de lembretes indisponível ou ainda não configurado.';
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _owner = owner;
      _key = key;
      _id = id;
      _message = message;
      _busy = false;
    });
  }

  Future<Map<String, dynamic>> _request(Map<String, dynamic> payload) async {
    final cloud = trainingCloudClient;
    final owner = _owner;
    final headers = await cloud.headers();
    if (owner == null || cloud.userId != owner) {
      throw const CloudFailure('A conta mudou. Atualize este painel.');
    }
    final response = await cloud.client
        .post(
          _url,
          headers: headers,
          body: jsonEncode({...payload, 'expected_user': owner}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200 || cloud.userId != owner) {
      throw const CloudFailure('Não foi possível atualizar os lembretes.');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<void> _enable() async {
    final key = _key;
    final minute = widget.minute;
    final owner = _owner;
    if (_busy ||
        key == null ||
        minute == null ||
        owner == null ||
        trainingCloudClient.userId != owner) {
      return;
    }
    final days = widget.days.toList()..sort();
    final generation = ++_generation;
    setState(() => _busy = true);
    var message = '';
    String? epoch;
    try {
      final raw = (await _subscribe(key).toDart).toDart;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (!mounted ||
          generation != _generation ||
          trainingCloudClient.userId != owner) {
        throw const CloudFailure('Configuração alterada. Tente novamente.');
      }
      epoch = (await _prepareReminder(owner).toDart).toDart;
      if (!mounted ||
          generation != _generation ||
          trainingCloudClient.userId != owner) {
        throw const CloudFailure('Configuração alterada. Tente novamente.');
      }
      final result = await _request({
        'operation': 'register',
        'minute': minute,
        'days': days,
        ...data,
      });
      if (!mounted ||
          generation != _generation ||
          trainingCloudClient.userId != owner) {
        throw const CloudFailure('Configuração alterada. Tente novamente.');
      }
      final id = result['id'] as String;
      await _commit(
        id,
        result['expires'] as String,
        result['registration_revision'] as String?,
        owner,
        epoch,
      ).toDart;
      if (!mounted ||
          generation != _generation ||
          trainingCloudClient.userId != owner) {
        throw const CloudFailure('Configuração alterada. Tente novamente.');
      }
      message = 'Lembretes ativados por até 30 dias neste dispositivo.';
      if (mounted && generation == _generation) setState(() => _id = id);
    } catch (_) {
      // Cancel only this pending generation. A stale request must not remove
      // another owner's or newer activation's receipt.
      if (epoch != null) {
        try {
          await _cancelReminder(owner, epoch).toDart;
        } catch (_) {}
      } else if (mounted &&
          generation == _generation &&
          trainingCloudClient.userId == owner) {
        await _stopOnlyReminder();
      }
      message =
          'Não foi possível ativar. Confira a permissão, instalação e conexão.';
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _message = message;
          _busy = false;
        });
      }
    }
  }

  Future<void> _disable() async {
    final id = _id;
    ++_generation;
    setState(() => _busy = true);
    await _stopOnlyReminder();
    var message = 'Lembretes desativados neste dispositivo.';
    try {
      if (id.isNotEmpty) await _request({'operation': 'disable', 'id': id});
    } catch (_) {
      message =
          'Lembretes interrompidos localmente. A autorização remota expira em até 30 dias.';
    }
    if (!mounted) return;
    setState(() {
      _id = '';
      _message = message;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Lembretes com o app fechado'),
        subtitle: Text(_message),
        leading: const Icon(Icons.notifications_outlined),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (_id.isNotEmpty)
            OutlinedButton(
              onPressed: _busy ? null : _disable,
              child: const Text('Desativar'),
            )
          else if (_key != null && _owner != null && widget.minute != null)
            FilledButton(
              onPressed: _busy ? null : _enable,
              child: const Text('Ativar lembretes'),
            ),
          TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Atualizar disponibilidade'),
          ),
        ],
      ),
    ],
  );
}
