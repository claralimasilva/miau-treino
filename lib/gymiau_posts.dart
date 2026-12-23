import 'dart:convert';
import 'dart:typed_data';

import 'cloud_client.dart';

class GymiauPostReceipt {
  const GymiauPostReceipt({
    required this.id,
    required this.path,
    required this.archivePath,
    required this.mime,
    required this.published,
    required this.deleted,
    required this.groups,
  });

  factory GymiauPostReceipt.fromJson(Map<String, dynamic> data) =>
      GymiauPostReceipt(
        id: data['id'] as String,
        path: data['path'] as String,
        archivePath: data['archive_path'] as String,
        mime: data['mime'] as String,
        published: data['published'] as bool,
        deleted: data['deleted'] as bool,
        groups: data['groups'] as int,
      );

  final String id;
  final String path;
  final String archivePath;
  final String mime;
  final bool published;
  final bool deleted;
  final int groups;
}

/// Private media transport. Each retry keeps the original draft ID.
class GymiauPosts {
  const GymiauPosts(this.cloud);
  final MiauCloud cloud;
  static const maxBytes = 2 * 1024 * 1024;
  static const feedAccessDenied = 'gymiau_feed_access_denied';

  void _requireUser(String user) {
    if (cloud.userId != user) {
      throw const CloudFailure('A conta mudou. Entre novamente.');
    }
  }

  Future<Map<String, String>> _headers(String user) async {
    _requireUser(user);
    final headers = await cloud.headers();
    _requireUser(user);
    return headers;
  }

