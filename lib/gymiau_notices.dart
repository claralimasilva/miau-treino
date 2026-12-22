import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'cloud_client.dart';

class GymiauNotice {
  const GymiauNotice({
    required this.id,
    required this.kind,
    required this.actor,
    required this.group,
    required this.post,
    required this.createdAt,
    this.caption,
    this.readAt,
  });

  factory GymiauNotice.fromJson(Map<String, dynamic> row) {
    final actor = (row['actor_name'] as String?)?.trim();
    return GymiauNotice(
      id: row['id'] as String,
      kind: row['kind'] as String,
      actor: actor == null || actor.isEmpty ? 'Alguém' : actor,
      group: row['group_id'] as String?,
      post: row['post_id'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String),
      readAt: DateTime.tryParse(row['read_at'] as String? ?? ''),
      caption: (row['caption'] as String?)?.trim(),
    );
  }

  final String id, kind, actor;
  final String? group, post, caption;
  final DateTime createdAt;
  final DateTime? readAt;

  String get title => switch (kind) {
    'comment' => '$actor comentou na sua publicação',
    'reaction' => '$actor reagiu à sua publicação',
    _ => '$actor publicou no grupo',
  };

  IconData get icon => switch (kind) {
    'comment' => Icons.chat_bubble_outline_rounded,
    'reaction' => Icons.favorite_border_rounded,
    _ => Icons.photo_outlined,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'actor_name': actor,
    'group_id': group,
    'post_id': post,
    'caption': caption,
    'created_at': createdAt.toIso8601String(),
    'read_at': readAt?.toIso8601String(),
  };

  GymiauNotice asRead() => GymiauNotice(
    id: id,
    kind: kind,
    actor: actor,
    group: group,
    post: post,
    caption: caption,
    createdAt: createdAt,
    readAt: DateTime.now(),
  );
}

class GymiauNoticeClient {
  const GymiauNoticeClient(this.cloud);
  final MiauCloud cloud;
  static final _pending =
      Expando<
        ({String user, Object? session, Future<List<GymiauNotice>> request})
      >();

  Future<Object?> _request(
    String user,
    String rpc,
    Map<String, Object?> args,
  ) async {
    if (cloud.userId != user) throw const CloudFailure('A conta mudou.');
    final headers = await cloud.headers();
    if (cloud.userId != user) throw const CloudFailure('A conta mudou.');
    final token = headers['Authorization'];
    final response = await cloud.client
        .post(
          Uri.parse('$cloudUrl/rest/v1/rpc/$rpc'),
          headers: headers,
          body: jsonEncode({'p_expected_user': user, ...args}),
        )
        .timeout(const Duration(seconds: 20));
    if (cloud.userId != user ||
        token != 'Bearer ${cloud.session?['access_token']}') {
      throw const CloudFailure('A sessão mudou. Atualize os avisos.');
    }
    if (response.statusCode != 200) {
      throw const CloudFailure('Não foi possível consultar os avisos.');
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<List<GymiauNotice>> list(String user) {
    final pending = _pending[cloud];
    final session = cloud.session;
    if (pending != null &&
        pending.user == user &&
        identical(pending.session, session)) {
      return pending.request;
    }
    late final Future<List<GymiauNotice>> request;
    request = _list(user).whenComplete(() {
      if (identical(_pending[cloud]?.request, request)) _pending[cloud] = null;
    });
    _pending[cloud] = (user: user, session: session, request: request);
    return request;
  }

  Future<List<GymiauNotice>> _list(String user) async {
    final result = await _request(user, 'gymiau_list_notices', {'p_limit': 30});
    if (result is! List) throw const FormatException('Avisos inválidos.');
    return [
      for (final row in result.whereType<Map<String, dynamic>>().take(30))
        if (const {'comment', 'reaction', 'post'}.contains(row['kind']))
          GymiauNotice.fromJson(row),
    ];
  }

  Future<void> setAndroidPush(String user, String device, String? token) async {
    final v = await _request(user, 'gymiau_set_android_push', {
      'p_device': device,
      'p_token': token,
    });
    if (v != true) {
      throw const CloudFailure('Não foi possível configurar o push.');
    }
  }

  /// Resolve a tapped notice by its opaque ID, independently of list paging.
  /// Older servers can still use the current, access-filtered inbox.
  Future<String?> resolveGroup(String user, String id) async {
    try {
      final result = await _request(user, 'gymiau_notice_group', {
        'p_notice_id': id,
      });
      if (result == null || result is String) return result as String?;
      throw const FormatException('Aviso inválido.');
    } catch (_) {
      if (cloud.userId != user) return null;
      return (await list(user)).where((n) => n.id == id).firstOrNull?.group;
    }
  }

  Future<void> markRead(String user, String id) async {
    final result = await _request(user, 'gymiau_read_notice', {
      'p_notice_id': id,
    });
    if (result != true) {
      throw const CloudFailure('Não foi possível marcar o aviso como lido.');
    }
  }
}

class GymiauNoticeBell extends StatefulWidget {
  const GymiauNoticeBell({
    super.key,
    required this.cloud,
    required this.user,
    required this.active,
    required this.refreshVersion,
    required this.openNotice,
    this.onLoaded,
    this.systemControls,
  });

  final MiauCloud cloud;
  final String user;
  final bool active;
  final int refreshVersion;
  final Future<void> Function(BuildContext, GymiauNotice) openNotice;
  final Future<void> Function(
    String user,
    bool Function() isCurrent,
    List<GymiauNotice> items,
  )?
  onLoaded;
  final WidgetBuilder? systemControls;

  @override
  State<GymiauNoticeBell> createState() => _GymiauNoticeBellState();
}

class _GymiauNoticeBellState extends State<GymiauNoticeBell>
    with WidgetsBindingObserver {
  final _changes = ValueNotifier(0);
  List<GymiauNotice>? _items;
  Object? _session;
  Future<void>? _request;
  DateTime? _updated;
  bool _inbox = false;
  bool _opening = false;
  bool _resumed = true;
  bool _failed = false;

  bool get _valid => widget.cloud.userId == widget.user;
  bool get _sameSession => _valid && identical(_session, widget.cloud.session);
  List<GymiauNotice> get _visible =>
      _sameSession ? _items ?? const [] : const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) unawaited(_refresh());
  }

