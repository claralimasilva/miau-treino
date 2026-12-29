import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

import 'cloud_client.dart';
import 'cloud_auto.dart';
import 'cloud_payload.dart';
import 'data_backup.dart';
import 'cloud_v1_import.dart';
import 'training_store.dart';
import 'google_mark.dart';
import 'training_oauth_flow.dart';
import 'settings_chevron.dart';

class CloudPanel extends StatefulWidget {
  const CloudPanel({
    super.key,
    required this.store,
    required this.onRestored,
    this.compact = false,
    this.authOnly = false,
    this.onboarding = false,
    this.additionalChildren = const [],
  }) : _importFixture = null;

  /// Explicit fixture entry point. The stock application never constructs it.
  /// Even a debug build needs the compile-time gate and an isolated client.
  @visibleForTesting
  const CloudPanel.importFixture({
    super.key,
    required this.store,
    required this.onRestored,
    required MiauCloud cloud,
  }) : compact = false,
       authOnly = false,
       onboarding = false,
       additionalChildren = const [],
       _importFixture = cloud;

  final MiauCloud? _importFixture;
  final bool compact;
  final bool authOnly;
  final bool onboarding;
  final List<Widget> additionalChildren;
  final TrainingStore store;
  final Future<void> Function() onRestored;

  @override
  State<CloudPanel> createState() => _CloudPanelState();
}

class _CloudPanelState extends State<CloudPanel> {
  static const _fixtureBuild = bool.fromEnvironment(
    'MIAU_TREINO_IMPORT_UI_FIXTURE',
  );
  bool get _fixtureMode => widget._importFixture != null;
  MiauCloud get _cloud => widget._importFixture ?? trainingCloudClient;
  bool get _fixtureEnabled =>
      kDebugMode &&
      _fixtureBuild &&
      _fixtureMode &&
      !identical(_cloud, trainingCloudClient) &&
      !_cloud.persistSession &&
      _cloud.isolatedBackupPilot;

  (V1ImportPlanner, V1ImportPlan)? _uncertainImport;
  bool _busy = false;
  String? _busyLabel;
  bool _loading = true;
  bool _automatic = false;
  DateTime? _lastSync;
  final _confirmationSentAt = <String, DateTime>{};
  String _message = 'Use a mesma conta dos seus aplicativos Miau.';

  @override
  void initState() {
    super.initState();
    trainingOAuthMessage.addListener(_oauthChanged);
    if (trainingOAuthMessage.value case final message?) _message = message;
    _load();
  }

  @override
  void dispose() {
    trainingOAuthMessage.removeListener(_oauthChanged);
    super.dispose();
  }

  void _oauthChanged() {
    if (_fixtureMode) return;
    final message = trainingOAuthMessage.value;
    if (!mounted || message == null) return;
    setState(() => _message = message);
    _load();
  }

