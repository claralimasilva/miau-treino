/// Invitation links for private GymCats groups.
///
/// The code is opaque: membership and revocation must always be checked by
/// the authenticated server. Parsing a link never grants access to a group.
class GymiauInvite {
  const GymiauInvite._();

  static final _token = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static const _host = 'claralimasilva.github.io';
  static const _path = '/miau-treino/';
  static const _landing = '/miau-treino/gymiau-invite.html';
  static const _vercelHost = 'miau-treino.vercel.app';
  static const _parameter = 'gymiau';

  /// Accepts the shared HTTPS link or its raw invitation code.
  static String? parse(String input) {
    final value = input.trim();
    if (_token.hasMatch(value)) return value.toLowerCase();
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        !_isTrustedLink(uri) ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasFragment) {
      return null;
    }
    final codes = uri.queryParametersAll[_parameter];
    if (codes == null || codes.length != 1 || !_token.hasMatch(codes.single)) {
      return null;
    }
    return codes.single.toLowerCase();
  }

  static bool _isTrustedLink(Uri uri) =>
      (uri.host == _host && (uri.path == _path || uri.path == _landing)) ||
      (uri.host == _vercelHost &&
          (uri.path == '/' || uri.path == '/gymiau-invite.html'));

  // Keep generating legacy links until the new origin is validated.
  static Uri link(String token) {
    if (!_token.hasMatch(token)) {
      throw ArgumentError('Código de convite inválido.');
    }
    return Uri.https(_host, _landing, {_parameter: token.toLowerCase()});
  }
}
