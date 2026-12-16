import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const _side = 64;
const _bytes = _side * _side * 4;

/// Store only a tiny re-rendered RGBA thumbnail, never the original photo or metadata.
Future<String?> pickGymiauAvatar() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Fotos',
        extensions: ['jpg', 'jpeg', 'png'],
        mimeTypes: ['image/jpeg', 'image/png'],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > 8 * 1024 * 1024) {
    throw const FormatException('Foto muito grande.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await file.readAsBytes(),
  );
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? original;
  ui.Image? thumbnail;
  ui.Picture? picture;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (descriptor.width * descriptor.height > 25000000) {
      throw const FormatException('Foto muito grande.');
    }
    codec = await descriptor.instantiateCodec(
      targetWidth: descriptor.width >= descriptor.height ? 256 : null,
      targetHeight: descriptor.height > descriptor.width ? 256 : null,
    );
    original = (await codec.getNextFrame()).image;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final side = original.width < original.height
        ? original.width.toDouble()
        : original.height.toDouble();
    canvas.drawImageRect(
      original,
      ui.Rect.fromLTWH(
        (original.width - side) / 2,
        (original.height - side) / 2,
        side,
        side,
      ),
      const ui.Rect.fromLTWH(0, 0, 64, 64),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    picture = recorder.endRecording();
    thumbnail = await picture.toImage(_side, _side);
    final data = await thumbnail.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null || data.lengthInBytes != _bytes) {
      throw const FormatException('Foto inválida.');
    }
    return base64Encode(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
  } finally {
    thumbnail?.dispose();
    picture?.dispose();
    original?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

class GymiauAvatar extends StatefulWidget {
  const GymiauAvatar({super.key, this.value});
  final String? value;

  @override
  State<GymiauAvatar> createState() => _GymiauAvatarState();
}

class _GymiauAvatarState extends State<GymiauAvatar> {
  ui.Image? _image;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(covariant GymiauAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _decode();
  }

  void _decode() {
    final generation = ++_generation;
    _image?.dispose();
    _image = null;
    final value = widget.value;
    if (value == null || value.length > 24000) return;
    try {
      final Uint8List bytes = base64Decode(value);
      if (bytes.length != _bytes) return;
      ui.decodeImageFromPixels(bytes, _side, _side, ui.PixelFormat.rgba8888, (
        image,
      ) {
        if (!mounted || generation != _generation) {
          image.dispose();
          return;
        }
        setState(() => _image = image);
      });
    } on FormatException {
      // An invalid image never prevents the group from opening.
    }
  }

  @override
  void dispose() {
    _generation++;
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CircleAvatar(
    child: _image == null
        ? const Icon(Icons.pets_rounded)
        : ClipOval(
            child: RawImage(
              image: _image,
              width: 40,
              height: 40,
              fit: BoxFit.cover,
            ),
          ),
  );
}
