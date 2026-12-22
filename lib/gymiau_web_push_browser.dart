import 'dart:convert';
import 'dart:js_interop';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'cloud_auto.dart';
import 'cloud_client.dart';

@JS('miauPushSupported')
external bool _supported();
@JS('miauGymcatsPushState')
external JSPromise<JSString> _state(String owner);
@JS('miauGymcatsPushSubscribe')
external JSPromise<JSString> _subscribe(String key, String owner);
@JS('miauGymcatsPushCommit')
external JSPromise<JSBoolean> _commit(
  String owner,
  String id,
  String expires,
  String epoch,
);
@JS('miauGymcatsPushStop')
external JSPromise<JSAny?> _stop();

class GymiauWebPushSettings extends StatefulWidget {
  const GymiauWebPushSettings({super.key, required this.user});
  final String user;
  @override
  State<GymiauWebPushSettings> createState() => _GymiauWebPushSettingsState();
}

class _GymiauWebPushSettingsState extends State<GymiauWebPushSettings> {
  static final _url = Uri.parse('$cloudUrl/functions/v1/gymiau-web-push');
  String? _key;
  String _id = '';
  bool _busy = true;
  int _generation = 0;
  String _status = 'Verificando notificações…';
  bool _current(int generation) =>
      mounted &&
      generation == _generation &&
      trainingCloudClient.userId == widget.user;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Map<String, dynamic>> _request({Map<String, dynamic>? body}) async {
    final cloud = trainingCloudClient;
    final owner = widget.user;
    final headers = await cloud.headers();
    if (cloud.userId != owner) throw const CloudFailure('A conta mudou.');
    final token = headers['Authorization'];
    final result =
        await (body == null
                ? cloud.client.get(_url, headers: headers)
                : cloud.client.post(
                    _url,
                    headers: headers,
                    body: jsonEncode({...body, 'expected_user': owner}),
                  ))
            .timeout(const Duration(seconds: 20));
    if (cloud.userId != owner ||
        token != 'Bearer ${cloud.session?['access_token']}' ||
        result.statusCode != 200) {
      throw const CloudFailure('Não foi possível configurar os avisos.');
    }
    final value = jsonDecode(result.body);
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Resposta inválida.');
    }
    return value;
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() => _busy = true);
    String? key;
    var id = '';
    var status =
        'Instale o app na tela inicial do iPhone/iPad (iOS 16.4 ou superior) e abra pelo ícone.';
    try {
      if (_supported()) {
        id = (await _state(widget.user).toDart).toDart;
        final result = await _request();
        key = result['publicKey'] as String?;
        if (key == null || key.isEmpty) {
          throw const FormatException('Configuração inválida.');
        }
        status = id.isEmpty
            ? 'Receba comentários, reações e publicações mesmo com o app fechado.'
            : 'Atividades do GymCats ativadas neste dispositivo. A autorização expira em até 30 dias.';
      }
    } catch (_) {
      status =
          'Notificações do GymCats ainda indisponíveis. Confira a instalação e a conexão.';
    }
    if (!_current(generation)) return;
    setState(() {
      _key = key;
      _id = id;
      _busy = false;
      _status = status;
    });
  }

  Future<void> _enable() async {
    final key = _key;
    final owner = widget.user;
    if (_busy || key == null || trainingCloudClient.userId != owner) return;
    final generation = ++_generation;
    setState(() => _busy = true);
    var status = '';
    try {
      final raw = (await _subscribe(key, owner).toDart).toDart;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (!_current(generation)) return;
      final result = await _request(
        body: {'operation': 'register', 'subscription': data['subscription']},
      );
      if (!_current(generation)) return;
      final id = result['id'] as String;
      final expires = result['expires'] as String;
      final epoch = data['epoch'] as String;
      final committed = (await _commit(
        owner,
        id,
        expires,
        epoch,
      ).toDart).toDart;
      if (!committed || !_current(generation)) {
        if (_current(generation)) {
          try {
            await _request(body: {'operation': 'disable', 'id': id});
          } catch (_) {}
        }
        throw const CloudFailure('A configuração mudou.');
      }
      _id = id;
      status = 'Atividades do GymCats ativadas neste dispositivo.';
    } catch (_) {
      // Never clear another user's or a newer generation's consent.
      if (_current(generation)) {
        try {
          await _stop().toDart;
        } catch (_) {}
      }
      status =
          'Não foi possível ativar. Confira a permissão, instalação e conexão.';
    } finally {
      if (_current(generation)) {
        setState(() {
          _busy = false;
          _status = status;
        });
      }
    }
  }

  Future<void> _disable() async {
    final id = _id;
    final generation = ++_generation;
    setState(() => _busy = true);
    var status = 'Atividades do GymCats desativadas neste dispositivo.';
    try {
      await _stop().toDart;
      if (id.isNotEmpty && _current(generation)) {
        await _request(body: {'operation': 'disable', 'id': id});
      }
    } catch (_) {
      status =
          'Avisos interrompidos neste dispositivo. A autorização remota expira em até 30 dias.';
    }
    if (_current(generation)) {
      setState(() {
        _id = '';
        _busy = false;
        _status = status;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Atividades com o app fechado'),
        subtitle: Text(_status),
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
          else if (_key != null)
            FilledButton(
              onPressed: _busy ? null : _enable,
              child: const Text('Ativar avisos'),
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
