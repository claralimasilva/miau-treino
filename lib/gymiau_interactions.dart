// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'cloud_client.dart';
import 'gymiau_avatar.dart';
import 'gymiau_client.dart';
import 'gymiau_posts.dart';
import 'gymiau_view_cache.dart';
import 'gymiau_reaction_list.dart';

const gymiauReactions = <String, String>{
  'like': 'Curtir',
  'love': 'Amar',
  'strength': 'Força',
  'celebrate': 'Comemorar',
  'funny': 'Divertido',
  'impressed': 'Impressionado',
};

class _ReactionArt extends StatelessWidget {
  const _ReactionArt(this.reaction, {required this.size});

  final String reaction;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/gymiau-reactions/$reaction.png',
    width: size,
    height: size,
    fit: BoxFit.contain,
    // The choice label or summary tooltip already names the reaction.
    excludeFromSemantics: true,
  );
}

class GymiauInteractionBar extends StatefulWidget {
  const GymiauInteractionBar({
    super.key,
    required this.api,
    required this.user,
    required this.group,
    required this.post,
    required this.summary,
    required this.admin,
    required this.onChanged,
  });

  final GymiauPosts api;
  final String user, group, post;
  final Map<String, dynamic> summary;
  final bool admin;
  final ValueChanged<Map<String, dynamic>> onChanged;

  @override
  State<GymiauInteractionBar> createState() => _GymiauInteractionBarState();
}

class _GymiauInteractionBarState extends State<GymiauInteractionBar> {
  final _reactionAnchor = GlobalKey();
  final _quickComment = TextEditingController();
  String? _quickDraftId;
  String? _quickDraftText;
  int _interactionScope = 0;
  late Map<String, dynamic> _summary = widget.summary;
  bool _busy = false;
  bool _previewDenied = false;
  List<Map<String, dynamic>>? _legacyRecent;
  int _previewRequest = 0;

  @override
  void initState() {
    super.initState();
    _loadLegacyPreview();
  }

  int get _commentCount => (_summary['comment_count'] as num?)?.toInt() ?? 0;

  Future<void> _loadLegacyPreview() async {
    final request = ++_previewRequest;
    if (!_valid ||
        _previewDenied ||
        _commentCount <= 0 ||
        _summary['recent_comments'] is List) {
      return;
    }
    try {
      final rows = await widget.api.recentComments(
        widget.user,
        widget.group,
        widget.post,
      );
      if (!mounted || request != _previewRequest || !_valid || _previewDenied) {
        return;
      }
      setState(() => _legacyRecent = rows);
    } catch (error) {
      if (!mounted || request != _previewRequest || !_valid) return;
      if (error is CloudFailure && error.code == 'gymiau_interaction_denied') {
        _hideRecentComments();
      }
      // Transient failure leaves the counter and full comments entry intact.
    }
  }

  bool get _valid => widget.api.cloud.userId == widget.user;

