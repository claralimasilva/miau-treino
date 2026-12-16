// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/gymiau_banner_editor.dart';

void main() {
  test('horizontal crop is bounded for portrait and landscape', () {
    for (final size in [const Size(400, 800), const Size(1600, 400)]) {
      for (final zoom in [1.0, 4.0]) {
        for (final focus in [Offset.zero, const Offset(1, 1)]) {
          final crop = gymiauBannerCrop(size, zoom, focus);
          expect(crop.width / crop.height, closeTo(3, .0001));
          expect(crop.left, greaterThanOrEqualTo(0));
          expect(crop.top, greaterThanOrEqualTo(0));
          expect(crop.right, lessThanOrEqualTo(size.width + .0001));
          expect(crop.bottom, lessThanOrEqualTo(size.height + .0001));
        }
      }
    }
  });
}
