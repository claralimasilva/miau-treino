import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'gymiau_avatar.dart';
import 'gymiau_client.dart';
import 'gymiau_compose.dart';
import 'gymiau_my_posts.dart';
import 'gymiau_posts.dart';

class GymiauFeed extends StatefulWidget {
  const GymiauFeed({
    super.key,
    required this.user,
    required this.group,
    this.cloud,
  });

  final String user;
  final GymiauGroup group;
  final MiauCloud? cloud;

  @override
  State<GymiauFeed> createState() => _GymiauFeedState();
}

class _GymiauFeedState extends State<GymiauFeed> {
  late final _api = GymiauPosts(widget.cloud ?? trainingCloudClient);
  List<Map<String, dynamic>> _rows = [];
  bool _busy = false;
  bool _more = false;
  String? _error;
  int _generation = 0;

  bool get _valid => _api.cloud.userId == widget.user;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      if (!append || !_valid) {
        _rows = [];
        _more = false;
        _generation++;
      }
    });
    try {
      if (!_valid || trainingCloudBusy) {
        throw const CloudFailure('Conta indisponível. Atualize o feed.');
      }
      trainingCloudBusy = true;
      late final List<Map<String, dynamic>> page;
      try {
        page = await _api.feed(
          widget.user,
          widget.group.id,
          before: append && _rows.isNotEmpty ? _rows.last : null,
        );
      } finally {
        trainingCloudBusy = false;
      }
      if (!mounted || !_valid) return;
      final unique = <String, Map<String, dynamic>>{
        if (append)
          for (final row in _rows) row['id'] as String: row,
        for (final row in page) row['id'] as String: row,
      };
      setState(() {
        _rows = unique.values.toList();
        _more = page.length == 20;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _rows = [];
          _more = false;
          _error = error is CloudFailure
              ? error.message
              : 'Não foi possível carregar o feed.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _compose() async {
    await showGymiauComposer(context);
    if (mounted) await _load();
  }

  Future<void> _manage() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => GymiauMyPosts(user: widget.user)),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.group.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        IconButton(
          tooltip: 'Minhas publicações',
          onPressed: _busy || !_valid ? null : _manage,
          icon: const Icon(Icons.photo_library_outlined),
        ),
        IconButton(
          tooltip: 'Atualizar feed',
          onPressed: _busy || !_valid ? null : () => _load(),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    floatingActionButton: _valid
        ? FloatingActionButton(
            onPressed: _busy ? null : _compose,
            tooltip: 'Nova publicação',
            child: const Icon(Icons.add_a_photo_outlined),
          )
        : null,
    body: !_valid
        ? const Center(child: Text('A conta mudou. Volte ao Gymiau.'))
        : RefreshIndicator(
            onRefresh: () => _load(),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
              itemCount: _rows.length + 1,
              itemBuilder: (context, index) {
                if (index == _rows.length) {
                  if (_busy) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (_error != null) {
                    return Column(
                      children: [
                        Text(_error!),
                        TextButton(
                          onPressed: () => _load(),
                          child: const Text('Tentar novamente'),
                        ),
                      ],
                    );
                  }
                  if (_rows.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('Nenhuma publicação neste grupo ainda.'),
                      ),
                    );
                  }
                  return _more
                      ? TextButton(
                          onPressed: () => _load(append: true),
                          child: const Text('Carregar mais'),
                        )
                      : const SizedBox.shrink();
                }
                final row = _rows[index];
                return _FeedCard(
                  key: ValueKey('$_generation:${row['id']}'),
                  row: row,
                  user: widget.user,
                  api: _api,
                  onManage: row['mine'] == true ? _manage : null,
                );
              },
            ),
          ),
  );
}

class _FeedCard extends StatefulWidget {
  const _FeedCard({
    super.key,
    required this.row,
    required this.user,
    required this.api,
    this.onManage,
  });

  final Map<String, dynamic> row;
  final String user;
  final GymiauPosts api;
  final VoidCallback? onManage;

  @override
  State<_FeedCard> createState() => _FeedCardState();
}

class _FeedCardState extends State<_FeedCard> {
  late Future<Uint8List> _image;

  @override
  void initState() {
    super.initState();
    _download();
  }

  void _download() {
    _image = widget.api.download(
      widget.user,
      widget.row['object_path'] as String,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.api.cloud.userId != widget.user) {
      return const SizedBox.shrink();
    }
    final row = widget.row;
    final workout = row['kind'] == 'workout';
    final caption = row['caption'] as String;
    final date = DateFormat(
      'dd/MM/yyyy HH:mm',
    ).format(DateTime.parse(row['published_at'] as String).toLocal());
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: GymiauAvatar(value: row['author_avatar'] as String?),
            title: Text(row['author_name'] as String),
            subtitle: Text(date),
            trailing: widget.onManage == null
                ? null
                : IconButton(
                    tooltip: 'Gerenciar minha publicação',
                    onPressed: widget.onManage,
                    icon: const Icon(Icons.more_vert),
                  ),
          ),
          if (workout)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text('Treino registrado no Miau Treino'),
            ),
          FutureBuilder<Uint8List>(
            future: _image,
            builder: (context, snapshot) {
              if (widget.api.cloud.userId != widget.user) {
                return const SizedBox.shrink();
              }
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () => setState(_download),
                  child: const Text('Imagem indisponível. Tentar novamente'),
                );
              }
              if (!snapshot.hasData) {
                return const SizedBox(
                  height: 160,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              return Image.memory(
                snapshot.data!,
                cacheWidth: workout ? null : 1000,
                fit: BoxFit.contain,
                semanticLabel: workout ? 'Card de treino' : 'Foto de treino',
                errorBuilder: (_, error, stackTrace) =>
                    const Text('Imagem indisponível. Atualize o feed.'),
              );
            },
          ),
          if (caption.isNotEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Text(caption)),
        ],
      ),
    );
  }
}
