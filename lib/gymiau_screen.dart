// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'cloud_panel.dart';
import 'gymiau_client.dart';
import 'gymiau_compose.dart';
import 'gymiau_my_posts.dart';
import 'gymiau_feed.dart';
import 'gymiau_notices.dart';
import 'gymiau_system_notices.dart';
import 'gymiau_web_push.dart';
import 'gymiau_posts.dart';
import 'gymiau_view_cache.dart';
import 'gymiau_avatar.dart';
import 'gymiau_invite.dart';
import 'gymiau_actions.dart';
import 'gymiau_banner.dart';
import 'gymiau_banner_editor.dart';
import 'gymiau_banners.dart';
import 'training_store.dart';

class GymiauScreen extends StatefulWidget {
  const GymiauScreen({
    super.key,
    required this.store,
    this.invite,
    this.onInviteUsed,
    this.active = true,
    this.cloud,
  });
  final TrainingStore store;
  final String? invite;
  final ValueChanged<String>? onInviteUsed;
  final bool active;
  final MiauCloud? cloud;

  @override
  State<GymiauScreen> createState() => _GymiauScreenState();
}

class _GymiauScreenState extends State<GymiauScreen> {
  late final _cloud = widget.cloud ?? trainingCloudClient;
  GymiauState? _data;
  bool _busy = false;
  DateTime? _lastLoaded;
  Map<String, dynamic>? _loadedSession;
  String? _error;
  String? _account;
  String? _pendingInvite;
  bool _openingGroup = false;
  int _noticeRefresh = 0;

