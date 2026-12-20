// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'cloud_client.dart';
import 'gymiau_posts.dart';

const _labels = {
  'like': 'Curtir',
  'love': 'Amar',
  'strength': 'Força',
  'celebrate': 'Comemorar',
  'funny': 'Divertido',
  'impressed': 'Impressionado',
};

/// Shows reactors for one authorized publication in one group only.
class GymiauReactionList extends StatefulWidget {
  const GymiauReactionList({
    super.key,
    required this.api,
    required this.user,
    required this.group,
    required this.post,
    this.counts = const {},
    this.onAccessDenied,
  });

  final GymiauPosts api;
  final String user, group, post;
  final Map<String, int> counts;
  final VoidCallback? onAccessDenied;

  @override
  State<GymiauReactionList> createState() => _GymiauReactionListState();
}

typedef _Reaction = ({String author, String kind, DateTime? updated});
typedef _Cursor = ({String time, String user});

class _GymiauReactionListState extends State<GymiauReactionList> {
  var _rows = <_Reaction>[];
  _Cursor? _next;
  bool _busy = false, _error = false, _denied = false;
  int _generation = 0;
  bool _legacy = false;

  bool get _valid => widget.api.cloud.userId == widget.user;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant GymiauReactionList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.api.cloud, widget.api.cloud) ||
        oldWidget.user != widget.user ||
        oldWidget.group != widget.group ||
        oldWidget.post != widget.post ||
        !_valid) {
      _generation++;
      _rows = [];
      _next = null;
      _busy = _error = _denied = _legacy = false;
      _load();
    }
  }

  Future<void> _load() async {
    if (!_valid || _busy || _denied) return;
    final generation = _generation;
    final cursor = _next;
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      final response = await widget.api.interaction(
        widget.user,
        widget.group,
        widget.post,
        'reaction_list',
        {
          if (cursor != null) 'before_time': cursor.time,
          if (cursor != null) 'before_user': cursor.user,
        },
      );
      if (!mounted || generation != _generation) return;
      if (!_valid) {
        _discard();
        return;
      }
      final page = (response['reactors'] as List).map((value) {
        final row = value as Map<String, dynamic>;
        return (
          author: (row['author_name'] as String?) ?? 'Membro do grupo',
          kind: (row['reaction'] as String?) ?? '',
          updated: DateTime.tryParse(row['updated_at'] as String? ?? ''),
        );
      }).toList();
      final next = response['next_cursor'] as Map<String, dynamic>?;
      final after = next == null
          ? null
          : (
              time: next['before_time'] as String,
              user: next['before_user'] as String,
            );
      if (after != null && (after == cursor || page.isEmpty)) {
        throw const FormatException('Cursor inválido.');
      }
      setState(() {
        _rows = [..._rows, ...page];
        _next = after;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      if (!_valid ||
          (error is CloudFailure &&
              error.code == 'gymiau_interaction_denied')) {
        _discard();
        if (_valid) widget.onAccessDenied?.call();
      } else if (cursor == null &&
          error is CloudFailure &&
          error.code == 'gymiau_reaction_list_unavailable') {
        setState(() => _legacy = true);
      } else {
        setState(() => _error = true);
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
      }
    }
  }

  void _discard() => setState(() {
    _rows = [];
    _next = null;
    _denied = true;
    _error = false;
  });

  Widget _reaction(_Reaction row) {
    final label = _labels[row.kind];
    return ListTile(
      leading: label == null
          ? const Icon(Icons.emoji_emotions_outlined)
          : Image.asset(
              'assets/images/gymiau-reactions/${row.kind}.png',
              width: 36,
              height: 36,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.emoji_emotions_outlined),
            ),
      title: Text(row.author),
      subtitle: Text(
        [
          label ?? 'Reação',
          if (row.updated case final date?)
            DateFormat('dd/MM/yyyy HH:mm').format(date.toLocal()),
        ].join(' · '),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .75,
    child: SafeArea(
      top: false,
      child: Column(
        children: [
          Text('Reações', style: Theme.of(context).textTheme.titleLarge),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: !_valid || _denied
                ? Center(
                    child: Text(
                      !_valid
                          ? 'A conta mudou.'
                          : 'Publicação indisponível. Atualize o feed.',
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final row in _rows) _reaction(row),
                      if (_legacy) ...[
                        const ListTile(
                          title: Text(
                            'Por enquanto, só a contagem está disponível.',
                          ),
                          subtitle: Text(
                            'Os nomes de quem reagiu não estão disponíveis neste momento.',
                          ),
                        ),
                        for (final entry in _labels.entries)
                          if ((widget.counts[entry.key] ?? 0) > 0)
                            ListTile(
                              title: Text(entry.value),
                              trailing: Text('${widget.counts[entry.key]}'),
                            ),
                      ] else if (_error)
                        ListTile(
                          title: const Text(
                            'Não foi possível carregar as reações.',
                          ),
                          trailing: TextButton(
                            onPressed: _busy ? null : _load,
                            child: const Text('Tentar novamente'),
                          ),
                        )
                      else if (_rows.isEmpty && !_busy)
                        const ListTile(title: Text('Nenhuma reação ainda.')),
                      if (_next != null && !_error)
                        TextButton(
                          onPressed: _busy ? null : _load,
                          child: const Text('Carregar mais'),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    ),
  );
}
