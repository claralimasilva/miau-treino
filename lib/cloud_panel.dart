import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_client.dart';
import 'cloud_auto.dart';
import 'cloud_payload.dart';
import 'training_store.dart';

class CloudPanel extends StatefulWidget {
  const CloudPanel({super.key, required this.store, required this.onRestored});
  final TrainingStore store;
  final Future<void> Function() onRestored;

  @override
  State<CloudPanel> createState() => _CloudPanelState();
}

class _CloudPanelState extends State<CloudPanel> {
  static final _cloud = trainingCloudClient;
  bool _busy = false;
  bool _automatic = false;
  String _message = 'Use a mesma conta dos seus aplicativos Miau.';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (_cloud.session == null) await _cloud.readSession();
      final prefs = await SharedPreferences.getInstance();
      _automatic = prefs.getBool(trainingAutoKey) ?? false;
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _message = 'Entre novamente na sua conta.');
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || trainingCloudBusy) return;
    trainingCloudBusy = true;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      _message = error is CloudFailure
          ? error.message
          : 'Não foi possível concluir. Seus dados locais foram preservados.';
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _login(bool signup) async {
    final email = TextEditingController();
    final password = TextEditingController();
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(signup ? 'Criar Conta Miau' : 'Entrar na Conta Miau'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail'),
              ),
              TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Senha'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continuar'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      if (signup) {
        final entered = await _cloud.signUp(email.text.trim(), password.text);
        _message = entered
            ? 'Conta conectada.'
            : 'Confirme seu e-mail para entrar.';
      } else {
        await _cloud.signIn(email.text.trim(), password.text);
        _message = 'Conta conectada. Sincronize quando desejar.';
      }
    } finally {
      email.dispose();
      password.dispose();
    }
  }

  String get _baseKey => 'miau_treino_cloud_base_${_cloud.userId}';

  Future<void> _sync({bool restoreOnly = false}) async {
    if (widget.store.workoutActive || widget.store.cloudApplying) return;
    widget.store.cloudApplying = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final local = await trainingCloudPayload(widget.store);
      final remote = await _cloud.fetch();
      if (!mounted) return;
      final key = _baseKey;
      final owner = prefs.getString(trainingOwnerKey);
      if (owner != null && owner != _cloud.userId) {
        throw const CloudFailure(
          'Os dados locais estão associados a outra conta. Exporte e apague os dados locais antes de trocar de conta.',
        );
      }
      final raw = prefs.getString(key);
      final base = raw == null ? null : jsonDecode(raw) as CloudMap;
      CloudMap next = local;
      if (restoreOnly) {
        if (remote == null) throw const CloudFailure('Não há backup na nuvem.');
        if (!await _confirm(
          'Restaurar backup?',
          'Substituir os dados locais pela cópia na nuvem?',
        )) {
          return;
        }
        next = remote.payload;
      } else if (remote == null) {
        if (!await _confirm(
          'Enviar backup?',
          'Guardar uma cópia dos seus treinos nesta conta?',
        )) {
          return;
        }
      } else {
        final plan = TrainingMerge(local, remote.payload, base: base);
        next = plan.resolve({});
        final choices = <String>{};
        for (final conflict in List<String>.of(plan.conflicts)) {
          if (!mounted) return;
          final choice = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Escolha a versão do registro'),
              content: Text(conflict),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancelar'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Neste aparelho'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Na nuvem'),
                ),
              ],
            ),
          );
          if (choice == null) return;
          if (choice) choices.add(conflict);
        }
        next = plan.resolve(choices);
        if (base == null) {
          if (!mounted) return;
          if (!await _confirm(
            'Mesclar dispositivos?',
            'Combinar os registros existentes nesta conta e neste aparelho?',
          )) {
            return;
          }
        }
      }
      if (!mounted ||
          !cloudEqual(local, await trainingCloudPayload(widget.store))) {
        throw const CloudFailure('Os dados locais mudaram. Tente novamente.');
      }
      final backup = validateTrainingCloud(next);
      if (!restoreOnly && !cloudEqual(next, remote?.payload)) {
        await _cloud.upload(next, expectedRevision: remote?.revision);
      }
      if (!mounted ||
          !cloudEqual(local, await trainingCloudPayload(widget.store))) {
        throw const CloudFailure('Dados locais mudaram. Sincronize novamente.');
      }
      if (!cloudEqual(local, next)) {
        await backup.restore(widget.store);
        await widget.onRestored();
      }
      await prefs.setString(key, jsonEncode(next));
      await prefs.setString(trainingOwnerKey, _cloud.userId!);
      _message = restoreOnly ? 'Backup restaurado.' : 'Dados sincronizados.';
    } finally {
      widget.store.cloudApplying = false;
    }
  }

  Future<void> _deleteBackup() async {
    if (!await _confirm(
      'Excluir backup do Miau Treino?',
      'Os dados locais e os backups dos outros aplicativos serão mantidos.',
    )) {
      return;
    }
    final remote = await _cloud.fetch();
    if (remote != null) await _cloud.delete(remote.revision);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(trainingAutoKey, false);
    _automatic = false;
    await prefs.remove(_baseKey);
    _message = 'Backup do Miau Treino excluído.';
  }

  Future<void> _deleteAccount() async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Excluir Conta Miau'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Isso exclui a conta e os backups de TODOS os aplicativos Miau. Os dados locais permanecem. Digite EXCLUIR CONTA MIAU para confirmar.',
              ),
              TextField(controller: confirmation),
              TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Senha'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Excluir conta'),
            ),
          ],
        ),
      );
      if (ok != true || confirmation.text != 'EXCLUIR CONTA MIAU') return;
      final key = _baseKey;
      await _cloud.deleteAccount(password.text);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(trainingAutoKey, false);
      _automatic = false;
      await prefs.remove(key);
      _message = 'Conta excluída. Seus dados locais foram mantidos.';
    } finally {
      password.dispose();
      confirmation.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: ExpansionTile(
      title: const Text('Conta e backup'),
      leading: const Icon(Icons.cloud_outlined),
      subtitle: Text(_cloud.email ?? 'Conta opcional'),
      children: [
        Padding(padding: const EdgeInsets.all(12), child: Text(_message)),
        if (_busy) const LinearProgressIndicator(),
        if (_cloud.userId == null) ...[
          ListTile(
            title: const Text('Entrar'),
            onTap: _busy ? null : () => _run(() => _login(false)),
          ),
          ListTile(
            title: const Text('Criar conta'),
            onTap: _busy ? null : () => _run(() => _login(true)),
          ),
        ] else ...[
          SwitchListTile(
            title: const Text('Sincronização automática'),
            value: _automatic,
            onChanged: _busy
                ? null
                : (value) => _run(() async {
                    final prefs = await SharedPreferences.getInstance();
                    if (value &&
                        prefs.getString(trainingOwnerKey) != _cloud.userId) {
                      throw const CloudFailure(
                        'Sincronize manualmente primeiro.',
                      );
                    }
                    await prefs.setBool(trainingAutoKey, value);
                    _automatic = value;
                  }),
          ),
          ListTile(
            title: const Text('Sincronizar agora'),
            onTap: _busy ? null : () => _run(_sync),
          ),
          ListTile(
            title: const Text('Restaurar da nuvem'),
            onTap: _busy ? null : () => _run(() => _sync(restoreOnly: true)),
          ),
          ListTile(
            title: const Text('Excluir backup na nuvem'),
            onTap: _busy ? null : () => _run(_deleteBackup),
          ),
          ListTile(
            title: const Text('Sair da conta'),
            onTap: _busy
                ? null
                : () => _run(() async {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool(trainingAutoKey, false);
                    _automatic = false;
                    await _cloud.signOut();
                  }),
          ),
          ListTile(
            title: const Text('Excluir Conta Miau'),
            onTap: _busy ? null : () => _run(_deleteAccount),
          ),
        ],
      ],
    ),
  );
}
