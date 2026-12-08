import 'dart:async';
import 'dart:convert';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/firebase_mocks.dart';
import '../utils/web_firebase_interop.dart';

class WebEngagementRepository implements IEngagementRepository {
  static final Set<String> _inFlightImageLikes = <String>{};
  static final Set<String> _inFlightCommentLikes = <String>{};
  static final Set<String> _inFlightFollows = <String>{};

  static void resetLocksForTesting() {
    _inFlightImageLikes.clear();
    _inFlightCommentLikes.clear();
    _inFlightFollows.clear();
  }

  final String? Function() _currentUserIdProvider;
  final Future<String> Function(String path) _getDocFn;
  final Future<void> Function(String opsJson) _batchCommitFn;
  final Future<String> Function(String path, String dataStr) _addDocFn;
  final Future<void> Function(String path, String dataStr) _updateDocFn;
  final Future<void> Function(String path) _deleteDocFn;

  WebEngagementRepository({
    String? Function()? currentUserIdProvider,
    Future<String> Function(String path)? getDocFn,
    Future<void> Function(String opsJson)? batchCommitFn,
    Future<String> Function(String path, String dataStr)? addDocFn,
    Future<void> Function(String path, String dataStr)? updateDocFn,
    Future<void> Function(String path)? deleteDocFn,
  })  : _currentUserIdProvider = currentUserIdProvider ?? getCurrentUserId,
        _getDocFn = getDocFn ?? fsGetDoc,
        _batchCommitFn = batchCommitFn ?? fsBatchCommit,
        _addDocFn = addDocFn ?? fsAddDoc,
        _updateDocFn = updateDocFn ?? fsUpdateDoc,
        _deleteDocFn = deleteDocFn ?? fsDeleteDoc;

