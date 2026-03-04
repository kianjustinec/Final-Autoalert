class LinkUtils {
  /// Extracts the password reset oobCode from a URL. Handles both direct
  /// Firebase action links and Dynamic Links wrapping via the `link` parameter.
  static String? extractOobCodeFromUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    try {
      final uri = Uri.parse(url);
      // If the link wraps another link (Dynamic Links), unwrap it
      final inner = uri.queryParameters['link'];
      final Uri target = inner != null ? Uri.parse(inner) : uri;
      final mode =
          target.queryParameters['mode'] ?? target.queryParameters['operation'];
      if (mode?.toLowerCase() == 'resetpassword') {
        final code = target.queryParameters['oobCode'];
        if (code != null && code.isNotEmpty) return code;
      }
    } catch (_) {
      return null;
    }
    return null;
  }
}
