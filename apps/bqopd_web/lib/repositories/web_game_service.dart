import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/web_firebase_interop.dart';

/// Concrete web implementation of [IGameService] backed by a shared canonical
/// single-world reactive store synchronized with Firestore (`canonical_prime`).
class WebGameService implements IGameService {
  static const String _charPath = 'artifacts/bqopd/public/data/game_characters';
  static const String _battlePath = 'artifacts/bqopd/public/data/game_battles';
  static const String _canonicalWorldDocPath =
      'artifacts/bqopd/public/data/terminal_world/canonical_prime';

  // Shared process-wide canonical single-world bus so every inline drawer,
  // desktop column, and WebAR tabletop view sees mutations instantaneously.
  static WorldStateSnapshot _canonicalState = TerminalWorldEngine.seedSector7G();
  static final StreamController<WorldStateSnapshot> _worldController =
      StreamController<WorldStateSnapshot>.broadcast();
  static FirebaseSubscription? _firestoreWorldSub;
  static bool _firestoreSyncStarted = false;
  static Timer? _syncRetryTimer;

  static void _applyCanonicalPayload(String jsonStr) {
    try {
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      if (decoded['error'] != null) {
        print('[WebGameService canonical sync error] ${decoded['error']}');
        return;
      }
      if (decoded['exists'] == true && decoded['data'] is Map) {
        final data = Map<String, dynamic>.from(decoded['data'] as Map);
        final remote = WorldStateSnapshot.fromMap(data);
        if (remote.rooms.isNotEmpty) {
          _canonicalState = remote;
          if (!_worldController.isClosed) {
            _worldController.add(_canonicalState);
          }
        }
      } else if (decoded['exists'] == false &&
          getCurrentUserId() != null &&
          !isCurrentUserAnonymous()) {
        // Seed Firestore with Sector 7G only when doc genuinely does not exist
        // and a registered user is signed in (never overwrite from an error/guest).
        _persistCanonicalState(_canonicalState);
      }
    } catch (e) {
      print('[WebGameService canonical sync parse warning] $e');
    }
  }

  static void _ensureCanonicalSync() {
    if (_firestoreSyncStarted) return;
    _firestoreSyncStarted = true;
    _syncRetryTimer?.cancel();

    // Immediate one-shot get fallback so fresh/incognito sessions hydrate right away
    // even if the live listener is delayed or briefly interrupted.
    unawaited(() async {
      try {
        final raw = await fsGetDoc(_canonicalWorldDocPath);
        _applyCanonicalPayload(raw);
      } catch (e) {
        print('[WebGameService canonical get warning] $e');
      }
    }());

    try {
      _firestoreWorldSub?.callAsFunction();
      _firestoreWorldSub = fsListenDoc(
        _canonicalWorldDocPath,
        _applyCanonicalPayload,
        onError: (err) {
          print('[WebGameService canonical listener error] $err');
          _firestoreSyncStarted = false;
          _syncRetryTimer?.cancel();
          _syncRetryTimer = Timer(const Duration(seconds: 2), () {
            _ensureCanonicalSync();
          });
        },
      );
    } catch (_) {
      _firestoreSyncStarted = false;
    }
  }

  static Future<void> _persistCanonicalState(
    WorldStateSnapshot next, {
    bool merge = true,
    bool rethrowErrors = false,
  }) async {
    final prev = _canonicalState;
    _canonicalState = next;
    if (!_worldController.isClosed) {
      _worldController.add(_canonicalState);
    }
    try {
      await fsSetDoc(
        _canonicalWorldDocPath,
        jsonEncode(next.toMap()),
        merge,
      );
    } catch (e) {
      if (rethrowErrors) {
        _canonicalState = prev;
        if (!_worldController.isClosed) {
          _worldController.add(_canonicalState);
        }
        rethrow;
      }
      // Allow local/guest interaction to proceed smoothly even if Firestore rules block writes
      print('[WebGameService persist info] $e');
    }
  }

