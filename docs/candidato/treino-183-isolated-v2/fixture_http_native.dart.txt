import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

class _FixtureHttpOverrides extends HttpOverrides {}

http.Client fixtureClient() => IOClient(
  _FixtureHttpOverrides().createHttpClient(null)..findProxy = (_) => 'DIRECT',
);
