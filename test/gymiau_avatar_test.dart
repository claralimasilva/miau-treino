import 'dart:convert';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/gymiau_avatar.dart';

void main() {
  test('default crop centers a landscape photo', () {
    expect(
      gymiauAvatarCrop(const Size(800, 400), 1, const Offset(.5, .5)),
      const Rect.fromLTWH(200, 0, 400, 400),
    );
  });

  test('zoom and focus stay within photo boundaries', () {
    const size = Size(400, 800);
    expect(
      gymiauAvatarCrop(size, 2, Offset.zero),
      const Rect.fromLTWH(0, 0, 200, 200),
    );
    expect(
      gymiauAvatarCrop(size, 4, const Offset(1, 1)),
      const Rect.fromLTWH(300, 700, 100, 100),
    );
  });

  testWidgets('editor returns adjusted crop and reset restores center', (
    tester,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 400, 200),
      Paint()..color = Colors.pink,
    );
    final picture = recorder.endRecording();
    final image = await tester.runAsync(() => picture.toImage(400, 200));
    picture.dispose();
    addTearDown(image!.dispose);
    Rect? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                saved = await showDialog<Rect>(
                  context: context,
                  builder: (_) => GymiauAvatarEditor(image: image),
                );
              },
              child: const Text('Editar'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    final slider = find.byKey(const Key('gymiau-avatar-zoom'));
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    await tester.tap(slider);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, greaterThan(1));
    await tester.ensureVisible(find.text('Redefinir enquadramento'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Redefinir enquadramento'));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, 1);
    await tester.tap(find.text('Salvar foto'));
    await tester.pumpAndSettle();
    expect(saved, const Rect.fromLTWH(100, 0, 200, 200));
    final rgba = await tester.runAsync(() => renderGymiauAvatar(image, saved!));
    expect(base64Decode(rgba!).length, 64 * 64 * 4);
  });
}