  @override
  Future<void> toggleImageLike({
    required String imageId,
    required String? fanzineId,
    required bool isCurrentlyLiked,
  }) async {
    final uid = _currentUserIdProvider();
    if (uid == null || uid.isEmpty || imageId.isEmpty) return;

    final lockKey = '$uid:$imageId';
    if (_inFlightImageLikes.contains(lockKey)) return;
    _inFlightImageLikes.add(lockKey);

    try {
      final likeDocPath = 'Users/$uid/activity/likes/images/$imageId';
      bool actualLiked = isCurrentlyLiked;
      try {
        final raw = await _getDocFn(likeDocPath);
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded.containsKey('exists')) {
          actualLiked = decoded['exists'] == true;
        }
      } catch (_) {}

      final ops = actualLiked
          ? <Map<String, dynamic>>[
              {
                'op': 'update',
                'path': 'images/$imageId',
                'data': {'likeCount': WebFieldValue.increment(-1)},
              },
              {
                'op': 'delete',
                'path': likeDocPath,
              },
            ]
          : <Map<String, dynamic>>[
              {
                'op': 'update',
                'path': 'images/$imageId',
                'data': {'likeCount': WebFieldValue.increment(1)},
              },
              {
                'op': 'set',
                'path': likeDocPath,
                'merge': true,
                'data': {
                  'imageId': imageId,
                  'fanzineContext': fanzineId,
                  'likedAt': WebFieldValue.serverTimestamp(),
                },
              },
            ];

      await _batchCommitFn(jsonEncode(ops));
    } finally {
      _inFlightImageLikes.remove(lockKey);
    }
  }

  @override
  Stream<bool> isImageLiked(String imageId) {
    final uid = _currentUserIdProvider();
    if (uid == null) return Stream.value(false);
    final controller = StreamController<bool>();
    final unsub = fsListenDoc('Users/$uid/activity/likes/images/$imageId', (String jsonStr) {
      controller.add(jsonDecode(jsonStr)['exists'] == true);
    });
    controller.onCancel = () { unsub.callAsFunction(); };
    return controller.stream;
  }

  @override
  Stream<List<Map<String, dynamic>>> watchImageComments(String imageId) {
    final controller = StreamController<List<Map<String, dynamic>>>();
    final currentUid = _currentUserIdProvider() ?? '';
    final unsub = fsListenCommentsForImage(imageId, currentUid, (String jsonStr) {
      try {
        final List decoded = jsonDecode(jsonStr) as List;
        controller.add(decoded.map((d) {
          final data = d['data'] is Map
              ? Map<String, dynamic>.from(restoreTimestamps(d['data']))
              : <String, dynamic>{};
          data['_id'] = d['id'];
          return data;
        }).toList());
      } catch (_) {}
    });
    controller.onCancel = () { unsub.callAsFunction(); };
    return controller.stream;
  }

  @override
  Future<void> addComment({
    required String imageId,
    required String text,
    String? fanzineId,
    String? fanzineTitle,
    String? fanzineShortCode,
    String? displayName,
    String? username,
    String? replyToCommentId,
  }) async {
    final uid = _currentUserIdProvider();
    if (uid == null || text.trim().isEmpty) return;

    final cleanReplyTo = (replyToCommentId ?? '').trim();

    await _addDocFn('artifacts/bqopd/public/data/comments', jsonEncode({
      'contentId': imageId,
      'aboutImageId': imageId,
      'authorUid': uid,
      'userId': uid,
      'text': text.trim(),
      'printStatus': 'queued',
      if (cleanReplyTo.isNotEmpty) 'replyToCommentId': cleanReplyTo,
      'createdAt': WebFieldValue.serverTimestamp(),
      'displayName': displayName,
      'username': username,
      'likeCount': 0,
      'context': {
        'fanzineId': fanzineId,
        'fanzineTitle': fanzineTitle,
        'fanzineShortCode': fanzineShortCode,
      }
    }));

    if (imageId.isNotEmpty) {
      await _updateDocFn('images/$imageId', jsonEncode({'commentCount': WebFieldValue.increment(1)}));
    }
  }

  @override
  Future<void> deleteComment(String commentId, String imageId) async {
    await _deleteDocFn('artifacts/bqopd/public/data/comments/$commentId');
    if (imageId.isNotEmpty) {
      await _updateDocFn('images/$imageId', jsonEncode({'commentCount': WebFieldValue.increment(-1)}));
    }
  }

  @override
  Future<void> toggleCommentLike(String commentId, bool isCurrentlyLiked) async {
    final uid = _currentUserIdProvider();
    if (uid == null || uid.isEmpty || commentId.isEmpty) return;

    final lockKey = '$uid:$commentId';
    if (_inFlightCommentLikes.contains(lockKey)) return;
    _inFlightCommentLikes.add(lockKey);

    try {
      final likeDocPath = 'Users/$uid/activity/likes/comments/$commentId';
      bool actualLiked = isCurrentlyLiked;
      try {
        final raw = await _getDocFn(likeDocPath);
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded.containsKey('exists')) {
          actualLiked = decoded['exists'] == true;
        }
      } catch (_) {}

      final commentPath = 'artifacts/bqopd/public/data/comments/$commentId';
      final ops = actualLiked
          ? <Map<String, dynamic>>[
              {
                'op': 'update',
                'path': commentPath,
                'data': {'likeCount': WebFieldValue.increment(-1)},
              },
              {
                'op': 'delete',
                'path': likeDocPath,
              },
            ]
          : <Map<String, dynamic>>[
              {
                'op': 'update',
                'path': commentPath,
                'data': {'likeCount': WebFieldValue.increment(1)},
              },
              {
                'op': 'set',
                'path': likeDocPath,
                'merge': true,
                'data': {'likedAt': WebFieldValue.serverTimestamp()},
              },
            ];

      await _batchCommitFn(jsonEncode(ops));
    } finally {
      _inFlightCommentLikes.remove(lockKey);
    }
  }

  @override
  Stream<bool> isCommentLiked(String commentId) {
    final uid = _currentUserIdProvider();
    if (uid == null) return Stream.value(false);
    final controller = StreamController<bool>();
    final unsub = fsListenDoc('Users/$uid/activity/likes/comments/$commentId', (String jsonStr) {
      controller.add(jsonDecode(jsonStr)['exists'] == true);
    });
    controller.onCancel = () { unsub.callAsFunction(); };
    return controller.stream;
  }

  @override
  Stream<bool> isFollowing(String targetUid) {
    final uid = _currentUserIdProvider();
    if (uid == null) return Stream.value(false);
    final controller = StreamController<bool>();
    final unsub = fsListenDoc('profiles/$uid/following/$targetUid', (String jsonStr) {
      controller.add(jsonDecode(jsonStr)['exists'] == true);
    });
    controller.onCancel = () { unsub.callAsFunction(); };
    return controller.stream;
  }

  @override
  Future<void> setFollowStatus(String targetUid, bool follow) async {
    final uid = _currentUserIdProvider();
    if (uid == null || uid.isEmpty || targetUid.isEmpty || uid == targetUid) {
      return;
    }

    final lockKey = '$uid:$targetUid';
    if (_inFlightFollows.contains(lockKey)) return;
    _inFlightFollows.add(lockKey);

    try {
      final followingPath = 'profiles/$uid/following/$targetUid';
      final followerPath = 'profiles/$targetUid/followers/$uid';

      bool alreadyFollowing = !follow;
      try {
        final raw = await _getDocFn(followingPath);
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded.containsKey('exists')) {
          alreadyFollowing = decoded['exists'] == true;
        }
      } catch (_) {}

      // Idempotency guard: if server edge state already matches desired state, skip batch
      if (alreadyFollowing == follow) {
        return;
      }

      final ops = follow
          ? <Map<String, dynamic>>[
              {
                'op': 'set',
                'path': followingPath,
                'merge': true,
                'data': {'followedAt': WebFieldValue.serverTimestamp()},
              },
              {
                'op': 'set',
                'path': followerPath,
                'merge': true,
                'data': {'followerAt': WebFieldValue.serverTimestamp()},
              },
              {
                'op': 'update',
                'path': 'profiles/$uid',
                'data': {'followingCount': WebFieldValue.increment(1)},
              },
              {
                'op': 'update',
                'path': 'profiles/$targetUid',
                'data': {'followerCount': WebFieldValue.increment(1)},
              },
            ]
          : <Map<String, dynamic>>[
              {
                'op': 'delete',
                'path': followingPath,
              },
              {
                'op': 'delete',
                'path': followerPath,
              },
              {
                'op': 'update',
                'path': 'profiles/$uid',
                'data': {'followingCount': WebFieldValue.increment(-1)},
              },
              {
                'op': 'update',
                'path': 'profiles/$targetUid',
                'data': {'followerCount': WebFieldValue.increment(-1)},
              },
            ];

      await _batchCommitFn(jsonEncode(ops));
    } finally {
      _inFlightFollows.remove(lockKey);
    }
  }
}
