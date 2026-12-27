import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'cloud_payload.dart';
import 'fitness_work.dart';
import 'gymiau_system_notices.dart';
import 'gymiau_view_cache.dart';
import 'web_push.dart';
import 'miau_oauth_client.dart';
import 'miau_oauth_config.dart';

const cloudUrl = 'https://gpdlrimrskohvgcanuod.supabase.co';
const cloudKey = 'sb_publishable_s_rss8MaInl5RhnhbaltRQ_ey0oqBMM';
const cloudApp = 'miau-treino';

class CloudFailure implements Exception {
  const CloudFailure(this.message, {this.code});
  final String message;
  final String? code;
  @override
  String toString() => message;
}

class CloudSnapshot {
  const CloudSnapshot(this.revision, this.payload);
  final int revision;
  final Map<String, dynamic> payload;
}

/// Candidate transport for the separate V2 relation. A legacy revision is
/// deliberately not accepted as an isolated revision.
class IsolatedCloudSnapshot {
  const IsolatedCloudSnapshot(this.revision, this.payload);
  final String revision;
  final CloudMap payload;
}

class LegacyV1ImportSnapshot {
  LegacyV1ImportSnapshot._(
    this._owner,
    this._generation,
    this.revision,
    this.updatedAt,
    this._payload,
  );

  final String _owner;
  final int _generation;

  final int revision;
  // Preserve the server's timestamp, including microseconds on Flutter Web.
  final String updatedAt;
  final String _payload;

  CloudMap get payload => jsonDecode(_payload) as CloudMap;
}

enum V1ImportStatus { imported, alreadyImported }

class V1ImportResult {
  const V1ImportResult(this.status, this.initialRevision, this.currentBackup);

  final V1ImportStatus status;
  final String initialRevision;
  final IsolatedCloudSnapshot? currentBackup;
}

class MiauCloud {
  MiauCloud(
    this.client, {
    FlutterSecureStorage? secure,
    bool? persistSession,
    MiauOAuthClient? oauth,
    this.isolatedBackupPilot = false,
  }) : secure = secure ?? const FlutterSecureStorage(),
       persistSession = persistSession ?? true,
       oauth = oauth ?? trainingOAuthClient(client, cloudUrl, cloudKey);
  final bool persistSession;
  // Off in every existing application construction. Enable only in the
  // isolated test harness until the hosted migration and UI are validated.
  final bool isolatedBackupPilot;
  final MiauOAuthClient? oauth;
  static const oauthPendingKey = 'miau_treino_oauth_pending_v1';

  Future<Uri> beginOAuth() => _serializeAuth(() async {
    final configured = oauth;
    if (configured == null || !persistSession) {
      throw const CloudFailure('Acesso Google indisponível.');
    }
    await _readSession();
    if (session != null) {
      throw const CloudFailure('Saia da conta atual antes de entrar.');
    }
    final attempt = configured.begin();
    await secure.write(
      key: oauthPendingKey,
      value: jsonEncode(configured.pendingRecord(attempt)),
    );
    return attempt.authorizationUri;
  });

  Future<void> cancelOAuth() =>
      _serializeAuth(() => secure.delete(key: oauthPendingKey));

  Future<void> completeOAuth(Uri callback) => _serializeAuth(() async {
    final configured = oauth;
    if (configured == null || !persistSession) {
      throw const CloudFailure('Acesso Google indisponível.');
    }
    await _readSession();
    final raw = await secure.read(key: oauthPendingKey);
    if (session != null || raw == null) {
      throw const CloudFailure('Solicitação de acesso inválida.');
    }
    // Remove the verifier before exchanging to prevent callback replay.
    await secure.delete(key: oauthPendingKey);
    try {
      final attempt = configured.restorePending(jsonDecode(raw));
      await _save(await configured.complete(attempt, callback));
    } on MiauOAuthFailure catch (error) {
      throw CloudFailure(error.message);
    } on FormatException {
      throw const CloudFailure('Solicitação de acesso inválida.');
    }
  });
  final http.Client client;
  final FlutterSecureStorage secure;
  static const sessionKey = 'miau_treino_cloud_session_v1';
  static const fitnessConsentKey = 'miau_treino_fitness_consent_v1';
  static const fitnessDeliveryKey = 'miau_treino_fitness_delivery_v1';
  Map<String, dynamic>? _session;
  String? _observedAccountId;
  final _accountRevision = ValueNotifier<int>(0);

