import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const _side = 64;
const _bytes = _side * _side * 4;

/// The square shown inside the circular preview is exactly the saved crop.
/// Focus is normalized within the source image; clamp to avoid empty edges.
Rect gymiauAvatarCrop(Size image, double zoom, Offset focus) {
  final side = image.shortestSide / zoom.clamp(1.0, 4.0);
  final left = (focus.dx * image.width - side / 2)
      .clamp(0.0, image.width - side)
      .toDouble();
  final top = (focus.dy * image.height - side / 2)
      .clamp(0.0, image.height - side)
      .toDouble();
  return Rect.fromLTWH(left, top, side, side);
}

Future<String?> pickGymiauAvatar(
  BuildContext context, {
  bool camera = false,
}) async {
  final file = camera
      ? await ImagePicker().pickImage(
          source: ImageSource.camera,
          preferredCameraDevice: CameraDevice.front,
          maxWidth: 2000,
          maxHeight: 2000,
          imageQuality: 92,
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
  ui.Image? original;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (descriptor.width * descriptor.height > 25000000) {
      throw const FormatException('Foto muito grande.');
    }
    final longest = descriptor.width > descriptor.height
        ? descriptor.width
        : descriptor.height;
    final target = longest > 1600 ? 1600 : longest;
    codec = await descriptor.instantiateCodec(
      targetWidth: descriptor.width >= descriptor.height ? target : null,
      targetHeight: descriptor.height > descriptor.width ? target : null,
    );
    original = (await codec.getNextFrame()).image;
    if (!context.mounted) return null;
    final crop = await showDialog<Rect>(
      context: context,
      builder: (_) => GymiauAvatarEditor(image: original!),
    );
    if (crop == null) return null;
    return await renderGymiauAvatar(original, crop);
  } finally {
    original?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

/// Only the selected 64×64 thumbnail leaves the device.
Future<String> renderGymiauAvatar(ui.Image image, Rect crop) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawImageRect(
    image,
    crop,
    const Rect.fromLTWH(0, 0, 64, 64),
    Paint()..filterQuality = FilterQuality.high,
  );
  final picture = recorder.endRecording();
  ui.Image? thumbnail;
  try {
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
    picture.dispose();
  }
}

class GymiauAvatarEditor extends StatefulWidget {
  const GymiauAvatarEditor({super.key, required this.image});
  final ui.Image image;

  @override
  State<GymiauAvatarEditor> createState() => _GymiauAvatarEditorState();
}

class _GymiauAvatarEditorState extends State<GymiauAvatarEditor> {
  double _zoom = 1;
  Offset _focus = const Offset(0.5, 0.5);
  double _gestureZoom = 1;
  Offset? _previousPoint;

  Size get _imageSize =>
      Size(widget.image.width.toDouble(), widget.image.height.toDouble());

  Rect get _crop => gymiauAvatarCrop(_imageSize, _zoom, _focus);

  void _adjust(double zoom, Offset delta, double viewport) {
    final before = _crop;
    final size = _imageSize;
    final center = before.center - delta * (before.width / viewport);
    setState(() {
      _zoom = zoom.clamp(1.0, 4.0).toDouble();
      final clamped = gymiauAvatarCrop(
        size,
        _zoom,
        Offset(center.dx / size.width, center.dy / size.height),
      );
      _focus = Offset(
        clamped.center.dx / size.width,
        clamped.center.dy / size.height,
      );
    });
  }

  Widget _preview(double side) => ClipOval(
    child: SizedBox.square(
      dimension: side,
      child: CustomPaint(painter: _AvatarCropPainter(widget.image, _crop)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    // AlertDialog measures intrinsic dimensions; an inner LayoutBuilder
    // cannot participate in that pass. Size the crop from the usable viewport.
    final previewSide = (MediaQuery.sizeOf(context).width - 128)
        .clamp(1.0, 240.0)
        .toDouble();
    return AlertDialog(
      title: const Text('Ajustar foto de perfil'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Arraste a foto para escolher o foco e use a pinça ou o controle de zoom.',
          ),
          const SizedBox(height: 16),
          Semantics(
            label: 'Área de recorte da foto de perfil',
            child: GestureDetector(
              key: const Key('gymiau-avatar-crop'),
              behavior: HitTestBehavior.opaque,
              onScaleStart: (details) {
                _gestureZoom = _zoom;
                _previousPoint = details.localFocalPoint;
              },
              onScaleUpdate: (details) {
                final previous = _previousPoint ?? details.localFocalPoint;
                _adjust(
                  _gestureZoom * details.scale,
                  details.localFocalPoint - previous,
                  previewSide,
                );
                _previousPoint = details.localFocalPoint;
              },
              onScaleEnd: (_) => _previousPoint = null,
              child: _preview(previewSide),
            ),
          ),
          const SizedBox(height: 12),
          Text('Zoom: ${_zoom.toStringAsFixed(1)}×'),
          Slider(
            key: const Key('gymiau-avatar-zoom'),
            value: _zoom,
            min: 1,
            max: 4,
            onChanged: (value) => _adjust(value, Offset.zero, 1),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [_preview(56), const Text('Prévia no perfil')],
          ),
          TextButton.icon(
            onPressed: () => setState(() {
              _zoom = 1;
              _focus = const Offset(0.5, 0.5);
            }),
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Redefinir enquadramento'),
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
          child: const Text('Salvar foto'),
        ),
      ],
    );
  }
}

class _AvatarCropPainter extends CustomPainter {
  const _AvatarCropPainter(this.image, this.crop);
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
  bool shouldRepaint(covariant _AvatarCropPainter oldDelegate) =>
      image != oldDelegate.image || crop != oldDelegate.crop;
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
