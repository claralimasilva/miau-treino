import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'miau_oauth_client.dart';

const trainingOAuthClientId = '093ea7f5-4a7c-493a-9030-93d99788a374';
const trainingOAuthWebRedirect = 'https://miau-treino.vercel.app/';
const trainingOAuthAndroidRedirect =
    'https://miau-conta.vercel.app/callback/miau-treino';
const trainingOAuthEnabled = bool.fromEnvironment('MIAU_OAUTH_ENABLED');

/// PKCE state and verifier are stored in the origin that starts the login.
bool isTrainingOAuthWebOrigin(Uri location) {
  final callback = Uri.parse(trainingOAuthWebRedirect);
  return location.scheme == callback.scheme &&
      location.host == callback.host &&
      location.port == callback.port &&
      location.userInfo.isEmpty;
}

MiauOAuthClient? trainingOAuthClient(
  http.Client client,
  String project,
  String key,
) {
  if (!trainingOAuthEnabled ||
      (kIsWeb && !isTrainingOAuthWebOrigin(Uri.base)) ||
      (!kIsWeb && defaultTargetPlatform != TargetPlatform.android)) {
    return null;
  }
  return MiauOAuthClient(
    client,
    clientId: trainingOAuthClientId,
    redirectUri: Uri.parse(
      kIsWeb ? trainingOAuthWebRedirect : trainingOAuthAndroidRedirect,
    ),
    projectUrl: Uri.parse(project),
    publishableKey: key,
  );
}