  Future<Map<String, dynamic>> request(
    String user,
    String operation,
    Map<String, Object> payload, {
    bool fitness = false,
  }) async {
    final response = await cloud.client
        .post(
          Uri.parse(
            '$cloudUrl/rest/v1/rpc/${fitness ? 'gymiau_fitness_action' : 'gymiau_post_action'}',
          ),
          headers: await _headers(user),
          body: jsonEncode({
            'expected_user': user,
            'operation': operation,
            'payload': payload,
          }),
        )
        .timeout(const Duration(seconds: 25));
    _requireUser(user);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 400 &&
          response.body.contains('Daily upload limit')) {
        throw const CloudFailure(
          'Limite de 20 novos envios em 24 horas atingido.',
        );
      }
      throw const CloudFailure('Não foi possível concluir a publicação.');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> interaction(
    String user,
    String group,
    String post,
    String operation, [
    Map<String, Object?> payload = const {},
  ]) async {
    final response = await cloud.client
        .post(
          Uri.parse('$cloudUrl/rest/v1/rpc/gymiau_post_interaction'),
          headers: await _headers(user),
          body: jsonEncode({
            'expected_user': user,
            'group_id': group,
            'post_id': post,
            'operation': operation,
            'payload': payload,
          }),
        )
        .timeout(const Duration(seconds: 25));
    _requireUser(user);
    if (response.statusCode == 403 || response.statusCode == 401) {
      throw const CloudFailure(
        'Publicação indisponível. Atualize o feed.',
        code: 'gymiau_interaction_denied',
      );
    }
    if (operation == 'reaction_list' && response.statusCode == 400) {
      // Only the installed Batch 18 rejection means names are unsupported.
      // Transport and permission errors still follow their usual UI states.
      try {
        if (jsonDecode(response.body) case {
          'code': '22023',
          'message': 'Invalid interaction',
        }) {
          throw const CloudFailure(
            'Lista de reações ainda indisponível.',
            code: 'gymiau_reaction_list_unavailable',
          );
        }
      } on FormatException {
        // A non-PostgREST response is not a capability signal.
      }
    }
    if (response.statusCode != 200) {
      throw const CloudFailure('Não foi possível concluir a interação.');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> recentComments(
    String user,
    String group,
    String post,
  ) async {
    // The installed endpoint returns its newest page by default. Ask for no
    // cursor and keep only preview fields (not avatars or permissions).
    final result = await interaction(user, group, post, 'list');
    final rows = result['recent_comments'] ?? result['comments'];
    if (rows is! List) throw const FormatException('Comentários inválidos.');
    return commentPreviewRows(rows);
  }

  static List<Map<String, dynamic>> commentPreviewRows(List<dynamic> rows) => [
    for (final row in rows.take(3))
      if (row case {
        'id': final String id,
        'body': final String body,
        'author_name': final String author,
      })
        <String, dynamic>{
          'id': id,
          'body': body,
          'author_name': author,
          'created_at': row['created_at'],
        },
  ];

  Uri _objectUri(String path, {bool download = false}) {
    final parts = path.split('/');
    if (parts.length != 2 ||
        parts.any(
          (part) => !RegExp(
            r'^[0-9a-fA-F-]+(?:-small)?(?:\.(?:jpg|png))?$',
          ).hasMatch(part),
        )) {
      throw const FormatException('Caminho de imagem inválido.');
    }
    return Uri.parse(
      '$cloudUrl/storage/v1/object/${download ? 'authenticated/' : ''}gymiau-posts/$path',
    );
  }

  Future<GymiauPostReceipt> publish({
    required String user,
    required String draftId,
    required Uint8List image,
    required Uint8List archive,
    required String mime,
    required String caption,
    String? sessionId,
    Set<String>? fitnessGroups,
    DateTime? fitnessStart,
    Future<void> Function()? beforeFitnessPublish,
  }) async {
    if (image.isEmpty ||
        image.length > maxBytes ||
        archive.isEmpty ||
        archive.length > maxBytes ||
        !const {'image/png', 'image/jpeg'}.contains(mime) ||
        caption.runes.length > 500) {
      throw const CloudFailure('Imagem ou legenda inválida.');
    }
    final fitness = fitnessGroups != null;
    if (fitness &&
        (fitnessGroups.isEmpty ||
            fitnessStart == null ||
            sessionId == null ||
            beforeFitnessPublish == null)) {
      throw const CloudFailure('Check-in inválido.');
    }
    if (fitness) await beforeFitnessPublish!();
    final draft = GymiauPostReceipt.fromJson(
      await request(user, 'reserve', {
        'id': draftId,
        'kind': sessionId == null ? 'photo' : 'workout',
        'mime': mime,
        'caption': caption,
        if (sessionId != null) 'session': sessionId,
        if (fitness) 'groups': fitnessGroups.toList()..sort(),
        if (fitnessStart != null)
          'started_at': fitnessStart.toUtc().toIso8601String(),
      }, fitness: fitness),
    );
    if (draft.deleted) {
      if (fitness) return draft;
      throw const CloudFailure('Esta publicação foi excluída.');
    }
    if (draft.published) return draft;
    if (draft.mime != mime) {
      throw const CloudFailure('A tentativa anterior usa outro formato.');
    }
    if (fitness) await beforeFitnessPublish!();
    await _upload(user, draft.path, mime, image);
    if (fitness) await beforeFitnessPublish!();
    await _upload(user, draft.archivePath, 'image/jpeg', archive);
    if (fitness) await beforeFitnessPublish!();
    return GymiauPostReceipt.fromJson(
      await request(user, 'publish', {'id': draft.id}, fitness: fitness),
    );
  }

  Future<void> _upload(
    String user,
    String path,
    String mime,
    Uint8List bytes,
  ) async {
    final response = await cloud.client
        .post(
          _objectUri(path),
          headers: {
            ...await _headers(user),
            'Content-Type': mime,
            'x-upsert': 'false',
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 40));
    _requireUser(user);
    // A retried upload may report a duplicate. The server checks that the
    // original object actually exists before publishing to any group.
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = response.body.toLowerCase();
      final duplicate =
          response.statusCode == 409 ||
          (response.statusCode == 400 &&
              (body.contains('duplicate') || body.contains('already exists')));
      if (!duplicate) {
        if (response.statusCode == 507 ||
            body.contains('storagequotaexceeded') ||
            body.contains('storage quota') ||
            body.contains('insufficient storage')) {
          throw const CloudFailure(
            'O espaço do servidor do GymCats está cheio. Tente mais tarde.',
            code: 'gymiau_storage_full',
          );
        }
        if (response.statusCode == 413 ||
            body.contains('entitytoolarge') ||
            body.contains('maximum allowed size')) {
          throw const CloudFailure(
            'O servidor recusou o tamanho desta imagem. Tente uma menor.',
            code: 'gymiau_media_too_large',
          );
        }
        throw const CloudFailure(
          'Não foi possível enviar a imagem. Tente novamente.',
        );
      }
    }
  }

  Future<Uint8List> download(String user, String path) async {
    final response = await cloud.client
        .get(_objectUri(path, download: true), headers: await _headers(user))
        .timeout(const Duration(seconds: 25));
    _requireUser(user);
    if (response.statusCode != 200 || response.bodyBytes.length > maxBytes) {
      throw const CloudFailure('Imagem indisponível.');
    }
    return response.bodyBytes;
  }

  Future<List<Map<String, dynamic>>> mine(String user, {int offset = 0}) async {
    final result = await request(user, 'mine', {'offset': offset});
    return (result['posts'] as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> feed(
    String user,
    String group, {
    Map<String, dynamic>? before,
  }) async {
    final headers = await _headers(user);
    final response = await cloud.client
        .post(
          Uri.parse('$cloudUrl/rest/v1/rpc/gymiau_group_feed'),
          headers: headers,
          body: jsonEncode({
            'expected_user': user,
            'group_id': group,
            if (before != null) ...{
              'before_time': before['published_at'],
              'before_id': before['id'],
            },
          }),
        )
        .timeout(const Duration(seconds: 25));
    _requireUser(user);
    if (response.statusCode == 401) {
      if (headers['Authorization'] ==
          'Bearer ${cloud.session?['access_token']}') {
        await cloud.signOut();
      }
      throw const CloudFailure('Sua sessão expirou. Entre novamente.');
    }
    if (response.statusCode == 403) {
      throw const CloudFailure(
        'Você não tem mais acesso a este grupo.',
        code: feedAccessDenied,
      );
    }
    if (response.statusCode != 200) {
      throw const CloudFailure(
        'Não foi possível carregar as publicações. Tente novamente.',
      );
    }
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    return (result['posts'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> moderate(String user, String group, String id) async {
    final response = await cloud.client
        .post(
          Uri.parse('$cloudUrl/rest/v1/rpc/gymiau_moderate_post'),
          headers: await _headers(user),
          body: jsonEncode({
            'expected_user': user,
            'group_id': group,
            'post_id': id,
          }),
        )
        .timeout(const Duration(seconds: 25));
    _requireUser(user);
    if (response.statusCode != 200) {
      throw const CloudFailure('Não foi possível remover deste grupo.');
    }
  }

  Future<void> finishUploadedDraft(String user, String id) async {
    await request(user, 'publish', {'id': id});
  }

  Future<void> edit(String user, String id, String caption) async {
    await request(user, 'edit', {'id': id, 'caption': caption});
  }

  /// Hide the post in all groups before removing its object via Storage API.
  /// A failed cleanup can be retried using the same post ID.
  Future<void> delete(String user, String id) async {
    final receipt = GymiauPostReceipt.fromJson(
      await request(user, 'delete', {'id': id}),
    );
    for (final path in [receipt.path, receipt.archivePath]) {
      final response = await cloud.client
          .delete(_objectUri(path), headers: await _headers(user))
          .timeout(const Duration(seconds: 25));
      _requireUser(user);
      if (response.statusCode != 404 &&
          (response.statusCode < 200 || response.statusCode >= 300)) {
        throw const CloudFailure(
          'Publicação excluída. A limpeza da imagem precisa ser repetida.',
        );
      }
    }
  }
}