  /// Notifies only account changes, including sign-out, not token refresh.
  ValueListenable<int> get accountRevision => _accountRevision;
  Map<String, dynamic>? get session => _session;
  int _isolatedSessionGeneration = 0;
  int get isolatedSessionGeneration => _isolatedSessionGeneration;

  set session(Map<String, dynamic>? value) => _setSession(value);

  void _setSession(Map<String, dynamic>? value, {bool refreshing = false}) {
    if (!refreshing && (_session != null || value != null)) {
      _isolatedSessionGeneration++;
    }
    _session = value;
    final user = value?['user'];
    final id = user is Map ? user['id'] : null;
    final accountId = id is String ? id : null;
    if (_observedAccountId != accountId) {
      _observedAccountId = accountId;
      _accountRevision.value++;
    }
  }

  Future<void>? _authQueue;

  // The foreground client is shared by backup and GymCats. Serialize session
  // mutations so concurrent requests cannot rotate the same refresh token.
  Future<T> _serializeAuth<T>(Future<T> Function() action) {
    final previous = _authQueue;
    final result = previous == null
        ? Future<T>.sync(action)
        : previous.then((_) => action());
    late final Future<void> tail;
    void release() {
      if (identical(_authQueue, tail)) _authQueue = null;
    }

    tail = result.then<void>(
      (_) => release(),
      onError: (Object error, StackTrace stack) => release(),
    );
    _authQueue = tail;
    return result;
  }

  String? get userId => (session?['user'] as Map?)?['id'] as String?;
  String? get email => (session?['user'] as Map?)?['email'] as String?;
  Future<void> readSession() => _serializeAuth(_readSession);