  static Stream<T> _watchDerived<T>(
    T Function(WorldStateSnapshot state) selector,
  ) {
    _ensureCanonicalSync();
    late final StreamController<T> controller;
    StreamSubscription<WorldStateSnapshot>? sub;

    controller = StreamController<T>.broadcast(
      onListen: () {
        controller.add(selector(_canonicalState));
        sub = _worldController.stream.listen((snap) {
          if (!controller.isClosed) {
            controller.add(selector(snap));
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );
    return controller.stream;
  }

  static String _cleanHandleForActor(String actorEntityId) {
    final email = getCurrentUserEmail();
    if (email != null && email.contains('@')) {
      return email.split('@').first;
    }
    if (actorEntityId.length > 8) {
      return 'Runner_${actorEntityId.substring(0, 6)}';
    }
    return actorEntityId;
  }

  // --- Legacy Character & Battle Log Compatibility ---

  @override
  Stream<List<GameCharacter>> getMyCharacters(String userId) {
    if (userId.isEmpty) return Stream.value([]);
    final controller = StreamController<List<GameCharacter>>.broadcast();

    final unsub = fsListenQuery(
      _charPath,
      'ownerId',
      '==',
      jsonEncode(userId),
      '',
      false,
      (String jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr) as List;
          final chars = decoded.map((d) {
            final data = Map<String, dynamic>.from(d['data'] as Map);
            return GameCharacter.fromMap(d['id'] as String, data);
          }).toList();
          if (!controller.isClosed) {
            controller.add(chars);
          }
        } catch (e) {
          print('[WebGameService getMyCharacters Error] $e');
          if (!controller.isClosed) {
            controller.add([]);
          }
        }
      },
    );

    controller.onCancel = () {
      unsub.callAsFunction();
    };
    return controller.stream;
  }

  @override
  Stream<List<GameCharacter>> getPublicCharacters(String currentUserId) {
    final controller = StreamController<List<GameCharacter>>.broadcast();

    final unsub = fsListenQuery(
      _charPath,
      '',
      '',
      '',
      '',
      false,
      (String jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr) as List;
          final chars = decoded
              .map((d) {
                final data = Map<String, dynamic>.from(d['data'] as Map);
                return GameCharacter.fromMap(d['id'] as String, data);
              })
              .where((c) => c.ownerId != currentUserId)
              .toList();

          if (!controller.isClosed) {
            controller.add(chars);
          }
        } catch (e) {
          print('[WebGameService getPublicCharacters Error] $e');
          if (!controller.isClosed) {
            controller.add([]);
          }
        }
      },
    );

    controller.onCancel = () {
      unsub.callAsFunction();
    };
    return controller.stream;
  }

  @override
  Future<void> createCharacter(String userId, String name) async {
    if (userId.isEmpty || name.trim().isEmpty) return;

    final rand = Random();
    int roll3d6() =>
        rand.nextInt(6) + 1 + rand.nextInt(6) + 1 + rand.nextInt(6) + 1;

    final int str = roll3d6();
    final int dex = roll3d6();
    final int con = roll3d6();
    final int hp = con * 3;

    final char = GameCharacter(
      id: '',
      ownerId: userId,
      name: name.trim(),
      bio: 'A wanderer in Terminal, CA',
      str: str,
      dex: dex,
      con: con,
      maxHp: hp,
      currentHp: hp,
      wins: 0,
      losses: 0,
    );

    await fsAddDoc(_charPath, jsonEncode(char.toMap()));
  }

  @override
  Future<void> updateCharacter(GameCharacter char) async {
    if (char.id.isEmpty) return;
    await fsUpdateDoc('$_charPath/${char.id}', jsonEncode(char.toMap()));
  }

