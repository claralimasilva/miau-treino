import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show SynchronousFuture, defaultTargetPlatform, kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:intl/intl.dart';

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'gymiau_avatar.dart';
import 'gymiau_banner.dart';
import 'gymiau_banners.dart';
import 'gymiau_client.dart';
import 'gymiau_compose.dart';
import 'gymiau_my_posts.dart';
import 'gymiau_interactions.dart';
import 'gymiau_posts.dart';
import 'gymiau_view_cache.dart';

class GymiauFeed extends StatefulWidget {
  const GymiauFeed({
    super.key,
    required this.user,
    required this.group,
    this.cloud,
    this.onGroupAction,
  });

  final String user;
  final GymiauGroup group;
  final MiauCloud? cloud;
  final Future<void> Function(GymiauGroup, String)? onGroupAction;

  @override
  State<GymiauFeed> createState() => _GymiauFeedState();
}

class _GymiauFeedState extends State<GymiauFeed> {
  late final _api = GymiauPosts(widget.cloud ?? trainingCloudClient);
  late GymiauGroup _group = widget.group;
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>>? _members;
  String? _membersError;
  bool _verified = false;
  bool _membersBusy = false;
  bool _rankingBusy = false;
  String _period = 'week';
  Map<String, dynamic>? _ranking;
  DateTime? _rankingLoaded;
  String? _rankingError;
  int _tab = 0;
  bool _busy = false;
  bool _more = false;
  final _postIndices = <Key, int>{};
  String? _error;
  bool _errorFromAppend = false;
  int _generation = 0;

  bool get _valid => _api.cloud.userId == widget.user;

  void _clearAuthorizedState() {
    _rows = [];
    _more = false;
    _generation++;
    _indexPosts();
    _verified = false;
    _members = null;
    _membersError = null;
    _ranking = null;
    _rankingLoaded = null;
    _rankingError = null;
  }

  Key _postKey(Map<String, dynamic> row) => ValueKey((
    widget.user,
    _group.id,
    _generation,
    row['id'],
    row['object_path'],
  ));

  void _indexPosts() {
    _postIndices.clear();
    for (var index = 0; index < _rows.length; index++) {
      _postIndices[_postKey(_rows[index])] = index + 1;
    }
  }

  @override
  void initState() {
    super.initState();
    _api.cloud.accountRevision.addListener(_onAccountChanged);
    final cached = gymiauFeedViews.peek(_api.cloud, widget.user, _group.id);
    if (cached != null) {
      _group = cached.value.group;
      _rows = List.of(cached.value.rows);
      _indexPosts();
      _more = _rows.length == 20;
      _verified = true;
    }
    if (cached == null || !cached.fresh) _load();
  }

