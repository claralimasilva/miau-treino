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
  });

  factory GymiauGroup.fromJson(Map<String, dynamic> row) => GymiauGroup(
    id: row['id'] as String,
    name: row['name'] as String,
    owner: row['owner'] as bool,
    invite: row['invite'] as String?,
    bannerPath: row['banner_path'] as String?,
  );

  final String id;
  final String name;
  final bool owner;
  final String? invite;
  final String? bannerPath;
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
      throw const CloudFailure('Não foi possível concluir no Gymiau.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Resposta Gymiau inválida.');
    }
    return decoded;
  }

  Future<GymiauState> load(
    String expectedUser, [
    String operation = 'list',
    Map<String, Object> payload = const {},
  ]) async =>
      GymiauState.fromJson(await request(expectedUser, operation, payload));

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
