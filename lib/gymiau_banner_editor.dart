import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'gymiau_banners.dart';

Rect gymiauBannerCrop(Size size, double zoom, Offset focus) {
  final width = math.min(size.width, size.height * 3) / zoom.clamp(1.0, 4.0);
  final height = width / 3;
  return Rect.fromLTWH(
    (focus.dx * size.width - width / 2)
        .clamp(0.0, size.width - width)
        .toDouble(),
    (focus.dy * size.height - height / 2)
        .clamp(0.0, size.height - height)
        .toDouble(),
    width,
    height,
  );
}

Uint8List _compress(Uint8List png) {
  final image = img.decodePng(png);
  if (image == null) throw const FormatException('Capa inválida.');
  for (final quality in [85, 70, 55, 40]) {
    final jpeg = img.encodeJpg(image, quality: quality);
    if (jpeg.length <= GymiauBanners.maxBytes) return jpeg;
  }
  throw const FormatException('Capa muito grande.');
}

Future<Uint8List?> pickGymiauBanner(
  BuildContext context, {
  bool camera = false,
}) async {
  final file = camera
      ? await ImagePicker().pickImage(
          source: ImageSource.camera,
          maxWidth: 2000,
          maxHeight: 2000,
        )
      : await openFile(
          acceptedTypeGroups: const [
            XTypeGroup(
              label: 'Fotos',
              extensions: ['jpg', 'jpeg', 'png'],
              mimeTypes: ['image/jpeg', 'image/png'],
            ),
          ],
        );
  if (file == null || !context.mounted) return null;
  if (await file.length() > 8 * 1024 * 1024) {
    throw const FormatException('Foto muito grande.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await file.readAsBytes(),
  );
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? source;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (descriptor.width * descriptor.height > 25000000) {
      throw const FormatException('Foto muito grande.');
    }
    final longest = math.max(descriptor.width, descriptor.height);
    final target = math.min(longest, 1800);
    codec = await descriptor.instantiateCodec(
      targetWidth: descriptor.width >= descriptor.height ? target : null,
      targetHeight: descriptor.height > descriptor.width ? target : null,
    );
    source = (await codec.getNextFrame()).image;
    if (!context.mounted) return null;
    final crop = await showDialog<Rect>(
      context: context,
      builder: (_) => GymiauBannerEditor(image: source!),
    );
    if (crop == null) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(Colors.white, BlendMode.src);
    canvas.drawImageRect(
      source,
      crop,
      const Rect.fromLTWH(0, 0, 900, 300),
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    ui.Image? rendered;
    try {
      rendered = await picture.toImage(900, 300);
      final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const FormatException('Capa inválida.');
      return await compute(
        _compress,
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      rendered?.dispose();
      picture.dispose();
    }
  } finally {
    source?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

class GymiauBannerEditor extends StatefulWidget {
  const GymiauBannerEditor({super.key, required this.image});
  final ui.Image image;

  @override
  State<GymiauBannerEditor> createState() => _GymiauBannerEditorState();
}

class _GymiauBannerEditorState extends State<GymiauBannerEditor> {
  double _zoom = 1;
  double _gestureZoom = 1;
  Offset _focus = const Offset(.5, .5);
  Offset? _last;

  Size get _size =>
      Size(widget.image.width.toDouble(), widget.image.height.toDouble());
  Rect get _crop => gymiauBannerCrop(_size, _zoom, _focus);

  void _adjust(double zoom, Offset delta, double viewport) {
    final center = _crop.center - delta * (_crop.width / viewport);
    setState(() {
      _zoom = zoom.clamp(1.0, 4.0).toDouble();
      final crop = gymiauBannerCrop(
        _size,
        _zoom,
        Offset(center.dx / _size.width, center.dy / _size.height),
      );
      _focus = Offset(
        crop.center.dx / _size.width,
        crop.center.dy / _size.height,
      );
    });
  }

  Widget _preview(double width) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: width,
      height: width / 3,
      child: CustomPaint(painter: _BannerPainter(widget.image, _crop)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 120)
        .clamp(1.0, 360.0)
        .toDouble();
    return AlertDialog(
      title: const Text('Ajustar capa do grupo'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Arraste para escolher o foco e ajuste o zoom.'),
          const SizedBox(height: 12),
          GestureDetector(
            onScaleStart: (details) {
              _gestureZoom = _zoom;
              _last = details.localFocalPoint;
            },
            onScaleUpdate: (details) {
              _adjust(
                _gestureZoom * details.scale,
                details.localFocalPoint - (_last ?? details.localFocalPoint),
                width,
              );
              _last = details.localFocalPoint;
            },
            onScaleEnd: (_) => _last = null,
            child: _preview(width),
          ),
          Text('Zoom: ${_zoom.toStringAsFixed(1)}×'),
          Slider(
            value: _zoom,
            min: 1,
            max: 4,
            onChanged: (value) => _adjust(value, Offset.zero, width),
          ),
          const Text('Prévia da capa'),
          _preview(width / 2),
          TextButton(
            onPressed: () => setState(() {
              _zoom = 1;
              _focus = const Offset(.5, .5);
            }),
            child: const Text('Redefinir enquadramento'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _crop),
          child: const Text('Salvar capa'),
        ),
      ],
    );
  }
}

class _BannerPainter extends CustomPainter {
  const _BannerPainter(this.image, this.crop);
  final ui.Image image;
  final Rect crop;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      crop,
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(covariant _BannerPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.crop != crop;
}