  void _onAccountChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _api.cloud.accountRevision.removeListener(_onAccountChanged);
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    if (_busy || _membersBusy || _rankingBusy) return;
    setState(() {
      _busy = true;
      _error = null;
      _errorFromAppend = false;
      if (!_verified || !_valid) {
        _clearAuthorizedState();
      }
    });
    try {
      if (!_valid) {
        throw const CloudFailure('A conta mudou. Entre novamente.');
      }
      final cloud = _api.cloud;
      final user = widget.user;
      final group = _group.id;
      Future<({GymiauGroup group, List<Map<String, dynamic>> rows})>
      fetch() async {
        if (trainingCloudBusy) {
          throw const CloudFailure(
            'A Conta Miau está sincronizando. Tente novamente.',
          );
        }
        trainingCloudBusy = true;
        try {
          final current = append
              ? _group
              : GymiauGroup.fromJson(
                  await GymiauClient(cloud).groupView(user, group),
                );
          final rows = await _api.feed(
            user,
            group,
            before: append && _rows.isNotEmpty ? _rows.last : null,
          );
          return (group: current, rows: rows);
        } finally {
          trainingCloudBusy = false;
        }
      }

      final result = append
          ? await fetch()
          : await gymiauFeedViews.read(cloud, user, group, fetch);
      final page = result.rows;
      if (!mounted || !_valid) return;
      final unique = <String, Map<String, dynamic>>{
        if (append)
          for (final row in _rows) row['id'] as String: row,
        for (final row in page) row['id'] as String: row,
      };
      setState(() {
        _group = result.group;
        _verified = true;
        _rows = unique.values.toList();
        _indexPosts();
        _more = page.length == 20;
      });
    } catch (error) {
      final accessRevoked =
          error is CloudFailure && error.code == GymiauPosts.feedAccessDenied;
      final canKeepRows = _verified && _valid && !accessRevoked;
      if (!canKeepRows) {
        gymiauFeedViews.invalidate(_api.cloud, widget.user, _group.id);
        gymiauCommentViews.invalidate(_api.cloud, widget.user);
        gymiauFeedMedia.invalidate(_api.cloud, widget.user);
      }
      if (mounted) {
        setState(() {
          if (!canKeepRows) {
            _clearAuthorizedState();
          }
          _errorFromAppend = canKeepRows && append;
          _error = error is CloudFailure
              ? error.message
              : 'Não foi possível carregar o feed.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _moderate(Map<String, dynamic> row) async {
    if (_busy || !_valid || trainingCloudBusy || !_group.owner) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover deste grupo?'),
        content: const Text(
          'A publicação continuará disponível nos outros grupos do autor.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true || !_valid || _busy || trainingCloudBusy) {
      return;
    }
    trainingCloudBusy = true;
    setState(() => _busy = true);
    try {
      await _api.moderate(widget.user, _group.id, row['id'] as String);
      gymiauFeedViews.invalidate(_api.cloud, widget.user, _group.id);
      gymiauCommentViews.invalidate(_api.cloud, widget.user, (
        _group.id,
        row['id'] as String,
      ));
      if (mounted && _valid) {
        gymiauFeedMedia.invalidate(_api.cloud, widget.user, (
          _group.id,
          row['object_path'],
        ));
        setState(() {
          _rows.removeWhere((item) => item['id'] == row['id']);
          _indexPosts();
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível remover do grupo.')),
        );
      }
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _valid) await _load();
  }

  Future<void> _compose() async {
    await showGymiauComposer(context);
    if (mounted) await _refreshAfterMutation();
  }

  Future<void> _manage() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => GymiauMyPosts(user: widget.user)),
    );
    if (mounted) await _refreshAfterMutation();
  }

  Future<void> _refreshAfterMutation() async {
    final cached = gymiauFeedViews.peek(_api.cloud, widget.user, _group.id);
    if (cached?.fresh != true) await _load();
  }

  Future<void> _loadRanking([String? period]) async {
    if (_rankingBusy || _busy || _membersBusy || !_verified || !_valid) return;
    final selected = period ?? _period;
    final generation = _generation;
    setState(() {
      _period = selected;
      _ranking = null;
      _rankingError = null;
      _rankingBusy = true;
    });
    var acquired = false;
    try {
      if (trainingCloudBusy) {
        throw const CloudFailure('Conta ocupada. Tente novamente.');
      }
      trainingCloudBusy = true;
      acquired = true;
      final result = await GymiauClient(
        _api.cloud,
      ).ranking(widget.user, _group.id, selected);
      if (!mounted || !_valid || generation != _generation) return;
      setState(() {
        _ranking = result;
        _rankingLoaded = DateTime.now();
      });
    } catch (error) {
      final accessRevoked =
          error is CloudFailure && error.code == GymiauPosts.feedAccessDenied;
      if (accessRevoked || !_valid) {
        gymiauFeedViews.invalidate(_api.cloud, widget.user, _group.id);
        gymiauCommentViews.invalidate(_api.cloud, widget.user);
        gymiauFeedMedia.invalidate(_api.cloud, widget.user);
        if (mounted) {
          setState(() {
            _clearAuthorizedState();
            _error = error is CloudFailure
                ? error.message
                : 'Não foi possível carregar a classificação.';
          });
        }
        return;
      }
      if (mounted && generation == _generation) {
        setState(
          () => _rankingError = error is CloudFailure
              ? error.message
              : 'Não foi possível carregar a classificação.',
        );
      }
    } finally {
      if (acquired) trainingCloudBusy = false;
      if (mounted) setState(() => _rankingBusy = false);
    }
  }

  Future<void> _reloadGroup() async {
    if (_busy || _membersBusy || _rankingBusy) return;
    await _load();
    if (!mounted || !_verified || !_valid) return;
    if (_tab == 1) await _loadRanking();
    if (_tab == 2) await _loadMembers();
  }

  Future<void> _loadMembers() async {
    if (_membersBusy ||
        _rankingBusy ||
        !_verified ||
        !_valid ||
        trainingCloudBusy) {
      return;
    }
    final generation = _generation;
    setState(() {
      _membersBusy = true;
      _membersError = null;
    });
    trainingCloudBusy = true;
    try {
      final result = await GymiauClient(
        _api.cloud,
      ).request(widget.user, 'members', {'id': _group.id});
      if (!mounted || !_valid || generation != _generation) return;
      final members = (result['members'] as List).cast<Map<String, dynamic>>();
      setState(() => _members = members);
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _members = null;
          _membersError = error is CloudFailure
              ? error.message
              : 'Não foi possível consultar os participantes.';
        });
      }
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _membersBusy = false);
    }
  }

  Future<void> _action(String action) async {
    if (_busy ||
        _membersBusy ||
        _rankingBusy ||
        !_verified ||
        !_valid ||
        widget.onGroupAction == null) {
      return;
    }
    try {
      await widget.onGroupAction!(_group, action);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is CloudFailure
                  ? error.message
                  : 'Não foi possível concluir a ação.',
            ),
          ),
        );
      }
    }
    if (!mounted || !_valid) return;
    gymiauFeedViews.invalidate(_api.cloud, widget.user, _group.id);
    gymiauCommentViews.invalidate(_api.cloud, widget.user);
    await _load();
    if (_tab == 2 && _verified) await _loadMembers();
  }

  void _updateInteractions(String post, Map<String, dynamic> summary) {
    if (!mounted || !_valid || !_verified) return;
    List<Map<String, dynamic>> update(List<Map<String, dynamic>> rows) => [
      for (final row in rows)
        if (row['id'] == post) {...row, 'interactions': summary} else row,
    ];
    gymiauFeedViews.update(
      _api.cloud,
      widget.user,
      _group.id,
      (value) => (group: value.group, rows: update(value.rows)),
    );
    setState(() => _rows = update(_rows));
  }

  Future<void> _openPost(Map<String, dynamic> row) async {
    if (!_verified || !_valid) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GymiauPostDetail(
          api: _api,
          user: widget.user,
          group: _group.id,
          post: row['id'] as String,
          admin: _group.owner,
          onChanged: (summary) =>
              _updateInteractions(row['id'] as String, summary),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: 3,
          child: GymiauBanner(
            api: GymiauBanners(_api.cloud),
            user: widget.user,
            path: _verified ? _group.bannerPath : null,
          ),
        ),
      ),
      const SizedBox(height: 10),
      Text(_group.name, style: Theme.of(context).textTheme.headlineSmall),
      if (_verified)
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            if (_group.memberCount != null)
              Text('${_group.memberCount} participantes'),
            Text(_group.owner ? 'Você: administrador' : 'Você: membro'),
          ],
        ),
      const SizedBox(height: 8),
      TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        onTap: (index) {
          setState(() => _tab = index);
          if (index == 1 &&
              (_ranking == null ||
                  _rankingLoaded == null ||
                  DateTime.now().difference(_rankingLoaded!) >=
                      GymiauViewCache.freshFor)) {
            _loadRanking();
          }
          if (index == 2 && _members == null) _loadMembers();
        },
        tabs: const [
          Tab(text: 'Publicações'),
          Tab(text: 'Classificação'),
          Tab(text: 'Detalhes'),
        ],
      ),
      const SizedBox(height: 12),
      if (_verified && _tab == 0 && _error != null && !_errorFromAppend)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            key: const ValueKey('feed-refresh-warning'),
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.wifi_off_rounded,
                    size: 18,
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy || _membersBusy || _rankingBusy
                        ? null
                        : _errorFromAppend
                        ? () => _load(append: true)
                        : _reloadGroup,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );

  Widget _rankingPlaceholderCard(ColorScheme scheme) {
    final barColor = scheme.surfaceContainerHighest;
    return Card(
      child: ListTile(
        leading: CircleAvatar(backgroundColor: barColor),
        title: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: 0.55,
            child: Container(
              height: 14,
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(7),
              ),
            ),
          ),
        ),
        trailing: Container(
          width: 44,
          height: 16,
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
    );
  }

  Widget _rankingView() {
    final result = _ranking;
    final rows =
        (result?['rows'] as List?)?.cast<Map<String, dynamic>>() ??
        const <Map<String, dynamic>>[];
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Dias ativos', style: theme.titleLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final entry in const {
              'week': 'Semana',
              'month': 'Mês',
              'year': 'Ano',
              'all': 'Geral',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _period == entry.key,
                onSelected: _rankingBusy
                    ? null
                    : (_) => _loadRanking(entry.key),
              ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          '1 dia por participante, mesmo com vários check-ins. Horário de Brasília (UTC−3).',
        ),
        const Text('Registros declarados, não verificados.'),
        if (_rankingBusy) ...[
          const SizedBox(height: 8),
          Semantics(
            label: 'Carregando classificação',
            child: Column(
              key: const ValueKey('ranking-loading-placeholder'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                ExcludeSemantics(
                  child: Column(
                    children: [
                      _rankingPlaceholderCard(scheme),
                      _rankingPlaceholderCard(scheme),
                      _rankingPlaceholderCard(scheme),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_rankingError != null) ...[
          Text(_rankingError!),
          TextButton(
            onPressed: _loadRanking,
            child: const Text('Tentar novamente'),
          ),
        ],
        if (!_rankingBusy && result == null && _rankingError == null)
          TextButton(
            onPressed: _loadRanking,
            child: const Text('Consultar classificação'),
          ),
        if (result != null) ...[
          const SizedBox(height: 8),
          if (rows.isEmpty || rows.every((row) => row['days'] == 0))
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Nenhum check-in registrado neste período.'),
            ),
          for (final row in rows)
            Card(
              color: row['mine'] == true ? scheme.primaryContainer : null,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: scheme.secondaryContainer,
                  foregroundColor: scheme.onSecondaryContainer,
                  child: FittedBox(child: Text('${row['position']}º')),
                ),
                title: Text(row['name'] as String),
                subtitle: row['mine'] == true ? const Text('Você') : null,
                trailing: Text(
                  row['days'] == 1 ? '1 dia' : '${row['days']} dias',
                  style: theme.titleMedium,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _details() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Participantes', style: Theme.of(context).textTheme.titleLarge),
      if (_membersBusy) const LinearProgressIndicator(),
      if (_membersError != null) Text(_membersError!),
      if (!_membersBusy && _members == null)
        TextButton(
          onPressed: _loadMembers,
          child: const Text('Consultar participantes'),
        ),
      for (final member in _members ?? const <Map<String, dynamic>>[])
        ListTile(
          leading: GymiauAvatar(value: member['avatar'] as String?),
          title: Text(member['name'] as String),
          subtitle: Text(member['owner'] == true ? 'Administrador' : 'Membro'),
        ),
      if (widget.onGroupAction != null) ...[
        const Divider(),
        if (_group.owner) ...[
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Alterar capa'),
            onTap: () => _action('banner'),
          ),
          ListTile(
            leading: const Icon(Icons.manage_accounts_outlined),
            title: const Text('Administrar participantes'),
            onTap: () => _action('members'),
          ),
          if (_group.invite != null) ...[
            ListTile(
              leading: const Icon(Icons.link_rounded),
              title: const Text('Copiar link de convite'),
              onTap: () => _action('copy'),
            ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('Renovar link'),
              onTap: () => _action('rotate'),
            ),
          ],
        ],
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Sair do grupo'),
          onTap: () => _action('leave'),
        ),
      ],
    ],
  );

  Widget _status() {
    if (_busy && !_verified) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null && (!_verified || _errorFromAppend)) {
      return Column(
        children: [
          Text(_error!, textAlign: TextAlign.center),
          TextButton(
            onPressed: _verified && _errorFromAppend
                ? () => _load(append: true)
                : _reloadGroup,
            child: const Text('Tentar novamente'),
          ),
        ],
      );
    }
    if (_busy) return const SizedBox.shrink();
    if (_rows.isEmpty && _error == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.photo_library_outlined, size: 44),
            const SizedBox(height: 12),
            const Text(
              'Nenhuma publicação neste grupo ainda.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _compose,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Publicar primeiro treino'),
            ),
          ],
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

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('GymCats'),
        actions: [
          IconButton(
            tooltip: 'Minhas publicações',
            onPressed: _busy || !_valid ? null : _manage,
            icon: const Icon(Icons.photo_library_outlined),
          ),
          IconButton(
            tooltip: 'Atualizar feed',
            onPressed: _busy || !_valid || _membersBusy || _rankingBusy
                ? null
                : _reloadGroup,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      // Keep the inline comment send button clear of the composer FAB.
      floatingActionButton:
          _valid &&
              _verified &&
              _tab == 0 &&
              MediaQuery.viewInsetsOf(context).bottom == 0
          ? FloatingActionButton(
              onPressed: _busy || _rankingBusy || _membersBusy
                  ? null
                  : _compose,
              tooltip: 'Nova publicação',
              child: const Icon(Icons.add_rounded),
            )
          : null,
      body: !_valid
          ? const Center(child: Text('A conta mudou. Volte ao GymCats.'))
          : Padding(
              // Outside the Scrollable: a gesture beginning at the system
              // navigation edge must not start scrolling the feed.
              padding: EdgeInsets.only(
                bottom:
                    !kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.android &&
                        _tab == 0 &&
                        MediaQuery.viewInsetsOf(context).bottom == 0
                    ? MediaQuery.systemGestureInsetsOf(context).bottom
                    : 0,
              ),
              child: RefreshIndicator(
                onRefresh: _reloadGroup,
                child: ListView.builder(
                  key: PageStorageKey((widget.user, _group.id, _tab)),
                  findChildIndexCallback: (key) =>
                      _tab == 0 && _verified ? _postIndices[key] : null,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                  itemCount: _tab == 0 && _verified ? _rows.length + 2 : 2,
                  itemBuilder: (context, position) {
                    if (position == 0) return _header(context);
                    if (!_verified) return _status();
                    if (_tab == 1) return _rankingView();
                    if (_tab == 2) return _details();
                    final index = position - 1;
                    if (index == _rows.length) return _status();
                    final row = _rows[index];
                    return _FeedCard(
                      key: _postKey(row),
                      row: row,
                      user: widget.user,
                      api: _api,
                      group: _group.id,
                      admin: _group.owner,
                      onChanged: (summary) =>
                          _updateInteractions(row['id'] as String, summary),
                      onOpen: () => _openPost(row),
                      onManage: row['mine'] == true ? _manage : null,
                      onModerate: _group.owner && !_busy && _valid
                          ? () => _moderate(row)
                          : null,
                    );
                  },
                ),
              ),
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
    required this.group,
    required this.admin,
    required this.onChanged,
    this.onManage,
    this.onModerate,
    this.onOpen,
    this.detail = false,
  });

  final Map<String, dynamic> row;
  final String user;
  final GymiauPosts api;
  final String group;
  final bool admin;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final VoidCallback? onManage;
  final VoidCallback? onModerate;
  final VoidCallback? onOpen;
  final bool detail;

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
    final path = widget.row['object_path'] as String;
    final api = widget.api;
    final user = widget.user;
    if (widget.detail) {
      _image = api.download(user, path);
      return;
    }
    final key = (widget.group, path);
    final cached = gymiauFeedMedia.peek(api.cloud, user, key);
    _image = cached?.fresh == true
        ? SynchronousFuture(cached!.value)
        : gymiauFeedMedia.read(
            api.cloud,
            user,
            key,
            () => api.download(user, path),
          );
  }

  Widget _media(bool workout, {double? photoCap}) => FutureBuilder<Uint8List>(
    future: _image,
    builder: (context, snapshot) {
      if (widget.api.cloud.userId != widget.user) {
        return const SizedBox.shrink();
      }
      if (snapshot.hasError) {
        return SizedBox(
          height: photoCap,
          child: Center(
            child: TextButton(
              onPressed: () => setState(_download),
              child: const Text('Imagem indisponível. Tentar novamente'),
            ),
          ),
        );
      }
      if (!snapshot.hasData) {
        return photoCap == null
            ? const SizedBox(
                height: 160,
                child: Center(child: CircularProgressIndicator()),
              )
            : _photoLoading(context, photoCap);
      }
      final provider = ResizeImage.resizeIfNeeded(
        workout ? null : 1000,
        null,
        MemoryImage(snapshot.data!),
      );
      final label = workout ? 'Card de treino' : 'Foto de treino';
      return Center(
        heightFactor: photoCap == null ? null : 1,
        child: _postImage(
          provider,
          workout: workout,
          label: label,
          photoCap: photoCap,
          onOpen: () {
            final cloud = widget.api.cloud;
            final user = widget.user;
            if (cloud.userId != user) return;
            final accountRevision = cloud.accountRevision.value;
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => _PostImageViewer(
                  provider: provider,
                  workout: workout,
                  label: label,
                  cloud: cloud,
                  user: user,
                  accountRevision: accountRevision,
                ),
              ),
            );
          },
        ),
      );
    },
  );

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
            trailing: widget.onManage == null && widget.onModerate == null
                ? null
                : PopupMenuButton<String>(
                    onSelected: (action) {
                      if (action == 'manage') {
                        widget.onManage?.call();
                      } else {
                        widget.onModerate?.call();
                      }
                    },
                    itemBuilder: (_) => [
                      if (widget.onManage != null)
                        const PopupMenuItem(
                          value: 'manage',
                          child: Text('Gerenciar minha publicação'),
                        ),
                      if (widget.onModerate != null)
                        const PopupMenuItem(
                          value: 'moderate',
                          child: Text('Remover deste grupo'),
                        ),
                    ],
                  ),
          ),
          if (caption.isNotEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Text(caption)),
          if (workout)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text('Card de treino informado pelo autor'),
            ),
          if (!workout)
            LayoutBuilder(
              builder: (context, constraints) {
                // Photos fill the post. Respect the natural aspect ratio
                // unless it is taller than 3:4, then crop only the excess.
                final height = constraints.maxWidth * 4 / 3;
                return ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: height),
                  child: _media(workout, photoCap: height),
                );
              },
            )
          else if (widget.detail)
            _media(workout)
          else
            LayoutBuilder(
              builder: (context, constraints) => SizedBox(
                height: (constraints.maxWidth * .7).clamp(160.0, 320.0),
                child: _media(workout),
              ),
            ),
          // Older deployments omit this field; keep the existing feed usable.
          if (row['interactions'] case final Map<String, dynamic> summary)
            GymiauInteractionBar(
              key: ValueKey('${widget.group}:${row['id']}'),
              api: widget.api,
              user: widget.user,
              group: widget.group,
              post: row['id'] as String,
              summary: summary,
              admin: widget.admin,
              onChanged: widget.onChanged,
            ),
          if (widget.onOpen != null)
            TextButton.icon(
              onPressed: widget.onOpen,
              icon: const Icon(Icons.open_in_new),
              label: const Text('Ver publicação'),
            ),
        ],
      ),
    );
  }
}

