import 'dart:convert';
import 'dart:math';

import 'cloud_client.dart';

class GymiauGroup {
  const GymiauGroup({
    required this.id,
    required this.name,
    required this.owner,
    this.invite,
    this.bannerPath,
    this.memberCount,
  });

  factory GymiauGroup.fromJson(Map<String, dynamic> row) => GymiauGroup(
    id: row['id'] as String,
    name: row['name'] as String,
    owner: row['owner'] as bool,
    invite: row['invite'] as String?,
    bannerPath: row['banner_path'] as String?,
    memberCount: row['member_count'] as int?,
  );

  final String id;
  final String name;
  final bool owner;
  final String? invite;
  final String? bannerPath;
  final int? memberCount;
}

class GymiauState {
  const GymiauState({required this.name, required this.groups, this.avatar});

  factory GymiauState.fromJson(Map<String, dynamic> row) => GymiauState(
    name: row['name'] as String?,
    avatar: row['avatar'] as String?,
    groups: (row['groups'] as List)
        .map((item) => GymiauGroup.fromJson(item as Map<String, dynamic>))
        .toList(growable: false),
  );

  final String? name;
  final String? avatar;
  final List<GymiauGroup> groups;
}

/// Separate from backup APIs. Bind each request to the account that initiated it.
class GymiauClient {
  const GymiauClient(this.cloud);
  final MiauCloud cloud;

  Future<Map<String, dynamic>> request(
    String expectedUser,
    String operation, [
    Map<String, Object> payload = const {},
  ]) async {
    if (cloud.userId != expectedUser) {
      throw const CloudFailure('Entre novamente na Conta Miau.');
    }
    final headers = await cloud.headers();
    if (cloud.userId != expectedUser) {
      throw const CloudFailure('A conta mudou. Tente novamente.');
    }
    final response = await cloud.client
        .post(
          Uri.parse('$cloudUrl/rest/v1/rpc/gymiau_action'),
          headers: headers,
          body: jsonEncode({
            'expected_user': expectedUser,
            'operation': operation,
            'payload': payload,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (cloud.userId != expectedUser) {
      throw const CloudFailure('A conta mudou. Tente novamente.');
    }
    if (response.statusCode == 401) {
      if (headers['Authorization'] ==
          'Bearer ${cloud.session?['access_token']}') {
        await cloud.signOut();
      }
      throw const CloudFailure('Sua sessão expirou. Entre novamente.');
    }
    if (response.statusCode == 400 && operation == 'join') {
      throw const CloudFailure('Convite inválido ou revogado.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const CloudFailure('Não foi possível concluir no GymCats.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Resposta GymCats inválida.');
    }
    return decoded;
  }

  Future<GymiauState> load(
    String expectedUser, [
    String operation = 'list',
    Map<String, Object> payload = const {},
  ]) async =>
      GymiauState.fromJson(await request(expectedUser, operation, payload));

  Future<Map<String, dynamic>> groupView(
    String user,
    String group, {
    String? post,
  }) async {
    if (cloud.userId != user) throw const CloudFailure('A conta mudou.');
    final headers = await cloud.headers();
    if (cloud.userId != user) throw const CloudFailure('A conta mudou.');
    final response = await cloud.client
        .post(
          Uri.parse('$cloudUrl/rest/v1/rpc/gymiau_group_view'),
          headers: headers,
          body: jsonEncode({
            'expected_user': user,
            'group_id': group,
            if (post != null) 'post_id': post,
          }),
        )
        .timeout(const Duration(seconds: 25));
    if (cloud.userId != user) throw const CloudFailure('A conta mudou.');
    if (response.statusCode == 401) {
      if (headers['Authorization'] ==
          'Bearer ${cloud.session?['access_token']}') {
        await cloud.signOut();
      }
      throw const CloudFailure('Sua sessão expirou. Entre novamente.');
    }
    if (response.statusCode == 403) {
      throw const CloudFailure(
        'Grupo ou publicação indisponível.',
        code: 'gymiau_feed_access_denied',
      );
    }
    if (response.statusCode != 200) {
      throw const CloudFailure('Não foi possível carregar. Tente novamente.');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> ranking(
    String user,
    String group,
    String period,
  ) async {
    if (!const {'week', 'month', 'year', 'all'}.contains(period)) {
      throw const FormatException('Período inválido.');
    }
    if (cloud.userId != user) throw const CloudFailure('A conta mudou.');
    final headers = await cloud.headers();
    if (cloud.userId != user) throw const CloudFailure('A conta mudou.');
    final response = await cloud.client
        .post(
          Uri.parse('$cloudUrl/rest/v1/rpc/gymiau_group_ranking'),
          headers: headers,
          body: jsonEncode({
            'expected_user': user,
            'group_id': group,
            'period': period,
          }),
        )
        .timeout(const Duration(seconds: 25));
    if (cloud.userId != user) throw const CloudFailure('A conta mudou.');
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
        code: 'gymiau_feed_access_denied',
      );
    }
    if (response.statusCode != 200) {
      throw const CloudFailure('Não foi possível carregar a classificação.');
    }
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    if (result['period'] != period || result['rows'] is! List) {
      throw const FormatException('Classificação inválida.');
    }
    return result;
  }

  static String newGroupId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