  @override
  void didUpdateWidget(covariant GymiauInteractionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.user != oldWidget.user ||
        widget.group != oldWidget.group ||
        widget.post != oldWidget.post ||
        !identical(widget.api, oldWidget.api)) {
      _interactionScope++;
      _quickComment.clear();
      _quickDraftId = null;
      _quickDraftText = null;
      _busy = false;
      _previewDenied = false;
      _summary = widget.summary;
      _legacyRecent = null;
      _loadLegacyPreview();
      return;
    }
    if (!_busy &&
        !identical(widget.summary, oldWidget.summary) &&
        !identical(widget.summary, _summary)) {
      final count = _commentCount;
      final wasNative = _summary['recent_comments'] is List;
      _summary = widget.summary;
      if (_summary['recent_comments'] is! List ||
          _commentCount != count ||
          !wasNative) {
        _legacyRecent = null;
        _loadLegacyPreview();
      }
    }
  }

  @override
  void dispose() {
    _quickComment.dispose();
    super.dispose();
  }

  bool get _canSendQuickComment {
    final body = _quickComment.text.trim();
    return !_busy && _valid && body.isNotEmpty && body.runes.length <= 500;
  }

  Future<void> _sendQuickComment() async {
    if (!_canSendQuickComment) return;
    final body = _quickComment.text.trim();
    final scope = _interactionScope;
    final owner = widget;
    if (_quickDraftId == null || _quickDraftText != body) {
      _quickDraftId = GymiauClient.newGroupId();
      _quickDraftText = body;
    }
    setState(() => _busy = true);
    try {
      final result = await widget.api.interaction(
        widget.user,
        widget.group,
        widget.post,
        'comment',
        {'id': _quickDraftId!, 'body': body},
      );
      gymiauCommentViews.invalidate(owner.api.cloud, owner.user, (
        owner.group,
        owner.post,
      ));
      if (!mounted || scope != _interactionScope || !_valid) return;
      _quickComment.clear();
      _quickDraftId = null;
      _quickDraftText = null;
      _apply(result, commentsChanged: true);
    } catch (error) {
      if (!mounted || scope != _interactionScope || !_valid) return;
      final denied =
          error is CloudFailure && error.code == 'gymiau_interaction_denied';
      if (denied) {
        _quickComment.clear();
        _quickDraftId = null;
        _quickDraftText = null;
        _hideRecentComments();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            denied
                ? 'Publicação indisponível. Atualize o feed.'
                : 'Não foi possível enviar o comentário. Tente novamente.',
          ),
        ),
      );
    } finally {
      if (mounted && scope == _interactionScope) {
        setState(() {
          _busy = false;
          if (!_valid) {
            _quickComment.clear();
            _quickDraftId = null;
            _quickDraftText = null;
          }
        });
      }
    }
  }

  Map<String, int> get _counts => {
    for (final entry in (_summary['reactions'] as Map? ?? {}).entries)
      if (entry.key is String && entry.value is num)
        entry.key as String: (entry.value as num).toInt(),
  };

  String? get _mine => _summary['my_reaction'] as String?;

  void _apply(
    Map<String, dynamic> value, {
    bool commentsChanged = false,
    bool deferLegacyPreview = false,
    List<Map<String, dynamic>>? latestLegacyComments,
  }) {
    if (!mounted || !_valid) return;
    final previousCount = _commentCount;
    final recent = value['recent_comments'] ?? _summary['recent_comments'];
    final summary = <String, dynamic>{
      'reactions': value['reactions'],
      'my_reaction': value['my_reaction'],
      'comment_count': value['comment_count'],
      if (_previewDenied)
        'recent_comments': const []
      else if (recent is List)
        'recent_comments': recent,
    };
    setState(() {
      _summary = summary;
      if (_commentCount <= 0) {
        _legacyRecent = null;
      } else if (latestLegacyComments != null) {
        _legacyRecent = latestLegacyComments;
      }
    });
    if (latestLegacyComments != null || deferLegacyPreview) {
      _previewRequest++;
    } else if (commentsChanged ||
        previousCount != _commentCount ||
        recent is List) {
      _loadLegacyPreview();
    }
    widget.onChanged(summary);
  }

  void _hideRecentComments() {
    if (!mounted || !_valid || _previewDenied) return;
    final summary = <String, dynamic>{..._summary, 'recent_comments': const []};
    setState(() {
      _previewDenied = true;
      _legacyRecent = null;
      _previewRequest++;
      _summary = summary;
    });
    widget.onChanged(summary);
  }

  List<(String, String, String, String?)> get _recentComments {
    if (_previewDenied || _commentCount <= 0) return const [];
    final rows = _summary['recent_comments'] ?? _legacyRecent;
    if (rows is! List) return const [];
    final seen = <String>{};
    return [
      for (final row in rows)
        if (row case {
          'id': final String id,
          'body': final String body,
          'author_name': final String author,
        } when id.isNotEmpty && body.trim().isNotEmpty && seen.add(id))
          (
            id,
            author.trim().isEmpty ? 'Membro' : author.trim(),
            body.trim(),
            _gymiauCommentTime(row['created_at']),
          ),
    ].take(3).toList();
  }

  Future<void> _react(String? reaction) async {
    if (_busy || !_valid) return;
    final scope = _interactionScope;
    final previous = _summary;
    final counts = _counts;
    final mine = _mine;
    if (mine != null) {
      final count = (counts[mine] ?? 0) - 1;
      if (count <= 0) {
        counts.remove(mine);
      } else {
        counts[mine] = count;
      }
    }
    if (reaction != null) counts[reaction] = (counts[reaction] ?? 0) + 1;
    setState(() {
      _busy = true;
      _summary = {...previous, 'reactions': counts, 'my_reaction': reaction};
    });
    try {
      final result = await widget.api.interaction(
        widget.user,
        widget.group,
        widget.post,
        'react',
        {'reaction': reaction},
      );
      if (scope == _interactionScope) _apply(result);
    } catch (error) {
      if (!mounted || scope != _interactionScope || !_valid) return;
      setState(() => _summary = previous);
      if (error is CloudFailure && error.code == 'gymiau_interaction_denied') {
        _hideRecentComments();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível reagir. Tente novamente.'),
        ),
      );
    } finally {
      if (mounted && scope == _interactionScope) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _choose() async {
    if (_busy || !_valid) return;
    final scope = _interactionScope;
    final button = _reactionAnchor.currentContext?.findRenderObject();
    final overlay = Navigator.of(
      context,
      rootNavigator: true,
    ).overlay?.context.findRenderObject();
    final anchor = button is RenderBox && overlay is RenderBox
        ? button.localToGlobal(Offset.zero, ancestor: overlay) & button.size
        : Rect.zero;
    final reaction = await showDialog<String>(
      context: context,
      animationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      useSafeArea: false,
      builder: (context) => CustomSingleChildLayout(
        delegate: _ReactionOverlayLayout(
          anchor,
          MediaQuery.paddingOf(context),
          MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(22),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Reagir',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final (index, entry)
                          in gymiauReactions.entries.indexed)
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.0, end: 1.0),
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 350),
                          curve: Interval(
                            index * .09,
                            1,
                            curve: Curves.easeOutBack,
                          ),
                          builder: (context, scale, child) => Transform.scale(
                            scale: scale.clamp(0.0, 1.15).toDouble(),
                            child: child,
                          ),
                          child: _ReactionChoice(
                            reaction: entry.key,
                            label: entry.value,
                            selected: _mine == entry.key,
                            onTap: () => Navigator.pop(context, entry.key),
                          ),
                        ),
                    ],
                  ),
                  if (_mine != null)
                    TextButton(
                      onPressed: () => Navigator.pop(context, 'remove'),
                      child: const Text('Remover reação'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || scope != _interactionScope || reaction == null || !_valid) {
      return;
    }
    await _react(reaction == 'remove' || reaction == _mine ? null : reaction);
  }

  Future<void> _showReactionList() async {
    if (_busy || !_valid) return;
    final opened = widget;
    final scope = _interactionScope;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => GymiauReactionList(
        api: opened.api,
        user: opened.user,
        group: opened.group,
        post: opened.post,
        counts: _counts,
        onAccessDenied: () {
          if (scope == _interactionScope) _hideRecentComments();
        },
      ),
    );
  }

  Future<void> _comments() async {
    if (_busy || !_valid) return;
    final scope = _interactionScope;
    final opened = widget;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => GymiauComments(
        api: opened.api,
        user: opened.user,
        group: opened.group,
        post: opened.post,
        admin: opened.admin,
        onChanged:
            (result, {latestLegacyComments, deferLegacyPreview = false}) {
              if (scope == _interactionScope) {
                _apply(
                  result,
                  commentsChanged: !result.containsKey('comments'),
                  latestLegacyComments: latestLegacyComments,
                  deferLegacyPreview: deferLegacyPreview,
                );
              }
            },
        onAccessDenied: () {
          if (scope == _interactionScope) _hideRecentComments();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_valid) return const SizedBox.shrink();
    final counts = _counts;
    final mine = _mine;
    final total = counts.values.fold<int>(0, (sum, value) => sum + value);
    final recent = _recentComments;
    final count = _commentCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final entry in gymiauReactions.entries)
                if ((counts[entry.key] ?? 0) > 0)
                  Tooltip(
                    message: entry.value,
                    child: _ReactionArt(entry.key, size: 22),
                  ),
              TextButton(
                onPressed: _busy ? null : _showReactionList,
                child: Text(total == 1 ? '1 reação' : '$total reações'),
              ),
              TextButton(
                onPressed: _busy ? null : _comments,
                child: Text(count == 1 ? '1 comentário' : '$count comentários'),
              ),
            ],
          ),
          const Divider(),
          Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                selected: mine != null,
                child: TextButton.icon(
                  key: _reactionAnchor,
                  style: mine == null
                      ? null
                      : TextButton.styleFrom(
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.secondaryContainer,
                          foregroundColor: Theme.of(
                            context,
                          ).colorScheme.onSecondaryContainer,
                        ),
                  onPressed: _busy
                      ? null
                      : () => _react(mine == null ? 'like' : null),
                  onLongPress: _busy ? null : _choose,
                  icon: mine != null && gymiauReactions.containsKey(mine)
                      ? _ReactionArt(mine, size: 24)
                      : const Icon(Icons.thumb_up_outlined),
                  label: Text(
                    gymiauReactions[mine] ?? gymiauReactions['like']!,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Escolher reação',
                onPressed: _busy ? null : _choose,
                icon: const Icon(Icons.expand_more_rounded),
              ),
              TextButton.icon(
                onPressed: _busy ? null : _comments,
                icon: const Icon(Icons.chat_bubble_outline_rounded),
                label: const Text('Comentar'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('gymiau-quick-comment'),
                  controller: _quickComment,
                  enabled: !_busy,
                  maxLines: 1,
                  maxLength: 500,
                  textInputAction: TextInputAction.send,
                  style: Theme.of(context).textTheme.bodyMedium,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _sendQuickComment(),
                  decoration: InputDecoration(
                    hintText: 'Digite seu comentário...',
                    hintStyle: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                    ),
                    isDense: true,
                    counterText: '',
                    filled: true,
                    fillColor: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerLow,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Enviar comentário rápido',
                icon: const Icon(Icons.send_rounded, size: 19),
                onPressed: _canSendQuickComment ? _sendQuickComment : null,
              ),
            ],
          ),
          for (final (id, author, body, time) in recent)
            _GymiauCommentPreview(
              key: ValueKey((widget.user, widget.group, widget.post, id)),
              author: author,
              body: body,
              time: time,
            ),
        ],
      ),
    );
  }
}