// One quiet placeholder for both downloading and decoding. Its geometry and
// appearance stay the same when the bytes arrive.
Widget _photoLoading(BuildContext context, double height) => SizedBox(
  width: double.infinity,
  height: height,
  child: ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Semantics(
      label: 'Carregando foto de treino',
      child: const Center(child: Icon(Icons.photo_outlined, size: 36)),
    ),
  ),
);

Widget _postImage(
  ImageProvider provider, {
  required bool workout,
  required String label,
  double? photoCap,
  VoidCallback? onOpen,
}) => Image(
  image: provider,
  width: photoCap == null ? null : double.infinity,
  fit: photoCap == null ? BoxFit.contain : BoxFit.cover,
  alignment: Alignment.center,
  semanticLabel: label,
  excludeFromSemantics: onOpen != null,
  errorBuilder: (_, _, _) => SizedBox(
    height: photoCap,
    child: const Center(child: Text('Imagem indisponível. Atualize o feed.')),
  ),
  frameBuilder: (context, child, frame, _) {
    if (frame == null) {
      // Without dimensions in the feed response, keep the capped frame until
      // the first decode. Cached images render immediately at their own ratio.
      return photoCap == null ? child : _photoLoading(context, photoCap);
    }
    final image = onOpen == null
        ? child
        : Semantics(
            label: 'Ampliar ${label.toLowerCase()}',
            button: true,
            onTap: onOpen,
            child: Stack(
              children: [
                child,
                Positioned.fill(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: onOpen,
                      excludeFromSemantics: true,
                      mouseCursor: SystemMouseCursors.zoomIn,
                    ),
                  ),
                ),
              ],
            ),
          );
    return workout
        ? ClipRRect(clipper: const _WorkoutImageCorners(), child: image)
        : image;
  },
);

