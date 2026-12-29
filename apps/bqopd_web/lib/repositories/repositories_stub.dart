import 'dart:async';
import 'dart:typed_data';
import 'package:bqopd_core/bqopd_core.dart';

class StubAuthRepository implements IAuthRepository {
  @override
  Stream<AuthUser?> get authStateChanges => Stream.value(null);
  @override
  Future<void> login(String email, String password) async {}
  @override
  Future<void> register({required String email, required String password, required String username}) async {}
  @override
  Future<void> sendPasswordResetEmail(String email) async {}
  @override
  Future<void> logout() async {}
  @override
  AuthUser? get currentUser => null;
}

class StubFanzineRepository implements IFanzineRepository {
  @override
  Stream<Fanzine> watchFanzineModel(String fanzineId) => Stream.empty();
  @override
  Stream<List<FanzinePage>> watchPageModels(String fanzineId) => Stream.value([]);
  @override
  Future<void> updateFanzine(String fanzineId, Map<String, dynamic> data) async {}
  @override
  Future<void> updatePageLayout(String fanzineId, FanzinePage page, String? spreadPosition, String sidePreference, List<FanzinePage> allPages) async {}
  @override
  Future<void> addPageByShortcode(String fanzineId, String shortcode) async {}
  @override
  Future<void> addExistingImageToFolio(String fanzineId, String imageId, String imageUrl, {int? width, int? height}) async {}
  @override
  Future<void> removePageFromFolio(String fanzineId, FanzinePage page, List<FanzinePage> allPages) async {}
  @override
  Future<void> togglePageOrdering(String fanzineId, FanzinePage page, bool shouldOrder) async {}
  @override
  Future<void> reorderPageModel(String fanzineId, FanzinePage page, int delta, List<FanzinePage> allPages) async {}
  @override
  Future<void> deleteAssetCompletely(String fanzineId, String imageId, bool isDirectUpload) async {}
  @override
  Future<void> softPublish(String fanzineId) async {}
  @override
  Future<String> insertPublisherPage(String fanzineId, int afterPageNumber, String initialText, List<FanzinePage> allPages) async => '';
}

class StubEngagementRepository implements IEngagementRepository {
  @override
  Future<void> toggleImageLike({required String imageId, required String? fanzineId, required bool isCurrentlyLiked}) async {}
  @override
  Stream<bool> isImageLiked(String imageId) => Stream.value(false);
  @override
  Stream<List<Map<String, dynamic>>> watchImageComments(String imageId) => Stream.value([]);
  @override
  Future<void> addComment({required String imageId, required String text, String? fanzineId, String? fanzineTitle, String? fanzineShortCode, String? displayName, String? username, String? replyToCommentId}) async {}
  @override
  Future<void> deleteComment(String commentId, String imageId) async {}
  @override
  Future<void> toggleCommentLike(String commentId, bool isCurrentlyLiked) async {}
  @override
  Stream<bool> isCommentLiked(String commentId) => Stream.value(false);
  @override
  Stream<bool> isFollowing(String targetUid) => Stream.value(false);
  @override
  Future<void> setFollowStatus(String targetUid, bool follow) async {}
}

class StubPipelineRepository implements IPipelineRepository {
  @override
  Future<void> triggerBatchOcr(String fanzineId) async {}
  @override
  Future<void> triggerAiClean(String fanzineId) async {}
  @override
  Future<void> triggerGenerateLinks(String fanzineId) async {}
  @override
  Future<void> rescanFanzine(String fanzineId) async {}

  @override
  Future<Map<String, dynamic>> compilePublisherFolio({
    required String fanzineId,
    String fullText = '',
    dynamic displayList,
    String? ownerUserId,
    String templateId = 'basic_text',
    int startPageNumber = 1,
  }) async => {};

  @override
  Future<Map<String, dynamic>> compilePublisherPage({
    required String fanzineId,
    required String imageId,
    String text = '',
    dynamic sheet,
    dynamic displayList,
    String? ownerUserId,
    String templateId = 'basic_text',
  }) async => {};

  @override
  Future<Map<String, dynamic>> compileMapCover(Map<String, dynamic> config) async => {};
}

class StubUploadRepository implements IUploadRepository {
  @override
  Future<String> uploadBytes(Uint8List bytes, String path, String contentType) async => '';
  @override
  Future<void> saveImageMetadata(Map<String, dynamic> data) async {}
  @override
  Future<Map<String, dynamic>?> lookupUserByHandle(String handle) async => null;
}

class StubUserRepository implements IUserRepository {
  @override
  Stream<UserProfile?> watchUser(String uid) => Stream.value(null);
  @override
  Stream<UserAccount?> watchUserAccount(String uid) => Stream.value(null);
  @override
  Future<void> updateProfile(String uid, Map<String, dynamic> data) async {}
  @override
  Stream<List<Map<String, dynamic>>> watchUserWorks(
    String uid, {
    bool includeDrafts = false,
  }) =>
      Stream.value([]);
  @override
  Stream<List<Map<String, dynamic>>> watchUserMentions(String uid) => Stream.value([]);
  @override
  Future<String?> claimHandleForUser(String handle) async => null;
}

