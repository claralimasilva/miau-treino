import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/gymiau_media.dart';

Uint8List box(String major, String compatible) => Uint8List.fromList([
  0,
  0,
  0,
  20,
  ...'ftyp'.codeUnits,
  ...major.codeUnits,
  0,
  0,
  0,
  0,
  ...compatible.codeUnits,
]);

void main() {
  test('detect HEIC by major or compatible brand, not filename', () {
    expect(isGymiauHeic(box('heic', 'heix')), isTrue);
    expect(isGymiauHeic(box('mif1', 'heic')), isTrue);
    expect(isGymiauHeic(box('isom', 'heic')), isTrue);
    expect(isGymiauHeic(box('avif', 'avif')), isFalse);
    expect(isGymiauHeic(box('isom', 'mp42')), isFalse);
    expect(isGymiauHeic(Uint8List.fromList([255, 216, 255])), isFalse);
    expect(isGymiauHeic(Uint8List(20)), isFalse);
  });
}
