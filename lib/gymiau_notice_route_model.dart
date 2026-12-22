class GymiauNoticeRoute {
  const GymiauNoticeRoute(this.owner, this.notice);
  final String owner, notice;
  static final _uuid = RegExp(r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$');

  static GymiauNoticeRoute? parse(Object? value) {
    if (value is! Map) return null;
    final owner = value['owner'];
    final notice = value['notice'];
    if (owner is! String ||
        notice is! String ||
        !_uuid.hasMatch(owner) ||
        !_uuid.hasMatch(notice)) {
      return null;
    }
    return GymiauNoticeRoute(owner, notice);
  }
}
