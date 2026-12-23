import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/gymiau_invite.dart';

void main() {
  const code = 'eb2d51d4-3c93-4d99-81c2-a8d7194a3ecf';

  test('link de convite preserva o código do grupo', () {
    final link = GymiauInvite.link(code);
    expect(link.scheme, 'https');
    expect(link.host, 'miau-treino.vercel.app');
    expect(link.path, '/gymiau-invite.html');
    expect(
      GymiauInvite.parse(
        'https://claralimasilva.github.io/miau-treino/gymiau-invite.html?gymiau=$code',
      ),
      code,
    );
    expect(
      GymiauInvite.parse(
        'https://claralimasilva.github.io/miau-treino/?gymiau=$code',
      ),
      code,
    );
    expect(GymiauInvite.parse(link.toString()), code);
    expect(
      GymiauInvite.parse('https://miau-treino.vercel.app/?gymiau=$code'),
      code,
    );
    expect(
      GymiauInvite.parse(
        'https://miau-treino.vercel.app/gymiau-invite.html?gymiau=$code',
      ),
      code,
    );
    expect(GymiauInvite.parse('  ${code.toUpperCase()}  '), code);
  });

  test('rejeita convites inválidos ou de outro domínio', () {
    for (final value in [
      '',
      'invalid',
      'https://example.com/miau-treino/?gymiau=$code',
      'https://miau-treino.vercel.app.evil.example/?gymiau=$code',
      'https://miau-treino.vercel.app/other/?gymiau=$code',
      'http://claralimasilva.github.io/miau-treino/?gymiau=$code',
      'https://claralimasilva.github.io/other/?gymiau=$code',
      'https://claralimasilva.github.io/miau-treino/?gymiau=$code&gymiau=$code',
      'https://user@claralimasilva.github.io/miau-treino/?gymiau=$code',
    ]) {
      expect(GymiauInvite.parse(value), isNull);
    }
    expect(() => GymiauInvite.link('invalid'), throwsArgumentError);
  });
}