  Future<void> _load() async {
    if (_fixtureMode && !_fixtureEnabled) {
      if (mounted) {
        setState(() {
          _loading = false;
          _message = 'Importação de teste indisponível.';
        });
      }
      return;
    }
    try {
      if (_cloud.session == null) await _cloud.readSession();
      final prefs = await SharedPreferences.getInstance();
      _readLastSync(prefs);
      _automatic =
          _cloud.userId != null &&
          prefs.getString(trainingOwnerKey) == _cloud.userId &&
          (prefs.getBool(trainingAutoKey) ?? false);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _message = 'Entre novamente na sua conta.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _readLastSync(SharedPreferences prefs) {
    final millis = prefs.getInt(trainingLastSyncKey);
    _lastSync =
        _cloud.userId != null &&
            prefs.getString(trainingOwnerKey) == _cloud.userId &&
            millis != null
        ? DateTime.fromMillisecondsSinceEpoch(millis)
        : null;
  }

  Future<void> _run(Future<void> Function() action, {String? label}) async {
    if (_busy || _loading || trainingCloudBusy || widget.store.cloudApplying) {
      if (mounted && (trainingCloudBusy || widget.store.cloudApplying)) {
        setState(
          () => _message =
              'Ação bloqueada enquanto a sincronização está em andamento. Aguarde concluir.',
        );
      }
      return;
    }
    trainingCloudBusy = true;
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      await action();
      _readLastSync(await SharedPreferences.getInstance());
    } catch (error) {
      _message = error is CloudFailure
          ? error.message
          : 'Não foi possível concluir. Seus dados locais foram preservados.';
    } finally {
      trainingCloudBusy = false;
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  Future<bool> _confirm(
    String title,
    String text, {
    String confirmLabel = 'Confirmar',
  }) async =>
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
              child: Text(confirmLabel),
            ),
          ],
        ),
      ) ??
      false;

  // Keep this path independent from _sync: it never uploads to V1, restores
  // the local store, changes the automatic-sync base, or persists consent.
  Future<void> _checkImportFixture(MiauCloud cloud, String owner) async {
    if (!_fixtureEnabled ||
        !identical(_cloud, cloud) ||
        cloud.userId != owner) {
      throw const CloudFailure('A sessão mudou. Prepare outro plano.');
    }
    final prefs = await SharedPreferences.getInstance();
    final localOwner = prefs.getString(trainingOwnerKey);
    if (localOwner != null && localOwner != owner) {
      throw const CloudFailure(
        'Os dados locais estão associados a outra conta.',
      );
    }
    if (!_fixtureEnabled ||
        !identical(_cloud, cloud) ||
        cloud.userId != owner) {
      throw const CloudFailure('A sessão mudou. Prepare outro plano.');
    }
  }

  Future<void> _importV1Fixture() async {
    final cloud = _cloud;
    final owner = cloud.userId;
    if (!_fixtureEnabled || owner == null) {
      throw const CloudFailure('Importação de teste indisponível.');
    }
    final store = widget.store;
    final pending = _uncertainImport;
    try {
      await _checkImportFixture(cloud, owner);
      final planner =
          pending?.$1 ?? V1ImportPlanner(cloud: cloud, store: store);
      final plan = pending?.$2 ?? await planner.prepare();
      if (!mounted || !identical(widget.store, store)) return;
      if (!identical(planner.cloud, cloud) ||
          !identical(planner.store, store) ||
          plan.owner != owner ||
          plan.accountGeneration != cloud.isolatedSessionGeneration) {
        throw const CloudFailure('A sessão mudou. Prepare outro plano.');
      }
      // Revalidate current account before presenting identifiable preview.
      await _checkImportFixture(cloud, owner);
      if (!mounted || !identical(widget.store, store)) return;
      final accepted = await _confirm(
        pending == null
            ? 'Importar backup V1?'
            : 'Verificar recibo da importação?',
        'Revisão V1: ${plan.legacyRevision}.\n'
        'Atualização: ${plan.legacyUpdatedAt}.\n'
        'A cópia V1 e os dados deste aparelho serão mantidos. '
        'Se os dados ou a sessão mudarem, a importação será bloqueada.',
        confirmLabel: pending == null
            ? 'Importar backup V1'
            : 'Verificar recibo',
      );
      if (!accepted || !mounted || !identical(widget.store, store)) {
        if (mounted) {
          _message = pending == null
              ? 'Importação cancelada.'
              : 'Sem nova tentativa. O resultado continua incerto.';
        }
        return;
      }
      await _checkImportFixture(cloud, owner);
      if (!mounted || !identical(widget.store, store)) return;
      // Only the explicit dialog action may mint a new confirmation, for
      // exactly the plan displayed. The planner rechecks the complete local
      // snapshot and generation after authentication and before the RPC.
      final confirmation = planner.confirm(plan);
      try {
        final result = await planner.requestCreate(plan, confirmation);
        _uncertainImport = null;
        _message = result.currentBackup == null
            ? 'Recibo verificado. Não há backup V2 atual.'
            : result.status == V1ImportStatus.imported
            ? 'Importação concluída. Seus dados locais foram mantidos.'
            : 'Importação já registrada. Seus dados locais foram mantidos.';
      } on CloudFailure catch (error) {
        if (error.code == 'v1_import_unconfirmed') {
          // Retain only this in-memory plan; a retry requires another tap
          // and another explicit confirmation, never an automatic replay.
          _uncertainImport = (planner, plan);
        } else {
          _uncertainImport = null;
        }
        rethrow;
      }
    } on CloudFailure catch (error) {
      if (error.code != 'v1_import_unconfirmed') _uncertainImport = null;
      rethrow;
    }
  }

  Future<void> _login(bool signup) async {
    var email = '';
    var password = '';
    {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(signup ? 'Criar Conta Miau' : 'Entrar na Conta Miau'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                onChanged: (value) => email = value,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'E-mail'),
              ),
              TextField(
                onChanged: (value) => password = value,
                obscureText: true,
                autofillHints: [
                  signup ? AutofillHints.newPassword : AutofillHints.password,
                ],
                decoration: InputDecoration(
                  labelText: 'Senha',
                  helperText: signup ? 'Mínimo de 6 caracteres' : null,
                ),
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
      if (ok != true || !mounted) return;
      email = email.trim();
      if (email.isEmpty || password.isEmpty) {
        throw const CloudFailure('Informe e-mail e senha.');
      }
      if (signup) {
        final entered = await _cloud.signUp(email, password);
        if (!entered) {
          _message = 'Confirme seu e-mail pelo link ou código recebido.';
          _confirmationSentAt[email.toLowerCase()] = DateTime.now();
          if (mounted) await _confirmEmail(initialEmail: email);
        } else {
          _message = 'Conta conectada.';
        }
      } else {
        try {
          await _cloud.signIn(email, password);
          _message = 'Conta conectada. Sincronize quando desejar.';
        } on CloudFailure catch (error) {
          if (error.code != 'email_not_confirmed') rethrow;
          if (mounted) await _confirmEmail(initialEmail: email);
        }
      }
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(trainingOwnerKey) != _cloud.userId) {
        await prefs.setBool(trainingAutoKey, false);
        _automatic = false;
      }
    }
  }

  Future<void> _confirmEmail({String initialEmail = ''}) async {
    var email = initialEmail;
    var code = '';
    var feedback =
        'Digite o código recebido por e-mail. Você também pode usar o link de confirmação.';
    while (true) {
      if (!mounted) return;
      final action = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          icon: const Icon(Icons.mark_email_read_outlined),
          title: const Text('Confirmar e-mail'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(feedback, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: email,
                onChanged: (value) => email = value,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'E-mail'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: code,
                onChanged: (value) => code = value,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: const InputDecoration(
                  labelText: 'Código do e-mail',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'resend'),
              child: const Text('Reenviar código'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'verify'),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      );
      if (action == null || !mounted) return;
      email = email.trim();
      if (email.isEmpty) {
        feedback = 'Informe o e-mail.';
        continue;
      }
      try {
        if (action == 'resend') {
          final key = email.toLowerCase();
          final last = _confirmationSentAt[key];
          if (last != null &&
              DateTime.now().difference(last) < const Duration(seconds: 60)) {
            feedback = 'Aguarde um minuto antes de reenviar.';
            continue;
          }
          await _cloud.resendConfirmation(email);
          _confirmationSentAt[key] = DateTime.now();
          code = '';
          feedback = 'Novo código solicitado. Confira seu e-mail e o spam.';
          continue;
        }
        if (code.length < 6) {
          feedback = 'Informe o código completo recebido.';
          continue;
        }
        await _cloud.verifyEmail(email, code);
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getString(trainingOwnerKey) != _cloud.userId) {
          await prefs.setBool(trainingAutoKey, false);
          _automatic = false;
        }
        _message = 'Conta conectada. Sincronize quando desejar.';
        return;
      } on CloudFailure catch (error) {
        feedback = error.message;
      } catch (_) {
        feedback =
            'Não foi possível concluir. Confira a conexão e tente novamente.';
      }
    }
  }

  Future<void> _recoverPassword() async {
    var email = '';
    var code = '';
    var password = '';
    var confirmation = '';
    var sent = false;
    String feedback = 'Informe o e-mail da sua Conta Miau.';
    DateTime? lastSent;
    while (true) {
      if (!mounted) return;
      final action = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Recuperar senha'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(feedback),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: email,
                enabled: !sent,
                onChanged: (value) => email = value,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'E-mail'),
              ),
              if (sent) ...[
                TextFormField(
                  initialValue: code,
                  onChanged: (value) => code = value,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Código do e-mail',
                  ),
                ),
                TextField(
                  onChanged: (value) => password = value,
                  obscureText: true,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: const InputDecoration(
                    labelText: 'Nova senha',
                    helperText: 'Mínimo de 8 caracteres',
                  ),
                ),
                TextField(
                  onChanged: (value) => confirmation = value,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Repita a nova senha',
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            if (sent)
              TextButton(
                onPressed: () => Navigator.pop(context, 'send'),
                child: const Text('Reenviar código'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context, sent ? 'reset' : 'send'),
              child: Text(sent ? 'Alterar senha' : 'Enviar código'),
            ),
          ],
        ),
      );
      if (action == null || !mounted) return;
      email = email.trim();
      try {
        if (action == 'send') {
          if (!email.contains('@')) {
            feedback = 'Informe um e-mail válido.';
            continue;
          }
          if (lastSent != null &&
              DateTime.now().difference(lastSent) <
                  const Duration(seconds: 60)) {
            feedback = 'Aguarde um minuto antes de reenviar.';
            continue;
          }
          await _cloud.requestPasswordRecovery(email);
          lastSent = DateTime.now();
          sent = true;
          code = '';
          feedback =
              'Se houver uma conta para este e-mail, você receberá um código. Confira também o spam.';
          continue;
        }
        if (password != confirmation || password.length < 8) {
          feedback =
              'As senhas precisam coincidir e ter pelo menos 8 caracteres.';
          continue;
        }
        await _cloud.resetPasswordWithCode(email, code, password);
        _message = 'Senha alterada. Entre novamente com a nova senha.';
        return;
      } on CloudFailure catch (error) {
        feedback = error.message;
      } catch (_) {
        feedback = 'Não foi possível concluir. Confira sua conexão.';
      } finally {
        password = '';
        confirmation = '';
      }
    }
  }

  String get _baseKey => 'miau_treino_cloud_base_${_cloud.userId}';

  Future<void> _sync({bool restoreOnly = false}) async {
    if (widget.store.workoutActive || widget.store.cloudApplying) {
      throw const CloudFailure(
        'Finalize ou descarte o treino antes de sincronizar.',
      );
    }
    widget.store.cloudApplying = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final local = await trainingCloudPayload(widget.store);
      final user = _cloud.userId;
      if (user == null) throw const CloudFailure('Entre na sua conta.');
      final key = _baseKey;
      final owner = prefs.getString(trainingOwnerKey);
      if (owner != null && owner != _cloud.userId) {
        throw const CloudFailure(
          'Os dados locais estão associados a outra conta. Exporte e apague os dados locais antes de trocar de conta.',
        );
      }
      final remote = await _cloud.fetch();
      if (!mounted) return;
      final raw = prefs.getString(key);
      final base = raw == null ? null : jsonDecode(raw) as CloudMap;
      CloudMap next = local;
      if (restoreOnly) {
        if (remote == null) throw const CloudFailure('Não há backup na nuvem.');
        if (!preservesLocalActualSets(local, remote.payload)) {
          throw const CloudFailure(
            'O backup da nuvem não contém todas as séries reais deste aparelho. Use Sincronizar agora para mesclar os dados.',
          );
        }
        if (!await _confirm(
          'Restaurar backup?',
          'Substituir os dados locais pela cópia na nuvem?',
          confirmLabel: 'Restaurar backup',
        )) {
          return;
        }
        next = remote.payload;
      } else if (remote == null) {
        if (!await _confirm(
          'Enviar backup?',
          'Guardar uma cópia dos seus treinos nesta conta?',
          confirmLabel: 'Enviar backup',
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
            confirmLabel: 'Mesclar dispositivos',
          )) {
            return;
          }
        }
      }
      next = preserveCloudVersion(next, remote: remote?.payload, base: base);
      if (!mounted ||
          _cloud.userId != user ||
          widget.store.workoutActive ||
          !cloudEqual(local, await trainingCloudPayload(widget.store))) {
        throw const CloudFailure('Os dados locais mudaram. Tente novamente.');
      }
      final backup = validateTrainingCloud(next);
      // Establish ownership before sending data or applying another device's backup.
      if (!await prefs.setString(trainingOwnerKey, user)) {
        throw const CloudFailure(
          'Não foi possível vincular os dados locais à conta.',
        );
      }
      if (!restoreOnly && !cloudEqual(next, remote?.payload)) {
        await _cloud.upload(next, expectedRevision: remote?.revision);
      }
      if (!mounted ||
          _cloud.userId != user ||
          widget.store.workoutActive ||
          !cloudEqual(local, await trainingCloudPayload(widget.store))) {
        throw const CloudFailure('Dados locais mudaram. Sincronize novamente.');
      }
      if (!cloudDataEqual(local, next)) {
        await backup.restore(widget.store);
      }
      if (!await prefs.setString(key, jsonEncode(next)) ||
          !await prefs.setInt(
            trainingLastSyncKey,
            DateTime.now().millisecondsSinceEpoch,
          )) {
        throw const CloudFailure(
          'Dados preservados, mas não foi possível registrar a sincronização. Tente novamente.',
        );
      }
      if (mounted && !cloudDataEqual(local, next)) await widget.onRestored();
      _message = next['version'] == 2
          ? '${restoreOnly ? 'Backup restaurado.' : 'Dados sincronizados.'} Atualize o GymCats nos outros aparelhos para preservar as séries reais.'
          : restoreOnly
          ? 'Backup restaurado.'
          : 'Dados sincronizados.';
    } finally {
      widget.store.cloudApplying = false;
    }
  }

  Future<void> _deleteBackup() async {
    if (widget.store.workoutActive) {
      throw const CloudFailure('Finalize o treino antes de excluir o backup.');
    }
    if (!await _confirm(
      'Excluir backup do Miau Treino?',
      'Os dados locais e os backups dos outros aplicativos serão mantidos.',
      confirmLabel: 'Excluir backup',
    )) {
      return;
    }
    final remote = await _cloud.fetch();
    if (remote != null) await _cloud.delete(remote.revision);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(trainingAutoKey, false);
    _automatic = false;
    await prefs.remove(_baseKey);
    await prefs.remove(trainingLastSyncKey);
    _message = 'Backup do Miau Treino excluído.';
  }

  Future<void> _deleteAccount() async {
    if (widget.store.workoutActive) {
      throw const CloudFailure('Finalize o treino antes de excluir a conta.');
    }
    var password = '';
    var confirmation = '';
    {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Excluir Conta Miau'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Isso exclui a conta e os backups de TODOS os aplicativos Miau. Os dados locais permanecem. Digite EXCLUIR CONTA MIAU para confirmar.',
              ),
              TextField(onChanged: (value) => confirmation = value),
              TextField(
                onChanged: (value) => password = value,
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
      if (ok != true) return;
      if (confirmation != 'EXCLUIR CONTA MIAU' || password.isEmpty) {
        throw const CloudFailure(
          'Informe a senha e digite a confirmação exatamente como indicado.',
        );
      }
      final key = _baseKey;
      await _cloud.deleteAccount(password);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(trainingAutoKey, false);
      _automatic = false;
      await prefs.remove(key);
      await prefs.remove(trainingLastSyncKey);
      _message = 'Conta excluída. Seus dados locais foram mantidos.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final tile = ExpansionTile(
      key: widget.compact
          ? const PageStorageKey<String>('settings-cloud-and-backup')
          : null,
      maintainState: true,
      initiallyExpanded: widget.authOnly || widget.onboarding,
      title: Text(widget.authOnly ? 'Conta Miau' : 'Conta Miau e backup'),
      leading: const Icon(Icons.cloud_outlined),
      subtitle: Text(
        _loading ? 'Verificando conta…' : _cloud.email ?? 'Conta opcional',
        maxLines: widget.compact ? null : 1,
        overflow: widget.compact ? null : TextOverflow.ellipsis,
      ),
      tilePadding: widget.compact ? settingsHeaderPadding : null,
      trailing: widget.compact ? const SettingsChevron.expand() : null,
      children: [
        Padding(padding: const EdgeInsets.all(12), child: Text(_message)),
        if (!_fixtureMode &&
            !widget.authOnly &&
            TrainingBackup.requiresV2Metrics(widget.store.data))
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Backup com séries reais'),
            subtitle: Text(
              'Atualize o GymCats no celular e no navegador antes de sincronizar. Mantenha também uma cópia em arquivo.',
            ),
          ),
        if (!_fixtureMode && !widget.authOnly && _lastSync != null)
          ListTile(
            title: const Text('Última sincronização'),
            subtitle: Text(DateFormat('dd/MM/yyyy HH:mm').format(_lastSync!)),
          ),
        if (_busy ||
            _loading ||
            widget.store.cloudApplying ||
            trainingCloudBusy) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              _loading
                  ? 'Verificando conta…'
                  : _busyLabel ??
                        'Sincronização em andamento. Outras ações ficam disponíveis ao concluir.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const LinearProgressIndicator(),
        ],
        if (_loading)
          ...[]
        else if (_fixtureMode) ...[
          if (_fixtureEnabled && _cloud.userId != null)
            ListTile(
              key: const ValueKey<String>('fixture-v1-import'),
              title: Text(
                _uncertainImport == null
                    ? 'Preparar importação V1'
                    : 'Verificar recibo da importação',
              ),
              subtitle: const Text('Somente no ambiente de teste.'),
              onTap: _busy
                  ? null
                  : () => _run(
                      _importV1Fixture,
                      label: _uncertainImport == null
                          ? 'Preparando importação V1…'
                          : 'Verificando recibo da importação…',
                    ),
            ),
        ] else if (_cloud.userId == null) ...[
          if (_cloud.oauth != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: FilledButton.icon(
                icon: const GoogleMark(),
                label: const Text('Continuar com Google'),
                onPressed: _busy
                    ? null
                    : () => _run(
                        openTrainingOAuth,
                        label: 'Abrindo acesso com Google…',
                      ),
              ),
            ),
          ListTile(
            title: const Text('Entrar'),
            onTap: _busy
                ? null
                : () => _run(() => _login(false), label: 'Entrando na conta…'),
          ),
          ListTile(
            title: const Text('Criar conta'),
            onTap: _busy
                ? null
                : () => _run(() => _login(true), label: 'Criando conta…'),
          ),
          ListTile(
            title: const Text('Esqueci minha senha'),
            onTap: _busy
                ? null
                : () => _run(_recoverPassword, label: 'Recuperando senha…'),
          ),
          ListTile(
            title: const Text('Confirmar e-mail'),
            onTap: _busy
                ? null
                : () =>
                      _run(() => _confirmEmail(), label: 'Confirmando e-mail…'),
          ),
        ] else if (widget.authOnly) ...[
          const ListTile(
            title: Text('Conta conectada'),
            subtitle: Text('Sua Conta Miau está disponível neste aplicativo.'),
          ),
        ] else if (widget.onboarding) ...[
          ListTile(
            title: const Text('Restaurar da nuvem'),
            onTap: _busy
                ? null
                : () => _run(
                    () => _sync(restoreOnly: true),
                    label: 'Restaurando backup…',
                  ),
          ),
        ] else if (!_loading) ...[
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: const Text('Conta conectada'),
            subtitle: Text(_cloud.email ?? 'Conta Miau'),
          ),
          SwitchListTile(
            title: const Text('Sincronização automática'),
            subtitle: const Text('A cada 7 dias, com o app aberto.'),
            value: _automatic,
            onChanged: _busy
                ? null
                : (value) => _run(() async {
                    final prefs = await SharedPreferences.getInstance();
                    if (value &&
                        (prefs.getString(trainingOwnerKey) != _cloud.userId ||
                            prefs.getString(_baseKey) == null)) {
                      throw const CloudFailure(
                        'Sincronize manualmente primeiro.',
                      );
                    }
                    await prefs.setBool(trainingAutoKey, value);
                    _automatic = value;
                  }, label: 'Atualizando preferência de sincronização…'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: FilledButton.icon(
              onPressed:
                  _busy || widget.store.cloudApplying || trainingCloudBusy
                  ? null
                  : () => _run(_sync, label: 'Sincronizando dados…'),
              icon: const Icon(Icons.sync_rounded),
              label: const Text('Sincronizar agora'),
            ),
          ),
          ListTile(
            title: const Text('Restaurar da nuvem'),
            onTap: _busy
                ? null
                : () => _run(
                    () => _sync(restoreOnly: true),
                    label: 'Restaurando backup…',
                  ),
          ),
          ListTile(
            title: const Text('Excluir backup na nuvem'),
            onTap: _busy
                ? null
                : () => _run(_deleteBackup, label: 'Excluindo backup…'),
          ),
          ListTile(
            title: const Text('Sair da conta'),
            onTap: _busy
                ? null
                : () => _run(() async {
                    if (!await _confirm(
                      'Sair da Conta Miau?',
                      'Seus dados locais e o backup remoto serão mantidos. Sincronize antes de trocar de aparelho.',
                      confirmLabel: 'Sair da conta',
                    )) {
                      return;
                    }
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool(trainingAutoKey, false);
                    _automatic = false;
                    await _cloud.signOut();
                    _message =
                        'Conta desconectada. Seus dados locais foram mantidos.';
                  }, label: 'Saindo da conta…'),
          ),
          ListTile(
            title: const Text('Excluir Conta Miau'),
            onTap: _busy
                ? null
                : () => _run(_deleteAccount, label: 'Excluindo conta…'),
          ),
        ],
        ...widget.additionalChildren,
      ],
    );
    return widget.compact ? tile : Card(child: tile);
  }
}
