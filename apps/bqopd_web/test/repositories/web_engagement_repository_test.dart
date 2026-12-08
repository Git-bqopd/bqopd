import 'dart:convert';
import 'package:bqopd_core/bqopd_core.dart';
import 'package:bqopd_web/repositories/web_engagement_repository.dart';
import 'package:bqopd_web/utils/web_firebase_interop.dart';
import 'package:test/test.dart';

/// Helper that mirrors the payload construction in [WebEngagementRepository.toggleImageLike]
/// so the JSON-encoded Firestore update structure can be asserted on both VM and Web runners.
String buildExpectedImageLikeUpdatePayload({required bool isCurrentlyLiked}) {
  return jsonEncode({
    'likeCount': WebFieldValue.increment(isCurrentlyLiked ? -1 : 1),
  });
}

/// Recording implementation of [IEngagementRepository] used to verify end-to-end
/// routing from [InteractionBloc] (`ToggleImageLikeRequested`) down to the repository.
class _RecordingEngagementRepository implements IEngagementRepository {
  final List<({String path, String payload})> recordedUpdates = [];
  final List<Map<String, dynamic>> recordedComments = [];
  String? currentUserId = 'test_user_123';

  @override
  Future<void> toggleImageLike({
    required String imageId,
    required String? fanzineId,
    required bool isCurrentlyLiked,
  }) async {
    if (currentUserId == null || imageId.isEmpty) return;

    final payload = jsonEncode({
      'likeCount': WebFieldValue.increment(isCurrentlyLiked ? -1 : 1),
    });
    recordedUpdates.add((path: 'images/$imageId', payload: payload));
  }

  @override
  Stream<bool> isImageLiked(String imageId) => Stream.value(false);

  @override
  Stream<List<Map<String, dynamic>>> watchImageComments(String imageId) =>
      Stream.value(const []);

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
    recordedComments.add({
      'imageId': imageId,
      'text': text,
      'replyToCommentId': replyToCommentId,
      'context': {
        'fanzineId': fanzineId,
        'fanzineTitle': fanzineTitle,
        'fanzineShortCode': fanzineShortCode,
      },
      'displayName': displayName,
      'username': username,
    });
  }

  @override
  Future<void> deleteComment(String commentId, String imageId) async {}

  @override
  Future<void> toggleCommentLike(
      String commentId,
      bool isCurrentlyLiked,
      ) async {}

  @override
  Stream<bool> isCommentLiked(String commentId) => Stream.value(false);

  @override
  Stream<bool> isFollowing(String targetUid) => Stream.value(false);

  @override
  Future<void> setFollowStatus(String targetUid, bool follow) async {}
}

