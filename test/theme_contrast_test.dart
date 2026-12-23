// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/training_theme.dart';

double contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

void main() {
  testWidgets(
    'botão escuro e gradiente do card têm contraste nas seis paletas',
    (tester) async {
      for (final brightness in Brightness.values) {
        final artwork = <Color>{};
        for (final palette in TrainingPalette.values) {
          await tester.pumpWidget(
            MaterialApp(
              theme: trainingTheme(brightness, palette: palette),
              themeAnimationDuration: Duration.zero,
              home: Builder(
                builder: (context) {
                  if (brightness == Brightness.dark) {
                    expect(context.workoutStartBackground, isNot(Colors.white));
                    expect(
                      contrast(
                        context.workoutStartInk,
                        context.workoutStartBackground,
                      ),
                      greaterThanOrEqualTo(4.5),
                    );
                  }
                  expect(
                    contrast(Colors.white, context.workoutArtworkTop),
                    greaterThanOrEqualTo(4.5),
                  );
                  expect(
                    contrast(Colors.white, context.workoutArtworkBottom),
                    greaterThanOrEqualTo(4.5),
                  );
                  artwork.add(context.workoutArtworkTop);
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
        }
        expect(artwork, hasLength(TrainingPalette.values.length));
      }
    },
  );

  for (final brightness in Brightness.values) {
    test('contraste das cores principais: ${brightness.name}', () {
      final scheme = trainingTheme(brightness).colorScheme;
      expect(
        contrast(scheme.onSurface, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onPrimary, scheme.primary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onPrimaryContainer, scheme.primaryContainer),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}
