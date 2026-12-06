/// Validates and normalizes `@handle` / username strings consistently across
/// web, Flutter, and Firestore Security Rules.
class HandleValidator {
  static const int minLength = 3;
  static const int maxLength = 30;

  static final RegExp _formatRegex = RegExp(r'^[a-z0-9][a-z0-9_-]{1,28}[a-z0-9]$');

  /// Reserved route, brand, system, and safety handles (always lowercase).
  static const Set<String> reservedHandles = {
    'login',
    'register',
    'signup',
    'signin',
    'logout',
    'signout',
    'profile',
    'edit-info',
    'edit_info',
    'reader',
    'editor',
    'curator',
    'maker',
    'publisher',
    'terminal',
    'home',
    'index',
    'search',
    'explore',
    'discover',
    'feed',
    'upload',
    'create',
    'settings',
    'account',
    'auth',
    'oauth',
    'bqopd',
    'bqopd2026',
    'admin',
    'administrator',
    'root',
    'system',
    'staff',
    'mod',
    'moderator',
    'official',
    'verified',
    'support',
    'help',
    'contact',
    'about',
    'faq',
    'privacy',
    'privacy-policy',
    'terms',
    'tos',
    'dmca',
    'legal',
    'security',
    'status',
    'api',
    'assets',
    'static',
    'public',
    'web',
    'app',
    'www',
    'mail',
    'email',
    'noreply',
    'postmaster',
    'webmaster',
    'robots',
    'sitemap',
    'favicon',
    'well-known',
    'manifest',
    'null',
    'undefined',
    'anonymous',
    'guest',
    'me',
    'you',
    'everyone',
    'all',
  };

  /// Normalizes raw input into lowercase `[a-z0-9_-]` (stripping leading `@`
  /// and converting whitespace to `_` when [whitespaceToUnderscore] is true).
  static String normalize(
    String raw, {
    bool whitespaceToUnderscore = false,
  }) {
    var cleaned = raw.trim().toLowerCase().replaceFirst(RegExp(r'^@+'), '');
    if (whitespaceToUnderscore) {
      cleaned = cleaned.replaceAll(RegExp(r'\s+'), '_');
    }
    return cleaned.replaceAll(RegExp(r'[^a-z0-9_-]'), '');
  }

  static bool isReserved(String raw) {
    return reservedHandles.contains(normalize(raw));
  }

  /// Validates [raw] after normalization. Returns `null` when valid, or a
  /// user-facing error message explaining what needs to be adjusted.
  static String? validate(String raw) {
    final clean = normalize(raw);
    if (clean.isEmpty) {
      return 'Please enter a valid handle (letters, numbers, hyphens, or underscores).';
    }
    if (clean.length < minLength) {
      return 'Handle must be at least $minLength characters.';
    }
    if (clean.length > maxLength) {
      return 'Handle must be $maxLength characters or fewer.';
    }
    if (!_formatRegex.hasMatch(clean)) {
      return 'Handle must start and end with a letter or number.';
    }
    if (reservedHandles.contains(clean)) {
      return 'Handle @$clean is reserved. Please choose another.';
    }
    return null;
  }

  static bool isValid(String raw) => validate(raw) == null;

  /// Produces a safe default handle suggestion from an OAuth display name or
  /// email prefix, returning `''` if no valid non-reserved candidate exists.
  static String suggest({String? displayName, String? email}) {
    final candidates = <String>[];
    if (displayName != null && displayName.trim().isNotEmpty) {
      candidates.add(normalize(displayName, whitespaceToUnderscore: true));
    }
    if (email != null && email.contains('@')) {
      candidates.add(normalize(email.split('@').first));
    }

    for (final candidate in candidates) {
      var trimmed = candidate
          .replaceFirst(RegExp(r'^[_-]+'), '')
          .replaceFirst(RegExp(r'[_-]+$'), '');
      if (trimmed.length > maxLength) {
        trimmed = trimmed
            .substring(0, maxLength)
            .replaceFirst(RegExp(r'[_-]+$'), '');
      }
      if (validate(trimmed) == null) {
        return trimmed;
      }
    }
    return '';
  }
}
