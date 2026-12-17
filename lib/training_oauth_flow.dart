import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'miau_oauth_browser.dart';
import 'miau_oauth_config.dart';

final trainingOAuthMessage = ValueNotifier<String?>(null);
const _channel = MethodChannel('com.clara.miautreino/oauth');

Future<void> openTrainingOAuth() async {
  final uri = await trainingCloudClient.beginOAuth();
  try {
    if (kIsWeb) {
      MiauOAuthBrowser.open(uri);
    } else {
      await _channel.invokeMethod<void>('open', {'url': uri.toString()});
    }
  } catch (_) {
    await trainingCloudClient.cancelOAuth();
    throw const CloudFailure('Não foi possível abrir o navegador.');
  }
}

Future<void> _complete(Uri callback) async {
  try {
    await trainingCloudClient.completeOAuth(callback);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(trainingOwnerKey) != trainingCloudClient.userId) {
      await prefs.setBool(trainingAutoKey, false);
    }
    trainingOAuthMessage.value = 'Conta Miau conectada.';
  } catch (error) {
    trainingOAuthMessage.value = error is CloudFailure
        ? error.message
        : 'Não foi possível concluir o acesso Google. Tente novamente.';
  }
}

Future<void> initializeTrainingOAuth() async {
  final configured = trainingCloudClient.oauth;
  if (!trainingOAuthEnabled || configured == null) return;
  if (kIsWeb) {
    final callback = MiauOAuthBrowser.consume(configured.redirectUri);
    if (callback != null) await _complete(callback);
    return;
  }
  Future<void> takeCallback() async {
    try {
      final raw = await _channel.invokeMethod<String>('take');
      final callback = raw == null ? null : Uri.tryParse(raw);
      if (callback != null) await _complete(callback);
    } on MissingPluginException {
      // Unsupported platform.
    } on PlatformException {
      trainingOAuthMessage.value =
          'Não foi possível recuperar o acesso Google.';
    }
  }

  _channel.setMethodCallHandler((call) async {
    if (call.method == 'available') await takeCallback();
  });
  await takeCallback();
}
