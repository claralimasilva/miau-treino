// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'gymiau_posts.dart';
import 'gymiau_view_cache.dart';

class GymiauMyPosts extends StatefulWidget {
  const GymiauMyPosts({super.key, required this.user});
  final String user;

  @override
  State<GymiauMyPosts> createState() => _GymiauMyPostsState();
}

class _GymiauMyPostsState extends State<GymiauMyPosts> {
  final _api = GymiauPosts(trainingCloudClient);
  List<Map<String, dynamic>> _rows = [];
  bool _busy = false;
  bool _more = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cached = gymiauMyPostViews.peek(_api.cloud, widget.user, 'mine');
    if (cached != null) {
      _rows = List.of(cached.value);
      _more = _rows.length == 20;
    }
    if (cached == null || !cached.fresh) _load();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || trainingCloudBusy) return;
    if (trainingCloudClient.userId != widget.user) {
      setState(() {
        _rows = [];
        _error = 'A conta mudou. Volte ao GymCats.';
      });
      return;
    }
    trainingCloudBusy = true;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is CloudFailure
              ? error.message
              : 'Não foi possível concluir. Tente novamente.';
          if (trainingCloudClient.userId != widget.user) _rows = [];
        });
      }
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fetch({bool append = false}) async {
    final user = widget.user;
    late final List<Map<String, dynamic>> rows;
    try {
      rows = append
          ? await _api.mine(user, offset: _rows.length)
          : await gymiauMyPostViews.read(
              _api.cloud,
              user,
              'mine',
              () => _api.mine(user),
            );
    } catch (_) {
      gymiauMyPostViews.invalidate(_api.cloud, user, 'mine');
      if (mounted) setState(() => _rows = []);
      rethrow;
    }
    if (!mounted || trainingCloudClient.userId != widget.user) return;
    setState(() {
      _rows = append ? [..._rows, ...rows] : rows;
      _more = rows.length == 20;
    });
  }

  Future<void> _load({bool append = false}) =>
      _run(() => _fetch(append: append));

  void _invalidatePublicationViews() {
    gymiauFeedViews.invalidate(_api.cloud, widget.user);
    gymiauFeedMedia.invalidate(_api.cloud, widget.user);
    gymiauCommentViews.invalidate(_api.cloud, widget.user);
    gymiauMyPostViews.invalidate(_api.cloud, widget.user, 'mine');
  }

  Future<void> _edit(Map<String, dynamic> row) async {
    var value = row['caption'] as String;
    final caption = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Editar legenda'),
        content: TextFormField(
          initialValue: value,
          maxLength: 500,
          maxLines: 3,
          onChanged: (text) => value = text,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, value.trim()),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (!mounted || caption == null) return;
    await _run(() async {
      await _api.edit(widget.user, row['id'] as String, caption);
      _invalidatePublicationViews();
      await _fetch();
    });
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir publicação?'),
        content: const Text('Ela será removida de todos os grupos.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    await _run(() async {
      try {
        await _api.delete(widget.user, row['id'] as String);
      } finally {
        _invalidatePublicationViews();
        await _fetch();
      }
    });
  }

  Future<void> _resume(Map<String, dynamic> row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Concluir publicação?'),
        content: const Text(
          'A imagem enviada será publicada em todos os seus grupos atuais.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Publicar'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(() async {
      await _api.finishUploadedDraft(widget.user, row['id'] as String);
      _invalidatePublicationViews();
      await _fetch();
    });
  }

  Future<void> _preview(Map<String, dynamic> row) async {
    await _run(() async {
      final bytes = await _api.download(
        widget.user,
        row['object_path'] as String,
      );
      if (!mounted || trainingCloudClient.userId != widget.user) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Sua publicação'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if ((row['caption'] as String).isNotEmpty)
                  Text(row['caption'] as String),
                Image.memory(bytes),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final valid = trainingCloudClient.userId == widget.user;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Minhas publicações'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _busy || !valid ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!valid)
            const Text('A conta mudou. Volte ao GymCats.')
          else ...[
            if (!_busy && _rows.isEmpty)
              const Text('Você ainda não tem publicações.'),
            for (final row in _rows)
              Card(
                child: ListTile(
                  leading: Icon(
                    row['kind'] == 'workout'
                        ? Icons.fitness_center
                        : Icons.photo_outlined,
                  ),
                  title: Text(
                    (row['caption'] as String).isEmpty
                        ? 'Sem legenda'
                        : row['caption'] as String,
                  ),
                  subtitle: Text(
                    row['published_at'] == null
                        ? (row['uploaded'] == true
                              ? 'Envio pendente de confirmação'
                              : 'Envio incompleto — descarte e tente novamente')
                        : DateFormat('dd/MM/yyyy HH:mm').format(
                            DateTime.parse(
                              row['published_at'] as String,
                            ).toLocal(),
                          ),
                  ),
                  onTap: _busy || row['uploaded'] != true
                      ? null
                      : () => _preview(row),
                  trailing: PopupMenuButton<String>(
                    enabled: !_busy,
                    onSelected: (action) {
                      if (action == 'edit') {
                        _edit(row);
                      } else if (action == 'resume') {
                        _resume(row);
                      } else {
                        _delete(row);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: Text('Editar legenda'),
                      ),
                      if (row['published_at'] == null &&
                          row['uploaded'] == true)
                        const PopupMenuItem(
                          value: 'resume',
                          child: Text('Concluir envio'),
                        ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Excluir'),
                      ),
                    ],
                  ),
                ),
              ),
            if (_more && _rows.isNotEmpty)
              TextButton(
                onPressed: _busy ? null : () => _load(append: true),
                child: const Text('Carregar mais'),
              ),
          ],
        ],
      ),
    );
  }
}
