// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/update_dialog.dart';
import 'package:miau_treino/whats_new.dart';

void main() {
  test('mostra somente as notas públicas da versão', () {
    const notes = '''
<!-- MIAU:START -->
## O que mudou
- Histórico mais leve.
- Novos ajustes.
<!-- MIAU:END -->
## What's Changed
* chore: format Dart
* fix: internal change
**Full Changelog**: https://example.com/compare/a...b
''';
    expect(releaseNotes(notes), ['Histórico mais leve.', 'Novos ajustes.']);
  });

  test('notas antigas ignoram manutenção interna e limitam o resumo', () {
    final notes = [
      '* chore: format Dart',
      '* test: new tests',
      for (var i = 1; i <= 9; i++) '* Melhoria $i',
      '**Full Changelog**: https://example.com/compare/a...b',
      'Histórico antigo',
    ].join('\n');
    expect(releaseNotes(notes), [for (var i = 1; i <= 6; i++) 'Melhoria $i']);
  });

  test('preserva notas antigas de funcionalidades', () {
    expect(
      releaseNotes(
        '## O que mudou\n* Novo lembrete de treino by @miau in https://example.com/pull/1',
      ),
      ['Novo lembrete de treino'],
    );
  });

  testWidgets('as novidades mais recentes aparecem primeiro', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WhatsNewScreen()));
    expect(find.text('Notas de atualização mais claras'), findsOneWidget);
    for (final title in [
      'Avisos do GymCats na web',
      'Inicie cada exercício',
      'Fim do treino sem descanso extra',
      'Treino com as suas cores',
      'Compartilhe suas conquistas',
      'Fotos do GymCats',
      'Mais bairros na busca de clima',
      'Temperatura local',
      'Card compartilhável com clima',
      'Novos gatinhos de exercícios',
    ]) {
      final item = find.text(title);
      await tester.scrollUntilVisible(item, 120);
      expect(item, findsOneWidget);
    }
  });
}
