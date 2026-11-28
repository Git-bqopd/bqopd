import 'dart:async';
import 'dart:convert';
import '../utils/web_firebase_interop.dart';

/// Shared service for bounded, prefix-indexed queries against the `profiles`
/// collection, eliminating full-collection `fsListenQuery('profiles', ...)` scans.
class ProfileSearchService {
  static final Map<String, Map<String, dynamic>> _profileCache = {};

  /// Normalizes a Firestore profile document wrapper (`{id, data}`) into a flat map
  /// with guaranteed `id` and `uid` keys and caches it in memory.
  static Map<String, dynamic> _normalizeAndCacheDoc(
      Map<String, dynamic> docWrapper) {
    final rawData = docWrapper['data'];
    final Map<String, dynamic> data =
    rawData is Map ? Map<String, dynamic>.from(rawData) : {};
    final String docId =
    (docWrapper['id'] ?? data['uid'] ?? '').toString().trim();
    if (docId.isNotEmpty) {
      data['id'] = docId;
      data['uid'] = docId;
      _profileCache[docId] = data;
    }
    return data;
  }

  /// Inserts or refreshes a profile map in the session cache.
  static void cacheProfile(Map<String, dynamic> profile) {
    final String uid =
    (profile['uid'] ?? profile['id'] ?? '').toString().trim();
    if (uid.isNotEmpty) {
      final copy = Map<String, dynamic>.from(profile);
      copy['id'] = uid;
      copy['uid'] = uid;
      _profileCache[uid] = copy;
    }
  }

  /// Synchronously returns a cached profile if already resolved during this session.
  static Map<String, dynamic>? getCached(String uid) {
    final clean = uid.trim();
    if (clean.isEmpty) return null;
    return _profileCache[clean];
  }

  /// Fetches a bounded initial list of profiles (ordered by `username`, capped at [limit])
  /// for initial dropdown focus before the user starts typing.
  static Future<List<Map<String, dynamic>>> fetchInitialSuggestions({
    int limit = 20,
  }) async {
    try {
      final jsonStr = await fsQueryLimit(
        'profiles',
        null,
        null,
        null,
        'username',
        false,
        limit,
      );
      final List decoded = jsonDecode(jsonStr) as List;
      final List<Map<String, dynamic>> results = [];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final normalized = _normalizeAndCacheDoc(item);
          if ((normalized['uid'] ?? '').toString().isNotEmpty) {
            results.add(normalized);
          }
        }
      }
      return results;
    } catch (e) {
      print('[ProfileSearchService.fetchInitialSuggestions Error] $e');
      return const [];
    }
  }

  /// Performs a bounded prefix range search (`>=` / `\uf8ff`, `limit`) across both
  /// `username` and `displayNameLower` in parallel, deduplicating matches by UID.
  static Future<List<Map<String, dynamic>>> searchPrefix(
      String rawQuery, {
        int limit = 20,
      }) async {
    final clean = rawQuery.trim().toLowerCase().replaceAll(RegExp(r'^@+'), '');
    if (clean.isEmpty) {
      return fetchInitialSuggestions(limit: limit);
    }

    try {
      final responses = await Future.wait([
        fsQueryPrefix('profiles', 'username', clean, limit: limit),
        fsQueryPrefix('profiles', 'displayNameLower', clean, limit: limit),
      ]);

      final Map<String, Map<String, dynamic>> merged = {};
      for (final resStr in responses) {
        final List decoded = jsonDecode(resStr) as List;
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final normalized = _normalizeAndCacheDoc(item);
            final uid = (normalized['uid'] ?? '').toString();
            if (uid.isNotEmpty && !merged.containsKey(uid)) {
              merged[uid] = normalized;
            }
          }
        }
      }

      final results = merged.values.toList();
      results.sort((a, b) {
        final nameA =
        (a['displayName'] ?? a['username'] ?? '').toString().toLowerCase();
        final nameB =
        (b['displayName'] ?? b['username'] ?? '').toString().toLowerCase();
        return nameA.compareTo(nameB);
      });

      if (results.length > limit) {
        return results.sublist(0, limit);
      }
      return results;
    } catch (e) {
      print('[ProfileSearchService.searchPrefix Error] $e');
      return const [];
    }
  }

  /// Hydrates specific profile documents by UID (used to render selected chips for
  /// `_curators`, `_collections`, and `_managers` without scanning `profiles`).
  static Future<Map<String, Map<String, dynamic>>> fetchProfilesByIds(
      Iterable<String> uids,
      ) async {
    final Map<String, Map<String, dynamic>> resolved = {};
    final List<String> missing = [];

    for (final rawUid in uids) {
      final uid = rawUid.trim();
      if (uid.isEmpty) continue;
      final cached = _profileCache[uid];
      if (cached != null) {
        resolved[uid] = cached;
      } else {
        missing.add(uid);
      }
    }

    if (missing.isEmpty) return resolved;

    await Future.wait(
      missing.map((uid) async {
        try {
          final resStr = await fsGetDoc('profiles/$uid');
          final decoded = jsonDecode(resStr) as Map<String, dynamic>;
          if (decoded['exists'] == true) {
            final normalized = _normalizeAndCacheDoc(decoded);
            if ((normalized['uid'] ?? '').toString().isNotEmpty) {
              resolved[uid] = normalized;
            }
          }
        } catch (_) {}
      }),
    );

    return resolved;
  }
}