  @override
  void didUpdateWidget(covariant GymiauNoticeBell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active &&
        (!oldWidget.active ||
            widget.refreshVersion != oldWidget.refreshVersion)) {
      unawaited(
        _refresh(force: widget.refreshVersion != oldWidget.refreshVersion),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed && !_resumed && widget.active) unawaited(_refresh());
    _resumed = resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changes.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) _changes.value++;
  }

  Future<void> _refresh({bool force = false}) {
    if (!_valid || _opening) return Future<void>.value();
    final pending = _request;
    if (pending != null) return pending;
    final updated = _updated;
    if (!force &&
        _sameSession &&
        updated != null &&
        DateTime.now().difference(updated) < const Duration(seconds: 45)) {
      return Future<void>.value();
    }
    late final Future<void> request;
    request =
        Future<void>.microtask(() async {
          final cloud = widget.cloud;
          final user = widget.user;
          try {
            final items = await GymiauNoticeClient(cloud).list(user);
            if (!mounted ||
                cloud != widget.cloud ||
                user != widget.user ||
                !_valid) {
              return;
            }
            _items = items;
            _session = cloud.session;
            _updated = DateTime.now();
            _failed = false;
            if (widget.onLoaded case final observe?) {
              unawaited(_observe(observe, user, items));
            }
          } catch (_) {
            if (!mounted) return;
            _failed = true;
          }
        }).whenComplete(() {
          _request = null;
          _changed();
        });
    _request = request;
    // didUpdateWidget and initState may run while ancestors are building.
    scheduleMicrotask(_changed);
    return request;
  }

  Future<void> _observe(
    Future<void> Function(String, bool Function(), List<GymiauNotice>) observe,
    String user,
    List<GymiauNotice> items,
  ) async {
    final session = widget.cloud.session;
    try {
      await observe(
        user,
        () =>
            mounted &&
            _sameSession &&
            _resumed &&
            identical(session, widget.cloud.session),
        items,
      );
    } catch (_) {
      // A local/system notification issue cannot hide the inbox.
    }
  }

  Future<void> _openInbox() async {
    if (_inbox || !_valid) return;
    _inbox = true;
    unawaited(_refresh(force: _items == null || _failed));
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => ValueListenableBuilder<int>(
            valueListenable: _changes,
            builder: (context, _, _) => _buildInbox(context),
          ),
        ),
      );
    } finally {
      _inbox = false;
    }
  }

  Future<void> _open(BuildContext context, GymiauNotice item) async {
    if (_opening || !_sameSession) return;
    _opening = true;
    try {
      final pending = _request;
      if (pending != null) await pending;
      if (!mounted || !context.mounted || !_sameSession) return;
      try {
        if (item.readAt == null) {
          await GymiauNoticeClient(widget.cloud).markRead(widget.user, item.id);
          if (!mounted || !_sameSession) return;
          _items = [
            for (final row in _items ?? <GymiauNotice>[])
              if (row.id == item.id) row.asRead() else row,
          ];
          _changed();
        }
      } catch (_) {
        if (!mounted || !context.mounted || !_sameSession) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível marcar como lido.')),
        );
      }
      if (mounted && context.mounted && _sameSession) {
        await widget.openNotice(context, item);
      }
    } finally {
      _opening = false;
    }
  }

  Widget _buildInbox(BuildContext context) {
    final items = _visible;
    final style = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Avisos do GymCats'),
        actions: [
          IconButton(
            tooltip: 'Atualizar avisos',
            onPressed: _valid && _request == null
                ? () => _refresh(force: true)
                : null,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: !_valid
          ? const Center(child: Text('A conta mudou.'))
          : RefreshIndicator(
              onRefresh: () => _refresh(force: true),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(14),
                children: [
                  if (widget.systemControls case final controls?)
                    controls(context),
                  if (_request != null) const LinearProgressIndicator(),
                  if (_failed)
                    ListTile(
                      title: const Text('Não foi possível carregar os avisos.'),
                      trailing: TextButton(
                        onPressed: _request == null
                            ? () => _refresh(force: true)
                            : null,
                        child: const Text('Tentar novamente'),
                      ),
                    ),
                  if (items.isEmpty && _request == null && !_failed)
                    const ListTile(title: Text('Nenhum aviso por aqui.')),
                  for (final item in items)
                    Card(
                      child: Semantics(
                        label: item.readAt == null ? 'Não lido' : null,
                        child: ListTile(
                          leading: Icon(item.icon),
                          title: Text(
                            item.title,
                            style: item.readAt == null
                                ? const TextStyle(fontWeight: FontWeight.bold)
                                : null,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (item.kind == 'post' &&
                                  (item.caption?.isNotEmpty ?? false))
                                Text(
                                  item.caption!,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              Text(
                                DateFormat(
                                  'dd/MM • HH:mm',
                                ).format(item.createdAt.toLocal()),
                                style: style.bodySmall,
                              ),
                            ],
                          ),
                          trailing: item.readAt == null
                              ? Icon(
                                  Icons.circle,
                                  size: 10,
                                  color: Theme.of(context).colorScheme.primary,
                                )
                              : null,
                          onTap: () => _open(context, item),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: _changes,
    builder: (context, _, _) {
      final count = _visible.where((item) => item.readAt == null).length;
      return IconButton(
        tooltip: 'Avisos do GymCats',
        onPressed: _valid ? _openInbox : null,
        icon: Badge(
          isLabelVisible: count > 0,
          label: Text('$count', semanticsLabel: '$count avisos não lidos'),
          child: const Icon(Icons.notifications_outlined),
        ),
      );
    },
  );
}

/// Native notification opt-in; the inbox itself does not need permission.
class GymiauSystemNoticeSettings extends StatefulWidget {
  const GymiauSystemNoticeSettings({
    super.key,
    required this.isCurrent,
    required this.isEnabled,
    required this.enable,
    required this.disable,
  });

  final bool Function() isCurrent;
  final Future<bool> Function() isEnabled;
  final Future<bool> Function(bool Function() isCurrent) enable;
  final Future<void> Function() disable;

  @override
  State<GymiauSystemNoticeSettings> createState() =>
      _GymiauSystemNoticeSettingsState();
}

class _GymiauSystemNoticeSettingsState
    extends State<GymiauSystemNoticeSettings> {
  bool _enabled = false;
  bool _busy = true;
  String? _error;

  bool get _current => mounted && widget.isCurrent();

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    try {
      final enabled = await widget.isEnabled();
      if (_current) setState(() => _enabled = enabled);
    } catch (_) {
      if (_current) setState(() => _error = 'Preferência indisponível.');
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  Future<void> _change(bool value) async {
    if (_busy || !_current) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (value) {
        final granted = await widget.enable(() => _current);
        if (_current) {
          setState(() {
            _enabled = granted;
            if (!granted) _error = 'Permissão não concedida no Android.';
          });
        }
      } else {
        await widget.disable();
        if (_current) setState(() => _enabled = false);
      }
    } catch (_) {
      if (_current) {
        setState(() => _error = 'Não foi possível mudar a preferência.');
      }
    } finally {
      if (_current) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    return SwitchListTile(
      value: _enabled,
      onChanged: _busy ? null : _change,
      title: const Text('Notificações do Android'),
      subtitle: Text(
        _error ??
            'Receba alertas do GymCats no Android. O sino guarda seus avisos.',
      ),
      secondary: const Icon(Icons.notifications_active_outlined),
    );
  }
}
