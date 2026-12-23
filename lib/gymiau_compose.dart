import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;
import 'package:flutter/foundation.dart' show compute;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'gymiau_client.dart';
import 'gymiau_posts.dart';
import 'gymiau_view_cache.dart';
import 'gymiau_media.dart';

/// Re-render only the first image frame; never upload the source file or EXIF.
/// Keep aspect ratio and reduce dimensions until the private bucket limit is met.
Future<Uint8List> prepareGymiauImage(Uint8List input) async {
  if (input.isEmpty || input.length > 12 * 1024 * 1024) {
    throw const FormatException('Imagem muito grande.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(input);
  ui.ImageDescriptor? descriptor;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (descriptor.width * descriptor.height > 40000000) {
      throw const FormatException('Imagem muito grande.');
    }
    for (final limit in [1000, 800, 640, 480]) {
      final width = descriptor.width;
      final height = descriptor.height;
      final longest = width > height ? width : height;
      final size = longest < limit ? longest : limit;
      final codec = await descriptor.instantiateCodec(
        targetWidth: width >= height ? size : null,
        targetHeight: height > width ? size : null,
      );
      ui.Image? image;
      try {
        image = (await codec.getNextFrame()).image;
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes != null && bytes.lengthInBytes <= GymiauPosts.maxBytes) {
          return bytes.buffer.asUint8List(
            bytes.offsetInBytes,
            bytes.lengthInBytes,
          );
        }
      } finally {
        image?.dispose();
        codec.dispose();
      }
    }
    throw const FormatException('Não foi possível reduzir a imagem.');
  } finally {
    descriptor?.dispose();
    buffer.dispose();
  }
}

/// Compact archive generated from the metadata-free PNG, with larger
/// dimensions and quality for workout-card text.
Uint8List _archiveImage((Uint8List, bool) args) {
  final (bytes, workout) = args;
  final source = img.decodePng(bytes);
  if (source == null) throw const FormatException('Imagem inválida.');
  final target = workout ? 160 * 1024 : 80 * 1024;
  final maxSide = workout ? 800 : 480;
  final longest = source.width > source.height ? source.width : source.height;
  final resized = longest <= maxSide
      ? source
      : img.copyResize(
          source,
          width: source.width >= source.height ? maxSide : null,
          height: source.height > source.width ? maxSide : null,
          interpolation: img.Interpolation.average,
        );
  for (final quality in (workout ? [88, 80, 72, 64] : [60, 45, 32, 22])) {
    final result = img.encodeJpg(resized, quality: quality);
    if (result.length <= target) return result;
  }
  return img.encodeJpg(resized, quality: workout ? 64 : 22);
}

Future<Uint8List> prepareGymiauArchive(
  Uint8List bytes, {
  required bool workout,
}) => compute(_archiveImage, (bytes, workout));

/// Photos keep the same EXIF-free pixels while taking substantially less
/// room than a lossless PNG. Workout cards keep PNG for sharp labels.
Uint8List _photoJpeg(Uint8List bytes) {
  final source = img.decodePng(bytes);
  if (source == null) throw const FormatException('Imagem inválida.');
  for (final quality in [83, 73, 60, 45]) {
    final result = img.encodeJpg(source, quality: quality);
    if (result.length <= 300 * 1024) return result;
  }
  return _archiveImage((bytes, false));
}