  @override
  Future<void> saveBattleLog(BattleLog log) async {
    final uid = getCurrentUserId();
    if (uid == null || uid.isEmpty) return;
    final payload = Map<String, dynamic>.from(log.toMap())..['ownerId'] = uid;
    await fsAddDoc(_battlePath, jsonEncode(payload));

    if (log.winnerId == log.attackerId && log.attackerId.isNotEmpty) {
      await fsUpdateDoc(
        '$_charPath/${log.attackerId}',
        jsonEncode({'wins': WebFieldValue.increment(1)}),
      );
      if (log.defenderId.isNotEmpty) {
        await fsUpdateDoc(
          '$_charPath/${log.defenderId}',
          jsonEncode({'losses': WebFieldValue.increment(1)}),
        );
      }
    } else if (log.winnerId == log.defenderId && log.defenderId.isNotEmpty) {
      await fsUpdateDoc(
        '$_charPath/${log.defenderId}',
        jsonEncode({'wins': WebFieldValue.increment(1)}),
      );
      if (log.attackerId.isNotEmpty) {
        await fsUpdateDoc(
          '$_charPath/${log.attackerId}',
          jsonEncode({'losses': WebFieldValue.increment(1)}),
        );
      }
    }
  }

  // --- Canonical Single-World `terminal` API (Phase 2 Live Sync) ---

  @override
  Stream<WorldStateSnapshot> watchCanonicalWorld() =>
      _watchDerived((snap) => snap);

  @override
  Stream<PageEncounter?> watchPageEncounter(String imageId) =>
      _watchDerived((snap) => TerminalWorldEngine.findEncounter(snap, imageId));

  @override
  Stream<WorldRoom?> watchWorldRoom(String roomId) =>
      _watchDerived((snap) => snap.rooms[roomId]);

  @override
  Stream<List<WorldEvent>> watchRoomEvents(String roomId) => _watchDerived(
        (snap) => snap.events.where((e) => e.roomId == roomId).toList(),
      );

  @override
  Future<List<String>> executePageAction({
    required String imageId,
    required String actorEntityId,
    required String actionId,
    String? inputCode,
  }) async {
    _ensureCanonicalSync();
    final seeded = TerminalWorldEngine.ensureActorEntity(
      _canonicalState,
      actorEntityId: actorEntityId,
      ownerUserId: actorEntityId,
      handle: _cleanHandleForActor(actorEntityId),
    );
    final res = TerminalWorldEngine.executePageAction(
      state: seeded,
      imageId: imageId,
      actorEntityId: actorEntityId,
      actionId: actionId,
      inputCode: inputCode,
    );
    await _persistCanonicalState(res.state);
    return res.outputLines;
  }

  @override
  Future<List<String>> executeTerminalCommand({
    required String actorEntityId,
    required String rawCommand,
  }) async {
    _ensureCanonicalSync();
    final seeded = TerminalWorldEngine.ensureActorEntity(
      _canonicalState,
      actorEntityId: actorEntityId,
      ownerUserId: actorEntityId,
      handle: _cleanHandleForActor(actorEntityId),
    );
    final res = TerminalWorldEngine.executeCommand(
      state: seeded,
      actorEntityId: actorEntityId,
      rawCommand: rawCommand,
    );
    await _persistCanonicalState(res.state);
    return res.outputLines;
  }

  @override
  Stream<TabletopArSession?> watchTabletopSession(String sessionId) =>
      _watchDerived((snap) => snap.arSessions[sessionId]);

  @override
  Future<List<String>> startTabletopArSession({
    required String anchorPageId,
    required String hostUserId,
    String? sessionId,
  }) async {
    _ensureCanonicalSync();
    final seeded = TerminalWorldEngine.ensureActorEntity(
      _canonicalState,
      actorEntityId: hostUserId,
      ownerUserId: hostUserId,
      handle: _cleanHandleForActor(hostUserId),
    );
    final res = TerminalWorldEngine.startTabletopArSession(
      state: seeded,
      anchorPageId: anchorPageId,
      hostUserId: hostUserId,
      sessionId: sessionId,
    );
    await _persistCanonicalState(res.state);
    return res.outputLines;
  }