  Future<void> _readSession() async {
    if (!persistSession || session != null) return;
    try {
      final raw = await secure.read(key: sessionKey);
      if (raw == null) return;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic> || !_validSession(data)) {
        await secure.delete(key: sessionKey);
        return;
      }
      session = data;
    } on FormatException {
      await secure.delete(key: sessionKey);
    } on MissingPluginException {
      // No secure storage on the test host; never use plaintext fallback.
    }
  }

  bool _validSession(Map<String, dynamic> data) =>
      data['access_token'] is String &&
      data['refresh_token'] is String &&
      data['user'] is Map &&
      (data['user'] as Map)['id'] is String &&
      (data['local_expiry'] == null || data['local_expiry'] is num);

  Future<void> _save(
    Map<String, dynamic> data, {
    bool refreshing = false,
  }) async {
    final previousUser = userId;
    if (!_validSession(data)) {
      throw const CloudFailure('Confirme seu e-mail antes de entrar.');
    }
    data['local_expiry'] =
        DateTime.now().millisecondsSinceEpoch +
        ((data['expires_in'] as num? ?? 3600) * 1000).toInt();
    if (persistSession) {
      try {
        if (userId != (data['user'] as Map)['id']) {
          await stopWebPush();
          await const FitnessWork().stop();
          await secure.delete(key: fitnessConsentKey);
          await secure.delete(key: fitnessDeliveryKey);
        }
        await secure.write(key: sessionKey, value: jsonEncode(data));
      } catch (_) {
        throw const CloudFailure(
          'Não foi possível guardar a sessão. Permita o armazenamento do aplicativo e tente novamente.',
        );
      }
    }
    if (previousUser != null && previousUser != (data['user'] as Map)['id']) {
      gymiauFeedMedia.invalidate(this, previousUser);
    }
    _setSession(data, refreshing: refreshing);
    if (persistSession && previousUser != userId) {
      await gymiauSystemNotices.clear();
    }
  }

  Future<Map<String, dynamic>> _auth(
    String path,
    Map<String, dynamic> body, {
    Map<String, String>? query,
  }) async {
    final response = await client
        .post(
          Uri.parse('$cloudUrl/auth/v1/$path').replace(queryParameters: query),
          headers: {'apikey': cloudKey, 'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? code;
      try {
        final error = jsonDecode(response.body);
        if (error is Map && error['error_code'] is String) {
          code = error['error_code'] as String;
        }
      } on FormatException {
        // Do not display raw server responses.
      }
      throw CloudFailure(switch (code) {
        'email_not_confirmed' => 'Confirme o e-mail antes de entrar.',
        'invalid_credentials' => 'E-mail ou senha incorretos.',
        'weak_password' =>
          'A senha precisa ter pelo menos 6 caracteres e atender aos requisitos de segurança.',
        'email_address_invalid' => 'Informe um e-mail válido.',
        'over_request_rate_limit' =>
          'Muitas tentativas. Aguarde e tente novamente.',
        'unexpected_failure' when path == 'signup' || path == 'resend' =>
          'O servidor não conseguiu concluir o cadastro ou enviar o e-mail de confirmação. Tente novamente mais tarde.',
        _ when response.statusCode == 429 =>
          'Muitas tentativas. Aguarde e tente novamente.',
        'over_email_send_rate_limit' =>
          'Limite de e-mails atingido. Tente mais tarde.',
        'otp_expired' => 'Código expirado ou inválido. Solicite outro.',
        _ => 'Não foi possível autenticar. Confira os dados ou a conexão.',
      }, code: code);
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<void> signIn(String email, String password) => _serializeAuth(
    () async => _save(
      await _auth(
        'token',
        {'email': email, 'password': password},
        query: {'grant_type': 'password'},
      ),
    ),
  );

  Future<bool> signUp(String email, String password) =>
      _serializeAuth(() => _signUp(email, password));

  Future<bool> _signUp(String email, String password) async {
    if (password.runes.length < 6) {
      throw const CloudFailure(
        'A senha precisa ter pelo menos 6 caracteres.',
        code: 'weak_password',
      );
    }
    final data = await _auth('signup', {'email': email, 'password': password});
    if (data['access_token'] == null) return false;
    await _save(data);
    return true;
  }

  Future<void> verifyEmail(String email, String token) => _serializeAuth(
    () async => _save(
      await _auth('verify', {'email': email, 'token': token, 'type': 'email'}),
    ),
  );

  Future<void> resendConfirmation(String email) async {
    await _auth('resend', {'email': email, 'type': 'signup'});
  }

  // Recovery tokens are never installed as an app session.
  Future<void> requestPasswordRecovery(String email) async {
    await _auth('recover', {'email': email.trim()});
  }

  Future<void> resetPasswordWithCode(
    String email,
    String code,
    String password,
  ) => _serializeAuth(() async {
    if (password.runes.length < 8) {
      throw const CloudFailure(
        'A nova senha precisa ter pelo menos 8 caracteres.',
      );
    }
    if (!RegExp(r'^\d{6,10}$').hasMatch(code)) {
      throw const CloudFailure('Informe o código completo recebido.');
    }
    final address = email.trim();
    final recovery = await _auth('verify', {
      'email': address,
      'token': code,
      'type': 'recovery',
    });
    final access = recovery['access_token'];
    final user = recovery['user'];
    if (access is! String ||
        access.isEmpty ||
        user is! Map ||
        user['id'] is! String ||
        user['email']?.toString().toLowerCase() != address.toLowerCase()) {
      throw const CloudFailure('Não foi possível confirmar a conta.');
    }
    final headers = {
      'apikey': cloudKey,
      'Authorization': 'Bearer $access',
      'Content-Type': 'application/json',
    };
    try {
      final result = await client
          .put(
            Uri.parse('$cloudUrl/auth/v1/user'),
            headers: headers,
            body: jsonEncode({'password': password}),
          )
          .timeout(const Duration(seconds: 20));
      if (result.statusCode < 200 || result.statusCode >= 300) {
        throw const CloudFailure(
          'Não foi possível alterar a senha. Solicite outro código e escolha uma nova senha.',
        );
      }
      final updated = jsonDecode(result.body);
      if (updated is! Map || updated['id'] != user['id']) {
        throw const CloudFailure('Não foi possível confirmar a alteração.');
      }
    } finally {
      // Revoke only the temporary recovery session, not other devices.
      try {
        await client
            .post(
              Uri.parse('$cloudUrl/auth/v1/logout?scope=local'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 10));
      } catch (_) {
        // Token is never stored or reused, even if cleanup is unavailable.
      }
    }
  });

  Future<void> signOut() => _serializeAuth(_signOut);

  Future<void> _signOut() async {
    if (persistSession) {
      try {
        await stopWebPush();
        await const FitnessWork().stop();
        await secure.delete(key: fitnessConsentKey);
        await secure.delete(key: fitnessDeliveryKey);
        await secure.delete(key: oauthPendingKey);
        await secure.delete(key: sessionKey);
      } on MissingPluginException {
        // On the test host only; no persisted session exists there.
      }
    }
    if (userId case final user?) gymiauFeedMedia.invalidate(this, user);
    session = null;
    if (persistSession) await gymiauSystemNotices.clear();
  }

  Future<Map<String, String>> headers() => _serializeAuth(_headers);

  Future<Map<String, String>> _headers() async {
    if (session == null) await _readSession();
    if (session == null) throw const CloudFailure('Entre na sua conta.');
    final oauthId = session!['oauth_client_id'];
    final configured = oauth;
    if (oauthId != null &&
        (configured == null || configured.clientId != oauthId)) {
      throw const CloudFailure('Acesso central indisponível. Entre novamente.');
    }
    if ((session!['local_expiry'] as num? ?? 0) <
        DateTime.now().millisecondsSinceEpoch + 60000) {
      final previousUser = userId;
      try {
        final Map<String, dynamic> refreshed;
        if (oauthId != null && configured != null) {
          try {
            refreshed = await configured.refresh(
              session!['refresh_token'] as String,
              expectedUser: previousUser!,
            );
          } on MiauOAuthFailure catch (error) {
            throw CloudFailure(error.message);
          }
        } else {
          refreshed = await _auth(
            'token',
            {'refresh_token': session!['refresh_token']},
            query: {'grant_type': 'refresh_token'},
          );
        }
        if ((refreshed['user'] as Map?)?['id'] != previousUser ||
            refreshed['oauth_client_id'] != oauthId) {
          await _signOut();
          throw const CloudFailure('Entre novamente na conta.');
        }
        await _save(refreshed, refreshing: true);
      } on CloudFailure catch (error) {
        if (const {
          'refresh_token_not_found',
          'refresh_token_already_used',
          'session_not_found',
          'session_expired',
        }.contains(error.code)) {
          await _signOut();
        }
        rethrow;
      }
    }
    return {
      'apikey': cloudKey,
      'Authorization': 'Bearer ${session!['access_token']}',
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };
  }

  String _requestOwner(Map<String, String> headers) {
    final owner = userId;
    if (owner == null ||
        headers['Authorization'] != 'Bearer ${session?['access_token']}') {
      throw const CloudFailure('A sessão mudou. Tente novamente.');
    }
    return owner;
  }

  void _requireOwner(String owner) {
    if (userId != owner) {
      throw const CloudFailure('A conta mudou. Tente novamente.');
    }
  }

  Uri _uri(String owner, {int? revision}) =>
      Uri.parse('$cloudUrl/rest/v1/miau_backups').replace(
        queryParameters: {
          'user_id': 'eq.$owner',
          'app_id': 'eq.$cloudApp',
          if (revision != null) 'revision': 'eq.$revision',
        },
      );
  Future<void> _checkUnauthorized(
    http.Response response,
    Map<String, String> h, {
    String? expectedOwner,
    int? expectedGeneration,
  }) async {
    if (response.statusCode != 401) return;
    await _serializeAuth(() async {
      if (expectedOwner != null) {
        _requireIsolatedOwner(expectedOwner, expectedGeneration!);
      }
      if (h['Authorization'] == 'Bearer ${session?['access_token']}') {
        await _signOut();
      }
    });
    throw const CloudFailure(
      'Sua sessão expirou. Entre novamente na Conta Miau.',
    );
  }

  static final _isolatedUuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  void _requireIsolatedPilot() {
    if (!isolatedBackupPilot) {
      throw const CloudFailure('Backup V2 isolado ainda indisponível.');
    }
  }

  Uri _isolatedUri(String owner, {String? revision}) {
    if (!_isolatedUuid.hasMatch(owner) ||
        (revision != null && !_isolatedUuid.hasMatch(revision))) {
      throw const CloudFailure('Identificador de backup inválido.');
    }
    return Uri.parse('$cloudUrl/rest/v1/miau_treino_backups_v2').replace(
      queryParameters: {
        'user_id': 'eq.$owner',
        if (revision != null) 'revision': 'eq.$revision',
      },
    );
  }

  void _requireIsolatedOwner(String owner, int generation) {
    _requireOwner(owner);
    if (_isolatedSessionGeneration != generation) {
      throw const CloudFailure('A sessão mudou. Consulte a nuvem novamente.');
    }
  }

  IsolatedCloudSnapshot? _isolatedRow(
    http.Response response,
    String owner, {
    required bool allowEmpty,
  }) {
    try {
      final rows = jsonDecode(response.body);
      if (rows is! List) throw const FormatException();
      if (rows.isEmpty && allowEmpty) return null;
      if (rows.length != 1 || rows.single is! Map) {
        throw const FormatException();
      }
      final row = rows.single as Map;
      final revision = row['revision'];
      final raw = row['payload'];
      if (row['user_id'] != owner ||
          revision is! String ||
          !_isolatedUuid.hasMatch(revision) ||
          raw is! Map) {
        throw const FormatException();
      }
      final payload = CloudMap.from(raw);
      if (payload['version'] != 2) throw const FormatException();
      validateTrainingCloud(payload);
      return IsolatedCloudSnapshot(revision, payload);
    } catch (_) {
      throw const CloudFailure(
        'Resposta do backup V2 inválida. Nenhum dado local foi aplicado.',
      );
    }
  }

  // Bind the queued authentication operation itself to the plan. An account
  // change while waiting for the auth queue must not refresh the new owner.
  Future<Map<String, String>> _isolatedImportHeaders(
    String expectedOwner,
    int expectedGeneration,
  ) => _serializeAuth(() async {
    _requireIsolatedOwner(expectedOwner, expectedGeneration);
    final h = await _headers();
    _requireIsolatedOwner(expectedOwner, expectedGeneration);
    return h;
  });

  /// Candidate-only strict legacy read for an explicit V1 import plan.
  /// Existing V1 sync continues to use [fetch] unchanged.
  Future<LegacyV1ImportSnapshot?> fetchLegacyV1ForIsolatedImport({
    required String expectedOwner,
    required int expectedGeneration,
  }) async {
    _requireIsolatedPilot();
    final h = await _isolatedImportHeaders(expectedOwner, expectedGeneration);
    final owner = _requestOwner(h);
    final generation = expectedGeneration;
    _requireIsolatedOwner(expectedOwner, generation);
    final response = await client
        .get(_uri(owner), headers: h)
        .timeout(const Duration(seconds: 25));
    _requireIsolatedOwner(owner, generation);
    await _checkUnauthorized(
      response,
      h,
      expectedOwner: expectedOwner,
      expectedGeneration: generation,
    );
    _requireIsolatedOwner(owner, generation);
    if (response.statusCode != 200) {
      throw const CloudFailure('Não foi possível consultar o backup V1.');
    }
    try {
      final rows = jsonDecode(response.body);
      if (rows is! List) throw const FormatException();
      if (rows.isEmpty) return null;
      if (rows.length != 1 || rows.single is! Map) {
        throw const FormatException();
      }
      final row = rows.single as Map;
      final revision = row['revision'];
      final updatedAt = row['updated_at'];
      final raw = row['payload'];
      if (row['user_id'] != owner ||
          row['app_id'] != cloudApp ||
          revision is! int ||
          revision < 1 ||
          revision > 9007199254740991 ||
          updatedAt is! String ||
          !_importTimestamp.hasMatch(updatedAt) ||
          DateTime.tryParse(updatedAt) == null ||
          raw is! Map) {
        throw const FormatException();
      }
      final payload = CloudMap.from(raw);
      if (payload['version'] != 1) throw const FormatException();
      final encoded = jsonEncode(payload);
      // PostgreSQL also checks its own JSONB representation, which can be larger.
      if (utf8.encode(encoded).length > 10 * 1024 * 1024) {
        throw const FormatException();
      }
      validateTrainingCloud(payload);
      return LegacyV1ImportSnapshot._(
        owner,
        generation,
        revision,
        updatedAt,
        encoded,
      );
    } catch (_) {
      throw const CloudFailure(
        'Resposta do backup V1 inválida. Nenhum dado local foi aplicado.',
      );
    }
  }

  static final _importTimestamp = RegExp(
    r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})$',
  );

  /// Candidate-only atomic import. Recheck local data after queued auth and
  /// submit only the original source. The server decides CAS and replay.
  Future<V1ImportResult> importLegacyV1Once({
    required LegacyV1ImportSnapshot source,
    required bool confirmImport,
    required Future<void> Function() recheckLocal,
  }) async {
    _requireIsolatedPilot();
    if (!confirmImport) {
      throw const CloudFailure('Confirme a importação do backup V1.');
    }
    final expectedOwner = source._owner;
    final expectedGeneration = source._generation;
    final request = await _serializeAuth(() async {
      _requireIsolatedOwner(expectedOwner, expectedGeneration);
      final h = await _headers();
      await recheckLocal();
      _requireIsolatedOwner(expectedOwner, expectedGeneration);
      final owner = _requestOwner(h);
      Future<http.Response?> send() async {
        try {
          return await client
              .post(
                Uri.parse('$cloudUrl/rest/v1/rpc/treino_import_v1_once'),
                headers: h,
                body: jsonEncode({
                  'expected_revision': source.revision,
                  'expected_updated_at': source.updatedAt,
                  'expected_payload': source.payload,
                  'confirm_import': true,
                }),
              )
              .timeout(const Duration(seconds: 30));
        } on TimeoutException {
          return null;
        } on http.ClientException {
          return null;
        }
      }

      // Start under the checked session, but let sign-out proceed while
      // waiting for the network. The reply is checked again below.
      return (owner: owner, headers: h, pending: send());
    });
    final owner = request.owner;
    const unconfirmed = CloudFailure(
      'O resultado da importação é incerto. Confirme novamente o mesmo plano '
      'para verificar o recibo.',
      code: 'v1_import_unconfirmed',
    );
    final response = await request.pending;
    _requireIsolatedOwner(owner, expectedGeneration);
    if (response == null) throw unconfirmed;
    await _checkUnauthorized(
      response,
      request.headers,
      expectedOwner: owner,
      expectedGeneration: expectedGeneration,
    );
    _requireIsolatedOwner(owner, expectedGeneration);
    if (response.statusCode != 200) {
      Object? error;
      try {
        error = jsonDecode(response.body);
      } on FormatException {
        // Never expose raw RPC responses.
      }
      final code = error is Map ? error['code'] : null;
      throw switch (code) {
        '40001' => const CloudFailure(
          'O backup V1 mudou ou a importação foi interrompida. Prepare outro plano.',
          code: '40001',
        ),
        '23505' => const CloudFailure(
          'Já existe um registro de inicialização V2 para esta conta.',
          code: '23505',
        ),
        _ when response.statusCode >= 500 => unconfirmed,
        _ => const CloudFailure('A importação do backup V1 foi recusada.'),
      };
    }

    final Object? receipt;
    try {
      receipt = jsonDecode(response.body);
    } on FormatException {
      throw unconfirmed;
    }
    if (receipt is! Map) throw unconfirmed;
    final status = switch (receipt['status']) {
      'imported' => V1ImportStatus.imported,
      'already_imported' => V1ImportStatus.alreadyImported,
      _ => throw unconfirmed,
    };
    final initial = receipt['initial_revision'];
    if (initial is! String || !_isolatedUuid.hasMatch(initial)) {
      throw unconfirmed;
    }

    // The receipt points to a historical revision. V2 can have changed or
    // been deleted by the time this authenticated read completes.
    final current = await fetchIsolatedBackup(
      expectedOwner: owner,
      expectedGeneration: expectedGeneration,
    );
    _requireIsolatedOwner(owner, expectedGeneration);
    return V1ImportResult(status, initial, current);
  }

  /// Experimental, called only by the test harness. A missing or denied
  /// route is a failure, never permission to fall back to the legacy row.
  Future<IsolatedCloudSnapshot?> fetchIsolatedBackup({
    String? expectedOwner,
    int? expectedGeneration,
  }) async {
    _requireIsolatedPilot();
    if ((expectedOwner == null) != (expectedGeneration == null)) {
      throw const CloudFailure('Identidade da importação incompleta.');
    }
    final h = expectedOwner == null
        ? await headers()
        : await _isolatedImportHeaders(expectedOwner, expectedGeneration!);
    final owner = _requestOwner(h);
    final generation = expectedGeneration ?? _isolatedSessionGeneration;
    if (expectedOwner != null) {
      _requireIsolatedOwner(expectedOwner, generation);
    }
    final response = await client
        .get(_isolatedUri(owner), headers: h)
        .timeout(const Duration(seconds: 25));
    if (expectedOwner != null) _requireIsolatedOwner(owner, generation);
    await _checkUnauthorized(
      response,
      h,
      expectedOwner: expectedOwner,
      expectedGeneration: expectedGeneration,
    );
    _requireIsolatedOwner(owner, generation);
    if (response.statusCode != 200) {
      throw const CloudFailure('Não foi possível consultar o backup V2.');
    }
    return _isolatedRow(response, owner, allowEmpty: true);
  }

  /// No automatic legacy fallback or re-creation: first creation requires
  /// explicit confirmation from the caller. The future UI must record consent
  /// and the exact legacy snapshot separately before calling this method.
  Future<IsolatedCloudSnapshot> uploadIsolatedBackup(
    CloudMap payload, {
    required String? expectedRevision,
    bool confirmCreate = false,
  }) async {
    _requireIsolatedPilot();
    validateTrainingCloud(payload);
    if (payload['version'] != 2 ||
        (expectedRevision == null && !confirmCreate) ||
        (expectedRevision != null &&
            !_isolatedUuid.hasMatch(expectedRevision))) {
      throw const CloudFailure('Backup V2 ou confirmação inválida.');
    }
    final h = await headers();
    final owner = _requestOwner(h);
    final generation = _isolatedSessionGeneration;
    final uri = _isolatedUri(owner, revision: expectedRevision);
    final response = expectedRevision == null
        ? await client
              .post(
                uri.replace(queryParameters: {}),
                headers: h,
                body: jsonEncode({'user_id': owner, 'payload': payload}),
              )
              .timeout(const Duration(seconds: 30))
        : await client
              .patch(uri, headers: h, body: jsonEncode({'payload': payload}))
              .timeout(const Duration(seconds: 30));
    await _checkUnauthorized(response, h);
    _requireIsolatedOwner(owner, generation);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const CloudFailure('Não foi possível enviar o backup V2.');
    }
    final snapshot = _isolatedRow(response, owner, allowEmpty: true);
    if (snapshot == null ||
        snapshot.revision == expectedRevision ||
        !cloudEqual(snapshot.payload, payload)) {
      throw const CloudFailure(
        'O backup V2 mudou ou o envio não pôde ser confirmado.',
      );
    }
    return snapshot;
  }

  Future<CloudSnapshot?> fetch() async {
    final h = await headers();
    final owner = _requestOwner(h);
    final response = await client
        .get(_uri(owner), headers: h)
        .timeout(const Duration(seconds: 25));
    await _checkUnauthorized(response, h);
    _requireOwner(owner);
    if (response.statusCode != 200) {
      throw const CloudFailure('Não foi possível consultar a nuvem.');
    }
    final rows = jsonDecode(response.body) as List;
    if (rows.isEmpty) return null;
    final row = rows.single as Map;
    final payload = Map<String, dynamic>.from(row['payload'] as Map);
    validateTrainingCloud(payload);
    return CloudSnapshot(row['revision'] as int, payload);
  }

  Future<int> upload(
    Map<String, dynamic> payload, {
    required int? expectedRevision,
  }) async {
    validateTrainingCloud(payload);
    final h = await headers();
    final owner = _requestOwner(h);
    final response = expectedRevision == null
        ? await client
              .post(
                Uri.parse('$cloudUrl/rest/v1/miau_backups'),
                headers: h,
                body: jsonEncode({
                  'user_id': owner,
                  'app_id': cloudApp,
                  'payload': payload,
                }),
              )
              .timeout(const Duration(seconds: 30))
        : await client
              .patch(
                _uri(owner, revision: expectedRevision),
                headers: h,
                body: jsonEncode({'payload': payload}),
              )
              .timeout(const Duration(seconds: 30));
    await _checkUnauthorized(response, h);
    _requireOwner(owner);
    if (response.statusCode == 409) {
      throw const CloudFailure(
        'Outro dispositivo alterou o backup. Consulte a nuvem novamente.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const CloudFailure('Não foi possível enviar o backup.');
    }
    final rows = jsonDecode(response.body) as List;
    if (rows.isEmpty) {
      throw const CloudFailure(
        'O backup mudou em outro dispositivo. Nenhum dado foi sobrescrito.',
      );
    }
    final row = rows.single as Map;
    final revision = row['revision'] as int;
    if (payload['version'] == 2) {
      // PostgREST returns the committed row (Prefer: return=representation).
      // Do not report a V2 upload as confirmed if actual series are absent.
      final returned = row['payload'];
      if (row['user_id'] != owner ||
          row['app_id'] != cloudApp ||
          revision <= 0 ||
          (expectedRevision != null && revision <= expectedRevision) ||
          returned is! Map ||
          !cloudEqual(payload, returned)) {
        throw const CloudFailure(
          'Não foi possível confirmar o backup completo. Os dados locais foram mantidos.',
        );
      }
    }
    return revision;
  }

  Future<void> deleteAccount(String password) async {
    final h = await headers();
    final owner = _requestOwner(h);
    final response = await client
        .post(
          Uri.parse('$cloudUrl/functions/v1/delete-miau-account'),
          headers: h,
          body: jsonEncode({
            'confirm': 'EXCLUIR CONTA MIAU',
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw const CloudFailure(
        'Não foi possível excluir a conta. Confira sua senha e conexão.',
      );
    }
    await _serializeAuth(() async {
      _requireOwner(owner);
      await _signOut();
    });
  }

  Future<void> delete(int revision) async {
    final h = await headers();
    final owner = _requestOwner(h);
    final response = await client
        .delete(_uri(owner, revision: revision), headers: h)
        .timeout(const Duration(seconds: 20));
    await _checkUnauthorized(response, h);
    _requireOwner(owner);
    if (response.statusCode != 200 ||
        (jsonDecode(response.body) as List).isEmpty) {
      throw const CloudFailure('O backup mudou ou não pôde ser excluído.');
    }
  }
}
