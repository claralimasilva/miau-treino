import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'gymiau_banners.dart';

class GymiauBanner extends StatefulWidget {
  const GymiauBanner({
    super.key,
    required this.api,
    required this.user,
    this.path,
  });
  final GymiauBanners api;
  final String user;
  final String? path;

  @override
  State<GymiauBanner> createState() => _GymiauBannerState();
}

class _GymiauBannerState extends State<GymiauBanner> {
  Future<Uint8List>? _image;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant GymiauBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path || oldWidget.user != widget.user) _load();
  }

  void _load() {
    final path = widget.path;
    _image = path == null ? null : widget.api.download(widget.user, path);
  }

  Widget _placeholder(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.primaryContainer,
    child: Center(
      child: Icon(
        Icons.pets_rounded,
        color: Theme.of(context).colorScheme.onPrimaryContainer,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.api.cloud.userId != widget.user || _image == null) {
      return _placeholder(context);
    }
    return FutureBuilder<Uint8List>(
      key: ValueKey((widget.user, widget.path)),
      future: _image,
      builder: (context, snapshot) {
        if (widget.api.cloud.userId != widget.user || !snapshot.hasData) {
          return _placeholder(context);
        }
        return Image.memory(
          snapshot.data!,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          semanticLabel: 'Capa do grupo',
          errorBuilder: (_, _, _) => _placeholder(context),
        );
      },
    );
  }
}