class _WorkoutImageCorners extends CustomClipper<RRect> {
  const _WorkoutImageCorners();

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
    Offset.zero & size,
    // Match the artwork's 28 dp radius at its original width of 250 dp.
    Radius.circular(size.width * 28 / 250),
  );

  @override
  bool shouldReclip(_WorkoutImageCorners oldClipper) => false;
}

class _PostImageViewer extends StatefulWidget {
  const _PostImageViewer({
    required this.provider,
    required this.workout,
    required this.label,
    required this.cloud,
    required this.user,
    required this.accountRevision,
  });

  final ImageProvider provider;
  final bool workout;
  final String label;
  final MiauCloud cloud;
  final String user;
  final int accountRevision;

  @override
  State<_PostImageViewer> createState() => _PostImageViewerState();
}

class _PostImageViewerState extends State<_PostImageViewer>
    with WidgetsBindingObserver {
  final _viewportKey = GlobalKey();
  final _transform = TransformationController();
  bool _invalidated = false;

  bool get _accountValid =>
      !_invalidated &&
      widget.cloud.userId == widget.user &&
      widget.cloud.accountRevision.value == widget.accountRevision;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.cloud.accountRevision.addListener(_checkAccount);
    _checkAccount();
  }

  // A private image is not eligible again if the user switches away and back.
  void _checkAccount() {
    if (_accountValid || _invalidated || !mounted) return;
    setState(() => _invalidated = true);
    unawaited(widget.provider.evict());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAccount();
  }

  @override
  void dispose() {
    widget.cloud.accountRevision.removeListener(_checkAccount);
    WidgetsBinding.instance.removeObserver(this);
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_accountValid) {
      return const Scaffold(
        body: Center(child: Text('A conta mudou. Volte ao GymCats.')),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            leading: CloseButton(onPressed: () => Navigator.maybePop(context)),
            title: Text(widget.label),
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: InteractiveViewer(
                    key: _viewportKey,
                    transformationController: _transform,
                    minScale: 1,
                    maxScale: 4,
                    trackpadScrollCausesScale: true,
                    child: SizedBox.expand(
                      child: Center(
                        child: _postImage(
                          widget.provider,
                          workout: widget.workout,
                          label: widget.label,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Restaurar zoom',
                      onPressed: () {
                        if (!_accountValid) {
                          _checkAccount();
                          return;
                        }
                        _transform.value = Matrix4.identity();
                      },
                      icon: const Icon(Icons.zoom_out_rounded),
                    ),
                    IconButton(
                      tooltip: 'Ampliar imagem',
                      onPressed: _zoomIn,
                      icon: const Icon(Icons.zoom_in_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _zoomIn() {
    if (!_accountValid) {
      _checkAccount();
      return;
    }
    final viewport =
        _viewportKey.currentContext!.findRenderObject() as RenderBox;
    final center = viewport.size.center(Offset.zero);
    final scale = (_transform.value.getMaxScaleOnAxis() * 2).clamp(1.0, 4.0);
    _transform.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(center.dx * (1 - scale), center.dy * (1 - scale), 0);
  }
}

/// Never render the cached feed row as a new detail view: authorize the
/// individual post against the current group first, even for its author.
class GymiauPostDetail extends StatefulWidget {
  const GymiauPostDetail({
    super.key,
    required this.api,
    required this.user,
    required this.group,
    required this.post,
    required this.admin,
    required this.onChanged,
    this.onOpenGroup,
  });
  final GymiauPosts api;
  final String user, group, post;
  final bool admin;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final VoidCallback? onOpenGroup;
  @override
  State<GymiauPostDetail> createState() => _PostDetailState();
}

class _PostDetailState extends State<GymiauPostDetail> {
  late Future<Map<String, dynamic>> _row;
  @override
  void initState() {
    super.initState();
    widget.api.cloud.accountRevision.addListener(_onAccountChanged);
    _load();
  }

  void _onAccountChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.api.cloud.accountRevision.removeListener(_onAccountChanged);
    super.dispose();
  }

  void _load() {
    _row = GymiauClient(
      widget.api.cloud,
    ).groupView(widget.user, widget.group, post: widget.post);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Publicação')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _row,
      builder: (context, snapshot) {
        if (widget.api.cloud.userId != widget.user) {
          return const Center(child: Text('A conta mudou.'));
        }
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Publicação indisponível.'),
                TextButton(
                  onPressed: () => setState(_load),
                  child: const Text('Tentar novamente'),
                ),
                if (widget.onOpenGroup != null)
                  TextButton(
                    onPressed: widget.onOpenGroup,
                    child: const Text('Abrir grupo'),
                  ),
              ],
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            _FeedCard(
              row: snapshot.data!,
              user: widget.user,
              api: widget.api,
              group: widget.group,
              admin: widget.admin,
              onChanged: widget.onChanged,
              detail: true,
            ),
          ],
        );
      },
    ),
  );
}