  @override
  Future<List<String>> ingestQrIntoTabletopSession({
    required String sessionId,
    required String scannedQrCode,
    String? fallbackHandle,
  }) async {
    _ensureCanonicalSync();
    final res = TerminalWorldEngine.ingestQrIntoArSession(
      state: _canonicalState,
      sessionId: sessionId,
      scannedQrCode: scannedQrCode,
      fallbackEntityHandle: fallbackHandle,
    );
    await _persistCanonicalState(res.state);
    return res.outputLines;
  }

  @override
  Future<List<String>> moveTabletopUnit({
    required String sessionId,
    required String entityId,
    required GridCoordinate targetCoord,
  }) async {
    _ensureCanonicalSync();
    final res = TerminalWorldEngine.moveTabletopUnit(
      state: _canonicalState,
      sessionId: sessionId,
      entityId: entityId,
      targetCoord: targetCoord,
    );
    await _persistCanonicalState(res.state);
    return res.outputLines;
  }

  @override
  Future<void> saveCanonicalWorld(WorldStateSnapshot snapshot) async {
    _ensureCanonicalSync();
    await _persistCanonicalState(
      snapshot,
      merge: false,
      rethrowErrors: true,
    );
  }

  @override
  Future<WorldStateSnapshot> resetCanonicalWorldToSeed() async {
    _ensureCanonicalSync();
    final seed = TerminalWorldEngine.seedSector7G();
    await _persistCanonicalState(
      seed,
      merge: false,
      rethrowErrors: true,
    );
    return seed;
  }

  // --- Phase 1 Live Multiplayer Room Chat & Presence (`3. TERMINAL CONSOLE`) ---

  static const String _liveRootPath =
      'artifacts/bqopd/public/data/terminal_world/live';

  static String _roomEventsPath(String roomId) =>
      '$_liveRootPath/rooms/$roomId/events';

  static String _roomPresencePath(String roomId) =>
      '$_liveRootPath/rooms/$roomId/presence';

  static String _playerSessionPath(String uid) =>
      '$_liveRootPath/entities/$uid';

  @override
  Stream<List<RoomChatEvent>> watchLiveRoomEvents(
    String roomId, {
    int limit = 50,
  }) {
    if (roomId.isEmpty) return Stream.value(const []);
    final controller = StreamController<List<RoomChatEvent>>.broadcast();
    FirebaseSubscription? sub;

    controller.onListen = () {
      try {
        sub = fsListenQueryLimit(
          _roomEventsPath(roomId),
          (String jsonStr) {
            try {
              final decoded = jsonDecode(jsonStr) as List;
              final events = decoded.map((d) {
                final data = Map<String, dynamic>.from(d['data'] as Map);
                return RoomChatEvent.fromMap(d['id'] as String, data);
              }).toList()
                ..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
              if (!controller.isClosed) {
                controller.add(events);
              }
            } catch (e) {
              print('[WebGameService watchLiveRoomEvents parse error] $e');
            }
          },
          orderBy: 'timestampMs',
          desc: true,
          limit: limit,
          onError: (err) {
            print('[WebGameService watchLiveRoomEvents error] $err');
          },
        );
      } catch (e) {
        print('[WebGameService watchLiveRoomEvents init error] $e');
      }
    };

    controller.onCancel = () {
      sub?.callAsFunction();
      sub = null;
    };

    return controller.stream;
  }

