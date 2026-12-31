import 'dart:async';
import 'dart:convert';
import 'package:bqopd_core/bqopd_core.dart';
import 'package:jaspr/jaspr.dart';
import '../utils/web_utils.dart';

/// Optional storage read/write hooks for session-level deduplication.
/// Defaults to `window.sessionStorage` on the browser or in-memory cache on VM/tests.
typedef SessionStorageReader = String? Function(String key);
typedef SessionStorageWriter = void Function(String key, String value);

/// Concrete web implementation of [IViewService] that records `regListCount`,
/// `anonListCount`, `regGridCount`, and `anonGridCount` increments on `images/{imageId}`
/// once per browser session per `(imageId, ViewType)`, with debouncing to avoid
/// inflating counts during rapid scroll pass-throughs.
class WebViewService implements IViewService {
  static const String _sessionStorageKey = 'bqopd_viewed_pages_v1';
  static const String _viewLogsCollection = 'artifacts/bqopd/public/data/view_logs';

  /// Shared in-memory session cache so multiple widget instances share deduplication state.
  static final Set<String> _inMemorySeenKeys = <String>{};
  static bool _storageHydrated = false;

  /// Active debounce timers keyed by `"$imageId:${type.name}"`.
  static final Map<String, Timer> _pendingTimers = <String, Timer>{};

  final Duration debounceDuration;
  final SessionStorageReader? _storageReader;
  final SessionStorageWriter? _storageWriter;
  final String? Function() _currentUserIdProvider;
  final bool Function() _isAnonymousProvider;
  final Future<void> Function(String path, String dataJson) _updateDocFn;
  final Future<String> Function(String path, String dataJson) _addDocFn;

  WebViewService({
    this.debounceDuration = const Duration(milliseconds: 350),
    SessionStorageReader? storageReader,
    SessionStorageWriter? storageWriter,
    String? Function()? currentUserIdProvider,
    bool Function()? isAnonymousProvider,
    Future<void> Function(String path, String dataJson)? updateDocFn,
    Future<String> Function(String path, String dataJson)? addDocFn,
  })  : _storageReader = storageReader,
        _storageWriter = storageWriter,
        _currentUserIdProvider = currentUserIdProvider ?? getCurrentUserId,
        _isAnonymousProvider = isAnonymousProvider ?? isCurrentUserAnonymous,
        _updateDocFn = updateDocFn ?? fsUpdateDoc,
        _addDocFn = addDocFn ?? fsAddDoc;

  /// Resets in-memory deduplication and cancels pending timers (useful in unit tests).
  static void resetSessionCacheForTesting() {
    for (final timer in _pendingTimers.values) {
      timer.cancel();
    }
    _pendingTimers.clear();
    _inMemorySeenKeys.clear();
    _storageHydrated = false;
  }

  /// Resolves the exact Firestore counter field name (`regListCount`, `anonListCount`,
  /// `regGridCount`, or `anonGridCount`) for a given [type] and authentication state.
  static String resolveCounterField({
    required ViewType type,
    required bool isAuthenticated,
  }) {
    if (type == ViewType.grid) {
      return isAuthenticated ? 'regGridCount' : 'anonGridCount';
    }
    return isAuthenticated ? 'regListCount' : 'anonListCount';
  }

  bool _isSyntheticId(String id) {
    final clean = id.trim();
    if (clean.isEmpty) return true;
    return clean.startsWith('preview_') ||
        clean.startsWith('admin_preview_') ||
        clean.startsWith('terminal_admin_') ||
        clean.startsWith('entity_sheet_') ||
        clean.startsWith('admin_room_');
  }

