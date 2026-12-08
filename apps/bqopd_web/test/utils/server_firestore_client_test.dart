import 'dart:async';
import 'dart:convert';
import 'package:bqopd_web/utils/server_firestore_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('ServerFirestoreClient.resolveHostFanzineForUgc', () {
    test('prefers explicit preferredFanzineId over originFolioId and usedInFanzines', () {
      final imageDoc = <String, dynamic>{
        'originFolioId': 'folio_origin',
        'usedInFanzines': ['issue_1', 'issue_2'],
      };

      final host = ServerFirestoreClient.resolveHostFanzineForUgc(
        imageDoc,
        preferredFanzineId: '  ad_steered_issue  ',
      );

      expect(host, equals('ad_steered_issue'));
    });

    test('uses originFolioId when preferredFanzineId is omitted or blank', () {
      final imageDoc = <String, dynamic>{
        'originFolioId': 'folio_origin',
        'usedInFanzines': ['second_issue', 'folio_origin'],
      };

      expect(
        ServerFirestoreClient.resolveHostFanzineForUgc(imageDoc),
        equals('folio_origin'),
      );
      expect(
        ServerFirestoreClient.resolveHostFanzineForUgc(
          imageDoc,
          preferredFanzineId: '   ',
        ),
        equals('folio_origin'),
      );
    });

    test('falls back to first non-empty entry in usedInFanzines when originFolioId is missing', () {
      final imageDoc = <String, dynamic>{
        'originFolioId': '',
        'usedInFanzines': ['', '  ', 'host_issue_A', 'host_issue_B'],
      };

      expect(
        ServerFirestoreClient.resolveHostFanzineForUgc(imageDoc),
        equals('host_issue_A'),
      );
    });

    test('returns null for unattached single-image upload', () {
      final imageDoc = <String, dynamic>{
        'shortCode': 'IMG1234',
        'originShortCode': 'IMG1234',
        'fileUrl': 'https://example.com/img.webp',
      };

      expect(
        ServerFirestoreClient.resolveHostFanzineForUgc(imageDoc),
        isNull,
      );
    });
  });

  group('ServerFirestoreClient.findPageNumberForImage', () {
    test('returns matching pageNumber when imageId sits inside host fanzine', () {
      final pages = <Map<String, dynamic>>[
        {'id': 'p1', 'pageNumber': 1, 'imageId': 'img_1'},
        {'id': 'p2', 'pageNumber': 2, 'imageId': 'img_2'},
        {'id': 'p3', 'pageNumber': 3, 'imageId': 'img_target'},
      ];

      expect(
        ServerFirestoreClient.findPageNumberForImage(pages, 'img_target'),
        equals(3),
      );
    });

    test('falls back to 1-based position when pageNumber is missing', () {
      final pages = <Map<String, dynamic>>[
        {'id': 'p1', 'imageId': 'img_1'},
        {'id': 'p2', 'imageId': 'img_target'},
      ];

      expect(
        ServerFirestoreClient.findPageNumberForImage(pages, 'img_target'),
        equals(2),
      );
    });

    test('returns null when imageId is not in pages', () {
      final pages = <Map<String, dynamic>>[
        {'id': 'p1', 'pageNumber': 1, 'imageId': 'img_1'},
      ];

      expect(
        ServerFirestoreClient.findPageNumberForImage(pages, 'img_other'),
        isNull,
      );
    });
  });

  group('ServerFirestoreClient.buildVirtualUgcPayload', () {
    test('synthesizes a single-page virtual fanzine payload for unattached image', () {
      final imageDoc = <String, dynamic>{
        'title': 'Lone Drawing',
        'indicia': 'Drawn in 2026',
        'uploaderId': 'user_42',
        'shortCode': 'UGC7777',
        'originShortCode': 'UGC7777',
        'fileUrl': 'https://cdn.example.com/orig.webp',
        'listUrl': 'https://cdn.example.com/list.webp',
        'gridUrl': 'https://cdn.example.com/grid.webp',
        'width': 1000,
        'height': 1600,
        'is5x8': true,
        'status': 'published',
        'likeCount': 5,
        'creators': [
          {'uid': 'user_42', 'name': 'Alice', 'role': 'Artist'},
        ],
      };

      final payload = ServerFirestoreClient.buildVirtualUgcPayload(
        imageId: 'img_999',
        imageDoc: imageDoc,
        fallbackShortCode: 'UGC7777',
        creatorProfiles: {
          'user_42': {'username': 'alice', 'displayName': 'Alice'},
        },
      );

      expect(payload['targetFanzineId'], equals('ugc_img_999'));
      expect(payload['targetPageNumber'], equals(1));
      expect(payload['status'], equals('fanzine'));

      final fanzineData = payload['fanzineData'] as Map<String, dynamic>;
      expect(fanzineData['id'], equals('ugc_img_999'));
      expect(fanzineData['title'], equals('Lone Drawing'));
      expect(fanzineData['isLive'], isTrue);
      expect(fanzineData['status'], equals('live'));
      expect(fanzineData['twoPage'], isFalse);
      expect(fanzineData['shortCode'], equals('UGC7777'));
      expect(fanzineData['masterIndicia'], equals('Drawn in 2026'));

      final pages = payload['pages'] as List;
      expect(pages, hasLength(1));
      expect(pages.first['imageId'], equals('img_999'));
      expect(pages.first['pageNumber'], equals(1));
      expect(pages.first['listUrl'], equals('https://cdn.example.com/list.webp'));

      final stats = payload['imageStats'] as Map<String, dynamic>;
      expect(stats['img_999']['likeCount'], equals(5));
      expect(stats['img_999']['originShortCode'], equals('UGC7777'));
    });

    test('respects draft status on unattached image', () {
      final payload = ServerFirestoreClient.buildVirtualUgcPayload(
        imageId: 'img_draft',
        imageDoc: {
          'fileName': 'sketch.png',
          'status': 'draft',
          'fileUrl': 'https://cdn.example.com/sketch.png',
        },
        fallbackShortCode: 'DRFT123',
      );

      final fanzineData = payload['fanzineData'] as Map<String, dynamic>;
      expect(fanzineData['title'], equals('sketch.png'));
      expect(fanzineData['isLive'], isFalse);
      expect(fanzineData['status'], equals('draft'));
    });
  });

  group('ServerFirestoreClient.resolveApiKey', () {
    test('prefers SERVER_FIREBASE_API_KEY over FIREBASE_WEB_API_KEY and default', () {
      final resolved = ServerFirestoreClient.resolveApiKey(
        envLookup: (name) => switch (name) {
          'SERVER_FIREBASE_API_KEY' => 'server-only-key',
          'FIREBASE_WEB_API_KEY' => 'fallback-env-key',
          _ => null,
        },
      );
      expect(resolved, equals('server-only-key'));
    });

    test('falls back to FIREBASE_WEB_API_KEY when SERVER_FIREBASE_API_KEY is absent', () {
      final resolved = ServerFirestoreClient.resolveApiKey(
        envLookup: (name) => switch (name) {
          'FIREBASE_WEB_API_KEY' => 'runtime-web-key',
          _ => null,
        },
      );
      expect(resolved, equals('runtime-web-key'));
    });

    test('falls back to default key when no runtime env vars are set', () {
      final resolved = ServerFirestoreClient.resolveApiKey(
        envLookup: (_) => null,
      );
      expect(resolved, isNotEmpty);
    });
  });

  group('ServerFirestoreClient.resolveProjectId & resolveBaseUrl', () {
    test('uses FIREBASE_PROJECT_ID and FIRESTORE_EMULATOR_HOST when set', () {
      expect(
        ServerFirestoreClient.resolveProjectId(
          envLookup: (k) => k == 'FIREBASE_PROJECT_ID' ? 'bqopd-staging' : null,
        ),
        equals('bqopd-staging'),
      );
      expect(
        ServerFirestoreClient.resolveBaseUrl(
          envLookup: (k) => switch (k) {
            'FIREBASE_PROJECT_ID' => 'bqopd-staging',
            'FIRESTORE_EMULATOR_HOST' => '127.0.0.1:8088',
            _ => null,
          },
        ),
        equals('http://127.0.0.1:8088/v1/projects/bqopd-staging/databases/(default)/documents'),
      );
    });

    test('defaults to production project and HTTPS Firestore API', () {
      expect(
        ServerFirestoreClient.resolveBaseUrl(envLookup: (_) => null),
        equals('https://firestore.googleapis.com/v1/projects/bqopd-9ce06/databases/(default)/documents'),
      );
    });
  });

  group('ServerFirestoreClient.isStaticAssetOrProbe', () {
    test('detects browser asset requests and scanner probes', () {
      for (final probe in [
        '',
        '   ',
        'favicon.ico',
        'apple-touch-icon.png',
        'apple-touch-icon-precomposed.png',
        'robots.txt',
        'sitemap.xml',
        '.env',
        '.git',
        '.well-known',
        'wp-login.php',
        'wp-admin',
        'main.dart.js.map',
        'styles.css',
      ]) {
        expect(
          ServerFirestoreClient.isStaticAssetOrProbe(probe),
          isTrue,
          reason: 'Expected "$probe" to be short-circuited',
        );
      }
    });

    test('allows valid shortcodes, handles, and fanzine IDs', () {
      for (final valid in [
        'WRbqopdA',
        '@alice',
        '@zine_maker-99',
        'folio_1795679052949',
        'ABC1234',
      ]) {
        expect(
          ServerFirestoreClient.isStaticAssetOrProbe(valid),
          isFalse,
          reason: 'Expected "$valid" not to be blocked',
        );
      }
    });

    test('resolveFullPayload short-circuits probes immediately without Firestore calls', () async {
      final res = await ServerFirestoreClient.resolveFullPayload('favicon.ico');
      expect(res['status'], equals("Link 'favicon.ico' not found."));
      expect(res['targetFanzineId'], isNull);
      expect(res['targetUserId'], isNull);
    });
  });

  group('ServerFirestoreClient.getCollection pagination & timeouts', () {
    test('requests pageSize=300 and paginates across nextPageToken', () async {
      final requestedUris = <Uri>[];
      final mockClient = MockClient((request) async {
        requestedUris.add(request.url);
        final pageToken = request.url.queryParameters['pageToken'];
        if (pageToken == null) {
          return http.Response(
            jsonEncode({
              'documents': List.generate(
                20,
                (i) => {
                  'name': 'projects/bqopd-9ce06/databases/(default)/documents/fanzines/fz1/pages/p${i + 1}',
                  'fields': {
                    'pageNumber': {'integerValue': '${i + 1}'},
                  },
                },
              ),
              'nextPageToken': 'token_page_2',
            }),
            200,
          );
        }
        expect(pageToken, equals('token_page_2'));
        return http.Response(
          jsonEncode({
            'documents': List.generate(
              6,
              (i) => {
                'name': 'projects/bqopd-9ce06/databases/(default)/documents/fanzines/fz1/pages/p${i + 21}',
                'fields': {
                  'pageNumber': {'integerValue': '${i + 21}'},
                },
              },
            ),
          }),
          200,
        );
      });

      final pages = await ServerFirestoreClient.getCollection(
        'fanzines/fz1/pages',
        client: mockClient,
      );

      expect(pages, hasLength(26));
      expect(pages.first['id'], equals('p1'));
      expect(pages.last['id'], equals('p26'));
      expect(requestedUris, hasLength(2));
      expect(requestedUris[0].queryParameters['pageSize'], equals('300'));
      expect(requestedUris[1].queryParameters['pageSize'], equals('300'));
      expect(requestedUris[1].queryParameters['pageToken'], equals('token_page_2'));
    });

    test('getDocument returns null gracefully when HTTP request throws', () async {
      final mockClient = MockClient((_) async {
        throw TimeoutException('Simulated upstream stall');
      });

      final doc = await ServerFirestoreClient.getDocument(
        'fanzines/fz1',
        client: mockClient,
      );
      expect(doc, isNull);
    });

    test('runQuery sends compositeFilter with boolean/string extraEquals when provided', () async {
      Map<String, dynamic>? capturedBody;
      final mockClient = MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode([
            {
              'document': {
                'name': 'projects/bqopd-9ce06/databases/(default)/documents/fanzines/fz_live',
                'fields': {
                  'shortCode': {'stringValue': 'LIVE123'},
                  'isLive': {'booleanValue': true},
                },
              }
            }
          ]),
          200,
        );
      });

      final docs = await ServerFirestoreClient.runQuery(
        collectionId: 'fanzines',
        fieldPath: 'shortCode',
        value: 'LIVE123',
        extraEquals: const {'isLive': true},
        client: mockClient,
      );

      expect(docs, hasLength(1));
      expect(docs.first['id'], equals('fz_live'));
      final where = capturedBody!['structuredQuery']['where'] as Map<String, dynamic>;
      final composite = where['compositeFilter'] as Map<String, dynamic>;
      expect(composite['op'], equals('AND'));
      final filters = composite['filters'] as List;
      expect(filters, hasLength(2));
      expect(filters[0]['fieldFilter']['field']['fieldPath'], equals('shortCode'));
      expect(filters[1]['fieldFilter']['field']['fieldPath'], equals('isLive'));
      expect(filters[1]['fieldFilter']['value'], equals({'booleanValue': true}));
    });

    test('buildSitemapXml emits homepage, live fanzines, and non-reserved profiles as valid XML', () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final col = body['structuredQuery']['from'][0]['collectionId'];
        if (col == 'fanzines') {
          return http.Response(
            jsonEncode([
              {
                'document': {
                  'name': 'projects/bqopd-9ce06/databases/(default)/documents/fanzines/fz1',
                  'fields': {
                    'shortCode': {'stringValue': 'ZINE42'},
                    'updatedAt': {'timestampValue': '2026-12-01T10:00:00Z'},
                  },
                },
              },
            ]),
            200,
          );
        }
        return http.Response(
          jsonEncode([
            {
              'document': {
                'name': 'projects/bqopd-9ce06/databases/(default)/documents/profiles/u1',
                'fields': {
                  'username': {'stringValue': 'alice'},
                  'updatedAt': {'timestampValue': '2026-12-02T12:00:00Z'},
                },
              },
            },
            {
              'document': {
                'name': 'projects/bqopd-9ce06/databases/(default)/documents/profiles/u2',
                'fields': {
                  'username': {'stringValue': 'admin'},
                },
              },
            },
          ]),
          200,
        );
      });

      final xml = await ServerFirestoreClient.buildSitemapXml(client: client);
      expect(xml, contains('<?xml version="1.0" encoding="UTF-8"?>'));
      expect(xml, contains('<loc>https://bqopd.com/</loc>'));
      expect(xml, contains('<loc>https://bqopd.com/ZINE42</loc>'));
      expect(xml, contains('<lastmod>2026-12-01</lastmod>'));
      expect(xml, contains('<loc>https://bqopd.com/@alice</loc>'));
      expect(xml, contains('<lastmod>2026-12-02</lastmod>'));
      expect(xml, isNot(contains('https://bqopd.com/@admin')));
    });
  });

  group('ServerFirestoreClient Cloud Run Metadata OAuth (Carry-Over 3A)', () {
    tearDown(() {
      ServerFirestoreClient.resetAuthTokenCacheForTesting();
    });

    test('fetches, caches, and refreshes Metadata Server OAuth token on Cloud Run', () async {
      DateTime fakeNow = DateTime.utc(2026, 12, 1, 12, 0, 0);
      ServerFirestoreClient.resetAuthTokenCacheForTesting(clock: () => fakeNow);

      int metadataCalls = 0;
      String? capturedAuthHeader;
      Uri? capturedDocUri;

      final client = MockClient((request) async {
        if (request.url.host == 'metadata.google.internal') {
          metadataCalls++;
          expect(request.headers['Metadata-Flavor'], equals('Google'));
          return http.Response(
            jsonEncode({'access_token': 'gcp_oauth_tok_$metadataCalls', 'expires_in': 300}),
            200,
          );
        }
        capturedAuthHeader = request.headers['Authorization'];
        capturedDocUri = request.url;
        return http.Response(
          jsonEncode({
            'name': 'projects/bqopd-9ce06/databases/(default)/documents/fanzines/fz_1',
            'fields': {'title': {'stringValue': 'Live Zine'}, 'isLive': {'booleanValue': true}},
          }),
          200,
        );
      });

      String? cloudRunEnv(String k) => k == 'K_SERVICE' ? 'bqopd-web' : null;

      // 1st call fetches token and sends Bearer auth without ?key=
      final doc1 = await ServerFirestoreClient.getDocument('fanzines/fz_1', client: client, envLookup: cloudRunEnv);
      expect(doc1?['title'], equals('Live Zine'));
      expect(metadataCalls, equals(1));
      expect(capturedAuthHeader, equals('Bearer gcp_oauth_tok_1'));
      expect(capturedDocUri?.queryParameters.containsKey('key'), isFalse);

      // 2nd call within TTL reuses cached token
      fakeNow = fakeNow.add(const Duration(seconds: 120));
      await ServerFirestoreClient.getDocument('fanzines/fz_1', client: client, envLookup: cloudRunEnv);
      expect(metadataCalls, equals(1));
      expect(capturedAuthHeader, equals('Bearer gcp_oauth_tok_1'));

      // Call after (300 - 60)s expiry margin refreshes token
      fakeNow = fakeNow.add(const Duration(seconds: 150));
      await ServerFirestoreClient.getDocument('fanzines/fz_1', client: client, envLookup: cloudRunEnv);
      expect(metadataCalls, equals(2));
      expect(capturedAuthHeader, equals('Bearer gcp_oauth_tok_2'));
    });

    test('skips metadata OAuth when running against FIRESTORE_EMULATOR_HOST', () async {
      expect(
        ServerFirestoreClient.isCloudRunEnvironment(
          envLookup: (k) => switch (k) {
            'K_SERVICE' => 'bqopd-web',
            'FIRESTORE_EMULATOR_HOST' => '127.0.0.1:8088',
            _ => null,
          },
        ),
        isFalse,
      );
    });
  });
}