  @override
  Stream<List<RoomPresence>> watchRoomPresence(String roomId) {
    if (roomId.isEmpty) return Stream.value(const []);
    final controller = StreamController<List<RoomPresence>>.broadcast();
    FirebaseSubscription? sub;

    controller.onListen = () {
      try {
        sub = fsListenQuery(
          _roomPresencePath(roomId),
          null,
          null,
          null,
          null,
          null,
          (String jsonStr) {
            try {
              final decoded = jsonDecode(jsonStr) as List;
              final list = decoded.map((d) {
                final data = Map<String, dynamic>.from(d['data'] as Map);
                return RoomPresence.fromMap(d['id'] as String, data);
              }).toList()
                ..sort(
                  (a, b) => a.handle
                      .toLowerCase()
                      .compareTo(b.handle.toLowerCase()),
                );
              if (!controller.isClosed) {
                controller.add(list);
              }
            } catch (e) {
              print('[WebGameService watchRoomPresence parse error] $e');
            }
          },
          onError: (err) {
            print('[WebGameService watchRoomPresence error] $err');
          },
        );
      } catch (e) {
        print('[WebGameService watchRoomPresence init error] $e');
      }
    };

    controller.onCancel = () {
      sub?.callAsFunction();
      sub = null;
    };

    return controller.stream;
  }

