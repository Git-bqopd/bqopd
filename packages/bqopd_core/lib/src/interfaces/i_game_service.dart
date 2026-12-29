import '../models/game_models.dart';

/// Unified interface for interacting with the single canonical `terminal` world
/// across Web (`bqopd_web`), Mobile (`bqopd_flutter`), Tabletop WebAR, and SSH.
abstract class IGameService {
  // --- Legacy compatibility methods ---
  Stream<List<GameCharacter>> getMyCharacters(String userId);
  Stream<List<GameCharacter>> getPublicCharacters(String currentUserId);
  Future<void> createCharacter(String userId, String name);
  Future<void> updateCharacter(GameCharacter char);
  Future<void> saveBattleLog(BattleLog log);

  // --- Canonical Single-World `terminal` API (Phase 1 & Phase 2) ---

  /// Streams the complete live [WorldStateSnapshot] for the single canonical world.
  Stream<WorldStateSnapshot> watchCanonicalWorld() =>
      Stream.value(const WorldStateSnapshot());

  /// Streams the live [PageEncounter] bound to a specific fanzine page or ad [imageId].
  Stream<PageEncounter?> watchPageEncounter(String imageId) =>
      Stream.value(null);

  /// Streams the live [WorldRoom] state (occupants, props, grid spec).
  Stream<WorldRoom?> watchWorldRoom(String roomId) => Stream.value(null);

  /// Streams recent canonical [WorldEvent] logs for [roomId].
  Stream<List<WorldEvent>> watchRoomEvents(String roomId) =>
      Stream.value(const []);

  /// Executes a contextual `terminal` social-button action on [imageId]
  /// (e.g., `Buy hand grenades`, `Listen to mixtape`, `Kill gang member`, `Unlock locker`).
  Future<List<String>> executePageAction({
    required String imageId,
    required String actorEntityId,
    required String actionId,
    String? inputCode,
  }) async => const [];

  /// Executes a raw MOO / SSH text command (`look`, `buy`, `listen`, `kill`, `unlock`, `go`, `say`)
  /// against the single canonical world.
  Future<List<String>> executeTerminalCommand({
    required String actorEntityId,
    required String rawCommand,
  }) async => const [];

  /// Starts or attaches to a Smartphone WebAR Tabletop session anchored to [anchorPageId]
  /// (1 positional anchor + up to 5 scan-once QR participants).
  Stream<TabletopArSession?> watchTabletopSession(String sessionId) =>
      Stream.value(null);

  /// Locks the single positional Overhead Grid Map anchor for Smartphone WebAR.
  Future<List<String>> startTabletopArSession({
    required String anchorPageId,
    required String hostUserId,
    String? sessionId,
  }) async => const [];

  /// Scans a secondary player/item QR code **once** into [sessionId] (up to 5 participants).
  Future<List<String>> ingestQrIntoTabletopSession({
    required String sessionId,
    required String scannedQrCode,
    String? fallbackHandle,
  }) async => const [];

  /// Moves a character miniature to [targetCoord] on the WebAR tactical grid.
  Future<List<String>> moveTabletopUnit({
    required String sessionId,
    required String entityId,
    required GridCoordinate targetCoord,
  }) async => const [];

  /// Persists an administrator-edited [WorldStateSnapshot] directly to the canonical world.
  Future<void> saveCanonicalWorld(WorldStateSnapshot snapshot) async {}

  /// Resets the canonical single world back to the baseline Sector 7G seed.
  Future<WorldStateSnapshot> resetCanonicalWorldToSeed() async =>
      const WorldStateSnapshot();

  // --- Phase 1 Live Multiplayer Room Chat & Presence (`3. TERMINAL CONSOLE`) ---

  /// Streams recent live chat/presence events for [roomId] ordered oldest → newest.
  Stream<List<RoomChatEvent>> watchLiveRoomEvents(
    String roomId, {
    int limit = 50,
  }) =>
      Stream.value(const []);

  /// Streams active presence records for players currently connected in [roomId].
  Stream<List<RoomPresence>> watchRoomPresence(String roomId) =>
      Stream.value(const []);

  /// Fetches a player's persisted console session (`currentRoomId` & `handle`).
  Future<TerminalPlayerSession?> getTerminalPlayerSession(String uid) async =>
      null;

  /// Creates or updates a player's persisted console session.
  Future<void> upsertTerminalPlayerSession(
    TerminalPlayerSession session,
  ) async {}

  /// Streams all known player session records for `who day`, `who week`, and `who tags`.
  Stream<List<TerminalPlayerSession>> watchTerminalPlayerSessions() =>
      Stream.value(const []);

  /// Updates only the player's `@tag` field on `terminal_world/live/entities/{uid}`.
  Future<void> updatePlayerTag(String uid, String tag) async {}

  /// Updates only the player's rolling `seenHoursUtc` list on `terminal_world/live/entities/{uid}`.
  Future<void> updatePlayerActivityHours(
    String uid,
    List<int> seenHoursUtc,
  ) async {}

  /// Appends a live room event (`say`, `emote`, `arrive`, `leave`) to [RoomChatEvent.roomId].
  Future<void> publishRoomChatEvent(RoomChatEvent event) async {}

  /// Refreshes a player's presence heartbeat inside [RoomPresence.roomId].
  Future<void> heartbeatRoomPresence(RoomPresence presence) async {}

  /// Removes a player's presence entry when leaving [roomId] or disconnecting.
  Future<void> removeRoomPresence(String roomId, String uid) async {}

  // --- Phase 3 Parent / Child MOO Objects (`terminal_world/live/objects`) ---

  /// Streams all live MOO objects (including custom parent prototype overrides
  /// and player-cloned child objects) so inheritance chains resolve instantaneously.
  Stream<List<MooObject>> watchLiveMooObjects() => Stream.value(const []);

  /// Creates or updates a live MOO object (enforced by Firestore ownership &
  /// prototype allowlist rules).
  Future<void> upsertMooObject(MooObject object) async {}

  /// Deletes a live MOO object (owner or GM/Admin).
  Future<void> deleteMooObject(String objectId) async {}

  // --- Phase 4 Shared Authoritative World Actions (Cloud Function Tx) ---

  /// Streams a player's server-authoritative entity map (`credits`, `hp`, `maxHp`, `inventory`).
  Stream<Map<String, dynamic>?> watchLiveEntityStats(String uid) =>
      Stream.value(null);

  /// Streams live authoritative NPC docs (e.g. `npc_razor_7g`) keyed by ID.
  Stream<Map<String, Map<String, dynamic>>> watchLiveNpcs() =>
      Stream.value(const {});

  /// Calls the transactional `terminal_action` Cloud Function for shared verbs
  /// (`buy`, `listen`, `unlock`, `lock`, `knock`, `open`, `close`, `kill`, `status`, `inventory`).
  Future<List<String>> executeSharedTerminalAction({
    required String action,
    required String roomId,
    String? targetId,
    String? code,
    String? handle,
  }) async =>
      const [];

  /// Streams live room definitions from `terminal_world/live/rooms/{roomId}`
  /// (cubes, apartments, Clone Vats, and GM-created live rooms).
  Stream<Map<String, WorldRoom>> watchLiveRooms() => Stream.value(const {});

  /// Creates or updates a live room definition at `terminal_world/live/rooms/{roomId}`.
  Future<void> upsertLiveRoom(WorldRoom room) async {}

  /// Deletes a live room definition at `terminal_world/live/rooms/{roomId}`.
  Future<void> deleteLiveRoom(String roomId) async {}
}