class StubGameService implements IGameService {
  @override
  Stream<List<GameCharacter>> getMyCharacters(String userId) => Stream.value([]);
  @override
  Stream<List<GameCharacter>> getPublicCharacters(String currentUserId) => Stream.value([]);
  @override
  Future<void> createCharacter(String userId, String name) async {}
  @override
  Future<void> updateCharacter(GameCharacter char) async {}
  @override
  Future<void> saveBattleLog(BattleLog log) async {}
  @override
  Stream<WorldStateSnapshot> watchCanonicalWorld() =>
      Stream.value(TerminalWorldEngine.seedSector7G());
  @override
  Stream<PageEncounter?> watchPageEncounter(String imageId) => Stream.value(null);
  @override
  Stream<WorldRoom?> watchWorldRoom(String roomId) => Stream.value(null);
  @override
  Stream<List<WorldEvent>> watchRoomEvents(String roomId) => Stream.value(const []);
  @override
  Future<List<String>> executePageAction({
    required String imageId,
    required String actorEntityId,
    required String actionId,
    String? inputCode,
  }) async => const [];
  @override
  Future<List<String>> executeTerminalCommand({
    required String actorEntityId,
    required String rawCommand,
  }) async => const [];
  @override
  Stream<TabletopArSession?> watchTabletopSession(String sessionId) =>
      Stream.value(null);
  @override
  Future<List<String>> startTabletopArSession({
    required String anchorPageId,
    required String hostUserId,
    String? sessionId,
  }) async => const [];
  @override
  Future<List<String>> ingestQrIntoTabletopSession({
    required String sessionId,
    required String scannedQrCode,
    String? fallbackHandle,
  }) async => const [];
  @override
  Future<List<String>> moveTabletopUnit({
    required String sessionId,
    required String entityId,
    required GridCoordinate targetCoord,
  }) async => const [];
  @override
  Future<void> saveCanonicalWorld(WorldStateSnapshot snapshot) async {}
  @override
  Future<WorldStateSnapshot> resetCanonicalWorldToSeed() async =>
      TerminalWorldEngine.seedSector7G();
  @override
  Stream<List<RoomChatEvent>> watchLiveRoomEvents(
    String roomId, {
    int limit = 50,
  }) =>
      Stream.value(const []);
  @override
  Stream<List<RoomPresence>> watchRoomPresence(String roomId) =>
      Stream.value(const []);
  @override
  Future<TerminalPlayerSession?> getTerminalPlayerSession(String uid) async =>
      null;
  @override
  Future<void> upsertTerminalPlayerSession(
    TerminalPlayerSession session,
  ) async {}
  @override
  Stream<List<TerminalPlayerSession>> watchTerminalPlayerSessions() =>
      Stream.value(const []);
  @override
  Future<void> updatePlayerTag(String uid, String tag) async {}
  @override
  Future<void> updatePlayerActivityHours(
    String uid,
    List<int> seenHoursUtc,
  ) async {}
  @override
  Future<void> publishRoomChatEvent(RoomChatEvent event) async {}
  @override
  Future<void> heartbeatRoomPresence(RoomPresence presence) async {}
  @override
  Future<void> removeRoomPresence(String roomId, String uid) async {}
  @override
  Stream<List<MooObject>> watchLiveMooObjects() => Stream.value(const []);
  @override
  Future<void> upsertMooObject(MooObject object) async {}
  @override
  Future<void> deleteMooObject(String objectId) async {}
  @override
  Stream<Map<String, dynamic>?> watchLiveEntityStats(String uid) =>
      Stream.value(null);
  @override
  Stream<Map<String, Map<String, dynamic>>> watchLiveNpcs() =>
      Stream.value(const {});
  @override
  Future<List<String>> executeSharedTerminalAction({
    required String action,
    required String roomId,
    String? targetId,
    String? code,
    String? handle,
  }) async =>
      const [];
  @override
  Stream<Map<String, WorldRoom>> watchLiveRooms() => Stream.value(const {});
  @override
  Future<void> upsertLiveRoom(WorldRoom room) async {}
  @override
  Future<void> deleteLiveRoom(String roomId) async {}
}

class StubViewService implements IViewService {
  @override
  Future<void> recordView({
    required String imageId,
    required String? pageId,
    required String fanzineId,
    required String fanzineTitle,
    required ViewType type,
  }) async {}

  @override
  Stream<dynamic> getFanzinePagesStream(String fanzineId) =>
      Stream.value(const []);
}

IAuthRepository createAuthRepository() => StubAuthRepository();
IFanzineRepository createFanzineRepository() => StubFanzineRepository();
IEngagementRepository createEngagementRepository() => StubEngagementRepository();
IPipelineRepository createPipelineRepository() => StubPipelineRepository();
IUploadRepository createUploadRepository() => StubUploadRepository();
IUserRepository createUserRepository() => StubUserRepository();
IGameService createGameService() => StubGameService();
IViewService createViewService() => StubViewService();