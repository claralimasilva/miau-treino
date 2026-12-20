import 'dart:convert';
import 'dart:typed_data';

import 'cloud_client.dart';
import 'gymiau_client.dart';

class GymiauBanners {
  const GymiauBanners(this.cloud);
  final MiauCloud cloud;
  static const maxBytes = 256 * 1024;

  void _check(String user) {
    if (cloud.userId != user) {
      throw const CloudFailure('A conta mudou. Entre novamente.');
    }
  }

  Future<Map<String, String>> _headers(String user) async {
    _check(user);
    final headers = await cloud.headers();
    _check(user);
    return headers;
  }

  Future<Map<String, dynamic>> _request(
    String user,
    String operation,
    String group, [
    String? id,
  ]) async {
    final response = await cloud.client
        .post(
          Uri.parse('$cloudUrl/rest/v1/rpc/gymiau_banner_action'),
          headers: await _headers(user),
          body: jsonEncode({
            'expected_user': user,
            'operation': operation,
            'group_id': group,
            if (id != null) 'banner_id': id,
          }),
        )
        .timeout(const Duration(seconds: 25));
    _check(user);
    if (response.statusCode != 200) {
      if (response.body.contains('Daily banner limit')) {
        throw const CloudFailure('Limite de cinco novas capas em 24 horas.');
      }
      throw const CloudFailure('Não foi possível alterar a capa do grupo.');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Uri _uri(String path, {bool download = false}) {
    if (!RegExp(r'^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$').hasMatch(path)) {
      throw const FormatException('Caminho de capa inválido.');
    }
    return Uri.parse(
      '$cloudUrl/storage/v1/object/${download ? 'authenticated/' : ''}gymiau-banners/$path',
    );
  }

  Future<void> replace(String user, String group, Uint8List jpeg) async {
    if (jpeg.isEmpty || jpeg.length > maxBytes) {
      throw const CloudFailure('Imagem de capa inválida.');
    }
    final id = GymiauClient.newGroupId();
    final draft = await _request(user, 'reserve', group, id);
    if (draft['published'] == true) return;
    final path = draft['path'] as String;
    if (path != '$group/$id.jpg') throw const FormatException('Capa inválida.');
    final response = await cloud.client
        .post(
          _uri(path),
          headers: {
            ...await _headers(user),
            'Content-Type': 'image/jpeg',
            'x-upsert': 'false',
          },
          body: jpeg,
        )
        .timeout(const Duration(seconds: 40));
    _check(user);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const CloudFailure('Não foi possível enviar a capa.');
    }
    await _request(user, 'publish', group, id);
  }

  Future<void> remove(String user, String group) async {
    await _request(user, 'remove', group);
  }

  Future<Uint8List> download(String user, String path) async {
    final response = await cloud.client
        .get(_uri(path, download: true), headers: await _headers(user))
        .timeout(const Duration(seconds: 25));
    _check(user);
    if (response.statusCode != 200 ||
        response.bodyBytes.isEmpty ||
        response.bodyBytes.length > maxBytes) {
      throw const CloudFailure('Capa indisponível.');
    }
    return response.bodyBytes;
  }
}