Future<void> showGymiauComposer(
  BuildContext context, {
  Future<Uint8List> Function()? captureWorkoutCard,
  String? sessionId,
  ValueChanged<String>? onMessage,
}) async {
  void showMessage(String message) {
    if (!context.mounted) return;
    if (onMessage != null) {
      onMessage(message);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  final cloud = trainingCloudClient;
  try {
    if (trainingCloudBusy) {
      throw const CloudFailure('Conta ocupada. Tente novamente.');
    }
    trainingCloudBusy = true;
    late final String user;
    late final GymiauState state;
    try {
      await cloud.readSession();
      final current = cloud.userId;
      if (current == null) {
        throw const CloudFailure(
          'Entre na Conta Miau pelo GymCats antes de publicar.',
        );
      }
      user = current;
      state = await GymiauClient(cloud).load(user);
    } finally {
      trainingCloudBusy = false;
    }
    if (state.name == null || state.groups.isEmpty) {
      throw const CloudFailure(
        'Entre em pelo menos um grupo do GymCats antes de publicar.',
      );
    }
    if (!context.mounted || cloud.userId != user) return;
    Uint8List? input = await captureWorkoutCard?.call();
    if (!context.mounted || cloud.userId != user) return;
    if (input == null) {
      final choice = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: const Text('Tirar foto'),
                onTap: () => Navigator.pop(context, 'camera'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Escolher da galeria'),
                onTap: () => Navigator.pop(context, 'gallery'),
              ),
            ],
          ),
        ),
      );
      if (choice == null || !context.mounted || cloud.userId != user) return;
      final file = await pickGymiauMedia(
        camera: choice == 'camera',
        maxSide: 1600,
      );
      if (file == null) return;
      input = await readGymiauMedia(
        file,
        maxBytes: 12 * 1024 * 1024,
        maxPixels: 40000000,
        maxSide: 1600,
      );
    }
    final png = await prepareGymiauImage(input);
    final workout = sessionId != null;
    final image = workout ? png : await compute(_photoJpeg, png);
    final archive = await prepareGymiauArchive(png, workout: workout);
    if (!context.mounted || cloud.userId != user) return;
    final published = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _GymiauComposer(
        user: user,
        image: image,
        archive: archive,
        sessionId: sessionId,
        groupCount: state.groups.length,
      ),
    );
    if (published == true) showMessage('Publicação enviada ao GymCats.');
  } catch (error) {
    showMessage(switch (error) {
      CloudFailure(:final message) => message,
      FormatException(:final message) => message,
      _ when captureWorkoutCard != null =>
        'Não foi possível preparar o card para o GymCats.',
      _ => 'Não foi possível preparar a imagem. Use JPG ou PNG de até 12 MB.',
    });
  }
}

class _GymiauComposer extends StatefulWidget {
  const _GymiauComposer({
    required this.user,
    required this.image,
    required this.archive,
    required this.groupCount,
    this.sessionId,
  });

  final String user;
  final Uint8List image;
  final Uint8List archive;
  final int groupCount;
  final String? sessionId;

  @override
  State<_GymiauComposer> createState() => _GymiauComposerState();
}

class _GymiauComposerState extends State<_GymiauComposer> {
  final _caption = TextEditingController();
  final _id = GymiauClient.newGroupId();
  bool _busy = false;
  bool _attempted = false;
  String? _error;

  Future<void> _publish() async {
    if (_busy) return;
    if (trainingCloudBusy || trainingCloudClient.userId != widget.user) {
      setState(() => _error = 'Conta indisponível. Tente novamente.');
      return;
    }
    trainingCloudBusy = true;
    setState(() {
      _busy = true;
      _attempted = true;
      _error = null;
    });
    try {
      await GymiauPosts(trainingCloudClient).publish(
        user: widget.user,
        draftId: _id,
        image: widget.image,
        archive: widget.archive,
        mime: widget.sessionId == null ? 'image/jpeg' : 'image/png',
        caption: _caption.text.trim(),
        sessionId: widget.sessionId,
      );
      gymiauFeedViews.invalidate(trainingCloudClient, widget.user);
      gymiauMyPostViews.invalidate(trainingCloudClient, widget.user, 'mine');
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is CloudFailure
              ? error.message
              : 'Não foi possível confirmar o envio. Tente novamente.',
        );
      }
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(
        widget.sessionId == null
            ? 'Nova publicação'
            : 'Compartilhar treino no GymCats',
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: Image.memory(widget.image, fit: BoxFit.contain),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _caption,
            enabled: !_busy && !_attempted,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Legenda (opcional)'),
          ),
          Text(
            'Será publicado em todos os seus grupos no momento do envio (atualmente ${widget.groupCount}).',
          ),
          if (_error case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_busy) const LinearProgressIndicator(),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Fechar'),
        ),
        FilledButton(
          onPressed: _busy ? null : _publish,
          child: Text(_attempted ? 'Tentar novamente' : 'Publicar'),
        ),
      ],
    ),
  );
}
