import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/miau_oauth_config.dart';

void main() {
  test('Google PKCE starts only on the registered web origin', () {
    for (final url in [
      'https://miau-treino.vercel.app/',
      'https://miau-treino.vercel.app/?invite=fixture',
      'https://miau-treino.vercel.app:443/anything',
    ]) {
      expect(isTrainingOAuthWebOrigin(Uri.parse(url)), isTrue, reason: url);
    }
    for (final url in [
      'https://claralimasilva.github.io/miau-treino/',
      'https://miau-treino-preview.vercel.app/',
      'http://miau-treino.vercel.app/',
      'https://miau-treino.vercel.app:8443/',
      'https://miau-conta.vercel.app/callback/miau-treino',
    ]) {
      expect(isTrainingOAuthWebOrigin(Uri.parse(url)), isFalse, reason: url);
    }
  });
}