  @override
  Future<TerminalPlayerSession?> getTerminalPlayerSession(String uid) async {
    if (uid.isEmpty) return null;
    try {
      final raw = await fsGetDoc(_playerSessionPath(uid));
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['exists'] == true && decoded['data'] is Map) {
        return TerminalPlayerSession.fromMap(
          uid,
          Map<String, dynamic>.from(decoded['data'] as Map),
        );
      }
    } catch (e) {
      print('[WebGameService getTerminalPlayerSession error] $e');
    }
    return null;
  }

  @override
  Future<void> upsertTerminalPlayerSession(
    TerminalPlayerSession session,
  ) async {
    if (session.uid.isEmpty) return;
    await fsSetDoc(
      _playerSessionPath(session.uid),
      jsonEncode(session.toMap()),
      true,
    );
  }

  @override
  Stream<List<TerminalPlayerSession>> watchTerminalPlayerSessions() {
    final controller = StreamController<List<TerminalPlayerSession>>.broadcast();
    FirebaseSubscription? sub;

    controller.onListen = () {
      try {
        sub = fsListenQuery(
          '$_liveRootPath/entities',
          null,
          null,
          null,
          null,
          null,
          (String jsonStr) {
            try {
              final decoded = jsonDecode(jsonStr) as List;
              final list = <TerminalPlayerSession>[];
              for (final d in decoded) {
                final id = d['id']?.toString() ?? '';
                if (id.isNotEmpty && d['data'] is Map) {
                  list.add(
                    TerminalPlayerSession.fromMap(
                      id,
                      Map<String, dynamic>.from(d['data'] as Map),
                    ),
                  );
                }
              }
              list.sort(
                (a, b) => a.handle
                    .toLowerCase()
                    .compareTo(b.handle.toLowerCase()),
              );
              if (!controller.isClosed) {
                controller.add(list);
              }
            } catch (e) {
              print('[WebGameService watchTerminalPlayerSessions parse error] $e');
            }
          },
          onError: (err) {
            print('[WebGameService watchTerminalPlayerSessions error] $err');
          },
        );
      } catch (e) {
        print('[WebGameService watchTerminalPlayerSessions init error] $e');
      }
    };

    controller.onCancel = () {
      sub?.callAsFunction();
      sub = null;
    };

    return controller.stream;
  }

  @override
  Future<void> updatePlayerTag(String uid, String tag) async {
    if (uid.isEmpty) return;
    final clean = tag.length > 120 ? tag.substring(0, 120) : tag;
    await fsSetDoc(
      _playerSessionPath(uid),
      jsonEncode({
        'tag': clean,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      }),
      true,
    );
  }

  @override
  Future<void> updatePlayerActivityHours(
    String uid,
    List<int> seenHoursUtc,
  ) async {
    if (uid.isEmpty) return;
    await fsSetDoc(
      _playerSessionPath(uid),
      jsonEncode({
        'seenHoursUtc': seenHoursUtc,
        'updatedAtMs': DateTime.now().millisecondsSinceEpoch,
      }),
      true,
    );
  }

  @override
  Future<void> publishRoomChatEvent(RoomChatEvent event) async {
    if (event.roomId.isEmpty || event.actorId.isEmpty) return;
    await fsAddDoc(
      _roomEventsPath(event.roomId),
      jsonEncode(event.toMap()),
    );
  }

  @override
  Future<void> heartbeatRoomPresence(RoomPresence presence) async {
    if (presence.roomId.isEmpty || presence.uid.isEmpty) return;
    await fsSetDoc(
      '${_roomPresencePath(presence.roomId)}/${presence.uid}',
      jsonEncode(presence.toMap()),
      true,
    );
  }

  @override
  Future<void> removeRoomPresence(String roomId, String uid) async {
    if (roomId.isEmpty || uid.isEmpty) return;
    try {
      await fsDeleteDoc('${_roomPresencePath(roomId)}/$uid');
    } catch (_) {
      // Best-effort cleanup on disconnect/navigation
    }
  }

  // --- Phase 3 Parent / Child MOO Objects (`terminal_world/live/objects`) ---

  static const String _liveObjectsPath = '$_liveRootPath/objects';

  @override
  Stream<List<MooObject>> watchLiveMooObjects() {
    final controller = StreamController<List<MooObject>>.broadcast();
    FirebaseSubscription? sub;

    controller.onListen = () {
      try {
        sub = fsListenQuery(
          _liveObjectsPath,
          null,
          null,
          null,
          null,
          null,
          (String jsonStr) {
            try {
              final decoded = jsonDecode(jsonStr) as List;
              final list = decoded.map((d) {
                final data = Map<String, dynamic>.from(d['data'] as Map);
                data['id'] = d['id']?.toString() ?? data['id']?.toString() ?? '';
                return MooObject.fromMap(data);
              }).toList();
              if (!controller.isClosed) {
                controller.add(list);
              }
            } catch (e) {
              print('[WebGameService watchLiveMooObjects parse error] $e');
            }
          },
          onError: (err) {
            print('[WebGameService watchLiveMooObjects error] $err');
          },
        );
      } catch (e) {
        print('[WebGameService watchLiveMooObjects init error] $e');
      }
    };

    controller.onCancel = () {
      sub?.callAsFunction();
      sub = null;
    };

    return controller.stream;
  }

  @override
  Future<void> upsertMooObject(MooObject object) async {
    if (object.id.isEmpty) return;
    await fsSetDoc(
      '$_liveObjectsPath/${object.id}',
      jsonEncode(object.toMap()),
      true,
    );
  }

  @override
  Future<void> deleteMooObject(String objectId) async {
    if (objectId.isEmpty) return;
    await fsDeleteDoc('$_liveObjectsPath/$objectId');
  }

  // --- Phase 4 Shared Authoritative World Actions (Cloud Function Tx) ---

  static const String _liveNpcsPath = '$_liveRootPath/npcs';

  @override
  Stream<Map<String, dynamic>?> watchLiveEntityStats(String uid) {
    if (uid.isEmpty) return Stream.value(null);
    final controller = StreamController<Map<String, dynamic>?>.broadcast();
    FirebaseSubscription? sub;

    controller.onListen = () {
      try {
        sub = fsListenDoc(_playerSessionPath(uid), (String jsonStr) {
          try {
            final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
            if (decoded['exists'] == true && decoded['data'] is Map) {
              if (!controller.isClosed) {
                controller.add(
                  Map<String, dynamic>.from(decoded['data'] as Map),
                );
              }
            } else if (!controller.isClosed) {
              controller.add(null);
            }
          } catch (e) {
            print('[WebGameService watchLiveEntityStats parse error] $e');
          }
        });
      } catch (e) {
        print('[WebGameService watchLiveEntityStats init error] $e');
      }
    };

    controller.onCancel = () {
      sub?.callAsFunction();
      sub = null;
    };

    return controller.stream;
  }

  @override
  Stream<Map<String, Map<String, dynamic>>> watchLiveNpcs() {
    final controller =
        StreamController<Map<String, Map<String, dynamic>>>.broadcast();
    FirebaseSubscription? sub;

    controller.onListen = () {
      try {
        sub = fsListenQuery(
          _liveNpcsPath,
          null,
          null,
          null,
          null,
          null,
          (String jsonStr) {
            try {
              final decoded = jsonDecode(jsonStr) as List;
              final out = <String, Map<String, dynamic>>{};
              for (final d in decoded) {
                final id = d['id']?.toString() ?? '';
                if (id.isNotEmpty && d['data'] is Map) {
                  out[id] = Map<String, dynamic>.from(d['data'] as Map);
                }
              }
              if (!controller.isClosed) {
                controller.add(out);
              }
            } catch (e) {
              print('[WebGameService watchLiveNpcs parse error] $e');
            }
          },
          onError: (err) {
            print('[WebGameService watchLiveNpcs error] $err');
          },
        );
      } catch (e) {
        print('[WebGameService watchLiveNpcs init error] $e');
      }
    };

    controller.onCancel = () {
      sub?.callAsFunction();
      sub = null;
    };

    return controller.stream;
  }

  @override
  Future<List<String>> executeSharedTerminalAction({
    required String action,
    required String roomId,
    String? targetId,
    String? code,
    String? handle,
  }) async {
    final payload = jsonEncode({
      'action': action,
      'roomId': roomId,
      if (targetId != null && targetId.isNotEmpty) 'targetId': targetId,
      if (code != null && code.isNotEmpty) 'code': code,
      if (handle != null && handle.isNotEmpty) 'handle': handle,
    });
    final raw = await fnCall('terminal_action', payload);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawLines = decoded['outputLines'];
    if (rawLines is List) {
      return rawLines.map((e) => e.toString()).toList();
    }
    return const [];
  }

  static const String _liveRoomsPath = '$_liveRootPath/rooms';

  @override
  Stream<Map<String, WorldRoom>> watchLiveRooms() {
    final controller = StreamController<Map<String, WorldRoom>>.broadcast();
    FirebaseSubscription? sub;

    controller.onListen = () {
      try {
        sub = fsListenQuery(
          _liveRoomsPath,
          null,
          null,
          null,
          null,
          null,
          (String jsonStr) {
            try {
              final decoded = jsonDecode(jsonStr) as List;
              final out = <String, WorldRoom>{};
              for (final d in decoded) {
                final id = d['id']?.toString() ?? '';
                if (id.isNotEmpty && d['data'] is Map) {
                  out[id] = WorldRoom.fromMap(
                    id,
                    Map<String, dynamic>.from(d['data'] as Map),
                  );
                }
              }
              if (!controller.isClosed) {
                controller.add(out);
              }
            } catch (e) {
              print('[WebGameService watchLiveRooms parse error] $e');
            }
          },
          onError: (err) {
            print('[WebGameService watchLiveRooms error] $err');
          },
        );
      } catch (e) {
        print('[WebGameService watchLiveRooms init error] $e');
      }
    };

    controller.onCancel = () {
      sub?.callAsFunction();
      sub = null;
    };

    return controller.stream;
  }

  @override
  Future<void> upsertLiveRoom(WorldRoom room) async {
    if (room.id.isEmpty) return;
    await fsSetDoc(
      '$_liveRoomsPath/${room.id}',
      jsonEncode(room.toMap()),
      true,
    );
  }

  @override
  Future<void> deleteLiveRoom(String roomId) async {
    if (roomId.isEmpty) return;
    await fsDeleteDoc('$_liveRoomsPath/$roomId');
  }

  /// Disposes static listener if ever needed during teardown.
  static void disposeStaticSync() {
    _firestoreWorldSub?.callAsFunction();
    _firestoreWorldSub = null;
    _firestoreSyncStarted = false;
  }
}
