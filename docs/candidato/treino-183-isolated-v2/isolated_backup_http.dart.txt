import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:miau_treino/cloud_client.dart';

import 'disposable_backup_http.dart' show fixtureOwner;

const isolatedPath = '/rest/v1/miau_treino_backups_v2';
final _fixtureTable = Uri.http('127.0.0.1:3000', '/miau_treino_backups_v2');
final uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

/// Test-only lane: rejects every old route, auth route and non-loopback destination.
/// The existing V1 adapter is used unchanged by the legacy checkout.
class IsolatedBackupHttp extends http.BaseClient {
  IsolatedBackupHttp(this.jwt, this._client);
  final String jwt;
  final http.Client _client;
  final attempts = <String>[];
  final statuses = <int>[];
  void Function()? afterResponse;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    attempts.add('${request.method} ${uri.path}');
    if (uri.scheme != 'https' ||
        uri.origin != cloudUrl ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.path != isolatedPath ||
        request.headers['authorization'] != 'Bearer $jwt' ||
        !_allowed(request)) {
      throw http.ClientException('Chamada fora do backup V2 descartável', uri);
    }

    final forwarded = http.Request(
      request.method,
      _fixtureTable.replace(query: uri.hasQuery ? uri.query : null),
    )
      ..followRedirects = false
      ..headers.addAll({
        for (final name in ['authorization', 'content-type', 'prefer'])
          if (request.headers[name] case final value?) name: value,
      })
      ..bodyBytes = await request.finalize().toBytes();
    final response = await _client.send(forwarded);
    statuses.add(response.statusCode);
    afterResponse?.call();
    return response;
  }

  bool _allowed(http.BaseRequest request) {
    final filters = request.url.queryParametersAll;
    final method = request.method;
    if (method == 'GET') {
      return filters.length == 1 &&
          _single(filters['user_id'], 'eq.$fixtureOwner');
    }
    if (request is! http.Request) return false;
    final Object? body;
    try {
      body = jsonDecode(request.body);
    } on FormatException {
      return false;
    }
    if (body is! Map || body['payload'] is! Map) return false;
    if (method == 'POST') {
      return filters.isEmpty &&
          body.length == 2 &&
          body['user_id'] == fixtureOwner;
    }
    if (method != 'PATCH' ||
        body.length != 1 ||
        filters.length != 2 ||
        !_single(filters['user_id'], 'eq.$fixtureOwner')) {
      return false;
    }
    final revision = filters['revision'];
    return revision != null &&
        revision.length == 1 &&
        revision.single.startsWith('eq.') &&
        uuid.hasMatch(revision.single.substring(3));
  }

  bool _single(List<String>? values, String expected) =>
      values?.length == 1 && values!.single == expected;

  @override
  void close() => _client.close();
}
