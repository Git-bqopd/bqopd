import 'dart:convert';
import 'package:bqopd_core/bqopd_core.dart';
import 'package:http/http.dart' as http;
import 'package:jaspr/jaspr.dart';
import 'server_env.dart';
import 'web_firebase_interop.dart';
import 'firebase_mocks.dart';
import 'unsaved_fanzine_registry.dart';

/// A hybrid client that uses the Google Cloud Firestore REST API with Web API Key authorization
/// during server-side pre-rendering, and falls back to the heavily optimized Firebase JS SDK
/// via interop for client-side routing.
class ServerFirestoreClient {
  static const String _defaultProjectId = 'bqopd-9ce06';

  static String resolveProjectId({String? Function(String name)? envLookup}) {
    final lookup = envLookup ?? getServerEnvVar;
    return lookup('FIREBASE_PROJECT_ID') ?? _defaultProjectId;
  }

  static String get projectId => resolveProjectId();

  static const String _compileTimeApiKey = String.fromEnvironment(
    'FIREBASE_WEB_API_KEY',
    defaultValue: 'AIzaSyAKrrl8l8A-3RDzaI04qgp99-vpeMLMR_g',
  );

  /// Resolves the Firestore REST API key for server-side pre-rendering.
  ///
  /// Precedence:
  /// 1. Runtime `SERVER_FIREBASE_API_KEY` env var on Cloud Run (recommended once
  ///    the public browser key is HTTP-referrer-restricted)
  /// 2. Runtime `FIREBASE_WEB_API_KEY` env var on Cloud Run
  /// 3. Compile-time `--dart-define=FIREBASE_WEB_API_KEY=...` or default fallback
  static String resolveApiKey({String? Function(String name)? envLookup}) {
    final lookup = envLookup ?? getServerEnvVar;
    return lookup('SERVER_FIREBASE_API_KEY') ??
        lookup('FIREBASE_WEB_API_KEY') ??
        _compileTimeApiKey;
  }

  static String get apiKey => resolveApiKey();

  static String resolveBaseUrl({String? Function(String name)? envLookup}) {
    final lookup = envLookup ?? getServerEnvVar;
    final pid = resolveProjectId(envLookup: lookup);
    final emulatorHost = lookup('FIRESTORE_EMULATOR_HOST');
    if (emulatorHost != null && emulatorHost.isNotEmpty) {
      final cleanHost = emulatorHost
          .replaceFirst(RegExp(r'^https?://'), '')
          .replaceFirst(RegExp(r'/+$'), '');
      return 'http://$cleanHost/v1/projects/$pid/databases/(default)/documents';
    }
    return 'https://firestore.googleapis.com/v1/projects/$pid/databases/(default)/documents';
  }

  static String get baseUrl => resolveBaseUrl();

  static const Duration requestTimeout = Duration(seconds: 6);
  static final http.Client _sharedClient = http.Client();

  static bool get verboseLogging =>
      const bool.fromEnvironment('BQOPD_VERBOSE_LOGS', defaultValue: false) ||
      (getServerEnvVar('BQOPD_VERBOSE_SSR_LOGS') == 'true');

  static void _logVerbose(String message) {
    if (verboseLogging) {
      print(message);
    }
  }

  /// Generates the standard public API parameter list.
  static String _getQueryString({Map<String, String>? extraParams}) {
    final params = <String, String>{
      if (extraParams != null) ...extraParams,
      'key': apiKey,
    };
    return '?${Uri(queryParameters: params).query}';
  }

  static const String _metadataTokenUrl =
      'http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token';

  static String? _cachedOAuthToken;
  static DateTime? _cachedOAuthExpiry;
  static Future<String?>? _inFlightOAuthFetch;
  static DateTime Function() _clock = DateTime.now;

  static void resetAuthTokenCacheForTesting({DateTime Function()? clock}) {
    _cachedOAuthToken = null;
    _cachedOAuthExpiry = null;
    _inFlightOAuthFetch = null;
    _clock = clock ?? DateTime.now;
  }

  static bool isCloudRunEnvironment({String? Function(String name)? envLookup}) {
    final lookup = envLookup ?? getServerEnvVar;
    final emulatorHost = lookup('FIRESTORE_EMULATOR_HOST');
    if (emulatorHost != null && emulatorHost.isNotEmpty) return false;
    if ((lookup('USE_GCP_METADATA_AUTH') ?? '').toLowerCase() == 'true') {
      return true;
    }
    final kService = lookup('K_SERVICE');
    return kService != null && kService.isNotEmpty;
  }