  @override
  void initState() {
    super.initState();
    _pendingInvite = widget.invite;
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant GymiauScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.invite != oldWidget.invite && widget.invite != null) {
      _pendingInvite = widget.invite;
    }
    if (widget.active && !oldWidget.active) {
      // Revalidate after switching tabs, without replacing the existing list.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.active) _refreshIfNeeded();
      });
    }
  }

  Future<void> _refreshIfNeeded() async {
    if (_busy) return;
    final last = _lastLoaded;
    if (_data == null ||
        _account != _cloud.userId ||
        !identical(_loadedSession, _cloud.session) ||
        last == null ||
        DateTime.now().difference(last) >= const Duration(minutes: 5)) {
      await _load();
    }
  }

  Future<void> _load([
    String operation = 'list',
    Map<String, Object> payload = const {},
  ]) async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var acquired = false;
    try {
      if (trainingCloudBusy) {
        throw const CloudFailure('Conta ocupada. Tente novamente.');
      }
      trainingCloudBusy = true;
      acquired = true;
      await _cloud.readSession();
      final user = _cloud.userId;
      if (_account != user) {
        _account = user;
        _data = null;
        _lastLoaded = null;
        _loadedSession = null;
      }
      if (user == null) return;
      final data = await GymiauClient(_cloud).load(user, operation, payload);
      if (operation != 'list') {
        gymiauFeedViews.invalidate(_cloud, user);
        gymiauFeedMedia.invalidate(_cloud, user);
        gymiauCommentViews.invalidate(_cloud, user);
      }
      if (mounted && _cloud.userId == user) {
        _data = data;
        _lastLoaded = DateTime.now();
        _loadedSession = _cloud.session;
      }
    } catch (error) {
      _error = error is CloudFailure
          ? error.message
          : 'Não foi possível acessar o GymCats. Tente novamente.';
      if (_account != _cloud.userId) {
        _account = _cloud.userId;
        _data = null;
        _lastLoaded = null;
        _loadedSession = null;
      }
    } finally {
      if (acquired) trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _ask(
    String title,
    String label, {
    String initial = '',
    int? maxLength,
  }) async {
    var value = initial;
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: TextFormField(
          initialValue: initial,
          maxLength: maxLength,
          autofocus: true,
          decoration: InputDecoration(labelText: label),
          onChanged: (text) => value = text,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, value.trim()),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
  }

  Future<void> _editName() async {
    final name = await _ask(
      'Seu nome no GymCats',
      'Nome de exibição',
      initial: _data?.name ?? widget.store.userName ?? '',
      maxLength: 60,
    );
    if (!mounted || name == null || name.isEmpty) return;
    await _load('profile', {'name': name});
  }

  Future<void> _changeAvatar() async {
    final user = _account;
    if (_busy || user == null || _data?.name == null) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Foto de perfil'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'camera'),
            child: const ListTile(
              leading: Icon(Icons.camera_alt_outlined),
              title: Text('Tirar foto'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'pick'),
            child: const ListTile(
              leading: Icon(Icons.photo_library_outlined),
              title: Text('Escolher da galeria'),
            ),
          ),
          if (_data?.avatar != null)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'remove'),
              child: const Text('Remover foto'),
            ),
        ],
      ),
    );
    if (!mounted || _cloud.userId != user || action == null) return;
    try {
      if (action == 'remove') {
        await _load('avatar');
      } else {
        final rgba = await pickGymiauAvatar(
          context,
          camera: action == 'camera',
        );
        if (mounted && _cloud.userId == user && rgba != null) {
          await _load('avatar', {'rgba': rgba});
        }
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is FormatException
              ? error.message
              : 'Não foi possível carregar a foto. Use JPG ou PNG de até 8 MB.',
        );
      }
    }
  }

  Future<void> _create() async {
    final name = await _ask('Criar grupo', 'Nome do grupo', maxLength: 80);
    if (!mounted || name == null || name.isEmpty) return;
    await _load('create', {'name': name, 'id': GymiauClient.newGroupId()});
  }

  Future<void> _join() async {
    final value = await _ask(
      'Entrar em um grupo',
      'Link ou código de convite',
      initial: _pendingInvite ?? '',
    );
    if (!mounted || value == null) return;
    final code = GymiauInvite.parse(value);
    if (code == null) {
      setState(() => _error = 'Link ou código de convite inválido.');
      return;
    }
    await _load('join', {'code': code});
    if (mounted && _error == null) {
      setState(() => _pendingInvite = null);
      widget.onInviteUsed?.call(code);
    }
  }

  Future<void> _accountPage() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Conta Miau')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              CloudPanel(
                store: widget.store,
                onRestored: () async {},
                authOnly: true,
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) await _refreshIfNeeded();
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _members(GymiauGroup group) async {
    final user = _account;
    if (user == null || trainingCloudBusy) return;
    setState(() => _busy = true);
    trainingCloudBusy = true;
    List<dynamic>? members;
    try {
      final data = await GymiauClient(
        _cloud,
      ).request(user, 'members', {'id': group.id});
      members = data['members'] as List;
    } catch (error) {
      _error = error is CloudFailure
          ? error.message
          : 'Não foi possível consultar os participantes.';
    } finally {
      trainingCloudBusy = false;
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || members == null || _cloud.userId != user) return;
    final action = await showDialog<(String, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(group.name),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Participantes'),
            for (final row in members!)
              ListTile(
                leading: GymiauAvatar(value: row['avatar'] as String?),
                title: Text(row['name'] as String),
                subtitle: row['owner'] == true
                    ? const Text('Administrador')
                    : null,
                trailing: group.owner && row['owner'] != true
                    ? PopupMenuButton<String>(
                        tooltip: 'Administrar participante',
                        onSelected: (operation) => Navigator.pop(context, (
                          operation,
                          row['id'] as String,
                        )),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'transfer',
                            child: Text('Transferir administração'),
                          ),
                          PopupMenuItem(
                            value: 'remove',
                            child: Text('Remover participante'),
                          ),
                        ],
                      )
                    : null,
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
    if (action == null || !mounted || _cloud.userId != user) return;
    final (operation, target) = action;
    final transfer = operation == 'transfer';
    final confirmed = await _confirm(
      transfer ? 'Transferir administração?' : 'Remover participante?',
      transfer
          ? 'A outra pessoa passará a administrar o grupo. O convite será renovado.'
          : 'A pessoa perderá o acesso ao grupo e o convite anterior será invalidado.',
    );
    if (confirmed && mounted && _cloud.userId == user) {
      await _load(operation, {'id': group.id, 'user': target});
    }
  }

  Future<void> _openGroup(GymiauGroup group) async {
    final user = _account;
    if (_openingGroup || user == null || _cloud.userId != user) return;
    _openingGroup = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => GymiauFeed(
            user: user,
            group: group,
            onGroupAction: (current, action) async {
              if (!mounted || _account != user || _cloud.userId != user) {
                throw const CloudFailure('A conta mudou.');
              }
              setState(() => _error = null);
              await _groupAction(current, action);
              if (_error case final message?) throw CloudFailure(message);
            },
          ),
        ),
      );
    } finally {
      _openingGroup = false;
      if (mounted && !_busy) await _load();
    }
  }

  Future<void> _editBanner(GymiauGroup group) async {
    final user = _account;
    if (user == null || !group.owner || _busy || _cloud.userId != user) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Capa do grupo'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'camera'),
            child: const ListTile(
              leading: Icon(Icons.camera_alt_outlined),
              title: Text('Tirar foto'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'gallery'),
            child: const ListTile(
              leading: Icon(Icons.photo_library_outlined),
              title: Text('Escolher da galeria'),
            ),
          ),
          if (group.bannerPath != null)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'remove'),
              child: const Text('Remover capa'),
            ),
        ],
      ),
    );
    if (action == null || !mounted || _cloud.userId != user) return;
    try {
      final bytes = action == 'remove'
          ? null
          : await pickGymiauBanner(context, camera: action == 'camera');
      if (!mounted ||
          _cloud.userId != user ||
          (action != 'remove' && bytes == null)) {
        return;
      }
      if (trainingCloudBusy) {
        throw const CloudFailure('Conta ocupada. Tente novamente.');
      }
      trainingCloudBusy = true;
      setState(() => _busy = true);
      try {
        final api = GymiauBanners(_cloud);
        if (action == 'remove') {
          await api.remove(user, group.id);
        } else {
          await api.replace(user, group.id, bytes!);
        }
      } finally {
        trainingCloudBusy = false;
        if (mounted) setState(() => _busy = false);
      }
      if (mounted && _cloud.userId == user) await _load();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is CloudFailure
              ? error.message
              : error is FormatException
              ? error.message
              : 'Não foi possível preparar a capa. Use JPG ou PNG de até 8 MB.',
        );
      }
    }
  }

  Future<void> _groupAction(GymiauGroup group, String action) async {
    if (action == 'banner') {
      await _editBanner(group);
      return;
    }
    if (action == 'members') {
      await _members(group);
    } else if (action == 'copy') {
      final invite = group.invite;
      if (invite == null) return;
      await Clipboard.setData(
        ClipboardData(text: GymiauInvite.link(invite).toString()),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Link de convite copiado.')),
        );
      }
    } else if (action == 'rotate') {
      if (await _confirm(
        'Renovar convite?',
        'O link anterior será invalidado.',
      )) {
        if (mounted) await _load('rotate', {'id': group.id});
      }
    } else if (action == 'leave') {
      if (await _confirm(
        'Sair do grupo?',
        group.owner
            ? 'Transfira a administração a outro participante antes de sair. Se o grupo estiver vazio, ele será excluído.'
            : 'Você perderá o acesso ao grupo.',
      )) {
        if (mounted) await _load('leave', {'id': group.id});
      }
    }
  }

  Future<void> _refreshScreen() async {
    if (mounted) setState(() => _noticeRefresh++);
    await _load();
  }

  Future<void> _openNotice(BuildContext from, GymiauNotice notice) async {
    final user = _cloud.userId;
    if (!mounted || !from.mounted || user == null || user != _account) return;
    final id = notice.group;
    if (id == null || id.isEmpty) {
      ScaffoldMessenger.of(from).showSnackBar(
        const SnackBar(content: Text('Publicação e grupo indisponíveis.')),
      );
      return;
    }
    final group =
        _data?.groups.where((group) => group.id == id).firstOrNull ??
        GymiauGroup(id: id, name: 'Grupo do GymCats', owner: false);
    Future<void> openGroup(BuildContext context) async {
      if (!context.mounted || _cloud.userId != user) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => GymiauFeed(user: user, group: group, cloud: _cloud),
        ),
      );
    }

    final post = notice.post;
    if (post == null || post.isEmpty) {
      await openGroup(from);
      return;
    }
    await Navigator.of(from).push(
      MaterialPageRoute<void>(
        builder: (context) => GymiauPostDetail(
          api: GymiauPosts(_cloud),
          user: user,
          group: group.id,
          post: post,
          admin: group.owner,
          onChanged: (summary) {
            gymiauFeedViews.invalidate(_cloud, user, group.id);
            gymiauFeedMedia.invalidate(_cloud, user);
          },
          onOpenGroup: () => openGroup(context),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _cloud.userId;
    final data = _account == user ? _data : null;
    return RefreshIndicator(
      onRefresh: _refreshScreen,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'GymCats',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              if (user != null && _account == user)
                GymiauNoticeBell(
                  key: ValueKey((_cloud, user)),
                  cloud: _cloud,
                  user: user,
                  active: widget.active,
                  refreshVersion: _noticeRefresh,
                  openNotice: _openNotice,
                  systemControls: gymiauSystemNotices.supported
                      ? (_) => GymiauSystemNoticeSettings(
                          isCurrent: () => mounted && _cloud.userId == user,
                          isEnabled: () => gymiauSystemNotices.isEnabled(user),
                          enable: (isCurrent) => gymiauSystemNotices.enable(
                            user,
                            isCurrent: isCurrent,
                          ),
                          disable: () => gymiauSystemNotices.disable(
                            user,
                            unregister: (device) => GymiauNoticeClient(
                              _cloud,
                            ).setAndroidPush(user, device, null),
                          ),
                        )
                      : kIsWeb
                      ? (_) => GymiauWebPushSettings(user: user)
                      : null,
                ),
              IconButton(
                tooltip: 'Atualizar GymCats',
                onPressed: _busy ? null : _refreshScreen,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const Text('Treine junto, mesmo de longe.'),
          const SizedBox(height: 16),
          if (_busy && data == null) const LinearProgressIndicator(),
          if (_error case final message?)
            Card(
              child: ListTile(
                title: Text(message),
                trailing: TextButton(
                  onPressed: _busy ? null : () => _load(),
                  child: const Text('Atualizar'),
                ),
              ),
            ),
          if (!_busy && _cloud.userId == null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const Text(
                      'Entre com a Conta Miau para participar de grupos.',
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _accountPage,
                      child: const Text('Entrar ou criar conta'),
                    ),
                  ],
                ),
              ),
            )
          else if (data != null && _account == _cloud.userId) ...[
            ListTile(
              leading: Semantics(
                button: true,
                enabled: !_busy && data.name != null,
                label: 'Alterar foto de perfil',
                child: Tooltip(
                  message: 'Alterar foto de perfil',
                  child: InkResponse(
                    radius: 26,
                    onTap: _busy || data.name == null ? null : _changeAvatar,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          GymiauAvatar(value: data.avatar),
                          if (data.name != null)
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary,
                                  shape: BoxShape.circle,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.camera_alt_outlined,
                                    size: 12,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onPrimary,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              title: Text(data.name ?? 'Escolha seu nome'),
              trailing: IconButton(
                tooltip: 'Editar nome',
                onPressed: _busy ? null : _editName,
                icon: const Icon(Icons.edit_outlined),
              ),
            ),
            if (data.name == null)
              FilledButton(
                onPressed: _busy ? null : _editName,
                child: const Text('Definir nome'),
              )
            else ...[
              GymiauActions(
                onCreate: _busy ? null : _create,
                onJoin: _busy ? null : _join,
                onPublish: _busy || data.groups.isEmpty
                    ? null
                    : () => showGymiauComposer(context),
                onMine: _busy
                    ? null
                    : () {
                        final user = _account;
                        if (user == null || _cloud.userId != user) return;
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => GymiauMyPosts(user: user),
                          ),
                        );
                      },
              ),
              if (_pendingInvite != null)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Convite recebido. Toque em Entrar por convite para confirmar.',
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                'Meus grupos',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (data.groups.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Você ainda não participa de nenhum grupo.'),
                ),
              for (final group in data.groups)
                Card(
                  key: ValueKey((_account, group.id)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openGroup(group),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              width: 76,
                              height: 52,
                              child: GymiauBanner(
                                api: GymiauBanners(_cloud),
                                user: _account!,
                                path: group.bannerPath,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  group.name,
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                Text(
                                  group.owner
                                      ? 'Administrador'
                                      : 'Participante',
                                ),
                                const Text('Ver publicações'),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded),
                          PopupMenuButton<String>(
                            enabled: !_busy,
                            onSelected: (action) => _groupAction(group, action),
                            itemBuilder: (_) => [
                              if (group.owner)
                                const PopupMenuItem(
                                  value: 'banner',
                                  child: Text('Alterar capa'),
                                ),
                              const PopupMenuItem(
                                value: 'members',
                                child: Text('Participantes'),
                              ),
                              if (group.invite != null) ...[
                                const PopupMenuItem(
                                  value: 'copy',
                                  child: Text('Copiar link de convite'),
                                ),
                                const PopupMenuItem(
                                  value: 'rotate',
                                  child: Text('Renovar link'),
                                ),
                              ],
                              const PopupMenuItem(
                                value: 'leave',
                                child: Text('Sair do grupo'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }
}
