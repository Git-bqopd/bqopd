import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:bqopd_core/bqopd_core.dart';

/// Flutter service responsible for generating, verifying, and assigning unique shortcodes.
/// Uses the unified pure-Dart ShortcodeGenerator from our core package.
class ShortcodeService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Generates a unique shortcode without registering it in `shortcodes/` yet.
  Future<String?> reserveUniqueCode({
    bool isVanity = false,
  }) async {
    int retries = 0;
    const int maxRetries = 10;

    while (retries < maxRetries) {
      final String displayCode = isVanity
          ? ShortcodeGenerator.generateVanityCode()
          : ShortcodeGenerator.generateStandardCode();
      final String dbKey = displayCode.toUpperCase();

      final docRef = _db.collection('shortcodes').doc(dbKey);
      final docSnapshot = await docRef.get();

      final userRef = _db.collection('usernames').doc(dbKey.toLowerCase());
      final userSnapshot = await userRef.get();

      if (!docSnapshot.exists && !userSnapshot.exists) {
        return displayCode;
      }
      retries++;
    }

    throw Exception('Failed to generate a unique shortcode after $maxRetries retries.');
  }

  /// Registers [displayCode] in `shortcodes/{CODE}` after the target doc exists.
  Future<void> registerShortcode({
    required String displayCode,
    required String contentType,
    required String contentId,
  }) async {
    final String dbKey = displayCode.trim().toUpperCase();
    if (dbKey.isEmpty || contentId.trim().isEmpty) return;
    try {
      await _db.collection('shortcodes').doc(dbKey).set({
        'type': contentType,
        'contentId': contentId,
        'displayCode': displayCode.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Error assigning shortcode: $e');
      rethrow;
    }
  }

  /// Generates a unique shortcode and registers it in the database.
  /// Target `fanzines/{contentId}` or `images/{contentId}` must already exist.
  Future<String?> assignShortcode({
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