  void _hydrateFromSessionStorage() {
    if (_storageHydrated) return;
    _storageHydrated = true;
    try {
      final raw = _storageReader != null
          ? _storageReader(_sessionStorageKey)
          : _readDefaultSessionStorage(_sessionStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is String && item.isNotEmpty) {
              _inMemorySeenKeys.add(item);
            }
          }
        }
      }
    } catch (_) {}
  }

  void _persistToSessionStorage() {
    try {
      final encoded = jsonEncode(_inMemorySeenKeys.toList());
      if (_storageWriter != null) {
        _storageWriter(_sessionStorageKey, encoded);
      } else {
        _writeDefaultSessionStorage(_sessionStorageKey, encoded);
      }
    } catch (_) {}
  }

  String? _readDefaultSessionStorage(String key) {
    if (!kIsWeb) return null;
    try {
      return getSessionPreference(key);
    } catch (_) {
      return null;
    }
  }

  void _writeDefaultSessionStorage(String key, String value) {
    if (!kIsWeb) return;
    try {
      setSessionPreference(key, value);
    } catch (_) {}
  }

  @override
  Future<void> recordView({
    required String imageId,
    required String? pageId,
    required String fanzineId,
    required String fanzineTitle,
    required ViewType type,
  }) async {
    final cleanImageId = imageId.trim();
    if (_isSyntheticId(cleanImageId) || _isSyntheticId(fanzineId)) {
      return;
    }

    _hydrateFromSessionStorage();

    final String dedupeKey = '$cleanImageId:${type.name}';
    if (_inMemorySeenKeys.contains(dedupeKey)) {
      return;
    }

    // Cancel any existing debounce timer for this key and schedule a fresh flush
    _pendingTimers[dedupeKey]?.cancel();

    final completer = Completer<void>();
    _pendingTimers[dedupeKey] = Timer(debounceDuration, () async {
      _pendingTimers.remove(dedupeKey);

      if (_inMemorySeenKeys.contains(dedupeKey)) {
        if (!completer.isCompleted) completer.complete();
        return;
      }

      // Mark seen immediately before awaiting network write to prevent concurrent duplicates
      _inMemorySeenKeys.add(dedupeKey);
      _persistToSessionStorage();

      try {
        final String? uid = _currentUserIdProvider();
        final bool isAnonymous = _isAnonymousProvider();
        final bool isAuthenticated =
            uid != null && uid.isNotEmpty && !isAnonymous;
        final String counterField = resolveCounterField(
          type: type,
          isAuthenticated: isAuthenticated,
        );

        await _updateDocFn(
          'images/$cleanImageId',
          jsonEncode({
            counterField: WebFieldValue.increment(1),
          }),
        );

        // Append a structured audit entry to `view_logs` for signed-in users
        if (isAuthenticated) {
          await _addDocFn(
            _viewLogsCollection,
            jsonEncode({
              'imageId': cleanImageId,
              if (pageId != null && pageId.isNotEmpty) 'pageId': pageId,
              'fanzineId': fanzineId,
              'fanzineTitle': fanzineTitle,
              'viewType': type.name,
              'userId': uid,
              'timestamp': WebFieldValue.serverTimestamp(),
            }),
          ).catchError((_) => '');
        }
      } catch (e) {
        // If the network write fails (e.g., transient offline state or draft permissions),
        // release the session lock so a subsequent view can retry.
        _inMemorySeenKeys.remove(dedupeKey);
        _persistToSessionStorage();
      } finally {
        if (!completer.isCompleted) completer.complete();
      }
    });

    return completer.future;
  }

  @override
  Stream<dynamic> getFanzinePagesStream(String fanzineId) {
    if (fanzineId.trim().isEmpty) {
      return Stream.value(const []);
    }
    final controller = StreamController<List<Map<String, dynamic>>>();
    final unsub = fsListenQuery(
      'fanzines/$fanzineId/pages',
      '',
      '',
      '',
      'pageNumber',
      false,
          (String jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr) as List;
          final pages = decoded.map((d) {
            final data = Map<String, dynamic>.from(d['data'] as Map? ?? {});
            data['id'] = d['id'];
            return data;
          }).toList();
          if (!controller.isClosed) {
            controller.add(pages);
          }
        } catch (e) {
          if (!controller.isClosed) {
            controller.addError(e);
          }
        }
      },
    );
    controller.onCancel = () {
      unsub.callAsFunction();
    };
    return controller.stream;
  }
}