  /// Resolves an OAuth Bearer token via the GCE Metadata Server when running on
  /// Cloud Run (with 60s expiry margin and concurrent refresh coalescing), or
  /// returns `null` on localhost/emulators so `?key=apiKey` fallback is used.
  static Future<String?> resolveServiceAccountToken({
    String? Function(String name)? envLookup,
    http.Client? client,
  }) async {
    final lookup = envLookup ?? getServerEnvVar;
    final explicitToken = lookup('GOOGLE_ACCESS_TOKEN');
    if (explicitToken != null && explicitToken.isNotEmpty) {
      return explicitToken;
    }
    if (!isCloudRunEnvironment(envLookup: lookup)) {
      return null;
    }

    final now = _clock().toUtc();
    if (_cachedOAuthToken != null &&
        _cachedOAuthExpiry != null &&
        now.isBefore(_cachedOAuthExpiry!)) {
      return _cachedOAuthToken;
    }

    if (_inFlightOAuthFetch != null) {
      return _inFlightOAuthFetch!;
    }

    final httpClient = client ?? _sharedClient;
    final future = () async {
      try {
        final response = await httpClient
            .get(
              Uri.parse(_metadataTokenUrl),
              headers: const {'Metadata-Flavor': 'Google'},
            )
            .timeout(const Duration(seconds: 2));
        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            final token = decoded['access_token']?.toString().trim() ?? '';
            final expiresIn = (decoded['expires_in'] as num?)?.toInt() ?? 3600;
            if (token.isNotEmpty) {
              final ttlSeconds = expiresIn > 70 ? expiresIn - 60 : 10;
              _cachedOAuthToken = token;
              _cachedOAuthExpiry =
                  _clock().toUtc().add(Duration(seconds: ttlSeconds));
              return token;
            }
          }
        } else {
          print(
              '[SSR AUTH] Metadata token fetch failed: HTTP ${response.statusCode}');
        }
      } catch (e) {
        print('[SSR AUTH] Metadata token fetch exception: $e');
      } finally {
        _inFlightOAuthFetch = null;
      }
      return null;
    }();

    _inFlightOAuthFetch = future;
    return future;
  }

  static Future<({String query, Map<String, String> headers})>
      _prepareRestRequest({
    Map<String, String>? extraParams,
    String? contentType,
    String? Function(String name)? envLookup,
    http.Client? client,
  }) async {
    final bearer = await resolveServiceAccountToken(
      envLookup: envLookup,
      client: client,
    );
    final headers = <String, String>{
      if (contentType != null) 'Content-Type': contentType,
      if (bearer != null && bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
    };
    final String query;
    if (bearer != null && bearer.isNotEmpty) {
      query = (extraParams != null && extraParams.isNotEmpty)
          ? '?${Uri(queryParameters: extraParams).query}'
          : '';
    } else {
      query = _getQueryString(extraParams: extraParams);
    }
    return (query: query, headers: headers);
  }

  static String? parseDateString(dynamic val) {
    if (val == null) return null;
    if (val is String) {
      if (val.contains('-') && val.length >= 10) {
        return val.substring(0, 10);
      }
      return val;
    }
    if (val is DateTime) {
      return "${val.year}-${val.month.toString().padLeft(2, '0')}-${val.day.toString().padLeft(2, '0')}";
    }
    try {
      final date = val.toDate();
      if (date is DateTime) {
        return "${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";
      }
    } catch (_) {}
    try {
      final secs = val.seconds;
      if (secs != null) {
        final dt = DateTime.fromMillisecondsSinceEpoch(
            (secs as num).toInt() * 1000)
            .toUtc();
        return "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
      }
    } catch (_) {}
    if (val is Map) {
      final seconds = val['seconds'] ?? val['_seconds'];
      if (seconds != null) {
        try {
          final dt = DateTime.fromMillisecondsSinceEpoch(
              (seconds as num).toInt() * 1000)
              .toUtc();
          return "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
        } catch (_) {}
      }
      final formatted = val['formatted'] ?? val['date'] ?? val['iso'];
      if (formatted != null) return formatted.toString();
    }
    final str = val.toString();
    if (str.startsWith('Timestamp(')) {
      try {
        final regExp = RegExp(r'seconds=(\d+)');
        final match = regExp.firstMatch(str);
        if (match != null) {
          final secs = int.parse(match.group(1)!);
          final dt =
          DateTime.fromMillisecondsSinceEpoch(secs * 1000).toUtc();
          return "${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}";
        }
      } catch (_) {}
    }
    if (str.contains('-') && str.length >= 10) {
      return str.substring(0, 10);
    }
    return null;
  }

  static String? parseSeriesString(dynamic val) {
    if (val == null) return null;
    if (val is String) return val;
    if (val is Map) {
      final name = val['name'] ?? val['title'] ?? val['id'];
      if (name != null) return name.toString();
    }
    try {
      final path = val.path;
      if (path != null) {
        return path.toString().split('/').last;
      }
    } catch (_) {}
    try {
      final id = val.id;
      if (id != null) {
        return id.toString();
      }
    } catch (_) {}
    return val.toString();
  }

  static Map<String, dynamic> sanitizeFanzineData(Map<String, dynamic> data) {
    final copy = Map<String, dynamic>.from(data);
    if (copy.containsKey('publishedDate')) {
      copy['publishedDate'] = parseDateString(copy['publishedDate']);
    }
    if (copy.containsKey('series')) {
      copy['series'] = parseSeriesString(copy['series']);
    }
    return copy;
  }

  static dynamic _decodeValue(Map<String, dynamic> val) {
    if (val.containsKey('stringValue')) return val['stringValue'];
    if (val.containsKey('booleanValue')) return val['booleanValue'];
    if (val.containsKey('integerValue')) {
      return int.tryParse(val['integerValue'].toString()) ?? 0;
    }
    if (val.containsKey('doubleValue')) {
      return (val['doubleValue'] as num).toDouble();
    }
    if (val.containsKey('arrayValue')) {
      final values = val['arrayValue']['values'] as List? ?? [];
      return values
          .map((v) => _decodeValue(v as Map<String, dynamic>))
          .toList();
    }
    if (val.containsKey('mapValue')) {
      final fields = val['mapValue']['fields'] as Map<String, dynamic>? ?? {};
      return fields.map((key, value) =>
          MapEntry(key, _decodeValue(value as Map<String, dynamic>)));
    }
    if (val.containsKey('timestampValue')) {
      return val['timestampValue'];
    }
    if (val.containsKey('nullValue')) {
      return null;
    }
    return null;
  }

  static Map<String, dynamic> decodeFields(Map<String, dynamic> fields) {
    return fields.map((key, value) =>
        MapEntry(key, _decodeValue(value as Map<String, dynamic>)));
  }

  static Future<Map<String, dynamic>?> getDocument(
    String path, {
    http.Client? client,
    String? Function(String name)? envLookup,
  }) async {
    final stopwatch = Stopwatch()..start();
    final httpClient = client ?? _sharedClient;
    try {
      final authReq = await _prepareRestRequest(
        client: httpClient,
        envLookup: envLookup,
      );
      final url = Uri.parse('$baseUrl/$path${authReq.query}');
      final response = await httpClient
          .get(url, headers: authReq.headers)
          .timeout(requestTimeout);
      stopwatch.stop();
      _logVerbose(
          '[REST CLIENT] GET /$path - Status: ${response.statusCode} (${stopwatch.elapsedMilliseconds}ms)');
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final fields = data['fields'] as Map<String, dynamic>? ?? {};
        final decoded = decodeFields(fields);
        decoded['id'] = data['name'].toString().split('/').last;
        return sanitizeFanzineData(decoded);
      } else if (response.statusCode != 404 && response.statusCode != 403) {
        print(
            '[REST CLIENT ERROR] GET /$path failed: Status ${response.statusCode}');
      } else {
        _logVerbose(
            '[REST CLIENT] GET /$path returned ${response.statusCode}');
      }
    } catch (e) {
      print('[REST CLIENT EXCEPTION] GET /$path - Error: $e');
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> getCollection(
    String path, {
    int pageSize = 300,
    int maxPages = 10,
    http.Client? client,
    String? Function(String name)? envLookup,
  }) async {
    final stopwatch = Stopwatch()..start();
    final httpClient = client ?? _sharedClient;
    final List<Map<String, dynamic>> allDocs = [];
    String? nextPageToken;

    try {
      for (int pageIndex = 0; pageIndex < maxPages; pageIndex++) {
        final extraParams = <String, String>{
          'pageSize': pageSize.toString(),
          if (nextPageToken != null && nextPageToken.isNotEmpty)
            'pageToken': nextPageToken,
        };
        final authReq = await _prepareRestRequest(
          extraParams: extraParams,
          client: httpClient,
          envLookup: envLookup,
        );
        final url = Uri.parse('$baseUrl/$path${authReq.query}');
        final response = await httpClient
            .get(url, headers: authReq.headers)
            .timeout(requestTimeout);

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          final docs = body['documents'] as List? ?? [];
          for (final doc in docs) {
            final data = doc as Map<String, dynamic>;
            final fields = data['fields'] as Map<String, dynamic>? ?? {};
            final decoded = decodeFields(fields);
            decoded['id'] = data['name'].toString().split('/').last;
            allDocs.add(sanitizeFanzineData(decoded));
          }
          nextPageToken = body['nextPageToken']?.toString();
          if (nextPageToken == null || nextPageToken.isEmpty) {
            break;
          }
        } else {
          if (response.statusCode != 404 && response.statusCode != 403) {
            print(
                '[REST CLIENT ERROR] GET COLLECTION /$path failed: Status ${response.statusCode}');
          } else {
            _logVerbose(
                '[REST CLIENT] GET COLLECTION /$path returned ${response.statusCode}');
          }
          break;
        }
      }
      stopwatch.stop();
      _logVerbose(
          '[REST CLIENT] GET COLLECTION /$path - ${allDocs.length} doc(s) (${stopwatch.elapsedMilliseconds}ms)');
    } catch (e) {
      print('[REST CLIENT EXCEPTION] GET COLLECTION /$path - Error: $e');
    }
    return allDocs;
  }

  static Map<String, dynamic> _encodeFirestoreValue(Object? val) {
    if (val is bool) return {'booleanValue': val};
    if (val is int) return {'integerValue': '$val'};
    if (val is double) return {'doubleValue': val};
    return {'stringValue': val?.toString() ?? ''};
  }

  static Future<List<Map<String, dynamic>>> runQuery({
    required String collectionId,
    required String fieldPath,
    required Object value,
    Map<String, Object>? extraEquals,
    List<String>? selectFields,
    int limit = 1,
    http.Client? client,
    String? Function(String name)? envLookup,
  }) async {
    final stopwatch = Stopwatch()..start();
    final httpClient = client ?? _sharedClient;
    try {
      final authReq = await _prepareRestRequest(
        contentType: 'application/json',
        client: httpClient,
        envLookup: envLookup,
      );
      final url = Uri.parse('$baseUrl:runQuery${authReq.query}');
      final Map<String, dynamic> primaryFilter = {
        'fieldFilter': {
          'field': {'fieldPath': fieldPath},
          'op': 'EQUAL',
          'value': _encodeFirestoreValue(value),
        }
      };
      final Map<String, dynamic> whereClause;
      if (extraEquals != null && extraEquals.isNotEmpty) {
        whereClause = {
          'compositeFilter': {
            'op': 'AND',
            'filters': [
              primaryFilter,
              for (final entry in extraEquals.entries)
                {
                  'fieldFilter': {
                    'field': {'fieldPath': entry.key},
                    'op': 'EQUAL',
                    'value': _encodeFirestoreValue(entry.value),
                  }
                },
            ],
          }
        };
      } else {
        whereClause = primaryFilter;
      }
      final structuredQuery = <String, dynamic>{
        'from': [
          {'collectionId': collectionId}
        ],
        'where': whereClause,
        'limit': limit,
        if (selectFields != null && selectFields.isNotEmpty)
          'select': {
            'fields': [
              for (final f in selectFields) {'fieldPath': f},
            ],
          },
      };
      final body = {'structuredQuery': structuredQuery};
      final response = await httpClient
          .post(
            url,
            headers: authReq.headers,
            body: jsonEncode(body),
          )
          .timeout(requestTimeout);
      stopwatch.stop();
      _logVerbose(
          '[REST CLIENT] runQuery on $collectionId ($fieldPath == $value) - Status: ${response.statusCode} (${stopwatch.elapsedMilliseconds}ms)');
      if (response.statusCode == 200) {
        final results = jsonDecode(response.body) as List? ?? [];
        final List<Map<String, dynamic>> decodedDocs = [];
        for (var res in results) {
          final doc = res['document'] as Map<String, dynamic>?;
          if (doc != null && doc.containsKey('fields')) {
            final fields = doc['fields'] as Map<String, dynamic>? ?? {};
            final decoded = decodeFields(fields);
            decoded['id'] = doc['name'].toString().split('/').last;
            decodedDocs.add(sanitizeFanzineData(decoded));
          }
        }
        return decodedDocs;
      } else if (response.statusCode != 404 && response.statusCode != 403) {
        print(
            '[REST CLIENT ERROR] runQuery on $collectionId failed: Status ${response.statusCode}');
      } else {
        _logVerbose(
            '[REST CLIENT] runQuery on $collectionId returned ${response.statusCode}');
      }
    } catch (e) {
      print('[REST CLIENT EXCEPTION] runQuery on $collectionId - Error: $e');
    }
    return [];
  }

  static Future<List<Map<String, dynamic>>> runCollectionScanQuery({
    required String collectionId,
    List<String>? selectFields,
    int limit = 1000,
    http.Client? client,
    String? Function(String name)? envLookup,
  }) async {
    final httpClient = client ?? _sharedClient;
    try {
      final authReq = await _prepareRestRequest(
        contentType: 'application/json',
        client: httpClient,
        envLookup: envLookup,
      );
      final url = Uri.parse('$baseUrl:runQuery${authReq.query}');
      final structuredQuery = <String, dynamic>{
        'from': [
          {'collectionId': collectionId}
        ],
        'limit': limit,
        if (selectFields != null && selectFields.isNotEmpty)
          'select': {
            'fields': [
              for (final f in selectFields) {'fieldPath': f},
            ],
          },
      };
      final response = await httpClient
          .post(
            url,
            headers: authReq.headers,
            body: jsonEncode({'structuredQuery': structuredQuery}),
          )
          .timeout(requestTimeout);
      if (response.statusCode == 200) {
        final results = jsonDecode(response.body) as List? ?? [];
        final List<Map<String, dynamic>> decodedDocs = [];
        for (var res in results) {
          final doc = res['document'] as Map<String, dynamic>?;
          if (doc != null && doc.containsKey('fields')) {
            final fields = doc['fields'] as Map<String, dynamic>? ?? {};
            final decoded = decodeFields(fields);
            decoded['id'] = doc['name'].toString().split('/').last;
            decodedDocs.add(sanitizeFanzineData(decoded));
          }
        }
        return decodedDocs;
      }
    } catch (e) {
      print('[REST CLIENT EXCEPTION] runCollectionScanQuery on $collectionId - Error: $e');
    }
    return [];
  }

  static String? _formatSitemapDate(dynamic raw) {
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw.toString().trim());
    if (parsed == null) return null;
    final utc = parsed.toUtc();
    final m = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    return '${utc.year}-$m-$d';
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  /// Fetches live public fanzines and public user profiles to assemble `/sitemap.xml`.
  static Future<String> buildSitemapXml({http.Client? client}) async {
    final results = await Future.wait([
      runQuery(
        collectionId: 'fanzines',
        fieldPath: 'isLive',
        value: true,
        selectFields: const ['shortCode', 'updatedAt', 'creationDate'],
        limit: 1000,
        client: client,
      ),
      runCollectionScanQuery(
        collectionId: 'profiles',
        selectFields: const ['username', 'updatedAt'],
        limit: 1000,
        client: client,
      ),
    ]);

    final liveFanzines = results[0];
    final profiles = results[1];

    final seenLocs = <String>{
      'https://bqopd.com/',
      'https://bqopd.com/privacy',
      'https://bqopd.com/terms',
      'https://bqopd.com/dmca',
    };
    final entries = <({String loc, String? lastmod, String changefreq, String priority})>[
      (
        loc: 'https://bqopd.com/',
        lastmod: null,
        changefreq: 'daily',
        priority: '1.0',
      ),
      (
        loc: 'https://bqopd.com/privacy',
        lastmod: null,
        changefreq: 'monthly',
        priority: '0.3',
      ),
      (
        loc: 'https://bqopd.com/terms',
        lastmod: null,
        changefreq: 'monthly',
        priority: '0.3',
      ),
      (
        loc: 'https://bqopd.com/dmca',
        lastmod: null,
        changefreq: 'monthly',
        priority: '0.3',
      ),
    ];

    for (final fz in liveFanzines) {
      final sc = (fz['shortCode'] ?? '').toString().trim();
      if (sc.isEmpty || sc.contains('/') || sc.contains(' ')) continue;
      final loc = 'https://bqopd.com/${Uri.encodeComponent(sc)}';
      if (seenLocs.add(loc)) {
        entries.add((
          loc: loc,
          lastmod: _formatSitemapDate(fz['updatedAt'] ?? fz['creationDate']),
          changefreq: 'weekly',
          priority: '0.8',
        ));
      }
    }

    for (final p in profiles) {
      final rawHandle = (p['username'] ?? '').toString().trim().toLowerCase();
      if (rawHandle.isEmpty || HandleValidator.isReserved(rawHandle)) continue;
      if (!RegExp(r'^[a-z0-9_-]{2,40}$').hasMatch(rawHandle)) continue;
      final loc = 'https://bqopd.com/@${Uri.encodeComponent(rawHandle)}';
      if (seenLocs.add(loc)) {
        entries.add((
          loc: loc,
          lastmod: _formatSitemapDate(p['updatedAt']),
          changefreq: 'weekly',
          priority: '0.6',
        ));
      }
    }

    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">');
    for (final e in entries) {
      buf.writeln('  <url>');
      buf.writeln('    <loc>${_escapeXml(e.loc)}</loc>');
      if (e.lastmod != null) {
        buf.writeln('    <lastmod>${_escapeXml(e.lastmod!)}</lastmod>');
      }
      buf.writeln('    <changefreq>${e.changefreq}</changefreq>');
      buf.writeln('    <priority>${e.priority}</priority>');
      buf.writeln('  </url>');
    }
    buf.writeln('</urlset>');
    return buf.toString();
  }

  /// Resolves which fanzine should host a given UGC `images/{imageId}` document.
  ///
  /// Precedence (centralized here so future ad/favoritism steering rules only
  /// need to be added in one place):
  /// 1. Explicit [preferredFanzineId] (e.g. shortcode override or steering rule)
  /// 2. `originFolioId` on [imageDoc] if non-empty
  /// 3. First non-empty entry in `usedInFanzines` on [imageDoc]
  /// 4. Returns `null` if unattached (caller synthesizes a virtual `'ugc_$imageId'` payload).
  static String? resolveHostFanzineForUgc(
    Map<String, dynamic> imageDoc, {
    String? preferredFanzineId,
  }) {
    if (preferredFanzineId != null && preferredFanzineId.trim().isNotEmpty) {
      return preferredFanzineId.trim();
    }

    final String originFolioId =
        (imageDoc['originFolioId'] ?? '').toString().trim();
    if (originFolioId.isNotEmpty) {
      return originFolioId;
    }

    final dynamic usedInRaw = imageDoc['usedInFanzines'];
    if (usedInRaw is List) {
      for (final entry in usedInRaw) {
        final String candidate = (entry ?? '').toString().trim();
        if (candidate.isNotEmpty) {
          return candidate;
        }
      }
    }

    return null;
  }

  /// Finds the 1-based `pageNumber` inside [pagesList] matching [imageId].
  static int? findPageNumberForImage(
    List<Map<String, dynamic>> pagesList,
    String imageId,
  ) {
    final String cleanId = imageId.trim();
    if (cleanId.isEmpty) return null;
    for (int i = 0; i < pagesList.length; i++) {
      final page = pagesList[i];
      if ((page['imageId'] ?? '').toString().trim() == cleanId) {
        final int? pageNum = (page['pageNumber'] as num?)?.toInt();
        return (pageNum != null && pageNum > 0) ? pageNum : (i + 1);
      }
    }
    return null;
  }

  /// Synthesizes a clean single-page virtual fanzine payload in-memory for an
  /// unattached single-image upload (`targetFanzineId = 'ugc_$imageId'`) so
  /// standalone UGC shortcodes never 404.
  static Map<String, dynamic> buildVirtualUgcPayload({
    required String imageId,
    required Map<String, dynamic> imageDoc,
    required String fallbackShortCode,
    Map<String, dynamic> creatorProfiles = const {},
  }) {
    final String cleanImageId = imageId.trim();
    final String virtualFanzineId = 'ugc_$cleanImageId';
    final String resolvedShortCode = (imageDoc['shortCode'] ??
            imageDoc['originShortCode'] ??
            fallbackShortCode)
        .toString()
        .trim();
    final String rawTitle = (imageDoc['title'] ?? '').toString().trim();
    final String rawFileName = (imageDoc['fileName'] ?? '').toString().trim();
    final String title = rawTitle.isNotEmpty
        ? rawTitle
        : (rawFileName.isNotEmpty ? rawFileName : 'Untitled');
    final String indicia =
        (imageDoc['indicia'] ?? imageDoc['description'] ?? '').toString().trim();
    final bool isImagePublished =
        imageDoc['status'] != 'draft' && imageDoc['isLive'] != false;
    final String ownerId =
        (imageDoc['uploaderId'] ?? imageDoc['uid'] ?? '').toString().trim();

    final List<dynamic> rawCreators =
        imageDoc['creators'] is List ? imageDoc['creators'] as List : const [];
    final List<Map<String, dynamic>> masterCreators = rawCreators
        .whereType<Map>()
        .map((c) => Map<String, dynamic>.from(c))
        .toList();

    final String fileUrl =
        (imageDoc['fileUrl'] ?? imageDoc['imageUrl'] ?? '').toString();
    final String listUrl = (imageDoc['listUrl'] ?? fileUrl).toString();
    final String gridUrl = (imageDoc['gridUrl'] ?? listUrl).toString();

    final String? textHtml =
        (imageDoc['textHtml'] ?? imageDoc['text_html'])?.toString();
    final String? plainText = (imageDoc['text'] ??
            imageDoc['text_corrected'] ??
            imageDoc['text_linked'])
        ?.toString();

    final Map<String, dynamic> pageEntry = {
      'id': cleanImageId,
      '__id': cleanImageId,
      'pageNumber': 1,
      'imageId': cleanImageId,
      'imageUrl': fileUrl,
      'listUrl': listUrl,
      'gridUrl': gridUrl,
      'status': 'ready',
      'width': imageDoc['width'],
      'height': imageDoc['height'],
      'is5x8': imageDoc['is5x8'] ?? true,
      if (plainText != null && plainText.isNotEmpty) 'text': plainText,
      if (textHtml != null && textHtml.isNotEmpty) 'textHtml': textHtml,
      if (textHtml != null && textHtml.isNotEmpty) 'text_html': textHtml,
      if (imageDoc['youtubeId'] != null) 'youtubeId': imageDoc['youtubeId'],
      if (resolvedShortCode.isNotEmpty) 'shortCode': resolvedShortCode,
      if (imageDoc['originShortCode'] != null)
        'originShortCode': imageDoc['originShortCode'],
    };

    final Map<String, dynamic> fanzineData = sanitizeFanzineData({
      'id': virtualFanzineId,
      'title': title,
      'type': 'folio',
      'isLive': isImagePublished,
      'status': isImagePublished ? 'live' : 'draft',
      'ownerId': ownerId,
      'editors': <String>[],
      'twoPage': false,
      'hasCover': true,
      'shortCode': resolvedShortCode,
      'masterCreators': masterCreators,
      'masterIndicia': indicia,
      if (gridUrl.isNotEmpty) 'gridCoverImage': gridUrl,
      if (listUrl.isNotEmpty) 'coverImage': listUrl,
      if (imageDoc['timestamp'] != null) 'publishedDate': imageDoc['timestamp'],
    });

    final Map<String, dynamic> statsEntry = {
      'likeCount': imageDoc['likeCount'] ?? 0,
      'commentCount': imageDoc['commentCount'] ?? 0,
      'regListCount': imageDoc['regListCount'] ?? 0,
      'anonListCount': imageDoc['anonListCount'] ?? 0,
      'regGridCount': imageDoc['regGridCount'] ?? 0,
      'anonGridCount': imageDoc['anonGridCount'] ?? 0,
      if (imageDoc['shortCode'] != null) 'shortCode': imageDoc['shortCode'],
      if (imageDoc['originShortCode'] != null)
        'originShortCode': imageDoc['originShortCode'],
      if (imageDoc['originFolioId'] != null)
        'originFolioId': imageDoc['originFolioId'],
      if (imageDoc['originFolioTitle'] != null)
        'originFolioTitle': imageDoc['originFolioTitle'],
      if (fileUrl.isNotEmpty) 'fileUrl': fileUrl,
      if (listUrl.isNotEmpty) 'listUrl': listUrl,
      if (gridUrl.isNotEmpty) 'gridUrl': gridUrl,
      if (rawTitle.isNotEmpty) 'title': rawTitle,
      if (indicia.isNotEmpty) 'indicia': indicia,
      if (masterCreators.isNotEmpty) 'creators': masterCreators,
      if (textHtml != null && textHtml.isNotEmpty) 'text_html': textHtml,
      if (plainText != null && plainText.isNotEmpty) 'text': plainText,
      if (imageDoc['youtubeId'] != null) 'youtubeId': imageDoc['youtubeId'],
    };

    return {
      'targetFanzineId': virtualFanzineId,
      'targetPageNumber': 1,
      'status': 'fanzine',
      'fanzineData': fanzineData,
      'pages': [pageEntry],
      'creatorProfiles': creatorProfiles,
      'imageStats': {cleanImageId: statsEntry},
    };
  }

  static Future<Map<String, dynamic>> _fetchCreatorProfilesJs(
    dynamic creatorsRaw,
  ) async {
    final creators = creatorsRaw as List? ?? [];
    final uids = creators
        .whereType<Map>()
        .map((c) => c['uid']?.toString() ?? '')
        .where((uid) => uid.isNotEmpty)
        .toSet()
        .toList();
    final Map<String, dynamic> profiles = {};
    if (uids.isEmpty) return profiles;
    await Future.wait(
      uids.map((uid) async {
        final pRes = await fsGetDoc('profiles/$uid');
        final Map<String, dynamic> pDoc = jsonDecode(pRes);
        if (pDoc['exists'] == true && pDoc['data'] is Map) {
          profiles[uid] = restoreTimestamps(pDoc['data']);
        }
      }),
    );
    return profiles;
  }

  static Future<Map<String, dynamic>> _fetchCreatorProfilesRest(
    dynamic creatorsRaw,
  ) async {
    final creators = creatorsRaw as List? ?? [];
    final uids = creators
        .whereType<Map>()
        .map((c) => c['uid']?.toString() ?? '')
        .where((uid) => uid.isNotEmpty)
        .toSet()
        .toList();
    final Map<String, dynamic> profiles = {};
    if (uids.isEmpty) return profiles;
    await Future.wait(
      uids.map((uid) async {
        final pDoc = await getDocument('profiles/$uid');
        if (pDoc != null) {
          profiles[uid] = pDoc;
        }
      }),
    );
    return profiles;
  }

  static final RegExp _staticOrProbeExtensionRe = RegExp(
    r'\.(?:ico|png|jpe?g|gif|webp|svg|bmp|tiff?|txt|xml|json|js|mjs|css|map|html?|php|asp|aspx|jsp|cgi|env|ini|conf|log|sql|bak|old|swp|yml|yaml|toml|lock|md|woff2?|ttf|otf|eot|pdf|zip|gz|tar|rar|glb)$',
    caseSensitive: false,
  );

  static const Set<String> _knownProbeSlugs = {
    'wp-login',
    'wp-admin',
    'xmlrpc',
    'phpmyadmin',
    'adminer',
    'apple-touch-icon-precomposed',
  };

  /// Returns `true` when [rawCode] looks like a browser asset miss (e.g.
  /// `favicon.ico`, `robots.txt`) or automated scanner probe (`.env`,
  /// `wp-login.php`), so [resolveFullPayload] can short-circuit before
  /// issuing Firestore REST or JS SDK queries.
  static bool isStaticAssetOrProbe(String rawCode) {
    final String clean;
    try {
      clean = Uri.decodeComponent(rawCode).trim();
    } catch (_) {
      return true;
    }
    if (clean.isEmpty) return true;
    if (clean.startsWith('.')) return true;
    if (_staticOrProbeExtensionRe.hasMatch(clean)) return true;
    if (_knownProbeSlugs.contains(clean.toLowerCase())) return true;
    return false;
  }

  static Future<Map<String, dynamic>> resolveFullPayload(String code) async {
    if (isStaticAssetOrProbe(code)) {
      return {'status': "Link '$code' not found."};
    }
    _logVerbose(
        '[PAYLOAD RESOLVER] Beginning payload resolution for path code: "$code"');
    if (kIsWeb) {
      _logVerbose(
          '[PAYLOAD RESOLVER] Context: Client-side browser. Routing to JS SDK channels.');
      return _resolveViaJsSdk(code);
    } else {
      _logVerbose(
          '[PAYLOAD RESOLVER] Context: Server-side container. Routing to REST public endpoints.');
      return _resolveViaRest(code);
    }
  }

  static Future<Map<String, dynamic>> _resolveViaJsSdk(String code) async {
    final payload = <String, dynamic>{};
    try {
      final String cleanCode = Uri.decodeComponent(code).trim();
      final bool isUserRoute = cleanCode.startsWith('@');
      final String handle = isUserRoute ? cleanCode.substring(1) : cleanCode;
      final String codeUpper = handle.toUpperCase();
      final String codeLower = handle.toLowerCase();

      String? resolvedImageId;
      Map<String, dynamic>? resolvedImageDoc;
      String? preferredHostFanzineId;

      // INTERCEPT FIRST: Check local temporary unsaved fanzines in client memory!
      if (!isUserRoute && UnsavedFanzineRegistry.hasCode(cleanCode)) {
        final fz = UnsavedFanzineRegistry.getByCode(cleanCode)!;
        payload['targetFanzineId'] = fz.id;
        payload['status'] = 'fanzine';
        payload['fanzineData'] = ServerFirestoreClient.sanitizeFanzineData({
          'id': fz.id,
          'title': fz.title,
          'volume': fz.volume,
          'issue': fz.issue,
          'wholeNumber': fz.wholeNumber,
          'type': fz.type.name,
          'isLive': fz.isLive,
          'processingStatus': fz.processingStatus,
          'ownerId': fz.ownerId,
          'editors': fz.editors,
          'twoPage': fz.twoPage,
          'hasCover': fz.hasCover,
          'shortCode': fz.shortCode,
          'sourceFile': fz.sourceFile,
          'draftEntities': fz.draftEntities,
          'masterCreators': fz.masterCreators,
          'masterIndicia': fz.masterIndicia,
          'indiciaPageId': fz.indiciaPageId,
          'startMonth': fz.startMonth,
          'startYear': fz.startYear,
          'isSoftPublished': fz.isSoftPublished,
          'series': fz.series,
          'publishedDate': fz.publishedDate,
          'hasManuscript': fz.hasManuscript,
          'manuscriptSheetCount': fz.manuscriptSheetCount,
        });
        final pgs = UnsavedFanzineRegistry.pages[fz.id] ?? [];
        payload['pages'] = pgs
            .map((p) => {
                  'id': p.id,
                  'pageNumber': p.pageNumber,
                  'imageId': p.imageId,
                  'imageUrl': p.imageUrl,
                  'gridUrl': p.gridUrl,
                  'listUrl': p.listUrl,
                  'status': p.status,
                  'templateId': p.templateId,
                  'spreadPosition': p.spreadPosition,
                  'sidePreference': p.sidePreference,
                  'width': p.width,
                  'height': p.height,
                  'is5x8': p.is5x8 ?? true,
                  if (p.text != null) 'text': p.text,
                  if (p.textHtml != null) 'textHtml': p.textHtml,
                  if (p.textHtml != null) 'text_html': p.textHtml,
                  if (p.flowSource != null) 'flowSource': p.flowSource,
                  if (p.sheetHash != null) 'sheetHash': p.sheetHash,
                  if (p.manuscriptSheetIndex != null)
                    'manuscriptSheetIndex': p.manuscriptSheetIndex,
                })
            .toList();
        payload['creatorProfiles'] = <String, Map<String, dynamic>>{};
        payload['imageStats'] = <String, Map<String, dynamic>>{};
        return payload;
      }

      if (isUserRoute) {
        final unRes = await fsGetDoc('usernames/$codeLower');
        final Map<String, dynamic> unDoc = jsonDecode(unRes);
        if (unDoc['exists'] == true) {
          Map<String, dynamic> uData =
              Map<String, dynamic>.from(unDoc['data'] as Map? ?? {});
          if (uData['isAlias'] == true && uData['redirect'] != null) {
            final redir = uData['redirect'].toString().trim().toLowerCase();
            if (redir.isNotEmpty) {
              final rRes = await fsGetDoc('usernames/$redir');
              final Map<String, dynamic> rDoc = jsonDecode(rRes);
              if (rDoc['exists'] == true && rDoc['data'] is Map) {
                uData = Map<String, dynamic>.from(rDoc['data'] as Map);
              }
            }
          }
          payload['targetUserId'] = uData['uid'];
          payload['status'] = 'user';
        } else {
          final prRes = await fsQuery(
              'profiles', 'username', '==', jsonEncode(codeLower), '');
          final List prDocs = jsonDecode(prRes);
          if (prDocs.isNotEmpty) {
            final firstDoc = prDocs.first;
            payload['targetUserId'] = firstDoc['id'];
            payload['status'] = 'user';
            if (firstDoc['data'] is Map) {
              payload['profileData'] = restoreTimestamps(
                Map<String, dynamic>.from(firstDoc['data'] as Map),
              );
            }
          } else {
            final scRes = await fsGetDoc('shortcodes/$codeUpper');
            final Map<String, dynamic> scDoc = jsonDecode(scRes);
            if (scDoc['exists'] == true) {
              final data = scDoc['data'] as Map<String, dynamic>? ?? {};
              if (data['type'] == 'user') {
                payload['targetUserId'] = data['contentId'];
                payload['status'] = 'user';
              }
            }
          }
        }
      } else {
        // First try exact case shortcode (e.g. "QrNsbYA"), then fall back to uppercase (e.g. "QRNSBYA")
        var scRes = await fsGetDoc('shortcodes/$cleanCode');
        var scDoc = jsonDecode(scRes) as Map<String, dynamic>;
        if (scDoc['exists'] != true && cleanCode != codeUpper) {
          scRes = await fsGetDoc('shortcodes/$codeUpper');
          scDoc = jsonDecode(scRes) as Map<String, dynamic>;
        }
        if (scDoc['exists'] == true) {
          final data = scDoc['data'] as Map<String, dynamic>? ?? {};
          final String type = (data['type'] ?? 'fanzine').toString();
          final String contentId = (data['contentId'] ?? '').toString().trim();
          final String scPreferredHost =
              (data['preferredHostFanzineId'] ?? '').toString().trim();

          if (type == 'user') {
            payload['targetUserId'] = contentId;
            payload['status'] = 'user';
          } else if (type == 'image') {
            resolvedImageId = contentId;
            if (scPreferredHost.isNotEmpty) {
              preferredHostFanzineId = scPreferredHost;
            }
          } else {
            payload['targetFanzineId'] =
                scPreferredHost.isNotEmpty ? scPreferredHost : contentId;
            payload['status'] = 'fanzine';
          }
        }

        // Fallback queries on `fanzines.shortCode` / owner's drafts and `images.shortCode`
        if (payload.isEmpty &&
            (resolvedImageId == null || resolvedImageId.isEmpty)) {
          List fzDocs = [];
          try {
            var fzRes = await fsQueryMulti(
              'fanzines',
              [
                {'field': 'shortCode', 'op': '==', 'value': cleanCode},
                {'field': 'isLive', 'op': '==', 'value': true},
              ],
            );
            fzDocs = jsonDecode(fzRes);
            if (fzDocs.isEmpty && cleanCode != codeUpper) {
              fzRes = await fsQueryMulti(
                'fanzines',
                [
                  {'field': 'shortCode', 'op': '==', 'value': codeUpper},
                  {'field': 'isLive', 'op': '==', 'value': true},
                ],
              );
              fzDocs = jsonDecode(fzRes);
            }
            if (fzDocs.isEmpty) {
              fzRes = await fsQueryMulti(
                'fanzines',
                [
                  {'field': 'shortCodeKey', 'op': '==', 'value': codeUpper},
                  {'field': 'isLive', 'op': '==', 'value': true},
                ],
              );
              fzDocs = jsonDecode(fzRes);
            }
          } catch (_) {
            fzDocs = [];
          }

          // Owner-scoped fallback for private drafts whose `shortcodes/{CODE}` doc was missing
          if (fzDocs.isEmpty) {
            final currentUid = getCurrentUserId();
            if (currentUid != null && currentUid.isNotEmpty) {
              try {
                final ownRes = await fsQuery(
                  'fanzines',
                  'ownerId',
                  '==',
                  jsonEncode(currentUid),
                  '',
                );
                final List ownDocs = jsonDecode(ownRes);
                for (final doc in ownDocs) {
                  final id = (doc['id'] ?? '').toString();
                  final d = doc['data'] as Map<String, dynamic>? ?? {};
                  final sc = (d['shortCode'] ?? '').toString().trim();
                  final scKey = (d['shortCodeKey'] ?? '').toString().trim();
                  if (id == cleanCode ||
                      sc.toUpperCase() == codeUpper ||
                      scKey.toUpperCase() == codeUpper) {
                    fzDocs = [doc];
                    // Self-heal missing shortcode registration for this owner's folio
                    if (sc.isNotEmpty) {
                      fsSetDoc(
                        'shortcodes/${sc.toUpperCase()}',
                        jsonEncode({
                          'type': 'fanzine',
                          'contentId': id,
                          'displayCode': sc,
                          'createdAt': WebFieldValue.serverTimestamp(),
                        }),
                        true,
                      ).catchError((_) {});
                    }
                    break;
                  }
                }
              } catch (_) {}
            }
          }

          // Direct fanzine document ID fallback
          if (fzDocs.isEmpty) {
            try {
              final directRes = await fsGetDoc('fanzines/$cleanCode');
              final directDoc = jsonDecode(directRes) as Map<String, dynamic>;
              if (directDoc['exists'] == true) {
                fzDocs = [
                  {'id': cleanCode, 'data': directDoc['data']}
                ];
              }
            } catch (_) {}
          }

          if (fzDocs.isNotEmpty) {
            final firstDoc = fzDocs.first;
            payload['targetFanzineId'] = firstDoc['id'];
            payload['status'] = 'fanzine';
          } else {
            final List<Map<String, String>> imageFallbackQueries = [
              {'field': 'shortCode', 'value': cleanCode},
              if (cleanCode != codeUpper)
                {'field': 'shortCode', 'value': codeUpper},
              {'field': 'originShortCode', 'value': cleanCode},
              if (cleanCode != codeUpper)
                {'field': 'originShortCode', 'value': codeUpper},
            ];
            for (final q in imageFallbackQueries) {
              try {
                final imgQueryRes = await fsQueryMulti(
                  'images',
                  [
                    {'field': q['field']!, 'op': '==', 'value': q['value']!},
                    {'field': 'status', 'op': '==', 'value': 'published'},
                  ],
                );
                final List imgDocs = jsonDecode(imgQueryRes);
                if (imgDocs.isNotEmpty) {
                  final firstImg = imgDocs.first as Map<String, dynamic>;
                  resolvedImageId = firstImg['id']?.toString();
                  if (firstImg['data'] is Map) {
                    resolvedImageDoc = restoreTimestamps(
                      Map<String, dynamic>.from(firstImg['data'] as Map),
                    );
                  }
                  break;
                }
              } catch (_) {}
            }
          }
        }

        // Resolve image shortcode -> host fanzine (or virtual single-page fanzine)
        if (resolvedImageId != null && resolvedImageId.isNotEmpty) {
          if (resolvedImageDoc == null) {
            final imgRes = await fsGetDoc('images/$resolvedImageId');
            final Map<String, dynamic> imgDoc = jsonDecode(imgRes);
            if (imgDoc['exists'] == true && imgDoc['data'] is Map) {
              resolvedImageDoc = restoreTimestamps(
                Map<String, dynamic>.from(imgDoc['data'] as Map),
              );
            }
          }
          if (resolvedImageDoc != null) {
            final String? hostFanzineId = resolveHostFanzineForUgc(
              resolvedImageDoc,
              preferredFanzineId: preferredHostFanzineId,
            );
            if (hostFanzineId != null) {
              payload['targetFanzineId'] = hostFanzineId;
              payload['status'] = 'fanzine';
            } else {
              final profiles = await _fetchCreatorProfilesJs(
                  resolvedImageDoc['creators']);
              payload.addAll(
                buildVirtualUgcPayload(
                  imageId: resolvedImageId,
                  imageDoc: resolvedImageDoc,
                  fallbackShortCode: cleanCode,
                  creatorProfiles: profiles,
                ),
              );
              return payload;
            }
          }
        }
      }

      if (payload['targetUserId'] != null && payload['profileData'] == null) {
        final String userId = payload['targetUserId'].toString();
        if (userId.isNotEmpty) {
          final pRes = await fsGetDoc('profiles/$userId');
          final Map<String, dynamic> pDoc = jsonDecode(pRes);
          if (pDoc['exists'] == true && pDoc['data'] is Map) {
            payload['profileData'] = restoreTimestamps(
              Map<String, dynamic>.from(pDoc['data'] as Map),
            );
          }
        }
      }

      if (payload['targetFanzineId'] != null &&
          !payload['targetFanzineId'].toString().startsWith('ugc_')) {
        final String fanzineId = payload['targetFanzineId'];
        final fzResults = await Future.wait([
          fsGetDoc('fanzines/$fanzineId'),
          fsQuery('fanzines/$fanzineId/pages', '', '', '', 'pageNumber')
        ]);
        final Map<String, dynamic> fzDoc = jsonDecode(fzResults[0]);
        final List pagesListRaw = jsonDecode(fzResults[1]);
        if (fzDoc['exists'] == true) {
          final Map<String, dynamic> fzData = fzDoc['data'] ?? {};
          payload['fanzineData'] = ServerFirestoreClient.sanitizeFanzineData(
              restoreTimestamps(fzData));
          final pagesList = pagesListRaw.map((p) {
            final Map<String, dynamic> mapItem = p;
            final d = restoreTimestamps(mapItem['data']);
            d['id'] = mapItem['id'];
            return d;
          }).toList();
          pagesList.sort((a, b) {
            final int pA = (a['pageNumber'] as num?)?.toInt() ?? 0;
            final int pB = (b['pageNumber'] as num?)?.toInt() ?? 0;
            return pA.compareTo(pB);
          });
          payload['pages'] = pagesList;

          if (resolvedImageId != null && resolvedImageId.isNotEmpty) {
            final int? matchedPage =
                findPageNumberForImage(pagesList, resolvedImageId);
            if (matchedPage != null) {
              payload['targetPageNumber'] = matchedPage;
            }
          }

          final creators = fzData['masterCreators'] as List? ?? [];
          final uidsToFetch = creators
              .whereType<Map>()
              .map((c) => c['uid'] as String?)
              .whereType<String>()
              .where((uid) => uid.isNotEmpty)
              .toSet()
              .toList();
          final Map<String, dynamic> creatorProfiles = {};
          final Map<String, dynamic> imageStats = {};
          final List<Future<void>> parallelFetches = [];

          for (final uid in uidsToFetch) {
            parallelFetches.add(
              fsGetDoc('profiles/$uid').then((pRes) {
                final Map<String, dynamic> pDoc = jsonDecode(pRes);
                if (pDoc['exists'] == true) {
                  creatorProfiles[uid] = restoreTimestamps(pDoc['data']);
                }
              }),
            );
          }

          for (final page in pagesList) {
            final imageId = page['imageId'];
            if (imageId != null && imageId.isNotEmpty) {
              parallelFetches.add(
                fsGetDoc('images/$imageId').then((imgRes) {
                  final Map<String, dynamic> imgDoc = jsonDecode(imgRes);
                  if (imgDoc['exists'] == true) {
                    final Map<String, dynamic> imgData =
                        imgDoc['data'] ?? {};
                    imageStats[imageId] = {
                      'likeCount': imgData['likeCount'] ?? 0,
                      'commentCount': imgData['commentCount'] ?? 0,
                      'regListCount': imgData['regListCount'] ?? 0,
                      'anonListCount': imgData['anonListCount'] ?? 0,
                      'regGridCount': imgData['regGridCount'] ?? 0,
                      'anonGridCount': imgData['anonGridCount'] ?? 0,
                      if (imgData['shortCode'] != null)
                        'shortCode': imgData['shortCode'],
                      if (imgData['originShortCode'] != null)
                        'originShortCode': imgData['originShortCode'],
                      if (imgData['originFolioId'] != null)
                        'originFolioId': imgData['originFolioId'],
                      if (imgData['originFolioTitle'] != null)
                        'originFolioTitle': imgData['originFolioTitle'],
                      if (imgData['isGame'] == true) 'isGame': true,
                      if (imgData['youtubeId'] != null)
                        'youtubeId': imgData['youtubeId'],
                      if (imgData['isIndiciaPage'] == true)
                        'isIndiciaPage': true,
                    };
                  }
                }),
              );
            }
          }
          await Future.wait(parallelFetches);
          payload['creatorProfiles'] = creatorProfiles;
          payload['imageStats'] = imageStats;
        } else if (resolvedImageId != null &&
            resolvedImageId.isNotEmpty &&
            resolvedImageDoc != null) {
          final profiles =
              await _fetchCreatorProfilesJs(resolvedImageDoc['creators']);
          payload
            ..clear()
            ..addAll(
              buildVirtualUgcPayload(
                imageId: resolvedImageId,
                imageDoc: resolvedImageDoc,
                fallbackShortCode: cleanCode,
                creatorProfiles: profiles,
              ),
            );
        }
      }
    } catch (e) {
      print('Error resolving client-side payload: $e');
      payload['status'] = 'Error: $e';
    }
    if (payload.isEmpty && !payload.containsKey('status')) {
      payload['status'] = "Link '$code' not found.";
    }
    return payload;
  }

  static Future<Map<String, dynamic>> _resolveViaRest(String code) async {
    final payload = <String, dynamic>{};
    try {
      final String cleanCode = Uri.decodeComponent(code).trim();
      final bool isUserRoute = cleanCode.startsWith('@');
      final String handle = isUserRoute ? cleanCode.substring(1) : cleanCode;
      final String codeUpper = handle.toUpperCase();
      final String codeLower = handle.toLowerCase();

      String? resolvedImageId;
      Map<String, dynamic>? resolvedImageDoc;
      String? preferredHostFanzineId;

      if (isUserRoute) {
        var usernameDoc = await getDocument('usernames/$codeLower');
        if (usernameDoc != null &&
            usernameDoc['isAlias'] == true &&
            usernameDoc['redirect'] != null) {
          final redir = usernameDoc['redirect'].toString().trim().toLowerCase();
          if (redir.isNotEmpty) {
            usernameDoc = await getDocument('usernames/$redir') ?? usernameDoc;
          }
        }
        if (usernameDoc != null) {
          payload['targetUserId'] = usernameDoc['uid'];
          payload['status'] = 'user';
          _logVerbose(
              '[RESOLVE REST] Successfully mapped "@$handle" to target User ID: "${usernameDoc['uid']}"');
        } else {
          final profileDocs = await runQuery(
              collectionId: 'profiles',
              fieldPath: 'username',
              value: codeLower);
          if (profileDocs.isNotEmpty) {
            payload['targetUserId'] = profileDocs.first['id'];
            payload['status'] = 'user';
            payload['profileData'] = profileDocs.first;
            _logVerbose(
                '[RESOLVE REST] Query matched "@$handle". Target ID: "${profileDocs.first['id']}"');
          } else {
            final scDoc = await getDocument('shortcodes/$codeUpper');
            if (scDoc != null && scDoc['type'] == 'user') {
              payload['targetUserId'] = scDoc['contentId'];
              payload['status'] = 'user';
            }
          }
        }
      } else {
        // First try exact case shortcode (e.g. "QrNsbYA"), then fall back to uppercase (e.g. "QRNSBYA")
        var scDoc = await getDocument('shortcodes/$cleanCode');
        if (scDoc == null && cleanCode != codeUpper) {
          scDoc = await getDocument('shortcodes/$codeUpper');
        }
        if (scDoc != null) {
          final String type = (scDoc['type'] ?? 'fanzine').toString();
          final String contentId = (scDoc['contentId'] ?? '').toString().trim();
          final String scPreferredHost =
              (scDoc['preferredHostFanzineId'] ?? '').toString().trim();

          if (type == 'user') {
            payload['targetUserId'] = contentId;
            payload['status'] = 'user';
          } else if (type == 'image') {
            resolvedImageId = contentId;
            if (scPreferredHost.isNotEmpty) {
              preferredHostFanzineId = scPreferredHost;
            }
          } else {
            payload['targetFanzineId'] =
                scPreferredHost.isNotEmpty ? scPreferredHost : contentId;
            payload['status'] = 'fanzine';
          }
          _logVerbose(
              '[RESOLVE REST] Successfully mapped code "$cleanCode" (type: $type) to contentId: "$contentId"');
        } else {
          var fzDocs = await runQuery(
            collectionId: 'fanzines',
            fieldPath: 'shortCode',
            value: cleanCode,
            extraEquals: const {'isLive': true},
          );
          if (fzDocs.isEmpty && cleanCode != codeUpper) {
            fzDocs = await runQuery(
              collectionId: 'fanzines',
              fieldPath: 'shortCode',
              value: codeUpper,
              extraEquals: const {'isLive': true},
            );
          }
          if (fzDocs.isEmpty) {
            fzDocs = await runQuery(
              collectionId: 'fanzines',
              fieldPath: 'shortCodeKey',
              value: codeUpper,
              extraEquals: const {'isLive': true},
            );
          }
          if (fzDocs.isNotEmpty) {
            payload['targetFanzineId'] = fzDocs.first['id'];
            payload['status'] = 'fanzine';
            _logVerbose(
                '[RESOLVE REST] Query matched fanzine shortcode. Target ID: "${fzDocs.first['id']}"');
          } else {
            final List<Map<String, String>> imageFallbackQueries = [
              {'field': 'shortCode', 'value': cleanCode},
              if (cleanCode != codeUpper)
                {'field': 'shortCode', 'value': codeUpper},
              {'field': 'originShortCode', 'value': cleanCode},
              if (cleanCode != codeUpper)
                {'field': 'originShortCode', 'value': codeUpper},
            ];
            for (final q in imageFallbackQueries) {
              final imgDocs = await runQuery(
                collectionId: 'images',
                fieldPath: q['field']!,
                value: q['value']!,
                extraEquals: const {'status': 'published'},
              );
              if (imgDocs.isNotEmpty) {
                resolvedImageDoc = imgDocs.first;
                resolvedImageId = resolvedImageDoc['id']?.toString();
                _logVerbose(
                    '[RESOLVE REST] Query matched image ${q['field']} == "${q['value']}". Image ID: "$resolvedImageId"');
                break;
              }
            }
          }
        }

        // Resolve image shortcode -> host fanzine (or virtual single-page fanzine)
        if (resolvedImageId != null && resolvedImageId.isNotEmpty) {
          resolvedImageDoc ??= await getDocument('images/$resolvedImageId');
          if (resolvedImageDoc != null) {
            final String? hostFanzineId = resolveHostFanzineForUgc(
              resolvedImageDoc,
              preferredFanzineId: preferredHostFanzineId,
            );
            if (hostFanzineId != null) {
              payload['targetFanzineId'] = hostFanzineId;
              payload['status'] = 'fanzine';
            } else if (resolvedImageDoc['status'] == 'published') {
              final profiles = await _fetchCreatorProfilesRest(
                  resolvedImageDoc['creators']);
              payload.addAll(
                buildVirtualUgcPayload(
                  imageId: resolvedImageId,
                  imageDoc: resolvedImageDoc,
                  fallbackShortCode: cleanCode,
                  creatorProfiles: profiles,
                ),
              );
              return payload;
            } else {
              // Defense-in-depth: never embed non-published image metadata in SSR HTML.
              payload['targetFanzineId'] = 'ugc_$resolvedImageId';
              payload['status'] = 'fanzine';
              return payload;
            }
          }
        }
      }

      if (payload['targetUserId'] != null && payload['profileData'] == null) {
        final String userId = payload['targetUserId'].toString();
        if (userId.isNotEmpty) {
          final profileDoc = await getDocument('profiles/$userId');
          if (profileDoc != null) {
            payload['profileData'] = profileDoc;
            _logVerbose(
                '[RESOLVE REST] Preloaded public profile metadata for User ID: "$userId"');
          }
        }
      }

      if (payload['targetFanzineId'] != null &&
          !payload['targetFanzineId'].toString().startsWith('ugc_')) {
        final String fanzineId = payload['targetFanzineId'];
        _logVerbose(
            '[RESOLVE REST] Gathering fanzine data and page matrices for ID: "$fanzineId"');
        final fzDataResults = await Future.wait([
          getDocument('fanzines/$fanzineId'),
          getCollection('fanzines/$fanzineId/pages'),
        ]);

        final Map<String, dynamic>? fanzineData =
            fzDataResults[0] as Map<String, dynamic>?;
        final List<Map<String, dynamic>> pagesList =
            (fzDataResults[1] as List).cast<Map<String, dynamic>>();

        final bool isFanzinePublic = fanzineData != null &&
            (fanzineData['isLive'] == true || fanzineData['status'] == 'live');

        if (isFanzinePublic) {
          payload['fanzineData'] =
              ServerFirestoreClient.sanitizeFanzineData(fanzineData);
          pagesList.sort((a, b) {
            final int pA = (a['pageNumber'] as num?)?.toInt() ?? 0;
            final int pB = (b['pageNumber'] as num?)?.toInt() ?? 0;
            return pA.compareTo(pB);
          });
          payload['pages'] = pagesList;

          if (resolvedImageId != null && resolvedImageId.isNotEmpty) {
            final int? matchedPage =
                findPageNumberForImage(pagesList, resolvedImageId);
            if (matchedPage != null) {
              payload['targetPageNumber'] = matchedPage;
            }
          }

          final creators = fanzineData['masterCreators'] as List? ?? [];
          final Set<String> uidsToFetch = creators
              .whereType<Map>()
              .map((c) => c['uid'] as String?)
              .whereType<String>()
              .toSet();
          final Map<String, dynamic> creatorProfiles = {};
          final Map<String, dynamic> imageStats = {};
          final List<Future<void>> parallelFetches = [];

          for (final uid in uidsToFetch) {
            parallelFetches.add(
              getDocument('profiles/$uid').then((pDoc) {
                if (pDoc != null) {
                  creatorProfiles[uid] = pDoc;
                }
              }),
            );
          }

          for (final page in pagesList) {
            final imageId = page['imageId'];
            if (imageId != null && imageId.isNotEmpty) {
              parallelFetches.add(
                getDocument('images/$imageId').then((imgDoc) {
                  if (imgDoc != null) {
                    imageStats[imageId] = {
                      'likeCount': imgDoc['likeCount'] ?? 0,
                      'commentCount': imgDoc['commentCount'] ?? 0,
                      'regListCount': imgDoc['regListCount'] ?? 0,
                      'anonListCount': imgDoc['anonListCount'] ?? 0,
                      'regGridCount': imgDoc['regGridCount'] ?? 0,
                      'anonGridCount': imgDoc['anonGridCount'] ?? 0,
                      if (imgDoc['shortCode'] != null)
                        'shortCode': imgDoc['shortCode'],
                      if (imgDoc['originShortCode'] != null)
                        'originShortCode': imgDoc['originShortCode'],
                      if (imgDoc['originFolioId'] != null)
                        'originFolioId': imgDoc['originFolioId'],
                      if (imgDoc['originFolioTitle'] != null)
                        'originFolioTitle': imgDoc['originFolioTitle'],
                      if (imgDoc['isGame'] == true) 'isGame': true,
                      if (imgDoc['youtubeId'] != null)
                        'youtubeId': imgDoc['youtubeId'],
                      if (imgDoc['isIndiciaPage'] == true)
                        'isIndiciaPage': true,
                    };
                  }
                }),
              );
            }
          }
          await Future.wait(parallelFetches);
          payload['creatorProfiles'] = creatorProfiles;
          payload['imageStats'] = imageStats;
          _logVerbose(
              '[RESOLVE REST] Preloaded Creator and Image Stats payload successfully built!');
        } else if (fanzineData == null &&
            resolvedImageId != null &&
            resolvedImageId.isNotEmpty &&
            resolvedImageDoc != null &&
            resolvedImageDoc['status'] == 'published') {
          final profiles =
              await _fetchCreatorProfilesRest(resolvedImageDoc['creators']);
          payload
            ..clear()
            ..addAll(
              buildVirtualUgcPayload(
                imageId: resolvedImageId,
                imageDoc: resolvedImageDoc,
                fallbackShortCode: cleanCode,
                creatorProfiles: profiles,
              ),
            );
        } else {
          // Defense-in-depth: never serialize private/draft fanzine metadata or pages in SSR HTML.
          _logVerbose(
              '[RESOLVE REST] Skipping SSR preloaded payload for private/unavailable fanzine: "$fanzineId"');
        }
      }
    } catch (e, stack) {
      print('[RESOLVE REST EXCEPTION] Master Exception occurred: $e\n$stack');
      payload['status'] = 'Error: $e';
    }
    if (payload.isEmpty) {
      payload['status'] = "Link '$code' not found.";
      _logVerbose(
          '[RESOLVE REST WARNING] No target entity mapped. Resolving with empty lookup payload.');
    }
    return payload;
  }
}