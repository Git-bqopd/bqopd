import 'dart:convert';
import 'package:bqopd_core/bqopd_core.dart';
import 'web_firebase_interop.dart';

/// Client-side Web service for shortcode validation and registration.
/// Fully compatible with both server-side SSR stubs and client-side JS interop.
class WebShortcodeService {
  /// Returns `true` when the active Firebase Auth user holds the `admin`
  /// custom claim (eligible for vanity shortcodes).
  static Future<bool> isVanityEligible() async {
    try {
      final claims = await getAuthClaims();
      return claims['admin'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Generates a unique shortcode that does not collide with `shortcodes` or
  /// `usernames`, without writing to Firestore yet.
  /// Call [registerShortcode] after the target `fanzines` or `images` document
  /// has been written so Firestore Rules can verify ownership via `existsAfter`.
  static Future<String?> reserveUniqueCode({
    bool isVanity = false,
  }) async {
    int retries = 0;
    const int maxRetries = 10;

    while (retries < maxRetries) {
      final String displayCode = isVanity
          ? ShortcodeGenerator.generateVanityCode()
          : ShortcodeGenerator.generateStandardCode();
      final String dbKey = displayCode.toUpperCase();

      final String scRes = await fsGetDoc('shortcodes/$dbKey');
      final Map<String, dynamic> scDoc = jsonDecode(scRes) as Map<String, dynamic>;

      final String unRes = await fsGetDoc('usernames/${dbKey.toLowerCase()}');
      final Map<String, dynamic> unDoc = jsonDecode(unRes) as Map<String, dynamic>;

      if (scDoc['exists'] != true && unDoc['exists'] != true) {
        return displayCode;
      }
      retries++;
    }

    throw Exception('Failed to generate a unique shortcode after $maxRetries retries.');
  }

  /// Registers [displayCode] in `shortcodes/{CODE}` after the target document exists.
  static Future<void> registerShortcode({
    required String displayCode,
    required String contentType,
    required String contentId,
  }) async {
    final String dbKey = displayCode.trim().toUpperCase();
    if (dbKey.isEmpty || contentId.trim().isEmpty) return;
    final scData = {
      'type': contentType,
      'contentId': contentId,
      'displayCode': displayCode.trim(),
      'createdAt': WebFieldValue.serverTimestamp(),
    };
    try {
      await fsSetDoc('shortcodes/$dbKey', jsonEncode(scData), true);
    } catch (e) {
      print('[WEB SHORTCODE SERVICE ERROR] Failed to write shortcode: $e');
      rethrow;
    }
  }

  /// Generates a unique shortcode, checks for database collisions,
  /// and registers it in the 'shortcodes' lookup collection.
  /// Note: Target `fanzines/{contentId}` or `images/{contentId}` must already exist.
  static Future<String?> assignShortcode({
    required String contentType,
    required String contentId,
    bool isVanity = false,
  }) async {
    final String? displayCode = await reserveUniqueCode(isVanity: isVanity);
    if (displayCode == null) return null;
    await registerShortcode(
      displayCode: displayCode,
      contentType: contentType,
      contentId: contentId,
    );
    return displayCode;
  }
}