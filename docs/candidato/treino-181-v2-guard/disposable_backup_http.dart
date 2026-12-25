import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:miau_treino/cloud_client.dart';

const fixtureOwner = '11111111-1111-1111-1111-111111111111';
const _backupPath = '/rest/v1/miau_backups';
final _fixtureTable = Uri.http('127.0.0.1:3000', '/miau_backups');

// Flutter tests can install a fake HttpClient. Opt into real IO only here.
class _FixtureHttpOverrides extends HttpOverrides {}

class DisposableBackupHttp extends http.BaseClient {
  DisposableBackupHttp(this.jwt);

  final String jwt;
  final _client = IOClient(
    _FixtureHttpOverrides().createHttpClient(null)..findProxy = (_) => 'DIRECT',
  );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.origin != cloudUrl ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.path != _backupPath ||
        request.headers['authorization'] != 'Bearer $jwt' ||
        !_allowed(request)) {
      throw http.ClientException('Chamada fora do backup descartável', uri);
    }

    // Fix the wire destination independently of the incoming URL and never
    // forward the app's API key, a caller-supplied Host, or other headers.
    final forwarded =
        http.Request(
            request.method,
            _fixtureTable.replace(query: uri.hasQuery ? uri.query : null),
          )
          ..followRedirects = false
          ..headers.addAll({
            for (final name in ['authorization', 'content-type', 'prefer'])
              if (request.headers[name] case final value?) name: value,
          })
          ..bodyBytes = await request.finalize().toBytes();
    return _client.send(forwarded);
  }

  bool _allowed(http.BaseRequest request) {
    final filters = request.url.queryParametersAll;
    final method = request.method;
    if (method == 'POST') {
      if (request.url.hasQuery || request is! http.Request) return false;
      final Object? body;
      try {
        body = jsonDecode(request.body);
      } on FormatException {
        return false;
      }
      return body is Map &&
          body.length == 3 &&
          body['user_id'] == fixtureOwner &&
          body['app_id'] == 'miau-treino' &&
          body['payload'] is Map;
    }
    final cas = method == 'PATCH' || method == 'DELETE';
    if ((!cas && method != 'GET') ||
        filters.length != (cas ? 3 : 2) ||
        filters['user_id']?.join(',') != 'eq.$fixtureOwner' ||
        filters['app_id']?.join(',') != 'eq.miau-treino') {
      return false;
    }
    if (!cas) return true;
    final revision = filters['revision'];
    return revision != null &&
        revision.length == 1 &&
        RegExp(r'^eq\.[1-9][0-9]*$').hasMatch(revision.single);
  }

  @override
  void close() => _client.close();
}
