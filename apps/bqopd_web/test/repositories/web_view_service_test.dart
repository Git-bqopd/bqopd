import 'dart:convert';
import 'package:bqopd_core/bqopd_core.dart';
import 'package:bqopd_web/repositories/web_view_service.dart';
import 'package:test/test.dart';

void main() {
  group('WebViewService.resolveCounterField', () {
    test('maps authenticated and anonymous grid/list views to exact Firestore fields', () {
      expect(
        WebViewService.resolveCounterField(
          type: ViewType.list,
          isAuthenticated: true,
        ),
        equals('regListCount'),
      );
      expect(
        WebViewService.resolveCounterField(
          type: ViewType.list,
          isAuthenticated: false,
        ),
        equals('anonListCount'),
      );
      expect(
        WebViewService.resolveCounterField(
          type: ViewType.grid,
          isAuthenticated: true,
        ),
        equals('regGridCount'),
      );
      expect(
        WebViewService.resolveCounterField(
          type: ViewType.grid,
          isAuthenticated: false,
        ),
        equals('anonGridCount'),
      );
    });
  });

  group('WebViewService.recordView deduplication & counter updates', () {
    late List<({String path, Map<String, dynamic> payload})> updates;
    late List<({String path, Map<String, dynamic> payload})> logs;
    late Map<String, String> mockSessionStorage;
    String? activeUid;
    bool activeIsAnonymous = false;

    setUp(() {
      WebViewService.resetSessionCacheForTesting();
      updates = [];
      logs = [];
      mockSessionStorage = {};
      activeUid = null;
      activeIsAnonymous = false;
    });

    WebViewService buildService() {
      return WebViewService(
        debounceDuration: const Duration(milliseconds: 10),
        storageReader: (key) => mockSessionStorage[key],
        storageWriter: (key, val) => mockSessionStorage[key] = val,
        currentUserIdProvider: () => activeUid,
        isAnonymousProvider: () => activeIsAnonymous,
        updateDocFn: (path, dataJson) async {
          updates.add((
          path: path,
          payload: jsonDecode(dataJson) as Map<String, dynamic>,
          ));
        },
        addDocFn: (path, dataJson) async {
          logs.add((
          path: path,
          payload: jsonDecode(dataJson) as Map<String, dynamic>,
          ));
          return 'log_${logs.length}';
        },
      );
    }

    test('increments anonListCount once per session for unauthenticated readers', () async {
      final service = buildService();

      await service.recordView(
        imageId: 'img_alpha_01',
        pageId: 'page_1',
        fanzineId: 'fz_001',
        fanzineTitle: 'The Fantasy Fan',
        type: ViewType.list,
      );

      // Duplicate view of the same (imageId, ViewType.list) in the same session should be skipped
      await service.recordView(
        imageId: 'img_alpha_01',
        pageId: 'page_1',
        fanzineId: 'fz_001',
        fanzineTitle: 'The Fantasy Fan',
        type: ViewType.list,
      );

      expect(updates, hasLength(1));
      expect(updates.single.path, equals('images/img_alpha_01'));
      expect(
        updates.single.payload,
        equals({
          'anonListCount': {'__op': 'increment', 'value': 1},
        }),
      );
      // Unauthenticated guests do not write to view_logs
      expect(logs, isEmpty);
    });

    test('tracks ViewType.grid and ViewType.list independently and records reg counters when signed in', () async {
      activeUid = 'user_signed_in_42';
      final service = buildService();

      await service.recordView(
        imageId: 'img_beta_02',
        pageId: 'page_2',
        fanzineId: 'fz_002',
        fanzineTitle: 'Phantagraph',
        type: ViewType.grid,
      );

      await service.recordView(
        imageId: 'img_beta_02',
        pageId: 'page_2',
        fanzineId: 'fz_002',
        fanzineTitle: 'Phantagraph',
        type: ViewType.list,
      );

      expect(updates, hasLength(2));
      expect(
        updates[0].payload,
        equals({
          'regGridCount': {'__op': 'increment', 'value': 1},
        }),
      );
      expect(
        updates[1].payload,
        equals({
          'regListCount': {'__op': 'increment', 'value': 1},
        }),
      );
      expect(logs, hasLength(2));
      expect(logs.first.path, equals('artifacts/bqopd/public/data/view_logs'));
      expect(logs.first.payload['userId'], equals('user_signed_in_42'));
      expect(logs.first.payload['viewType'], equals('grid'));
    });

    test('skips synthetic preview and admin asset IDs', () async {
      final service = buildService();

      await service.recordView(
        imageId: 'preview_reader',
        pageId: 'p1',
        fanzineId: 'fz_001',
        fanzineTitle: 'Preview',
        type: ViewType.list,
      );
      await service.recordView(
        imageId: 'img_real_01',
        pageId: 'p1',
        fanzineId: 'admin_preview_atlas',
        fanzineTitle: 'Admin',
        type: ViewType.list,
      );

      expect(updates, isEmpty);
      expect(logs, isEmpty);
    });

    test('treats anonymous UIDs as guests for counters and skips view_logs', () async {
      activeUid = 'anon_clone_uid_99';
      activeIsAnonymous = true;
      final service = buildService();

      await service.recordView(
        imageId: 'img_guest_01',
        pageId: 'page_1',
        fanzineId: 'fz_003',
        fanzineTitle: 'Guest Zine',
        type: ViewType.list,
      );

      expect(updates, hasLength(1));
      expect(
        updates.single.payload,
        equals({
          'anonListCount': {'__op': 'increment', 'value': 1},
        }),
      );
      expect(logs, isEmpty);
    });
  });
}