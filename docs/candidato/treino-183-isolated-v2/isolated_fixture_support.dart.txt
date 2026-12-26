import 'package:http/http.dart' as http;

import 'fixture_http_web.dart'
    if (dart.library.io) 'fixture_http_native.dart' as platform;

http.Client fixtureClient() => platform.fixtureClient();

Map<String, dynamic> fixtureSession(String jwt, String owner) => {
  'access_token': jwt,
  'local_expiry': DateTime.now()
      .add(const Duration(minutes: 5))
      .millisecondsSinceEpoch,
  'user': {'id': owner},
};