// Formato numérico pt-BR, sem depender da inicialização de dados de locale.
String? _gymiauCommentTime(Object? timestamp) {
  if (timestamp is! String) return null;
  final date = DateTime.tryParse(timestamp)?.toLocal();
  if (date == null) return null;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} '
      '${two(date.hour)}:${two(date.minute)}';
}

class _GymiauCommentPreview extends StatefulWidget {
  const _GymiauCommentPreview({
    super.key,
    required this.author,
    required this.body,
    required this.time,
  });

  final String author, body;
  final String? time;

  @override
  State<_GymiauCommentPreview> createState() => _GymiauCommentPreviewState();
}

class _GymiauCommentPreviewState extends State<_GymiauCommentPreview> {
  static const _previewLines = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(Theme.of(context).textTheme.bodyMedium);
    final span = TextSpan(text: widget.body, style: style);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.author, style: Theme.of(context).textTheme.labelLarge),
          if (widget.time case final String time)
            Text(
              time,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 2),
          LayoutBuilder(
            builder: (context, constraints) {
              final painter = TextPainter(
                text: span,
                textDirection: direction,
                textScaler: scaler,
                locale: locale,
                maxLines: _previewLines,
                ellipsis: '…',
              )..layout(maxWidth: constraints.maxWidth);
              final overflows = painter.didExceedMaxLines;
              painter.dispose();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.body,
                    style: style,
                    locale: locale,
                    textScaler: scaler,
                    maxLines: overflows && !_expanded ? _previewLines : null,
                    overflow: overflows && !_expanded
                        ? TextOverflow.ellipsis
                        : TextOverflow.visible,
                  ),
                  if (overflows)
                    TextButton(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      child: Text(
                        _expanded ? 'Recolher' : 'Ver mais',
                        semanticsLabel: _expanded
                            ? 'Recolher comentário de ${widget.author}'
                            : 'Ver mais do comentário de ${widget.author}',
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ReactionOverlayLayout extends SingleChildLayoutDelegate {
  const _ReactionOverlayLayout(this.anchor, this.safe, this.keyboard);
  final Rect anchor;
  final EdgeInsets safe;
  final double keyboard;

  @override
  BoxConstraints getConstraintsForChild(
    BoxConstraints constraints,
  ) => BoxConstraints(
    maxWidth: (constraints.maxWidth - safe.horizontal - 24).clamp(0.0, 380.0),
    maxHeight: (constraints.maxHeight - safe.top - safe.bottom - keyboard - 24)
        .clamp(0.0, constraints.maxHeight),
  );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = safe.left + 12;
    final top = safe.top + 12;
    final right = size.width - safe.right - 12 - childSize.width;
    final bottom = size.height - safe.bottom - keyboard - 12 - childSize.height;
    final above = anchor.top - 8 - childSize.height;
    final dy = above >= top ? above : anchor.bottom + 8;
    return Offset(
      (anchor.center.dx - childSize.width / 2).clamp(
        left,
        right < left ? left : right,
      ),
      dy.clamp(top, bottom < top ? top : bottom),
    );
  }

  @override
  bool shouldRelayout(_ReactionOverlayLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      safe != oldDelegate.safe ||
      keyboard != oldDelegate.keyboard;
}

class _ReactionChoice extends StatefulWidget {
  const _ReactionChoice({
    required this.reaction,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String reaction;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ReactionChoice> createState() => _ReactionChoiceState();
}

class _ReactionChoiceState extends State<_ReactionChoice> {
  bool _hovered = false;
  late final _focus = FocusNode()..addListener(_focusChanged);

  void _focusChanged() => setState(() {});

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered || _focus.hasFocus ? 1.08 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 120),
        child: ChoiceChip(
          avatar: _ReactionArt(widget.reaction, size: 24),
          label: Text(widget.label),
          selected: widget.selected,
          focusNode: _focus,
          onSelected: (_) => widget.onTap(),
        ),
      ),
    );
  }
}

class GymiauComments extends StatefulWidget {
  const GymiauComments({
    super.key,
    required this.api,
    required this.user,
    required this.group,
    required this.post,
    required this.admin,
    required this.onChanged,
    this.onAccessDenied,
  });

  final GymiauPosts api;
  final String user, group, post;
  final bool admin;
  final VoidCallback? onAccessDenied;
  final void Function(
    Map<String, dynamic>, {
    List<Map<String, dynamic>>? latestLegacyComments,
    bool deferLegacyPreview,
  })
  onChanged;

  @override
  State<GymiauComments> createState() => _GymiauCommentsState();
}

class _GymiauCommentsState extends State<GymiauComments> {
  final _controller = TextEditingController();
  List<Map<String, dynamic>> _rows = [];
  bool _busy = false;
  bool _silent = false;
  bool _more = false;
  bool? _ascending;
  Map<String, dynamic>? _pageCursor;
  String? _legacySentId;
  bool _retryAppend = false;
  bool _accessDenied = false;
  String? _error;
  String? _editId;
  String? _draftId;
  String? _draftText;
  String? _composerBeforeEdit;

  bool get _valid => !_accessDenied && widget.api.cloud.userId == widget.user;

  @override
  void initState() {
    super.initState();
    final cached = gymiauCommentViews.peek(widget.api.cloud, widget.user, (
      widget.group,
      widget.post,
    ));
    if (cached != null) _applyPage(cached.value, notify: false);
    if (cached == null || !cached.fresh) _load(silent: cached != null);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(
    String operation, [
    Map<String, Object?> payload = const {},
  ]) => widget.api.interaction(
    widget.user,
    widget.group,
    widget.post,
    operation,
    payload,
  );

  bool _clearUnauthorized(Object error) {
    if (!mounted ||
        error is! CloudFailure ||
        error.code != 'gymiau_interaction_denied') {
      return false;
    }
    gymiauCommentViews.invalidate(widget.api.cloud, widget.user, (
      widget.group,
      widget.post,
    ));
    _controller.clear();
    setState(() {
      _accessDenied = true;
      _rows = [];
      _more = false;
      _editId = null;
      _draftId = null;
      _draftText = null;
      _composerBeforeEdit = null;
    });
    widget.onAccessDenied?.call();
    return true;
  }

  Future<void> _read({bool append = false}) async {
    final legacySentId = _legacySentId;
    final cursor = append && legacySentId == null ? _pageCursor : null;
    final requestAscending = !append || _ascending != false;
    final payload = <String, Object?>{
      if (requestAscending) 'order': 'asc',
      if (cursor != null && requestAscending) ...{
        'after_time': cursor['created_at'],
        'after_id': cursor['id'],
      },
      if (cursor != null && !requestAscending) ...{
        'before_time': cursor['created_at'],
        'before_id': cursor['id'],
      },
    };
    Future<Map<String, dynamic>> fetch() async {
      final result = await _request('list', payload);
      // Do not retain malformed rows that would fail again on route entry.
      final rows = (result['comments'] as List).cast<Map<String, dynamic>>();
      for (final row in rows) {
        if (row['id'] is! String) {
          throw const FormatException('Invalid comment');
        }
      }
      return result;
    }

    final result = !append
        ? await gymiauCommentViews.read(widget.api.cloud, widget.user, (
            widget.group,
            widget.post,
          ), fetch)
        : await fetch();
    if (!mounted || !_valid) return;
    _applyPage(
      result,
      append: append,
      legacySentId: legacySentId,
      newestPage: cursor == null,
    );
  }

  void _applyPage(
    Map<String, dynamic> result, {
    bool append = false,
    String? legacySentId,
    bool notify = true,
    bool newestPage = true,
  }) {
    final page = (result['comments'] as List).cast<Map<String, dynamic>>();
    final ascending = result['comment_order'] == 'asc';
    final latestLegacyComments = !ascending && newestPage
        ? GymiauPosts.commentPreviewRows(page)
        : null;
    if (legacySentId != null && !ascending) {
      // No forward cursor on the old endpoint. Preserve the loaded pages;
      // refresh only the confirmed comment from the newest page.
      final newRows = page.where((row) => row['id'] == legacySentId);
      setState(() {
        if (_rows.isEmpty) {
          _rows = page.reversed.toList();
          _pageCursor = page.isEmpty ? null : page.last;
          _more = page.length == 20;
        } else {
          _rows = [
            for (final row in _rows)
              if (row['id'] != legacySentId) row,
            ...newRows,
          ];
        }
        _legacySentId = null;
      });
      if (notify) {
        widget.onChanged(result, latestLegacyComments: latestLegacyComments);
      }
      return;
    }
    final unique = <String, Map<String, dynamic>>{
      if (append && ascending)
        for (final row in _rows) row['id'] as String: row,
      for (final row in ascending ? page : page.reversed)
        row['id'] as String: row,
      if (append && !ascending)
        for (final row in _rows) row['id'] as String: row,
    };
    setState(() {
      _rows = unique.values.toList();
      _ascending = ascending;
      if (page.isNotEmpty || !append) {
        _pageCursor = page.isEmpty ? null : page.last;
      }
      _more = page.length == 20;
    });
    if (notify) {
      widget.onChanged(result, latestLegacyComments: latestLegacyComments);
    }
  }

  Future<void> _load({bool append = false, bool silent = false}) async {
    if (_busy || !_valid) return;
    setState(() {
      _busy = true;
      _silent = silent;
      _error = null;
      _retryAppend = false;
    });
    try {
      await _read(append: append);
    } catch (error) {
      if (!_clearUnauthorized(error) && mounted) {
        setState(() {
          _retryAppend = append;
          _error = 'Não foi possível carregar os comentários.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final body = _controller.text.trim();
    if (_busy || !_valid || body.isEmpty || body.runes.length > 500) return;
    final editing = _editId;
    if (editing == null && (_draftId == null || _draftText != body)) {
      _draftId = GymiauClient.newGroupId();
      _draftText = body;
    }
    setState(() {
      _busy = true;
      _error = null;
      _retryAppend = false;
    });
    final sentId = editing ?? _draftId!;
    final owner = widget;
    try {
      final result = await _request(editing == null ? 'comment' : 'edit', {
        'id': sentId,
        'body': body,
      });
      gymiauCommentViews.invalidate(owner.api.cloud, owner.user, (
        owner.group,
        owner.post,
      ));
      if (!mounted || !_valid) return;
      setState(() {
        if (editing == null) {
          _controller.clear();
          _draftId = null;
          _draftText = null;
        } else {
          _restoreComposer();
        }
      });
      final willReloadLegacy = editing == null && _ascending == false;
      widget.onChanged(result, deferLegacyPreview: willReloadLegacy);
      if (editing != null) {
        setState(() {
          _rows = [
            for (final row in _rows)
              if (row['id'] == editing)
                {...row, 'body': body, 'edited_at': true}
              else
                row,
          ];
        });
      } else if (!_more || _ascending == false) {
        // Continue from the cursor on the current endpoint. On a legacy
        // endpoint, seek only the confirmed comment in its latest page.
        if (_ascending == false) _legacySentId = sentId;
        try {
          await _read(append: _pageCursor != null);
        } catch (error) {
          if (!_clearUnauthorized(error) && mounted && _valid) {
            setState(() {
              _retryAppend = _pageCursor != null;
              _error =
                  'Comentário enviado, mas não foi possível atualizar a lista.';
            });
          }
        }
      }
    } catch (error) {
      if (!_clearUnauthorized(error) && mounted) {
        setState(() => _error = 'Não foi possível atualizar. Tente novamente.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    if (_busy || !_valid) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir comentário?'),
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
    if (!mounted || confirmed != true || _busy || !_valid) return;
    setState(() {
      _busy = true;
      _error = null;
      _retryAppend = false;
    });
    final owner = widget;
    try {
      final result = await _request('delete', {'id': row['id']});
      gymiauCommentViews.invalidate(owner.api.cloud, owner.user, (
        owner.group,
        owner.post,
      ));
      if (!mounted || !_valid) return;
      setState(() => _rows.removeWhere((item) => item['id'] == row['id']));
      if (_editId == row['id']) {
        setState(_restoreComposer);
      }
      widget.onChanged(result);
    } catch (error) {
      if (!_clearUnauthorized(error) && mounted) {
        setState(() => _error = 'Não foi possível excluir o comentário.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _restoreComposer() {
    _controller.text = _composerBeforeEdit ?? '';
    _composerBeforeEdit = null;
    _editId = null;
  }

  void _edit(Map<String, dynamic> row) {
    setState(() {
      if (_editId == null) _composerBeforeEdit = _controller.text;
      _editId = row['id'] as String;
      _controller.text = row['body'] as String;
    });
  }

  Widget _comment(Map<String, dynamic> row) {
    final mine = row['mine'] == true;
    final created = DateTime.tryParse(row['created_at'] as String? ?? '');
    return ListTile(
      key: ValueKey(row['id']),
      leading: GymiauAvatar(value: row['author_avatar'] as String?),
      title: Text(row['author_name'] as String),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (created != null)
            Text(
              '${DateFormat('dd/MM/yyyy HH:mm').format(created.toLocal())}'
              '${row['edited_at'] != null ? ' · editado' : ''}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          Text(row['body'] as String),
        ],
      ),
      trailing: mine || widget.admin
          ? PopupMenuButton<String>(
              enabled: !_busy,
              tooltip: 'Opções de comentário',
              onSelected: (action) {
                if (action == 'edit') {
                  _edit(row);
                } else {
                  _delete(row);
                }
              },
              itemBuilder: (_) => [
                if (mine)
                  const PopupMenuItem(value: 'edit', child: Text('Editar')),
                const PopupMenuItem(value: 'delete', child: Text('Excluir')),
              ],
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return FractionallySizedBox(
        heightFactor: .35,
        child: Center(
          child: Text(
            _accessDenied
                ? 'Publicação indisponível. Atualize o feed.'
                : 'A conta mudou.',
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .85,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Comentários',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  IconButton(
                    tooltip: 'Atualizar comentários',
                    onPressed: _busy ? null : _load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (_busy && !_silent) const LinearProgressIndicator(),
              Expanded(
                child: ListView(
                  children: [
                    if (_error != null)
                      ListTile(
                        title: Text(_error!),
                        trailing: TextButton(
                          onPressed: _busy
                              ? null
                              : () => _load(append: _retryAppend),
                          child: const Text('Tentar novamente'),
                        ),
                      ),
                    if (_rows.isEmpty && !_busy && _error == null)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('Nenhum comentário ainda.')),
                      ),
                    for (final row in _rows) _comment(row),
                    if (_more)
                      TextButton(
                        onPressed: _busy ? null : () => _load(append: true),
                        child: Text(
                          'Carregar mais',
                          semanticsLabel: _ascending == false
                              ? 'Carregar comentários anteriores'
                              : 'Carregar comentários mais recentes',
                        ),
                      ),
                  ],
                ),
              ),
              if (_editId != null)
                ListTile(
                  title: const Text('Editando comentário'),
                  trailing: IconButton(
                    tooltip: 'Cancelar edição',
                    onPressed: _busy ? null : () => setState(_restoreComposer),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        enabled: !_busy,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Escreva um comentário',
                          counterText: '',
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: _editId == null
                          ? 'Enviar comentário'
                          : 'Salvar edição',
                      onPressed: _busy ? null : _send,
                      icon: Icon(
                        _editId == null
                            ? Icons.send_rounded
                            : Icons.check_rounded,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