void main() {
  group('WebEngagementRepository.toggleImageLike payload format', () {
    test('wraps increment(1) inside a likeCount field map when liking', () {
      final rawJson = buildExpectedImageLikeUpdatePayload(
        isCurrentlyLiked: false,
      );
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;

      // Must be a field-path map {'likeCount': ...}, never a bare sentinel {'__op': 'increment'}
      expect(decoded.containsKey('__op'), isFalse);
      expect(decoded.keys, equals(['likeCount']));
      expect(
        decoded['likeCount'],
        equals({'__op': 'increment', 'value': 1}),
      );
    });

    test('wraps increment(-1) inside a likeCount field map when unliking', () {
      final rawJson = buildExpectedImageLikeUpdatePayload(
        isCurrentlyLiked: true,
      );
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;

      expect(decoded.containsKey('__op'), isFalse);
      expect(decoded.keys, equals(['likeCount']));
      expect(
        decoded['likeCount'],
        equals({'__op': 'increment', 'value': -1}),
      );
    });

    test('WebEngagementRepository instantiates and exits cleanly when unauthenticated or empty imageId', () async {
      final repo = WebEngagementRepository();

      // Should return safely without throwing when imageId is empty or no user is signed in
      await expectLater(
        repo.toggleImageLike(
          imageId: '',
          fanzineId: 'fz_001',
          isCurrentlyLiked: false,
        ),
        completes,
      );
      await expectLater(
        repo.toggleImageLike(
          imageId: 'img_001',
          fanzineId: 'fz_001',
          isCurrentlyLiked: false,
        ),
        completes,
      );
    });
  });

  group('InteractionBloc ToggleImageLikeRequested routing', () {
    late _RecordingEngagementRepository recordingRepo;
    late InteractionBloc bloc;

    setUp(() {
      recordingRepo = _RecordingEngagementRepository();
      bloc = InteractionBloc(repository: recordingRepo);
    });

    tearDown(() async {
      await bloc.close();
    });

    test('dispatches like (+1) and unlike (-1) with wrapped likeCount field map', () async {
      bloc.add(
        ToggleImageLikeRequested(
          imageId: 'img_7g_01',
          fanzineId: 'fz_7g_01',
          isCurrentlyLiked: false,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(recordingRepo.recordedUpdates, hasLength(1));
      expect(recordingRepo.recordedUpdates.first.path, equals('images/img_7g_01'));
      expect(
        jsonDecode(recordingRepo.recordedUpdates.first.payload),
        equals({
          'likeCount': {'__op': 'increment', 'value': 1},
        }),
      );

      bloc.add(
        ToggleImageLikeRequested(
          imageId: 'img_7g_01',
          fanzineId: 'fz_7g_01',
          isCurrentlyLiked: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(recordingRepo.recordedUpdates, hasLength(2));
      expect(
        jsonDecode(recordingRepo.recordedUpdates.last.payload),
        equals({
          'likeCount': {'__op': 'increment', 'value': -1},
        }),
      );
      expect(bloc.state.errorMessage, isNull);
    });

    test('forwards fanzineShortCode and replyToCommentId through AddCommentRequested', () async {
      bloc.add(
        AddCommentRequested(
          imageId: 'img_ugc_42',
          text: 'Great illustration!',
          fanzineId: 'fz_origin_1',
          fanzineTitle: 'Origin Fanzine',
          fanzineShortCode: 'ORIG1',
          displayName: 'Alice',
          username: 'alice',
          replyToCommentId: 'cmt_root_1',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(recordingRepo.recordedComments, hasLength(1));
      expect(
        recordingRepo.recordedComments.first['context'],
        equals({
          'fanzineId': 'fz_origin_1',
          'fanzineTitle': 'Origin Fanzine',
          'fanzineShortCode': 'ORIG1',
        }),
      );
      expect(
        recordingRepo.recordedComments.first['replyToCommentId'],
        equals('cmt_root_1'),
      );
      expect(bloc.state.errorMessage, isNull);
    });
  });

  group('WebEngagementRepository atomic batching & concurrency locks', () {
    setUp(() {
      WebEngagementRepository.resetLocksForTesting();
    });

    test('toggleImageLike commits atomic batch and blocks concurrent double-taps', () async {
      final List<List<dynamic>> committedBatches = [];
      final repo = WebEngagementRepository(
        currentUserIdProvider: () => 'u1',
        getDocFn: (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return jsonEncode({'exists': false});
        },
        batchCommitFn: (opsJson) async {
          committedBatches.add(jsonDecode(opsJson) as List<dynamic>);
        },
      );

      // Fire two concurrent taps while the first is still in flight
      await Future.wait([
        repo.toggleImageLike(imageId: 'img_1', fanzineId: 'fz_1', isCurrentlyLiked: false),
        repo.toggleImageLike(imageId: 'img_1', fanzineId: 'fz_1', isCurrentlyLiked: false),
      ]);

      expect(committedBatches, hasLength(1));
      final ops = committedBatches.first;
      expect(ops, hasLength(2));
      expect(ops[0]['op'], equals('update'));
      expect(ops[0]['path'], equals('images/img_1'));
      expect(ops[0]['data']['likeCount'], equals({'__op': 'increment', 'value': 1}));
      expect(ops[1]['op'], equals('set'));
      expect(ops[1]['path'], equals('Users/u1/activity/likes/images/img_1'));
    });

    test('toggleCommentLike commits atomic batch using server state', () async {
      final List<List<dynamic>> committedBatches = [];
      final repo = WebEngagementRepository(
        currentUserIdProvider: () => 'u1',
        getDocFn: (_) async => jsonEncode({'exists': true}),
        batchCommitFn: (opsJson) async {
          committedBatches.add(jsonDecode(opsJson) as List<dynamic>);
        },
      );

      await repo.toggleCommentLike('cmt_1', true);

      expect(committedBatches, hasLength(1));
      final ops = committedBatches.first;
      expect(ops, hasLength(2));
      expect(ops[0]['op'], equals('update'));
      expect(ops[0]['path'], equals('artifacts/bqopd/public/data/comments/cmt_1'));
      expect(ops[0]['data']['likeCount'], equals({'__op': 'increment', 'value': -1}));
      expect(ops[1]['op'], equals('delete'));
      expect(ops[1]['path'], equals('Users/u1/activity/likes/comments/cmt_1'));
    });

    test('setFollowStatus batches all 4 ops and skips idempotent no-op', () async {
      final List<List<dynamic>> committedBatches = [];
      bool serverFollowing = false;

      final repo = WebEngagementRepository(
        currentUserIdProvider: () => 'u_me',
        getDocFn: (_) async => jsonEncode({'exists': serverFollowing}),
        batchCommitFn: (opsJson) async {
          committedBatches.add(jsonDecode(opsJson) as List<dynamic>);
        },
      );

      await repo.setFollowStatus('u_target', true);
      expect(committedBatches, hasLength(1));
      final followOps = committedBatches.first;
      expect(followOps, hasLength(4));
      expect(followOps[0]['path'], equals('profiles/u_me/following/u_target'));
      expect(followOps[1]['path'], equals('profiles/u_target/followers/u_me'));
      expect(followOps[2]['data']['followingCount'], equals({'__op': 'increment', 'value': 1}));
      expect(followOps[3]['data']['followerCount'], equals({'__op': 'increment', 'value': 1}));

      // If server edge already exists, follow=true becomes a safe no-op
      serverFollowing = true;
      await repo.setFollowStatus('u_target', true);
      expect(committedBatches, hasLength(1));
    });
  });
}