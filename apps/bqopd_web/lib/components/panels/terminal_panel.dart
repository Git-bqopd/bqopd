import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../utils/web_firebase_interop.dart';
import '../../utils/web_utils.dart';
import '../../repositories/repositories.dart';

enum _TerminalTab {
  encounter,
  webarTabletop,
  subnetConsole,
}

/// Dedicated mobile / inline accordion drawer (`bonusRow`) for `terminal`.
///
/// Triggered when a reader taps the `terminal` social button beneath any fanzine
/// page or 1-page drama advertisement on their smartphone or tablet.
class TerminalRowPanel extends StatelessComponent {
  final String imageId;
  const TerminalRowPanel({required this.imageId, super.key});

  @override
  Component build(BuildContext context) {
    return _TerminalSingleWorldWorkstation(
      imageId: imageId,
      isCompactDrawer: true,
    );
  }
}

/// Dedicated desktop 3rd-column (`bonusColumn`) full-height `terminal` workstation.
class TerminalColumnPanel extends StatelessComponent {
  final String imageId;
  const TerminalColumnPanel({required this.imageId, super.key});

  @override
  Component build(BuildContext context) {
    return _TerminalSingleWorldWorkstation(
      imageId: imageId,
      isCompactDrawer: false,
    );
  }
}

/// Backwards-compatible alias.
typedef TerminalPanel = TerminalColumnPanel;

class _TerminalSingleWorldWorkstation extends StatefulComponent {
  final String imageId;
  final bool isCompactDrawer;

  const _TerminalSingleWorldWorkstation({
    required this.imageId,
    required this.isCompactDrawer,
  });

  @override
  State<_TerminalSingleWorldWorkstation> createState() =>
      _TerminalSingleWorldWorkstationState();
}

class _TerminalSingleWorldWorkstationState
    extends State<_TerminalSingleWorldWorkstation> {
  late final IGameService _gameService;
  late final String _webarContainerId;
  late final String _consoleLogId;
  late final String _consoleInputId;
  late final String _consoleFxId;

  StreamSubscription<WorldStateSnapshot>? _worldSub;
  StreamSubscription<List<RoomChatEvent>>? _roomEventsSub;
  StreamSubscription<List<RoomPresence>>? _roomPresenceSub;
  Timer? _presenceHeartbeatTimer;
  void Function()? _disposeEscapeListener;
  void Function()? _disposeViewportListener;
  WorldStateSnapshot _worldState = TerminalWorldEngine.seedSector7G();

  _TerminalTab _activeTab = _TerminalTab.encounter;
  String? _overrideEncounterKey;
  String _lockerCodeInput = '';
  String _qrScanInput = '';
  String _consoleInput = '';
  String? _selectedArEntityId;
  bool _isCameraQrScanning = false;
  bool _isMixtapeAudioPlaying = false;
  bool _isBusy = false;

  // Phase 2 Blowtorch-style fullscreen console state
  bool _isConsoleFullscreen = false;
  double? _viewportHeightPx;
  double _viewportOffsetTopPx = 0;
  bool _hasUnreadBelow = false;
  final List<String> _commandHistory = <String>[];
  int _historyIndex = -1;
  String _historyDraft = '';

  // Phase 1 live multiplayer room state
  String _currentRoomId = TerminalWorldEngine.warehouseRoomId;
  String? _resolvedHandle;
  String? _liveSessionUid;
  bool _liveRoomInitialized = false;
  List<RoomPresence> _roomPresence = const [];
  final Set<String> _seenLiveEventIds = <String>{};

  // Phase 3 live parent/child MOO objects state
  StreamSubscription<List<MooObject>>? _liveObjectsSub;
  List<MooObject> _liveObjects = const [];
  bool _isTerminalGm = false;
  String? _checkedGmUid;

  // Phase 4 server-authoritative player stats & shared NPC state
  StreamSubscription<Map<String, dynamic>?>? _entityStatsSub;
  StreamSubscription<Map<String, Map<String, dynamic>>>? _liveNpcsSub;
  Map<String, dynamic>? _liveEntityStats;
  Map<String, Map<String, dynamic>> _liveNpcs = const {};

  // World Expansion Step 1: live rooms map overlaying seeded rooms
  StreamSubscription<Map<String, WorldRoom>>? _liveRoomsSub;
  Map<String, WorldRoom> _liveRooms = const {};

  // `who day` / `who week` / `who tags` session stream & hour tracking
  StreamSubscription<List<TerminalPlayerSession>>? _playerSessionsSub;
  List<TerminalPlayerSession> _allPlayerSessions = const [];
  int? _lastRecordedActivityHour;

  // World Expansion Step 6: abandon-to-NPC cleanup on tab close / dispose
  void Function()? _disposePageHideListener;
  bool _guestAbandonSent = false;

  // Guest / new-clone starter picker (`A)`, `B)`, `C)` for active Clone Vat exits)
  bool _awaitingCloneStarterChoice = false;
  bool _pendingStarterIsGuest = false;
  List<({String code, WorldRoom exitRoom, WorldEntity? templateNpc})>
      _pendingCloneStarters = const [];

  final List<String> _consoleLogs = [
    'TERMINAL // SINGLE CANONICAL WORLD [SECTOR 7G]',
    'Type "help" for commands · "hi to speak · :waves to emote · who [day|week|tags] · @tag <text>.',
  ];

  @override
  void initState() {
    super.initState();
    _gameService = createGameService();
    final hash = identityHashCode(this);
    _webarContainerId = 'terminal-webar-$hash';
    _consoleLogId = 'terminal-console-log-$hash';
    _consoleInputId = 'terminal-console-input-$hash';
    _consoleFxId = 'terminal-console-fx-$hash';
    if (kIsWeb) {
      _subscribeCanonicalWorld();
    }
  }

  @override
  void didUpdateComponent(_TerminalSingleWorldWorkstation oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.imageId != component.imageId) {
      // If reader scrolled/switched to a page with its own PageEncounter, focus it automatically
      if (TerminalWorldEngine.findEncounter(_worldState, component.imageId) !=
          null) {
        _overrideEncounterKey = null;
      }
      if (kIsWeb && _activeTab == _TerminalTab.webarTabletop) {
        _syncWebArViewport();
      }
    }
  }

  @override
  void dispose() {
    _worldSub?.cancel();
    _presenceHeartbeatTimer?.cancel();
    _roomEventsSub?.cancel();
    _roomPresenceSub?.cancel();
    _liveObjectsSub?.cancel();
    _entityStatsSub?.cancel();
    _liveNpcsSub?.cancel();
    _liveRoomsSub?.cancel();
    _playerSessionsSub?.cancel();
    _disposePageHideListener?.call();
    _disposePageHideListener = null;
    _triggerAbandonGuestClone();
    _teardownFullscreenChrome();
    final uid = getCurrentUserId();
    if (kIsWeb && uid != null && uid.isNotEmpty && _liveRoomInitialized) {
      unawaited(_gameService.removeRoomPresence(_currentRoomId, uid));
    }
    if (kIsWeb) {
      disposeTerminalWebAr(_webarContainerId);
      stopTerminalAsciiFx(_consoleFxId);
      if (_isMixtapeAudioPlaying) {
        playTerminalMixtapeSynth(false);
      }
    }
    super.dispose();
  }

  void _subscribeCanonicalWorld() {
    _worldSub = _gameService.watchCanonicalWorld().listen((snapshot) {
      if (!mounted) return;
      setState(() {
        _worldState = snapshot;
        _ensureDefaultSelectedArUnit();
      });
      if (_activeTab == _TerminalTab.webarTabletop) {
        _syncWebArViewport();
      }
    });
  }

  String _resolveActorId() {
    final uid = getCurrentUserId();
    if (uid != null && uid.isNotEmpty) return uid;
    return 'guest_street_reader';
  }

  PageEncounter _resolveActiveEncounter() {
    if (_overrideEncounterKey != null) {
      final manual = TerminalWorldEngine.findEncounter(
        _worldState,
        _overrideEncounterKey!,
      );
      if (manual != null) return manual;
    }

    final bound = TerminalWorldEngine.findEncounter(
      _worldState,
      component.imageId,
    );
    if (bound != null) return bound;

    // Fallback to the live 1-page Sector 7G Gang Drama Ad so any page can test & jack in
    return _worldState.encounters[TerminalWorldEngine.gangDramaAdPageId] ??
        _worldState.encounters.values.first;
  }

  bool get _hasDirectPageBinding =>
      TerminalWorldEngine.findEncounter(_worldState, component.imageId) != null;

  String _activeSessionId(PageEncounter enc) =>
      'ar_${enc.shortCode.toLowerCase()}';

  void _ensureDefaultSelectedArUnit() {
    final actorId = _resolveActorId();
    if (_selectedArEntityId != null &&
        _worldState.entities.containsKey(_selectedArEntityId)) {
      return;
    }
    if (_worldState.entities.containsKey(actorId)) {
      _selectedArEntityId = actorId;
    } else if (_worldState.entities.containsKey('entity_owner_7g')) {
      _selectedArEntityId = 'entity_owner_7g';
    } else if (_worldState.entities.isNotEmpty) {
      _selectedArEntityId = _worldState.entities.keys.first;
    }
  }

  void _appendLogs(Iterable<String> lines, {bool forceScroll = false}) {
    final bool shouldAutoScroll = forceScroll ||
        !kIsWeb ||
        isContainerNearBottom(_consoleLogId);
    bool addedAny = false;
    for (final line in lines) {
      if (line.trim().isNotEmpty) {
        _consoleLogs.add(line);
        addedAny = true;
      }
    }
    if (_consoleLogs.length > 200) {
      _consoleLogs.removeRange(0, _consoleLogs.length - 200);
    }
    if (addedAny && kIsWeb && _activeTab == _TerminalTab.subnetConsole) {
      if (shouldAutoScroll) {
        _hasUnreadBelow = false;
        _scheduleConsoleScrollBottom();
      } else {
        _hasUnreadBelow = true;
      }
    }
  }

  void _scheduleConsoleScrollBottom({bool smooth = false}) {
    if (!kIsWeb) return;
    Future<void>.delayed(const Duration(milliseconds: 24), () {
      if (!mounted) return;
      scrollContainerToBottom(_consoleLogId, smooth: smooth);
    });
  }

  void _setConsoleFullscreen(bool enabled) {
    if (_isConsoleFullscreen == enabled) return;
    if (enabled) {
      _isConsoleFullscreen = true;
      if (kIsWeb) {
        setBodyScrollLocked(true);
        _disposeEscapeListener?.call();
        _disposeEscapeListener = listenEscapeKey(() {
          if (mounted && _isConsoleFullscreen) {
            _setConsoleFullscreen(false);
          }
        });
        _disposeViewportListener?.call();
        _disposeViewportListener = listenVisualViewportChange((h, offsetTop) {
          if (!mounted || !_isConsoleFullscreen) return;
          final double? nextH = h > 0 ? h : null;
          final double nextTop = h > 0 ? offsetTop : 0;
          if (_viewportHeightPx != nextH || _viewportOffsetTopPx != nextTop) {
            setState(() {
              _viewportHeightPx = nextH;
              _viewportOffsetTopPx = nextTop;
            });
          }
        });
      }
      if (mounted) {
        setState(() {
          _hasUnreadBelow = false;
        });
      }
      if (kIsWeb) {
        _scheduleConsoleScrollBottom();
        Future<void>.delayed(const Duration(milliseconds: 60), () {
          if (mounted) focusElementById(_consoleInputId);
        });
      }
    } else {
      _teardownFullscreenChrome();
      if (mounted) {
        setState(() {
          _isConsoleFullscreen = false;
          _viewportHeightPx = null;
          _viewportOffsetTopPx = 0;
        });
      }
    }
  }

  void _teardownFullscreenChrome() {
    if (kIsWeb) {
      setBodyScrollLocked(false);
    }
    _disposeEscapeListener?.call();
    _disposeEscapeListener = null;
    _disposeViewportListener?.call();
    _disposeViewportListener = null;
  }

  void _recordCommandHistory(String cmd) {
    if (cmd.isEmpty) return;
    if (_commandHistory.isEmpty || _commandHistory.last != cmd) {
      _commandHistory.add(cmd);
      if (_commandHistory.length > 40) {
        _commandHistory.removeAt(0);
      }
    }
    _historyIndex = -1;
    _historyDraft = '';
  }

  void _handleConsoleKeyDown(dynamic event) {
    final key = getEventKey(event);
    if (key == 'ArrowUp') {
      if (_commandHistory.isEmpty) return;
      event.preventDefault();
      if (_historyIndex == -1) {
        _historyDraft = _consoleInput;
        _historyIndex = _commandHistory.length - 1;
      } else if (_historyIndex > 0) {
        _historyIndex--;
      }
      final recalled = _commandHistory[_historyIndex];
      setState(() => _consoleInput = recalled);
      setInputValueById(_consoleInputId, recalled);
    } else if (key == 'ArrowDown') {
      if (_historyIndex == -1) return;
      event.preventDefault();
      if (_historyIndex < _commandHistory.length - 1) {
        _historyIndex++;
        final recalled = _commandHistory[_historyIndex];
        setState(() => _consoleInput = recalled);
        setInputValueById(_consoleInputId, recalled);
      } else {
        _historyIndex = -1;
        setState(() => _consoleInput = _historyDraft);
        setInputValueById(_consoleInputId, _historyDraft);
      }
    }
  }

  // --- Phase 1 Live Multiplayer Room Chat, Presence & Navigation ---

  List<RoomPresence> _activeOnlinePlayers() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return _roomPresence.where((p) => p.isOnlineAt(nowMs)).toList();
  }

  Map<String, WorldRoom> _realRooms() => {
        ..._worldState.rooms,
        ..._liveRooms,
      };

  Map<String, WorldRoom> _allRooms() {
    final real = _realRooms();
    final cityMap = CityGridMap.createSector7GSeed();
    final streets = cityMap.buildStreetRooms(real.values);
    return {
      ...streets,
      for (final entry in real.entries)
        entry.key: cityMap.attachStreetExit(entry.value),
    };
  }

  WorldRoom? _resolveConsoleRoom() {
    final rooms = _allRooms();
    return rooms[_currentRoomId] ??
        rooms[TerminalWorldEngine.warehouseRoomId] ??
        (rooms.isNotEmpty ? rooms.values.first : null);
  }

  Future<String> _ensurePlayerHandle(String uid) async {
    if (_resolvedHandle != null && _liveSessionUid == uid) {
      return _resolvedHandle!;
    }
    if (kIsWeb && isCurrentUserAnonymous()) {
      final tag = uid.length >= 4 ? uid.substring(0, 4).toUpperCase() : uid;
      final cloneHandle = 'Clone_$tag';
      _resolvedHandle = cloneHandle;
      _liveSessionUid = uid;
      return cloneHandle;
    }
    String handle = '';
    try {
      final raw = await fsGetDoc('profiles/$uid');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['exists'] == true && decoded['data'] is Map) {
        final data = Map<String, dynamic>.from(decoded['data'] as Map);
        final username = data['username']?.toString().trim() ?? '';
        final displayName = data['displayName']?.toString().trim() ?? '';
        if (username.isNotEmpty) {
          handle = username;
        } else if (displayName.isNotEmpty) {
          handle = displayName;
        }
      }
    } catch (_) {}

    if (handle.isEmpty) {
      final email = getCurrentUserEmail();
      if (email != null && email.contains('@')) {
        handle = email.split('@').first.trim();
      }
    }
    if (handle.isEmpty) {
      handle = uid.length > 8 ? 'Runner_${uid.substring(0, 6)}' : uid;
    }
    if (handle.length > 60) {
      handle = handle.substring(0, 60);
    }
    _resolvedHandle = handle;
    _liveSessionUid = uid;
    return handle;
  }

  List<({String code, WorldRoom exitRoom, WorldEntity? templateNpc})>
      _buildCloneStarterOptions() {
    final exits = _realRooms()
        .values
        .where((r) => r.isCloneVatExit)
        .toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return [
      for (var i = 0; i < exits.length; i++)
        (
          code: CityGridMap.legendCodeForIndex(i),
          exitRoom: exits[i],
          templateNpc: _worldState.entities[
              TerminalAdminEngine.cloneTemplateNpcId(exits[i].id)],
        ),
    ];
  }

  String _formatCloneStarterMenu(
    List<({String code, WorldRoom exitRoom, WorldEntity? templateNpc})>
        options,
  ) {
    final lines = <String>[
      'TERMINAL // SELECT YOUR CLONE STARTER',
      '═' * 68,
    ];
    for (final opt in options) {
      final npc = opt.templateNpc;
      final name = npc?.handle ?? opt.exitRoom.title;
      final faction = npc?.factionId ?? 'gang_${opt.exitRoom.id}';
      final hp = npc?.maxHp ?? 18;
      final credits = npc?.credits ?? 15;
      lines.add('${opt.code}) $name  [$faction]');
      lines.add('   Exit: ${opt.exitRoom.title}  ·  HP $hp · ${credits}c');
    }
    lines.add('─' * 68);
    final choices = options.map((o) => o.code).join(', ');
    lines.add('Type $choices (or tap a button below) to decant your clone.');
    return lines.join('\n');
  }

  Future<void> _selectCloneStarter(
    ({String code, WorldRoom exitRoom, WorldEntity? templateNpc}) chosen,
  ) async {
    final uid = getCurrentUserId();
    if (uid == null || uid.isEmpty) {
      setState(() => _isBusy = false);
      return;
    }
    final isGuest = _pendingStarterIsGuest;
    final handle = await _ensurePlayerHandle(uid);
    String targetRoomId = chosen.exitRoom.id;
    final chosenName = chosen.templateNpc?.handle ?? chosen.exitRoom.title;
    try {
      final vatLines = await _gameService.executeSharedTerminalAction(
        action: 'enter_vat',
        roomId: chosen.exitRoom.id,
        targetId: chosen.exitRoom.id,
        handle: handle,
      );
      final refreshed = await _gameService.getTerminalPlayerSession(uid);
      if (refreshed != null) {
        if (refreshed.currentRoomId.isNotEmpty) {
          targetRoomId = refreshed.currentRoomId;
        }
        if (refreshed.handle.isNotEmpty) {
          _resolvedHandle = refreshed.handle;
          _liveSessionUid = uid;
        }
      }
      _awaitingCloneStarterChoice = false;
      _pendingCloneStarters = const [];
      _pendingStarterIsGuest = false;
      _ensureEntityStatsSubscribed(uid);
      if (isGuest) {
        _isTerminalGm = false;
        _checkedGmUid = uid;
        _guestAbandonSent = false;
        _disposePageHideListener?.call();
        _disposePageHideListener = listenPageHide(_triggerAbandonGuestClone);
      } else {
        unawaited(_ensureGmStatus(uid));
      }
      _subscribeToLiveRoom(targetRoomId, announceArrival: false);
      await _sendPresenceHeartbeat(targetRoomId, uid);
      final vatRoom = _allRooms()[targetRoomId];
      if (mounted) {
        setState(() {
          _appendLogs([
            '> ${chosen.code} ($chosenName)',
            ...vatLines,
            if (vatRoom != null)
              ...TerminalWorldEngine.describeLiveRoom(
                room: _roomWithLiveNpcs(vatRoom),
                onlinePlayers: _activeOnlinePlayers(),
                viewerId: uid,
                entities: _entitiesWithLiveNpcs(),
              ),
          ], forceScroll: true);
          _isBusy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _appendLogs(['> ${chosen.code}', 'Starter error: $e']);
          _isBusy = false;
        });
      }
    }
  }

  Future<void> _ensureLiveConsoleConnected() async {
    if (!kIsWeb) return;
    String? uid = getCurrentUserId();
    bool isSignedIn = uid != null && uid.isNotEmpty;

    if (_liveRoomInitialized && _liveSessionUid == (isSignedIn ? uid : null)) {
      return;
    }

    _liveRoomInitialized = true;
    String targetRoomId = _currentRoomId;

    // Step 5 Guest-as-Clone: logged-out visitors spawn as a RAM-only anonymous
    // clone inside a one-way Clone Vat (abandoned forever on tab close/refresh).
    if (!isSignedIn) {
      final guestUid = await signInAsGuestClone();
      if (guestUid.isNotEmpty) {
        uid = guestUid;
        isSignedIn = true;
      }
    }

    if (isSignedIn && uid != null && uid.isNotEmpty) {
      final handle = await _ensurePlayerHandle(uid);
      final isGuest = isCurrentUserAnonymous();
      final savedSession = isGuest
          ? null
          : await _gameService.getTerminalPlayerSession(uid);
      if (savedSession != null && savedSession.currentRoomId.isNotEmpty) {
        targetRoomId = savedSession.currentRoomId;
        if (!mounted) return;
        await _gameService.upsertTerminalPlayerSession(
          TerminalPlayerSession(
            uid: uid,
            handle: handle,
            currentRoomId: targetRoomId,
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      } else {
        // Ensure canonical_prime has finished loading before counting Clone Vat
        // exit templates (prevents fresh incognito tabs from racing the 1-exit seed).
        var starters = _buildCloneStarterOptions();
        if (starters.length < 2) {
          try {
            final loaded = await _gameService
                .watchCanonicalWorld()
                .firstWhere(
                  (s) =>
                      s.tick > 1 ||
                      s.rooms.values.where((r) => r.isCloneVatExit).length >= 2,
                )
                .timeout(const Duration(milliseconds: 2500));
            if (mounted) {
              _worldState = loaded;
            }
            starters = _buildCloneStarterOptions();
          } catch (_) {
            // Timeout or offline — continue with whatever rooms are available.
          }
        }
        // Brand-new player or disposable guest clone: if multiple Clone Vat exits
        // exist, present an A) / B) / C) starter picker first!
        if (starters.length >= 2) {
          _awaitingCloneStarterChoice = true;
          _pendingStarterIsGuest = isGuest;
          _pendingCloneStarters = starters;
          _ensureLiveRoomsSubscribed();
          _ensureLiveNpcsSubscribed();
          _ensurePlayerSessionsSubscribed();
          if (mounted) {
            setState(() {
              _appendLogs([
                _formatCloneStarterMenu(starters),
                if (isGuest)
                  'YOU ARE A DISPOSABLE CLONE! — closing or refreshing this tab abandons this body permanently.',
              ], forceScroll: true);
            });
          }
          return;
        }

        // Single (or fallback) Clone Vat exit: auto-spawn straight into it.
        final chosenExitId = starters.isNotEmpty
            ? starters.first.exitRoom.id
            : TerminalWorldEngine.alleyRoomId;
        try {
          final vatLines = await _gameService.executeSharedTerminalAction(
            action: 'enter_vat',
            roomId: chosenExitId,
            targetId: chosenExitId,
            handle: handle,
          );
          final refreshed = await _gameService.getTerminalPlayerSession(uid);
          if (refreshed != null && refreshed.currentRoomId.isNotEmpty) {
            targetRoomId = refreshed.currentRoomId;
          }
          if (mounted) {
            setState(() {
              _appendLogs([
                ...vatLines,
                if (isGuest)
                  'YOU ARE A DISPOSABLE CLONE! — closing or refreshing this tab abandons this body permanently.',
              ]);
            });
          }
        } catch (_) {
          // Graceful fallback if offline or function unavailable
          targetRoomId = chosenExitId;
        }
      }
    } else {
      _liveSessionUid = null;
      _resolvedHandle = null;
      if (!_allRooms().containsKey(targetRoomId)) {
        targetRoomId = TerminalWorldEngine.warehouseRoomId;
      }
    }

    if (!mounted) return;
    _ensureLiveRoomsSubscribed();
    _ensureLiveObjectsSubscribed();
    _ensureLiveNpcsSubscribed();
    if (isSignedIn && uid != null && uid.isNotEmpty) {
      _ensureEntityStatsSubscribed(uid);
      if (!isCurrentUserAnonymous()) {
        unawaited(_ensureGmStatus(uid));
      } else {
        _isTerminalGm = false;
        _checkedGmUid = uid;
        _guestAbandonSent = false;
        _disposePageHideListener?.call();
        _disposePageHideListener = listenPageHide(_triggerAbandonGuestClone);
      }
    } else {
      _entityStatsSub?.cancel();
      _entityStatsSub = null;
      _liveEntityStats = null;
      _isTerminalGm = false;
      _checkedGmUid = null;
    }
    _ensurePlayerSessionsSubscribed();
    final isPrivateRoom =
        targetRoomId.startsWith('cube_') || targetRoomId.startsWith('vat_');
    _subscribeToLiveRoom(
      targetRoomId,
      announceArrival: isSignedIn && !isPrivateRoom,
    );

    final room = _allRooms()[targetRoomId];
    if (room != null && mounted) {
      setState(() {
        _appendLogs(
          TerminalWorldEngine.describeLiveRoom(
            room: _roomWithLiveNpcs(room),
            onlinePlayers: _activeOnlinePlayers(),
            viewerId: _resolveActorId(),
            entities: _entitiesWithLiveNpcs(),
          ),
        );
      });
    }

    _presenceHeartbeatTimer?.cancel();
    if (isSignedIn && uid != null && uid.isNotEmpty) {
      await _sendPresenceHeartbeat(targetRoomId, uid);
      _presenceHeartbeatTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) {
          if (!mounted) return;
          final currentUid = getCurrentUserId();
          if (currentUid != null && currentUid.isNotEmpty) {
            unawaited(_sendPresenceHeartbeat(_currentRoomId, currentUid));
          }
        },
      );
    }
  }

  void _subscribeToLiveRoom(
    String roomId, {
    bool announceArrival = false,
    String arrivalDirection = '',
  }) {
    _roomEventsSub?.cancel();
    _roomPresenceSub?.cancel();
    _currentRoomId = roomId;
    _seenLiveEventIds.clear();
    _roomPresence = const [];

    bool initialSnapshotConsumed = false;
    _roomEventsSub = _gameService
        .watchLiveRoomEvents(roomId, limit: 50)
        .listen((events) {
      if (!mounted || _currentRoomId != roomId) return;
      // Consume the initial historical snapshot without printing past actions,
      // keeping all room events logged in Firestore and showing only live events
      // that occur after entering the room.
      if (!initialSnapshotConsumed) {
        for (final evt in events) {
          if (evt.id.isNotEmpty) {
            _seenLiveEventIds.add(evt.id);
          }
        }
        initialSnapshotConsumed = true;
        return;
      }
      final newLines = <String>[];
      final viewerId = _resolveActorId();
      for (final evt in events) {
        if (evt.id.isNotEmpty && !_seenLiveEventIds.add(evt.id)) continue;
        // Skip echoing our own arrival so entering a room displays only `look`.
        if (evt.verb == 'arrive' && evt.actorId == viewerId) continue;
        newLines.add(
          TerminalWorldEngine.formatRoomChatEvent(evt, viewerId: viewerId),
        );
      }
      if (newLines.isNotEmpty) {
        setState(() {
          _appendLogs(newLines);
        });
      }
    });

    _roomPresenceSub = _gameService.watchRoomPresence(roomId).listen((list) {
      if (!mounted || _currentRoomId != roomId) return;
      setState(() {
        _roomPresence = list;
      });
    });

    if (announceArrival) {
      final uid = getCurrentUserId();
      if (uid != null && uid.isNotEmpty) {
        unawaited(() async {
          final handle = await _ensurePlayerHandle(uid);
          await _gameService.publishRoomChatEvent(
            RoomChatEvent(
              roomId: roomId,
              actorId: uid,
              actorHandle: handle,
              verb: 'arrive',
              text: '',
              direction: arrivalDirection.isNotEmpty ? arrivalDirection : null,
              timestampMs: DateTime.now().millisecondsSinceEpoch,
            ),
          );
        }());
      }
    }
  }

  void _ensurePlayerSessionsSubscribed() {
    if (_playerSessionsSub != null) return;
    _playerSessionsSub =
        _gameService.watchTerminalPlayerSessions().listen((sessions) {
      if (!mounted) return;
      setState(() {
        _allPlayerSessions = sessions;
      });
    });
  }

  List<TerminalPlayerSession> _mergedWhoSessions() {
    final byUid = <String, TerminalPlayerSession>{
      for (final s in _allPlayerSessions) s.uid: s,
    };
    final currentHour = WhoFormatter.epochHourUtc(DateTime.now());
    for (final p in _activeOnlinePlayers()) {
      final existing = byUid[p.uid];
      if (existing == null) {
        byUid[p.uid] = TerminalPlayerSession(
          uid: p.uid,
          handle: p.handle,
          currentRoomId: p.roomId,
          updatedAtMs: p.lastSeenMs,
          seenHoursUtc: [currentHour],
        );
      } else if (!existing.seenHoursUtc.contains(currentHour)) {
        byUid[p.uid] = TerminalPlayerSession(
          uid: existing.uid,
          handle: existing.handle,
          currentRoomId: existing.currentRoomId,
          updatedAtMs: existing.updatedAtMs,
          tag: existing.tag,
          seenHoursUtc: WhoFormatter.mergeActivityHour(
            existing.seenHoursUtc,
            currentHour,
          ),
        );
      }
    }
    return byUid.values.toList();
  }

  Future<void> _sendPresenceHeartbeat(String roomId, String uid) async {
    try {
      final handle = await _ensurePlayerHandle(uid);
      final now = DateTime.now();
      await _gameService.heartbeatRoomPresence(
        RoomPresence(
          uid: uid,
          handle: handle,
          roomId: roomId,
          lastSeenMs: now.millisecondsSinceEpoch,
        ),
      );

      final hourUtc = WhoFormatter.epochHourUtc(now);
      if (_lastRecordedActivityHour != hourUtc) {
        TerminalPlayerSession? existing;
        for (final s in _allPlayerSessions) {
          if (s.uid == uid) {
            existing = s;
            break;
          }
        }
        final nextHours = WhoFormatter.mergeActivityHour(
          existing?.seenHoursUtc ?? const [],
          hourUtc,
        );
        await _gameService.updatePlayerActivityHours(uid, nextHours);
        _lastRecordedActivityHour = hourUtc;
      }
    } catch (_) {
      // Ignore transient offline/App Check hiccups during background heartbeat
    }
  }

  // --- Phase 3 Parent / Child MOO Objects Helpers ---

  void _ensureLiveRoomsSubscribed() {
    if (_liveRoomsSub != null) return;
    _liveRoomsSub = _gameService.watchLiveRooms().listen((rooms) {
      if (!mounted) return;
      setState(() {
        _liveRooms = rooms;
      });
    });
  }

  void _ensureLiveObjectsSubscribed() {
    if (_liveObjectsSub != null) return;
    _liveObjectsSub = _gameService.watchLiveMooObjects().listen((list) {
      if (!mounted) return;
      setState(() {
        _liveObjects = list;
      });
    });
  }

  void _ensureLiveNpcsSubscribed() {
    if (_liveNpcsSub != null) return;
    _liveNpcsSub = _gameService.watchLiveNpcs().listen((npcs) {
      if (!mounted) return;
      setState(() {
        _liveNpcs = npcs;
      });
    });
  }

  void _ensureEntityStatsSubscribed(String uid) {
    _entityStatsSub?.cancel();
    _entityStatsSub = _gameService.watchLiveEntityStats(uid).listen((stats) {
      if (!mounted) return;
      final serverRoomId = stats?['currentRoomId']?.toString() ?? '';
      final wasFlatlinedToVat = serverRoomId.startsWith('vat_') &&
          serverRoomId != _currentRoomId &&
          !_currentRoomId.startsWith('vat_') &&
          _liveRoomInitialized;
      setState(() {
        _liveEntityStats = stats;
        if (wasFlatlinedToVat) {
          _appendLogs([
            'FLATLINED — you wake gasping inside your Clone Vat. Type "out" to return to the Alley.',
          ]);
        }
      });
      if (wasFlatlinedToVat) {
        if (kIsWeb) {
          playTerminalAsciiFx(_consoleFxId, 'kill', '▓▓▓ FLATLINED ▓▓▓');
        }
        unawaited(_gameService.removeRoomPresence(_currentRoomId, uid));
        _subscribeToLiveRoom(serverRoomId, announceArrival: false);
        unawaited(_sendPresenceHeartbeat(serverRoomId, uid));
      }
    });
  }

  void _triggerAbandonGuestClone() {
    if (!kIsWeb || _guestAbandonSent || !_liveRoomInitialized) return;
    if (!isCurrentUserAnonymous()) return;
    final uid = getCurrentUserId();
    if (uid == null || uid.isEmpty) return;
    if (_currentRoomId.startsWith('vat_') ||
        _currentRoomId.startsWith('cube_')) {
      return;
    }
    _guestAbandonSent = true;
    unawaited(
      _gameService
          .executeSharedTerminalAction(
            action: 'abandon_clone',
            roomId: _currentRoomId,
            handle: _resolvedHandle ?? 'Clone_${uid.substring(0, 4).toUpperCase()}',
          )
          .catchError((_) => const <String>[]),
    );
  }

  /// Overlays authoritative Phase 4 live NPC state (HP / DEAD) onto seeded entities
  /// AND synthesizes live entries for abandoned guest clones (`clone_<uid>`).
  Map<String, WorldEntity> _entitiesWithLiveNpcs() {
    if (_liveNpcs.isEmpty) return _worldState.entities;
    final merged = Map<String, WorldEntity>.from(_worldState.entities);
    _liveNpcs.forEach((npcId, data) {
      final alive = data['alive'] != false;
      final base = merged[npcId];
      if (base != null) {
        final hp = (data['hp'] as num?)?.toInt() ?? base.currentHp;
        final maxHp = (data['maxHp'] as num?)?.toInt() ?? base.maxHp;
        merged[npcId] = base.copyWith(
          currentHp: hp,
          maxHp: maxHp,
          condition: alive ? EntityCondition.alive : EntityCondition.dead,
        );
      } else {
        final handle = data['handle']?.toString() ?? npcId;
        final roomId =
            data['roomId']?.toString() ?? TerminalWorldEngine.alleyRoomId;
        final hp = (data['hp'] as num?)?.toInt() ?? 18;
        final maxHp = (data['maxHp'] as num?)?.toInt() ?? 18;
        final isAbandoned = data['npcControlled'] == true;
        merged[npcId] = WorldEntity(
          id: npcId,
          ownerId: data['ownerUid']?.toString() ?? 'guest_clone',
          handle: handle,
          bio: isAbandoned
              ? 'An empty-eyed disposable clone shell humming with residual link static.'
              : 'A freshly decanted disposable clone.',
          role: EntityRole.npc,
          condition: alive ? EntityCondition.alive : EntityCondition.dead,
          currentRoomId: roomId,
          kenneyCharacterId: 'char_player_runner',
          maxHp: maxHp,
          currentHp: hp,
          credits: (data['lootCredits'] as num?)?.toInt() ?? 15,
        );
      }
    });
    return merged;
  }

  /// Includes any live NPCs (such as abandoned guest clones) located in [room].
  /// Hides the viewer's own still-connected clone NPC so you don't see a duplicate copy.
  WorldRoom _roomWithLiveNpcs(WorldRoom room) {
    if (_liveNpcs.isEmpty) return room;
    final selfUid = _resolveActorId();
    final occ = <String>{...room.occupantIds};
    _liveNpcs.forEach((npcId, data) {
      if (data['roomId']?.toString() != room.id) return;
      final isSelfClone = data['ownerUid']?.toString() == selfUid &&
          data['npcControlled'] != true;
      if (isSelfClone) return;
      occ.add(npcId);
    });
    if (occ.length == room.occupantIds.length) return room;
    return room.copyWith(occupantIds: occ.toList());
  }

  String? _resolveLiveNpcTargetId(String query, String roomId) {
    final q = query.trim().toLowerCase();
    for (final entry in _liveNpcs.entries) {
      final data = entry.value;
      if (data['roomId']?.toString() != roomId) continue;
      final id = entry.key.toLowerCase();
      final handle = data['handle']?.toString().toLowerCase() ?? '';
      final aliases = (data['aliases'] as List?)
              ?.map((e) => e.toString().toLowerCase())
              .toList() ??
          const <String>[];
      if (q.isEmpty ||
          id == q ||
          handle.contains(q) ||
          aliases.any((a) => a == q || a.contains(q))) {
        return entry.key;
      }
    }
    return null;
  }

  String? _resolveLivePlayerTargetUid(String query, String roomId) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return null;
    final selfUid = _resolveActorId();
    for (final p in _activeOnlinePlayers()) {
      if (p.roomId != roomId || p.uid == selfUid) continue;
      if (p.uid.toLowerCase() == q || p.handle.toLowerCase() == q) {
        return p.uid;
      }
    }
    for (final p in _activeOnlinePlayers()) {
      if (p.roomId != roomId || p.uid == selfUid) continue;
      if (p.handle.toLowerCase().contains(q)) {
        return p.uid;
      }
    }
    return null;
  }

  Future<bool> _ensureGmStatus(String uid) async {
    if (_checkedGmUid == uid) return _isTerminalGm;
    bool gm = false;
    try {
      final raw = await fsGetDoc('roles/$uid');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['exists'] == true && decoded['data'] is Map) {
        final data = Map<String, dynamic>.from(decoded['data'] as Map);
        gm = data['terminalGM'] == true || data['admin'] == true;
      }
    } catch (_) {}
    _checkedGmUid = uid;
    _isTerminalGm = gm;
    return gm;
  }

  Map<String, MooObject> _mooCatalog() {
    final seededProps = <String, MooObject>{};
    for (final r in _allRooms().values) {
      for (final obj in r.objects) {
        if (obj.id.isNotEmpty) seededProps[obj.id] = obj;
      }
    }
    return MooObjectSystem.buildCatalog([
      ...seededProps.values,
      ..._liveObjects,
    ]);
  }

  List<MooObject> _liveObjectsInRoom(String roomId) => _liveObjects
      .where((o) => !o.isPrototype && o.roomId == roomId)
      .toList();

  MooObject? _findMooObject(
    String query, {
    required WorldRoom? room,
    bool includePrototypes = true,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return null;
    final catalog = _mooCatalog();

    // 1. Live objects in the current room first
    final roomLive = _liveObjectsInRoom(_currentRoomId);
    for (final obj in roomLive) {
      if (obj.matchesTarget(q)) return obj;
    }
    // 2. Seeded room props (overlayed if a live override shares the same id)
    if (room != null) {
      for (final prop in room.objects) {
        final effective = catalog[prop.id] ?? prop;
        if (effective.matchesTarget(q) || prop.matchesTarget(q)) {
          return effective;
        }
      }
    }
    // 3. Prototypes (e.g. `@messages proto_note`)
    if (includePrototypes) {
      for (final obj in catalog.values) {
        if (obj.isPrototype && obj.matchesTarget(q)) return obj;
      }
    }
    return null;
  }

  Future<List<String>?> _tryHandleMooCommand({
    required ({String verb, String arg}) parsed,
    required WorldRoom? room,
    required String? uid,
    required bool isSignedIn,
  }) async {
    final verb = parsed.verb;
    final arg = parsed.arg.trim();
    final catalog = _mooCatalog();

    if (verb == '@parents') {
      return MooObjectSystem.formatParentList(catalog);
    }

    if (verb == '@messages') {
      if (arg.isEmpty) {
        return const ['Usage: @messages <object or prototypeId>'];
      }
      final obj = _findMooObject(arg, room: room);
      if (obj == null) {
        return ['No object matching "$arg" found here (try @parents).'];
      }
      final isGm = isSignedIn ? await _ensureGmStatus(uid!) : false;
      return MooObjectSystem.formatMessagesView(obj, catalog, isGm: isGm);
    }

    if (verb == 'examine') {
      if (arg.isEmpty) {
        return const ['Examine what?'];
      }
      final obj = _findMooObject(arg, room: room);
      if (obj == null) {
        // Also allow examining live NPCs / abandoned guest clones in this room
        final npcId = _resolveLiveNpcTargetId(arg, _currentRoomId);
        if (npcId != null) {
          final data = _liveNpcs[npcId]!;
          final alive = data['alive'] != false;
          final handle = data['handle']?.toString() ?? npcId;
          final hp = (data['hp'] as num?)?.toInt() ?? 18;
          final maxHp = (data['maxHp'] as num?)?.toInt() ?? 18;
          final isShell = data['npcControlled'] == true;
          return [
            '== ${handle.toUpperCase()} [${alive ? "$hp/$maxHp HP" : "DEAD"}] ==',
            isShell
                ? 'Empty-eyed disposable clone — neural link severed.'
                : 'A living clone wandering Sector 7G.',
          ];
        }
        return null; // fall through to legacy engine for actors/props
      }
      final itemName = obj.state['itemName']?.toString() ??
          obj.state['mixtapeTitle']?.toString() ??
          'item';
      final price = obj.state['priceCredits']?.toString() ?? '0';
      final rendered = MooObjectSystem.resolveMessage(
        obj,
        'examine_msg',
        catalog,
        tokens: {
          'actor': _resolvedHandle ?? 'you',
          'room': room?.title ?? _currentRoomId,
          'item': itemName,
          'price': price,
        },
        fallback: obj.description,
      );
      final verbs = MooObjectSystem.resolveVerbs(obj, catalog);
      final editable = MooObjectSystem.resolveEditableMessages(obj, catalog);
      return [
        '== ${obj.name.toUpperCase()} (${obj.id}) ==',
        if (obj.description.isNotEmpty) obj.description,
        if (rendered.isNotEmpty && rendered != obj.description) rendered,
        obj.isPrototype
            ? 'Type: PARENT PROTOTYPE · Child-editable: [${obj.editableMessages.join(', ')}]'
            : 'Parent: ${obj.parentId ?? MooObjectSystem.protoRootId} · Verbs: [${verbs.join(', ')}] · Editable msgs: [${editable.join(', ')}]',
      ];
    }

    if (verb == 'read') {
      if (arg.isEmpty) return const ['Read what?'];
      final obj = _findMooObject(arg, room: room, includePrototypes: false);
      if (obj == null) {
        return ['No readable object matching "$arg" in this room.'];
      }
      final verbs = MooObjectSystem.resolveVerbs(obj, catalog);
      if (!verbs.contains('read')) {
        return ['You cannot read "${obj.name}".'];
      }
      final handle = isSignedIn
          ? await _ensurePlayerHandle(uid!)
          : (_resolvedHandle ?? 'Someone');
      final readText = MooObjectSystem.resolveMessage(
        obj,
        'read_msg',
        catalog,
        tokens: {
          'actor': handle,
          'room': room?.title ?? _currentRoomId,
        },
        fallback: obj.description.isNotEmpty ? obj.description : '(blank)',
      );
      if (isSignedIn) {
        final broadcast = MooObjectSystem.resolveMessage(
          obj,
          'oread_msg',
          catalog,
          tokens: {
            'actor': handle,
            'room': room?.title ?? _currentRoomId,
          },
        );
        if (broadcast.isNotEmpty) {
          unawaited(
            _gameService.publishRoomChatEvent(
              RoomChatEvent(
                roomId: _currentRoomId,
                actorId: uid!,
                actorHandle: handle,
                verb: 'action',
                text: broadcast,
                timestampMs: DateTime.now().millisecondsSinceEpoch,
              ),
            ),
          );
        }
      }
      return ['[${obj.name}] $readText'];
    }

    // Mutating MOO builder commands require authentication
    if (verb == '@clone' ||
        verb == '@note' ||
        verb == '@rename' ||
        verb == '@setmsg' ||
        verb == '@clearmsg' ||
        verb == '@describe' ||
        verb == '@destroy') {
      if (!isSignedIn) {
        return const ['Sign in to create or edit MOO objects.'];
      }
      if (kIsWeb && isCurrentUserAnonymous()) {
        return const [
          'Disposable clones cannot build permanent objects — sign in with a bqopd account to build.',
        ];
      }
      final isGm = await _ensureGmStatus(uid!);

      if (verb == '@clone') {
        final match = RegExp(
          r'^(\S+)\s+(?:as|named)\s+(.+)$',
          caseSensitive: false,
        ).firstMatch(arg);
        if (match == null) {
          return const [
            'Usage: @clone <parentId> as <object name>',
            'Example: @clone proto_note as Torn Flyer',
          ];
        }
        final parentId = match.group(1)!.trim().toLowerCase();
        final name = match.group(2)!.trim();
        if (name.length > MooObjectSystem.maxObjectNameLength) {
          return [
            'Object name must be <= ${MooObjectSystem.maxObjectNameLength} characters.',
          ];
        }
        final proto = catalog[parentId];
        if (proto == null || !proto.isPrototype) {
          return [
            'Unknown parent prototype "$parentId". Type @parents to list valid parents.',
          ];
        }
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final newId = MooObjectSystem.buildChildId(proto.id, name, nowMs);
        final child = MooObjectSystem.cloneFromPrototype(
          prototype: proto,
          newId: newId,
          name: name,
          ownerId: uid,
          roomId: _currentRoomId,
          nowMs: nowMs,
        );
        await _gameService.upsertMooObject(child);
        final editable =
            MooObjectSystem.resolveEditableMessages(child, catalog);
        final handle = await _ensurePlayerHandle(uid);
        unawaited(
          _gameService.publishRoomChatEvent(
            RoomChatEvent(
              roomId: _currentRoomId,
              actorId: uid,
              actorHandle: handle,
              verb: 'action',
              text: '$handle places ${child.name} here.',
              timestampMs: nowMs,
            ),
          ),
        );
        return [
          'Cloned "${child.name}" ($newId) from ${proto.id}.',
          'Editable slots: ${editable.join(', ')} (try @messages $newId)',
        ];
      }

      if (verb == '@setmsg') {
        final eqIdx = arg.indexOf('=');
        if (eqIdx <= 0) {
          return const ['Usage: @setmsg <object> <key> = <message>'];
        }
        final lhs = arg.substring(0, eqIdx).trim();
        final value = arg.substring(eqIdx + 1).trim();
        final lhsTokens =
            lhs.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
        if (lhsTokens.length < 2) {
          return const ['Usage: @setmsg <object> <key> = <message>'];
        }
        final key = lhsTokens.last.toLowerCase();
        final targetQuery = lhsTokens.sublist(0, lhsTokens.length - 1).join(' ');
        final obj = _findMooObject(targetQuery, room: room);
        if (obj == null) {
          return ['No object matching "$targetQuery" found here.'];
        }
        final check = MooObjectSystem.canEditMessage(
          obj: obj,
          key: key,
          actorId: uid,
          isGm: isGm,
          catalog: catalog,
        );
        if (!check.allowed) {
          return ['DENIED: ${check.reason}'];
        }
        final valErr = MooObjectSystem.validateMessageText(value);
        if (valErr != null) {
          return ['DENIED: $valErr'];
        }
        final updatedMsgs = Map<String, String>.from(obj.messages)
          ..[key] = value;
        final updated = obj.copyWith(
          messages: updatedMsgs,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        await _gameService.upsertMooObject(updated);
        return [
          'Set $key on "${obj.name}" -> "$value"',
        ];
      }

      if (verb == '@clearmsg') {
        final tokens =
            arg.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
        if (tokens.length < 2) {
          return const ['Usage: @clearmsg <object> <key>'];
        }
        final key = tokens.last.toLowerCase();
        final targetQuery = tokens.sublist(0, tokens.length - 1).join(' ');
        final obj = _findMooObject(targetQuery, room: room);
        if (obj == null) {
          return ['No object matching "$targetQuery" found here.'];
        }
        final check = MooObjectSystem.canEditMessage(
          obj: obj,
          key: key,
          actorId: uid,
          isGm: isGm,
          catalog: catalog,
        );
        if (!check.allowed) {
          return ['DENIED: ${check.reason}'];
        }
        final updatedMsgs = Map<String, String>.from(obj.messages)..remove(key);
        await _gameService.upsertMooObject(
          obj.copyWith(
            messages: updatedMsgs,
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        return [
          'Cleared custom "$key" on "${obj.name}". Now inherits from ${obj.parentId ?? MooObjectSystem.protoRootId}.',
        ];
      }

      if (verb == '@describe') {
        final eqIdx = arg.indexOf('=');
        if (eqIdx <= 0) {
          return const ['Usage: @describe <object> = <description>'];
        }
        final targetQuery = arg.substring(0, eqIdx).trim();
        final desc = arg.substring(eqIdx + 1).trim();
        if (desc.length > 500) {
          return const ['DENIED: Description must be <= 500 characters.'];
        }
        final obj = _findMooObject(targetQuery, room: room);
        if (obj == null) {
          return ['No object matching "$targetQuery" found here.'];
        }
        if (!isGm && (obj.isPrototype || obj.ownerId != uid)) {
          return ['DENIED: You do not own "${obj.name}".'];
        }
        await _gameService.upsertMooObject(
          obj.copyWith(
            description: desc,
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        return ['Updated description for "${obj.name}".'];
      }

      if (verb == '@rename') {
        final eqIdx = arg.indexOf('=');
        if (eqIdx <= 0) {
          return const ['Usage: @rename <object> = <new name>'];
        }
        final targetQuery = arg.substring(0, eqIdx).trim();
        final newName = arg.substring(eqIdx + 1).trim();
        if (newName.isEmpty ||
            newName.length > MooObjectSystem.maxObjectNameLength) {
          return [
            'DENIED: Name must be 1-${MooObjectSystem.maxObjectNameLength} characters.',
          ];
        }
        final obj = _findMooObject(targetQuery, room: room);
        if (obj == null) {
          return ['No object matching "$targetQuery" found here.'];
        }
        if (!isGm && (obj.isPrototype || obj.ownerId != uid)) {
          return ['DENIED: You do not own "${obj.name}".'];
        }
        final newAliases = <String>{
          ...obj.aliases,
          ...newName
              .toLowerCase()
              .split(RegExp(r'\s+'))
              .where((w) => w.length >= 3),
        }.toList();
        await _gameService.upsertMooObject(
          obj.copyWith(
            name: newName,
            aliases: newAliases,
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        return ['Renamed "${obj.name}" -> "$newName".'];
      }

      if (verb == '@note') {
        final eqIdx = arg.indexOf('=');
        if (eqIdx <= 0) {
          return const [
            'Usage: @note <title> = <message>',
            'Example: @note Red Flyer = Meet at Pier 4 after midnight.',
          ];
        }
        final title = arg.substring(0, eqIdx).trim();
        final noteText = arg.substring(eqIdx + 1).trim();
        if (title.isEmpty ||
            title.length > MooObjectSystem.maxObjectNameLength) {
          return [
            'DENIED: Note title must be 1-${MooObjectSystem.maxObjectNameLength} characters.',
          ];
        }
        final valErr = MooObjectSystem.validateMessageText(noteText);
        if (valErr != null) {
          return ['DENIED: $valErr'];
        }
        final proto = catalog[MooObjectSystem.protoNoteId]!;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final newId = MooObjectSystem.buildChildId(proto.id, title, nowMs);
        final child = MooObjectSystem.cloneFromPrototype(
          prototype: proto,
          newId: newId,
          name: title,
          ownerId: uid,
          roomId: _currentRoomId,
          nowMs: nowMs,
        ).copyWith(
          messages: {'read_msg': noteText},
        );
        await _gameService.upsertMooObject(child);
        final handle = await _ensurePlayerHandle(uid);
        unawaited(
          _gameService.publishRoomChatEvent(
            RoomChatEvent(
              roomId: _currentRoomId,
              actorId: uid,
              actorHandle: handle,
              verb: 'action',
              text: '$handle leaves a note: "$title".',
              timestampMs: nowMs,
            ),
          ),
        );
        return [
          'Posted note "$title" ($newId). Others can type: read $title',
        ];
      }

      if (verb == '@destroy') {
        if (arg.isEmpty) return const ['Usage: @destroy <object>'];
        final obj = _findMooObject(arg, room: room, includePrototypes: isGm);
        if (obj == null) {
          return ['No object matching "$arg" found here.'];
        }
        if (!isGm && (obj.isPrototype || obj.ownerId != uid)) {
          return ['DENIED: You do not own "${obj.name}".'];
        }
        await _gameService.deleteMooObject(obj.id);
        return ['Destroyed "${obj.name}" (${obj.id}).'];
      }
    }

    if (verb == 'exits' && room != null) {
      if (room.exits.isEmpty) {
        return const ['Exits: none'];
      }
      final lines = <String>['EXITS FROM ${room.title.toUpperCase()}:'];
      final rooms = _allRooms();
      room.exits.forEach((dir, destId) {
        final destTitle = rooms[destId]?.title ?? destId;
        lines.add('  $dir -> $destTitle');
      });
      return lines;
    }

    return null;
  }

  // --- Contextual `terminal` Social Button Action Handlers ---

  Future<void> _handleEncounterAction(
    PageEncounter encounter,
    TerminalPageAction action,
  ) async {
    if (_isBusy) return;

    if (action.type == TerminalActionType.scanArTabletop) {
      await _openWebArTabletop(encounter);
      return;
    }

    if (action.type == TerminalActionType.unlockCode &&
        _lockerCodeInput.trim().isEmpty) {
      setState(() {
        _appendLogs([
          'Enter the 4-digit keypad code first (Hint: listen to Razor\'s mixtape!).',
        ]);
      });
      return;
    }

    setState(() => _isBusy = true);
    try {
      final lines = await _gameService.executePageAction(
        imageId: encounter.imageId,
        actorEntityId: _resolveActorId(),
        actionId: action.id,
        inputCode: _lockerCodeInput.trim(),
      );

      if (action.type == TerminalActionType.playMedia && kIsWeb) {
        playTerminalMixtapeSynth(true);
        _isMixtapeAudioPlaying = true;
      }

      if (mounted) {
        setState(() {
          _appendLogs(['> [${encounter.shortCode}] ${action.label}', ...lines]);
          if (action.type == TerminalActionType.unlockCode) {
            _lockerCodeInput = '';
          }
          _isBusy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _appendLogs(['Action error: $e']);
          _isBusy = false;
        });
      }
    }
  }

  // --- Smartphone WebAR Tabletop ("1 Positional Anchor + Max 5 Scan-Once QR") ---

  Future<void> _openWebArTabletop(PageEncounter encounter) async {
    final sessionId = _activeSessionId(encounter);
    final lines = await _gameService.startTabletopArSession(
      anchorPageId: encounter.imageId,
      hostUserId: _resolveActorId(),
      sessionId: sessionId,
    );
    if (!mounted) return;
    setState(() {
      _activeTab = _TerminalTab.webarTabletop;
      _ensureDefaultSelectedArUnit();
      _appendLogs(lines);
    });
    if (kIsWeb) {
      _mountOrUpdateWebAr(forceMount: true);
    }
  }

  String _buildWebArSceneJson(PageEncounter encounter) {
    final room = _worldState.rooms[encounter.roomId] ??
        _worldState.rooms[TerminalWorldEngine.warehouseRoomId];
    final grid = room?.gridSpec;
    final sessionId = _activeSessionId(encounter);
    final session = _worldState.arSessions[sessionId];

    final tilesJson = <Map<String, dynamic>>[];
    if (grid != null) {
      for (final t in grid.tiles) {
        final def = KenneyAssetCatalog.getOrFallback(t.kenneyAssetId);
        tilesJson.add({
          'x': t.coord.x,
          'y': t.coord.y,
          'assetId': t.kenneyAssetId,
          'glbPath': def.model3dGlbPath,
          'blocks': t.blocksMovement,
        });
      }
    }

    final propsJson = <Map<String, dynamic>>[];
    if (room != null) {
      for (final p in room.objects) {
        if (p.gridPos == null) continue;
        final def = KenneyAssetCatalog.getOrFallback(p.kenneyAssetId);
        propsJson.add({
          'id': p.id,
          'name': p.name,
          'x': p.gridPos!.x,
          'y': p.gridPos!.y,
          'glbPath': def.model3dGlbPath,
          'isBoombox': p.id == TerminalWorldEngine.boomboxPropId,
        });
      }
    }

    final unitsJson = <Map<String, dynamic>>[];
    final seenEntityIds = <String>{
      ...?room?.occupantIds,
      ...?session?.unitPositions.keys,
    };
    final liveEnts = _entitiesWithLiveNpcs();
    for (final entId in seenEntityIds) {
      final ent = liveEnts[entId];
      if (ent == null) continue;
      final coord = session?.unitPositions[entId] ?? ent.gridPos;
      if (coord == null) continue;
      final def = KenneyAssetCatalog.getOrFallback(ent.kenneyCharacterId);
      unitsJson.add({
        'id': ent.id,
        'handle': ent.handle,
        'x': coord.x,
        'y': coord.y,
        'glbPath': def.model3dGlbPath,
        'isAlive': ent.isAlive,
        'isHostile': ent.role == EntityRole.hiredThug,
        'isSelected': ent.id == _selectedArEntityId,
      });
    }

    return jsonEncode({
      'roomId': room?.id ?? 'room_warehouse_7g_east',
      'width': grid?.width ?? 8,
      'height': grid?.height ?? 10,
      'anchorMarkerId': grid?.anchorMarkerId ?? 'QR-7G-WH01',
      'anchorShortCode': encounter.shortCode,
      'tiles': tilesJson,
      'props': propsJson,
      'units': unitsJson,
    });
  }

  void _mountOrUpdateWebAr({bool forceMount = false}) {
    if (!kIsWeb) return;
    final encounter = _resolveActiveEncounter();
    final sceneJson = _buildWebArSceneJson(encounter);
    if (forceMount) {
      mountTerminalWebAr(
        containerId: _webarContainerId,
        sceneJson: sceneJson,
        onQrDetected: (String qr) {
          _handleIngestQrCode(qr);
        },
        onTileTapped: (int x, int y) {
          _handleMoveArUnitTo(GridCoordinate(x, y));
        },
      );
    } else {
      updateTerminalWebArScene(_webarContainerId, sceneJson);
    }
  }

  void _syncWebArViewport() {
    _mountOrUpdateWebAr(forceMount: false);
  }

  Future<void> _handleIngestQrCode(
    String rawCode, {
    String? fallbackHandle,
  }) async {
    final code = rawCode.trim();
    if (code.isEmpty) return;
    final encounter = _resolveActiveEncounter();
    final sessionId = _activeSessionId(encounter);

    // Ensure anchor session exists first
    if (!_worldState.arSessions.containsKey(sessionId)) {
      await _gameService.startTabletopArSession(
        anchorPageId: encounter.imageId,
        hostUserId: _resolveActorId(),
        sessionId: sessionId,
      );
    }

    final lines = await _gameService.ingestQrIntoTabletopSession(
      sessionId: sessionId,
      scannedQrCode: code,
      fallbackHandle: fallbackHandle,
    );
    if (!mounted) return;
    setState(() {
      _isCameraQrScanning = false;
      _qrScanInput = '';
      _appendLogs(lines);
      // Auto-select newly spawned participant if available
      final updatedSession = _worldState.arSessions[sessionId];
      if (updatedSession != null &&
          updatedSession.ingestedEntityIds.isNotEmpty) {
        _selectedArEntityId = updatedSession.ingestedEntityIds.last;
      }
    });
    _syncWebArViewport();
  }

  Future<void> _handleMoveArUnitTo(GridCoordinate target) async {
    final encounter = _resolveActiveEncounter();
    final sessionId = _activeSessionId(encounter);
    final unitId = _selectedArEntityId ?? _resolveActorId();

    if (!_worldState.arSessions.containsKey(sessionId)) {
      await _gameService.startTabletopArSession(
        anchorPageId: encounter.imageId,
        hostUserId: _resolveActorId(),
        sessionId: sessionId,
      );
    }

    final lines = await _gameService.moveTabletopUnit(
      sessionId: sessionId,
      entityId: unitId,
      targetCoord: target,
    );
    if (!mounted) return;
    setState(() {
      _appendLogs(lines);
    });
    _syncWebArViewport();
  }

  Future<void> _handleStepSelectedUnit(int dx, int dy) async {
    final encounter = _resolveActiveEncounter();
    final session = _worldState.arSessions[_activeSessionId(encounter)];
    final unitId = _selectedArEntityId ?? _resolveActorId();
    final current = session?.unitPositions[unitId] ??
        _worldState.entities[unitId]?.gridPos ??
        const GridCoordinate(3, 8);
    await _handleMoveArUnitTo(GridCoordinate(current.x + dx, current.y + dy));
  }

  // --- Live Multiplayer Console Command Execution (`3. TERMINAL CONSOLE`) ---

  Future<void> _handleConsoleSubmit([String? presetCommand]) async {
    final cmd = (presetCommand ?? _consoleInput).trim();
    if (cmd.isEmpty || _isBusy) return;
    _recordCommandHistory(cmd);
    setState(() {
      _isBusy = true;
      if (presetCommand == null) {
        _consoleInput = '';
        if (kIsWeb) setInputValueById(_consoleInputId, '');
      }
    });
    try {
      // Intercept A / B / C starter choice while the Clone Starter picker is open.
      if (_awaitingCloneStarterChoice) {
        final cleaned = cmd.replaceAll(')', '').trim().toUpperCase();
        ({String code, WorldRoom exitRoom, WorldEntity? templateNpc})? match;
        for (final opt in _pendingCloneStarters) {
          if (opt.code.toUpperCase() == cleaned) {
            match = opt;
            break;
          }
        }
        if (match != null) {
          await _selectCloneStarter(match);
          return;
        }
      }

      await _ensureLiveConsoleConnected();
      final parsed = TerminalWorldEngine.parseConsoleCommand(cmd);
      final uid = getCurrentUserId();
      final isSignedIn = uid != null && uid.isNotEmpty;
      final room = _resolveConsoleRoom();

      // 1. Live room `say` / `emote`
      if (parsed.verb == 'say' || parsed.verb == 'emote') {
        if (!isSignedIn) {
          if (mounted) {
            setState(() {
              _appendLogs([
                '> $cmd',
                'Sign in to speak or emote with other players in this room.',
              ]);
              _isBusy = false;
            });
          }
          return;
        }
        if (parsed.arg.isEmpty) {
          if (mounted) {
            setState(() {
              _appendLogs([
                parsed.verb == 'say' ? 'Say what?' : 'Emote what?',
              ]);
              _isBusy = false;
            });
          }
          return;
        }
        final trimmedText = parsed.arg.length > 500
            ? parsed.arg.substring(0, 500)
            : parsed.arg;
        final handle = await _ensurePlayerHandle(uid);
        await _gameService.publishRoomChatEvent(
          RoomChatEvent(
            roomId: _currentRoomId,
            actorId: uid,
            actorHandle: handle,
            verb: parsed.verb,
            text: trimmedText,
            timestampMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        unawaited(_sendPresenceHeartbeat(_currentRoomId, uid));
        if (mounted) {
          setState(() => _isBusy = false);
        }
        return;
      }

      // 2. Live `who` (`who day` default, `who week` / `who week 28`, `who tags`)
      if (parsed.verb == 'who') {
        _ensurePlayerSessionsSubscribed();
        final rendered = WhoFormatter.format(
          _mergedWhoSessions(),
          rawArg: parsed.arg,
          viewerUid: _resolveActorId(),
        );
        if (mounted) {
          setState(() {
            _appendLogs(['> $cmd', rendered]);
            _isBusy = false;
          });
        }
        return;
      }

      // 2A. Player `@tag` verb (`@tag <text>`, `@tag clear`, `@tag`)
      if (parsed.verb == '@tag') {
        if (!isSignedIn) {
          if (mounted) {
            setState(() {
              _appendLogs([
                '> $cmd',
                'Sign in to set your public @tag for "who tags".',
              ]);
              _isBusy = false;
            });
          }
          return;
        }
        final rawTag = parsed.arg.trim();
        TerminalPlayerSession? existing;
        for (final s in _allPlayerSessions) {
          if (s.uid == uid) {
            existing = s;
            break;
          }
        }
        if (rawTag.isEmpty) {
          final current = existing?.tag.trim() ?? '';
          if (mounted) {
            setState(() {
              _appendLogs([
                '> $cmd',
                current.isEmpty
                    ? 'You have no @tag set. Usage: @tag <text> (or @tag clear)'
                    : 'Current @tag: $current',
              ]);
              _isBusy = false;
            });
          }
          return;
        }
        final nextTag = rawTag.toLowerCase() == 'clear'
            ? ''
            : (rawTag.length > 120 ? rawTag.substring(0, 120) : rawTag);
        await _ensurePlayerHandle(uid);
        await _gameService.updatePlayerTag(uid, nextTag);
        if (mounted) {
          setState(() {
            final updated = List<TerminalPlayerSession>.from(_allPlayerSessions);
            final idx = updated.indexWhere((s) => s.uid == uid);
            if (idx >= 0) {
              final s = updated[idx];
              updated[idx] = TerminalPlayerSession(
                uid: s.uid,
                handle: s.handle,
                currentRoomId: s.currentRoomId,
                updatedAtMs: DateTime.now().millisecondsSinceEpoch,
                tag: nextTag,
                seenHoursUtc: s.seenHoursUtc,
              );
              _allPlayerSessions = updated;
            }
            _appendLogs([
              '> $cmd',
              nextTag.isEmpty
                  ? 'Your @tag has been cleared.'
                  : '@tag set to: $nextTag',
            ]);
            _isBusy = false;
          });
        }
        return;
      }

      // 2B. Live ASCII City Grid Map (`map` or `help map`)
      if (parsed.verb == 'map' ||
          (parsed.verb == 'help' && parsed.arg == 'map')) {
        final cityMap = CityGridMap.createSector7GSeed()
            .withRoomPlacements(_realRooms().values);
        final playerCoord = cityMap.roomMapCoord(room);
        final rendered = cityMap.renderAscii(
          playerX: playerCoord?.x,
          playerY: playerCoord?.y,
        );
        if (mounted) {
          setState(() {
            _appendLogs(['> $cmd', rendered]);
            _isBusy = false;
          });
        }
        return;
      }

      // 3. Live room `look`
      if (parsed.verb == 'look' && parsed.arg.isEmpty && room != null) {
        if (mounted) {
          setState(() {
            _appendLogs([
              '> $cmd',
              ...TerminalWorldEngine.describeLiveRoom(
                room: _roomWithLiveNpcs(room),
                onlinePlayers: _activeOnlinePlayers(),
                viewerId: _resolveActorId(),
                entities: _entitiesWithLiveNpcs(),
                liveObjects: _liveObjectsInRoom(_currentRoomId),
              ),
            ]);
            _isBusy = false;
          });
        }
        return;
      }

      // 3B. Phase 3 Parent / Child MOO Object commands
      final mooLines = await _tryHandleMooCommand(
        parsed: parsed,
        room: room,
        uid: uid,
        isSignedIn: isSignedIn,
      );
      if (mooLines != null) {
        if (mounted) {
          setState(() {
            _appendLogs(['> $cmd', ...mooLines]);
            _isBusy = false;
          });
        }
        return;
      }

      // 4. Live room movement (`go <exit>`, `n`, `s`, `e`, `w`, `in`, `out`)
      if (parsed.verb == 'go' && room != null) {
        if (!isSignedIn) {
          if (mounted) {
            setState(() {
              _appendLogs([
                '> $cmd',
                'Sign in to walk between rooms with other players.',
              ]);
              _isBusy = false;
            });
          }
          return;
        }
        final steps = TerminalWorldEngine.parseMoveSteps(parsed.arg);
        if (steps.isEmpty) {
          if (mounted) {
            setState(() {
              _appendLogs([
                '> $cmd',
                'Go where? Exits: ${room.exits.keys.join(', ')}',
              ]);
              _isBusy = false;
            });
          }
          return;
        }

        final allRooms = _allRooms();
        final oldRoomId = _currentRoomId;
        final handle = await _ensurePlayerHandle(uid);

        // Exiting a Clone Vat permanently deletes it server-side (one-way hatch).
        if (oldRoomId.startsWith('vat_')) {
          final firstDir = steps.first;
          final vatNextId = room.exits[firstDir];
          final vatNextRoom = vatNextId != null ? allRooms[vatNextId] : null;
          if (vatNextId == null || vatNextRoom == null) {
            if (mounted) {
              setState(() {
                _appendLogs([
                  '> $cmd',
                  'No exit "$firstDir". Available exits: ${room.exits.keys.join(', ')}',
                ]);
                _isBusy = false;
              });
            }
            return;
          }
          final sealLines = await _gameService.executeSharedTerminalAction(
            action: 'seal_vat',
            roomId: oldRoomId,
            handle: handle,
          );
          await _gameService.removeRoomPresence(oldRoomId, uid);
          final refreshed = await _gameService.getTerminalPlayerSession(uid);
          final fallbackExit = room.exits['out'] ??
              room.exits['exit'] ??
              TerminalWorldEngine.alleyRoomId;
          final vatExitId = (refreshed?.currentRoomId.isNotEmpty == true &&
                  !refreshed!.currentRoomId.startsWith('vat_'))
              ? refreshed.currentRoomId
              : fallbackExit;
          _subscribeToLiveRoom(vatExitId, announceArrival: false);
          await _sendPresenceHeartbeat(vatExitId, uid);
          final alleyRoom = _allRooms()[vatExitId];
          if (kIsWeb) {
            playTerminalAsciiFx(
              _consoleFxId,
              'unlock',
              '╔══ VAT DRAINED // SEALED FOREVER ══╗',
            );
          }
          if (mounted) {
            setState(() {
              _appendLogs(
                [
                  '> $cmd',
                  ...sealLines,
                  if (alleyRoom != null)
                    ...TerminalWorldEngine.describeLiveRoom(
                      room: _roomWithLiveNpcs(alleyRoom),
                      onlinePlayers: const [],
                      viewerId: uid,
                      entities: _entitiesWithLiveNpcs(),
                      liveObjects: _liveObjectsInRoom(vatExitId),
                    ),
                ],
                forceScroll: true,
              );
              _isBusy = false;
            });
          }
          return;
        }

        // Walk 1 or more steps deterministically through `allRooms`.
        final catalog = _mooCatalog();
        var cursorRoom = room;
        final walked = <String>[];
        String? stopMessage;
        bool wasDenied = false;

        for (final step in steps) {
          final targetId = cursorRoom.exits[step];
          final targetRoom = targetId != null ? allRooms[targetId] : null;
          if (targetId == null || targetRoom == null) {
            stopMessage =
                'No exit "$step". Available exits: ${cursorRoom.exits.keys.join(', ')}';
            break;
          }
          final access = TerminalWorldEngine.canEnterRoom(
            destination: targetRoom,
            origin: cursorRoom,
            direction: step,
            viewerUid: uid,
            catalog: catalog,
          );
          if (!access.allowed) {
            wasDenied = true;
            stopMessage = 'DENIED: ${access.reason}';
            break;
          }
          cursorRoom = targetRoom;
          walked.add(step);
        }

        if (walked.isEmpty) {
          if (wasDenied && kIsWeb) {
            playTerminalAsciiFx(_consoleFxId, 'denied', '!! ACCESS DENIED !!');
          }
          if (mounted) {
            setState(() {
              _appendLogs([
                '> $cmd',
                if (stopMessage != null) stopMessage,
              ]);
              _isBusy = false;
            });
          }
          return;
        }

        final finalRoomId = cursorRoom.id;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (!oldRoomId.startsWith('cube_')) {
          await _gameService.publishRoomChatEvent(
            RoomChatEvent(
              roomId: oldRoomId,
              actorId: uid,
              actorHandle: handle,
              verb: 'leave',
              text: '',
              direction: walked.first,
              timestampMs: nowMs,
            ),
          );
        }
        await _gameService.removeRoomPresence(oldRoomId, uid);
        await _gameService.upsertTerminalPlayerSession(
          TerminalPlayerSession(
            uid: uid,
            handle: handle,
            currentRoomId: finalRoomId,
            updatedAtMs: nowMs,
          ),
        );
        _subscribeToLiveRoom(
          finalRoomId,
          announceArrival: !finalRoomId.startsWith('cube_') &&
              !finalRoomId.startsWith('vat_'),
          arrivalDirection: TerminalWorldEngine.oppositeDirection(walked.last),
        );
        await _sendPresenceHeartbeat(finalRoomId, uid);
        if (wasDenied && kIsWeb) {
          playTerminalAsciiFx(_consoleFxId, 'denied', '!! ACCESS DENIED !!');
        }
        if (mounted) {
          setState(() {
            _appendLogs(
              [
                '> $cmd',
                if (walked.length > 1)
                  'Walked ${walked.length} steps (${walked.join(" → ")}).',
                if (stopMessage != null) stopMessage,
                ...TerminalWorldEngine.describeLiveRoom(
                  room: _roomWithLiveNpcs(cursorRoom),
                  onlinePlayers: const [],
                  viewerId: uid,
                  entities: _entitiesWithLiveNpcs(),
                  liveObjects: _liveObjectsInRoom(finalRoomId),
                ),
              ],
              forceScroll: true,
            );
            _isBusy = false;
          });
        }
        return;
      }

      // 4B. Phase 4 + Step 1 server-authoritative shared world verbs (Firestore transactions)
      const sharedActionAliases = <String, String>{
        'buy': 'buy',
        'purchase': 'buy',
        'listen': 'listen',
        'play': 'listen',
        'unlock': 'unlock',
        'lock': 'lock',
        'knock': 'knock',
        'open': 'open',
        'close': 'close',
        'rent_cube': 'rent_cube',
        'enter_cube': 'enter_cube',
        'checkout_cube': 'checkout_cube',
        'kill': 'kill',
        'attack': 'kill',
        'k': 'kill',
        'fight': 'kill',
        'status': 'status',
        'stat': 'status',
        'inventory': 'inventory',
        'inv': 'inventory',
        'i': 'inventory',
      };
      final sharedAction = sharedActionAliases[parsed.verb];
      if (sharedAction != null && isSignedIn) {
        final handle = await _ensurePlayerHandle(uid);
        String? targetId;
        String? unlockCode;
        if (sharedAction == 'unlock' || sharedAction == 'lock') {
          final tokens = parsed.arg
              .split(RegExp(r'\s+'))
              .where((s) => s.isNotEmpty)
              .toList();
          if (tokens.isNotEmpty &&
              RegExp(r'^[0-9A-Za-z]{3,16}$').hasMatch(tokens.last) &&
              tokens.length >= 2) {
            unlockCode = tokens.last;
            final targetQuery =
                tokens.sublist(0, tokens.length - 1).join(' ');
            targetId = _findMooObject(
                  targetQuery,
                  room: room,
                  includePrototypes: false,
                )?.id ??
                room?.exitDoors[targetQuery.toLowerCase()];
          } else if (tokens.isNotEmpty) {
            // Single token could be a door/object name (keyholder/owner) or locker passcode
            final matchObj = _findMooObject(
              tokens.first,
              room: room,
              includePrototypes: false,
            );
            if (matchObj != null) {
              targetId = matchObj.id;
            } else if (room?.exitDoors.containsKey(tokens.first.toLowerCase()) ==
                true) {
              targetId = room!.exitDoors[tokens.first.toLowerCase()];
            } else {
              unlockCode = tokens.first;
            }
          }
          targetId ??= (room?.exitDoors.isNotEmpty == true
                  ? room!.exitDoors.values.first
                  : null) ??
              _findMooObject('locker', room: room, includePrototypes: false)
                  ?.id ??
              TerminalWorldEngine.lockerPropId;
        } else if (sharedAction == 'knock' ||
            sharedAction == 'open' ||
            sharedAction == 'close') {
          final query = parsed.arg.trim();
          targetId = (query.isNotEmpty
                  ? (_findMooObject(
                        query,
                        room: room,
                        includePrototypes: false,
                      )?.id ??
                      room?.exitDoors[query.toLowerCase()])
                  : null) ??
              (room?.exitDoors.isNotEmpty == true
                  ? room!.exitDoors.values.first
                  : null) ??
              room?.doorObjectId;
        } else if (sharedAction == 'buy') {
          targetId = (parsed.arg.isNotEmpty
                  ? _findMooObject(parsed.arg, room: room, includePrototypes: false)?.id
                  : null) ??
              TerminalWorldEngine.grenadeCrateId;
        } else if (sharedAction == 'listen') {
          targetId = (parsed.arg.isNotEmpty
                  ? _findMooObject(parsed.arg, room: room, includePrototypes: false)?.id
                  : null) ??
              TerminalWorldEngine.boomboxPropId;
        } else if (sharedAction == 'kill') {
          final rawArg = parsed.arg.trim();
          if (rawArg.isEmpty) {
            if (mounted) {
              setState(() {
                _appendLogs([
                  '> $cmd',
                  'Kill whom? Specify an NPC or player in this room.',
                ]);
                _isBusy = false;
              });
            }
            return;
          }
          final npcTarget = _resolveLiveNpcTargetId(rawArg, _currentRoomId);
          if (npcTarget != null) {
            targetId = npcTarget;
          } else {
            final playerTarget =
                _resolveLivePlayerTargetUid(rawArg, _currentRoomId);
            if (playerTarget != null) {
              targetId = 'player:$playerTarget';
            } else {
              if (mounted) {
                setState(() {
                  _appendLogs([
                    '> $cmd',
                    'No target matching "$rawArg" in this room.',
                  ]);
                  _isBusy = false;
                });
              }
              return;
            }
          }
        }

        final lines = await _gameService.executeSharedTerminalAction(
          action: sharedAction,
          roomId: _currentRoomId,
          targetId: targetId,
          code: unlockCode,
          handle: handle,
        );
        final joined = lines.join(' ');

        // Handle Cube Hotel room transitions when server approves them
        if (sharedAction == 'rent_cube' || sharedAction == 'enter_cube') {
          final failed = joined.startsWith('Head to') ||
              joined.startsWith('You do not') ||
              joined.startsWith('Insufficient') ||
              joined.startsWith('DENIED');
          if (!failed) {
            final cubeRoomId = 'cube_$uid';
            if (_currentRoomId != cubeRoomId) {
              await _gameService.removeRoomPresence(_currentRoomId, uid);
              _subscribeToLiveRoom(cubeRoomId, announceArrival: false);
              await _sendPresenceHeartbeat(cubeRoomId, uid);
            }
            if (kIsWeb) {
              playTerminalAsciiFx(
                _consoleFxId,
                'unlock',
                '╔══ SLEEPER CUBE SEALED // SAFE ZONE ══╗',
              );
            }
          } else if (kIsWeb) {
            playTerminalAsciiFx(_consoleFxId, 'denied', '!! CUBE DENIED !!');
          }
        } else if (sharedAction == 'checkout_cube') {
          if (!joined.startsWith('You do not')) {
            final refreshed = await _gameService.getTerminalPlayerSession(uid);
            final fallbackLobby = room?.exits['lobby'] ??
                room?.exits['out'] ??
                TerminalWorldEngine.cubeLobbyRoomId;
            final lobbyId = (refreshed?.currentRoomId.isNotEmpty == true &&
                    !refreshed!.currentRoomId.startsWith('cube_'))
                ? refreshed.currentRoomId
                : fallbackLobby;
            if (_currentRoomId != lobbyId) {
              await _gameService.removeRoomPresence(_currentRoomId, uid);
              _subscribeToLiveRoom(lobbyId, announceArrival: true);
              await _sendPresenceHeartbeat(lobbyId, uid);
            }
          }
        } else if (sharedAction == 'listen' && kIsWeb) {
          playTerminalMixtapeSynth(true);
          _isMixtapeAudioPlaying = true;
          playTerminalAsciiFx(_consoleFxId, 'listen', 'CHROME RUST VOL. 4');
        } else if (kIsWeb) {
          if (sharedAction == 'unlock' && joined.contains('CLACK-HISS')) {
            playTerminalAsciiFx(
              _consoleFxId,
              'unlock',
              '╔══ CLACK-HISS // ACCESS GRANTED ══╗',
            );
          } else if (sharedAction == 'unlock' && joined.contains('DENIED')) {
            playTerminalAsciiFx(_consoleFxId, 'denied', '!! ACCESS DENIED !!');
          } else if (sharedAction == 'kill' && joined.contains('FLATLINED')) {
            if (kIsWeb) {
              playTerminalAsciiFx(_consoleFxId, 'kill', '▓▓▓ FLATLINED ▓▓▓');
            }
            final refreshed = await _gameService.getTerminalPlayerSession(uid);
            final newVatId = refreshed?.currentRoomId;
            if (newVatId != null &&
                newVatId.startsWith('vat_') &&
                newVatId != _currentRoomId) {
              await _gameService.removeRoomPresence(_currentRoomId, uid);
              _subscribeToLiveRoom(newVatId, announceArrival: false);
              await _sendPresenceHeartbeat(newVatId, uid);
            }
          } else if (sharedAction == 'kill' &&
              joined.contains('TARGET DOWN')) {
            playTerminalAsciiFx(_consoleFxId, 'kill', '▓▓▓ TARGET DOWN ▓▓▓');
          } else if (sharedAction == 'buy' &&
              !joined.contains('SOLD OUT') &&
              !joined.contains('Insufficient') &&
              !joined.contains('dead')) {
            playTerminalAsciiFx(_consoleFxId, 'buy', '── [ DISPENSED ] ──');
          }
        }
        if (mounted) {
          setState(() {
            _appendLogs(['> $cmd', ...lines]);
            _isBusy = false;
          });
        }
        return;
      } else if (sharedAction != null &&
          sharedAction != 'status' &&
          sharedAction != 'inventory' &&
          !isSignedIn) {
        if (mounted) {
          setState(() {
            _appendLogs([
              '> $cmd',
              'Sign in to interact with shared world gear, credits, and NPCs.',
            ]);
            _isBusy = false;
          });
        }
        return;
      }

      // 5. Fallback to canonical engine commands (`help`, guest `status`/`inventory`, etc.)
      final lines = await _gameService.executeTerminalCommand(
        actorEntityId: _resolveActorId(),
        rawCommand: parsed.verb == 'help' ? 'help' : cmd,
      );
      if (cmd.toLowerCase().startsWith('listen') && kIsWeb) {
        playTerminalMixtapeSynth(true);
        _isMixtapeAudioPlaying = true;
      }
      if (mounted) {
        setState(() {
          _appendLogs(['> $cmd', ...lines]);
          _isBusy = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _appendLogs(['Console error: $e']);
          _isBusy = false;
        });
      }
    }
  }

  void _switchTab(_TerminalTab nextTab, PageEncounter encounter) {
    if (_activeTab == _TerminalTab.webarTabletop &&
        nextTab != _TerminalTab.webarTabletop &&
        kIsWeb) {
      disposeTerminalWebAr(_webarContainerId);
      _isCameraQrScanning = false;
    }

    if (nextTab == _TerminalTab.webarTabletop) {
      if (_isConsoleFullscreen) _setConsoleFullscreen(false);
      _openWebArTabletop(encounter);
      return;
    }

    if (nextTab != _TerminalTab.subnetConsole && _isConsoleFullscreen) {
      _setConsoleFullscreen(false);
    }

    setState(() {
      _activeTab = nextTab;
    });

    if (nextTab == _TerminalTab.subnetConsole && kIsWeb) {
      unawaited(_ensureLiveConsoleConnected());
      _scheduleConsoleScrollBottom();
      Future<void>.delayed(const Duration(milliseconds: 80), () {
        if (mounted && _activeTab == _TerminalTab.subnetConsole) {
          playTerminalAsciiFx(
            _consoleFxId,
            'boot',
            'SECTOR 7G // LINK ESTABLISHED',
          );
        }
      });
    }
  }

  // ===========================================================================
  // UI BUILDERS
  // ===========================================================================

  @override
  Component build(BuildContext context) {
    final uid = getCurrentUserId();
    final actorId = _resolveActorId();
    final actor = _worldState.entities[actorId];
    final encounter = _resolveActiveEncounter();
    final room = _worldState.rooms[encounter.roomId] ??
        _worldState.rooms[TerminalWorldEngine.warehouseRoomId];

    // Minimal fullscreen console takeover: ONLY scrollable text box + command bar + SEND
    if (_isConsoleFullscreen && _activeTab == _TerminalTab.subnetConsole) {
      final useExplicitVv = _viewportHeightPx != null && _viewportHeightPx! > 0;
      final overlayBounds = useExplicitVv
          ? 'top:${_viewportOffsetTopPx.round()}px;height:${_viewportHeightPx!.round()}px;'
          : 'top:0;bottom:0;';
      return div(
        attributes: const {
          'style':
              'position:fixed;inset:0;z-index:9998;background:#03060c;overflow:hidden;',
        },
        [
          div(
            classes: 'terminal-canonical-panel terminal-fullscreen-console',
            attributes: {
              'style':
                  'position:fixed;left:0;right:0;$overlayBounds z-index:9999;display:flex;flex-direction:column;gap:6px;padding:6px 6px env(safe-area-inset-bottom,0px);background:#03060c;color:#00FF41;font-family:"JetBrains Mono","Courier New",Courier,monospace;font-variant-ligatures:none;font-feature-settings:"liga" 0,"calt" 0;box-sizing:border-box;overflow:hidden;',
            },
            [
              _buildSubnetConsoleView(
                _resolveConsoleRoom(),
                isFullscreen: true,
              ),
            ],
          ),
        ],
      );
    }

    return div(
      classes: 'terminal-canonical-panel',
      attributes: {
        'style':
            'display:flex;flex-direction:column;gap:${component.isCompactDrawer ? "10px" : "12px"};padding:${component.isCompactDrawer ? "12px" : "16px"};background:#080c14;color:#00FF41;border:1px solid #005522;border-radius:8px;font-family:"JetBrains Mono","Courier New",Courier,monospace;font-variant-ligatures:none;font-feature-settings:"liga" 0,"calt" 0;width:100%;box-sizing:border-box;',
      },
      [
        // 1. Top Canonical World Bar + Sign-In / Persona Credits Badge
        div(
          attributes: const {
            'style':
                'display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:8px;border-bottom:1px solid rgba(0,255,65,0.28);padding-bottom:8px;',
          },
          [
            div(
              attributes: const {
                'style': 'display:flex;align-items:center;gap:6px;',
              },
              [
                span(
                  [Component.text('●')],
                  attributes: const {'style': 'color:#00FF41;font-size:10px;'},
                ),
                span(
                  [Component.text('TERMINAL // CANONICAL WORLD')],
                  attributes: const {
                    'style':
                        'font-weight:bold;font-size:12px;letter-spacing:0.6px;color:#00FF41;',
                  },
                ),
                span(
                  [Component.text('TICK #${_worldState.tick}')],
                  attributes: const {
                    'style':
                        'font-size:10px;padding:1px 6px;background:#0f172a;border:1px solid #1e293b;border-radius:4px;color:#94a3b8;',
                  },
                ),
              ],
            ),
            div(
              attributes: const {
                'style': 'display:flex;align-items:center;gap:8px;',
              },
              [
                if (_liveEntityStats != null &&
                    _liveEntityStats!['credits'] != null)
                  span(
                    [
                      Component.text(
                        '${_liveEntityStats!['handle'] ?? _resolvedHandle ?? "runner"} · HP ${_liveEntityStats!['hp'] ?? 30}/${_liveEntityStats!['maxHp'] ?? 30} · ${_liveEntityStats!['credits']}c',
                      ),
                    ],
                    attributes: const {
                      'style':
                          'font-size:11px;font-weight:bold;color:#38bdf8;background:rgba(56,189,248,0.1);padding:2px 7px;border-radius:4px;border:1px solid rgba(56,189,248,0.35);',
                    },
                  )
                else if (actor != null)
                  span(
                    [
                      Component.text(
                        '${actor.handle} · HP ${actor.currentHp}/${actor.maxHp} · ${actor.credits}c',
                      ),
                    ],
                    attributes: const {
                      'style':
                          'font-size:11px;font-weight:bold;color:#38bdf8;background:rgba(56,189,248,0.1);padding:2px 7px;border-radius:4px;border:1px solid rgba(56,189,248,0.35);',
                    },
                  )
                else
                  span(
                    [Component.text('200c STARTER')],
                    attributes: const {
                      'style': 'font-size:10px;color:#38bdf8;',
                    },
                  ),
                if (_isMixtapeAudioPlaying)
                  button(
                    [Component.text('■ MUTE TAPE')],
                    attributes: const {
                      'type': 'button',
                      'style':
                          'background:#ec4899;color:#fff;border:none;padding:2px 7px;font-size:10px;font-weight:bold;font-family:monospace;border-radius:4px;cursor:pointer;',
                    },
                    events: {
                      'click': (_) {
                        playTerminalMixtapeSynth(false);
                        stopTerminalAsciiFx(_consoleFxId);
                        setState(() => _isMixtapeAudioPlaying = false);
                      },
                    },
                  ),
                if (uid == null || (kIsWeb && isCurrentUserAnonymous()))
                  button(
                    [Component.text('SIGN IN')],
                    attributes: const {
                      'type': 'button',
                      'style':
                          'background:#00FF41;color:#000;border:none;padding:3px 8px;font-size:10px;font-weight:bold;font-family:monospace;border-radius:4px;cursor:pointer;',
                    },
                    events: {'click': (_) => GlobalModalBus.show()},
                  ),
              ],
            ),
          ],
        ),

        // 2. 3-Lens Mode Switcher: [PAGE ENCOUNTER] | [WEBAR TABLETOP] | [MOO / SSH]
        div(
          attributes: const {
            'style': 'display:flex;gap:6px;flex-wrap:wrap;',
          },
          [
            _buildTabButton(
              label: '1. PAGE ENCOUNTER',
              selected: _activeTab == _TerminalTab.encounter,
              accentColor: '#00FF41',
              onTap: () => _switchTab(_TerminalTab.encounter, encounter),
            ),
            _buildTabButton(
              label: '2. WEBAR TABLETOP (3D)',
              selected: _activeTab == _TerminalTab.webarTabletop,
              accentColor: '#ec4899',
              onTap: () => _switchTab(_TerminalTab.webarTabletop, encounter),
            ),
            _buildTabButton(
              label: '3. TERMINAL CONSOLE',
              selected: _activeTab == _TerminalTab.subnetConsole,
              accentColor: '#38bdf8',
              onTap: () => _switchTab(_TerminalTab.subnetConsole, encounter),
            ),
          ],
        ),

        // 3. Digital Twin Node Switcher (shows whether current page is directly bound or browsing Sector 7G nodes)
        _buildNodeSelectorStrip(encounter),

        // 4. Active Tab Body
        if (_activeTab == _TerminalTab.encounter)
          _buildEncounterView(encounter, room, actor)
        else if (_activeTab == _TerminalTab.webarTabletop)
          _buildWebArTabletopView(encounter, room)
        else
          _buildSubnetConsoleView(_resolveConsoleRoom()),

        // 5. Compact Live Feedback Tail (shown on Encounter & WebAR tabs so every button press shows instant narrative output)
        if (_activeTab != _TerminalTab.subnetConsole && _consoleLogs.isNotEmpty)
          div(
            attributes: const {
              'style':
                  'background:#03060c;border:1px solid #1e293b;border-radius:6px;padding:8px 10px;display:flex;flex-direction:column;gap:3px;max-height:92px;overflow-y:auto;',
            },
            [
              for (final line in _consoleLogs.skip(
                math.max(0, _consoleLogs.length - 4),
              ))
                div(
                  [Component.text(line)],
                  attributes: {
                    'style':
                        'font-size:10px;line-height:1.35;color:${_logColor(line)};',
                  },
                ),
            ],
          ),
      ],
    );
  }

  Component _buildTabButton({
    required String label,
    required bool selected,
    required String accentColor,
    required void Function() onTap,
  }) {
    return button(
      [Component.text(label)],
      attributes: {
        'type': 'button',
        'style':
            'flex:1;min-width:110px;padding:6px 8px;font-family:monospace;font-size:10px;font-weight:bold;border-radius:5px;cursor:pointer;border:1px solid ${selected ? accentColor : "#1e293b"};background:${selected ? accentColor : "#0f172a"};color:${selected ? "#050811" : "#cbd5e1"};',
      },
      events: {'click': (_) => onTap()},
    );
  }

  Component _buildNodeSelectorStrip(PageEncounter active) {
    const presetNodes = [
      ('7GAD01', 'Gang Ad (1p)'),
      ('7GWH01', 'Warehouse Grid'),
      ('7GDS01', 'Crew Dossier'),
    ];

    return div(
      attributes: const {
        'style':
            'display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:6px;padding:6px 8px;background:#0f172a;border:1px solid #1e293b;border-radius:6px;font-size:10px;',
      },
      [
        span(
          [
            Component.text(
              _hasDirectPageBinding && _overrideEncounterKey == null
                  ? 'DIGITAL TWIN BOUND: ${active.shortCode}'
                  : 'SECTOR 7G NODE: ${active.shortCode}',
            ),
          ],
          attributes: const {'style': 'color:#94a3b8;font-weight:bold;'},
        ),
        div(
          attributes: const {'style': 'display:flex;gap:4px;flex-wrap:wrap;'},
          [
            for (final (code, label) in presetNodes)
              button(
                [Component.text(label)],
                attributes: {
                  'type': 'button',
                  'style':
                      'padding:2px 6px;font-family:monospace;font-size:9px;border-radius:3px;cursor:pointer;border:1px solid ${active.shortCode == code ? "#00FF41" : "#334155"};background:${active.shortCode == code ? "rgba(0,255,65,0.18)" : "#080c14"};color:${active.shortCode == code ? "#00FF41" : "#94a3b8"};',
                },
                events: {
                  'click': (_) {
                    setState(() => _overrideEncounterKey = code);
                    if (_activeTab == _TerminalTab.webarTabletop) {
                      _syncWebArViewport();
                    }
                  },
                },
              ),
          ],
        ),
      ],
    );
  }

  // --- TAB 1: CONTEXTUAL PAGE ENCOUNTER (`2026 -> 2099` Evergreen Digital Twin) ---

  Component _buildEncounterView(
    PageEncounter encounter,
    WorldRoom? room,
    WorldEntity? actor,
  ) {
    return div(
      attributes: const {
        'style': 'display:flex;flex-direction:column;gap:10px;',
      },
      [
        // Encounter Header Card
        div(
          attributes: const {
            'style':
                'padding:10px 12px;background:#0f172a;border-left:3px solid #00FF41;border-radius:4px;display:flex;flex-direction:column;gap:4px;',
          },
          [
            div(
              attributes: const {
                'style':
                    'display:flex;justify-content:space-between;align-items:center;gap:6px;flex-wrap:wrap;',
              },
              [
                span(
                  [Component.text(encounter.title)],
                  attributes: const {
                    'style': 'font-weight:bold;font-size:12px;color:#f8fafc;',
                  },
                ),
                span(
                  [
                    Component.text(
                      encounter.isPublic
                          ? 'PUBLIC EVERGREEN TWIN'
                          : 'PRIVATE TURN TWIN',
                    ),
                  ],
                  attributes: {
                    'style':
                        'font-size:9px;padding:2px 6px;border-radius:3px;font-weight:bold;background:${encounter.isPublic ? "rgba(0,255,65,0.15)" : "rgba(236,72,153,0.18)"};color:${encounter.isPublic ? "#00FF41" : "#ec4899"};',
                  },
                ),
              ],
            ),
            if (encounter.subtitle.isNotEmpty)
              div(
                [Component.text(encounter.subtitle)],
                attributes: const {'style': 'font-size:10px;color:#94a3b8;'},
              ),
          ],
        ),

        // Kenney 2D Sprite Strip for Featured NPCs & Stateful MOO Props
        if (room != null) _buildKenneyRoomCards(encounter, room),

        // Contextual Action Buttons (`Buy hand grenades`, `Listen to mixtape`, `Kill gang member`, `WebAR`)
        div(
          attributes: const {
            'style': 'display:flex;flex-direction:column;gap:6px;',
          },
          [
            span(
              [Component.text('CONTEXTUAL TERMINAL ACTIONS')],
              attributes: const {
                'style':
                    'font-size:10px;font-weight:bold;color:#94a3b8;letter-spacing:0.5px;',
              },
            ),
            for (final action in encounter.actions)
              if (action.type == TerminalActionType.unlockCode)
                _buildUnlockActionRow(encounter, action, room)
              else
                _buildActionButton(encounter, action),
          ],
        ),

        // Player Inventory Pills (shows grenades / gear acquired in canonical world)
        if (actor != null && actor.inventory.isNotEmpty)
          div(
            attributes: const {
              'style':
                  'display:flex;flex-wrap:wrap;gap:6px;align-items:center;padding-top:4px;',
            },
            [
              span(
                [Component.text('GEAR:')],
                attributes: const {'style': 'font-size:10px;color:#94a3b8;'},
              ),
              for (final item in actor.inventory)
                div(
                  attributes: const {
                    'style':
                        'display:flex;align-items:center;gap:5px;padding:3px 7px;background:#0f172a;border:1px solid #334155;border-radius:4px;font-size:10px;color:#f8fafc;',
                  },
                  [
                    img(
                      src: KenneyAssetCatalog.getOrFallback(
                        item.kenneyAssetId,
                      ).sprite2dPath,
                      attributes: const {
                        'style':
                            'width:16px;height:16px;image-rendering:pixelated;border-radius:2px;',
                      },
                    ),
                    span([Component.text('${item.name} x${item.quantity}')]),
                  ],
                ),
            ],
          ),
      ],
    );
  }

  Component _buildKenneyRoomCards(PageEncounter encounter, WorldRoom room) {
    final cards = <Component>[];

    final liveEnts = _entitiesWithLiveNpcs();
    for (final entId in encounter.featuredEntityIds) {
      final ent = liveEnts[entId];
      if (ent == null) continue;
      final asset = KenneyAssetCatalog.getOrFallback(ent.kenneyCharacterId);
      final alive = ent.isAlive;
      cards.add(
        div(
          attributes: {
            'style':
                'display:flex;align-items:center;gap:8px;padding:7px 9px;background:#050811;border:1px solid ${alive ? "#1e293b" : "#7f1d1d"};border-radius:6px;min-width:190px;flex:1;',
          },
          [
            img(
              src: asset.sprite2dPath,
              attributes: const {
                'style':
                    'width:34px;height:34px;image-rendering:pixelated;border-radius:4px;flex-shrink:0;',
              },
            ),
            div(
              attributes: const {
                'style': 'display:flex;flex-direction:column;gap:2px;min-width:0;',
              },
              [
                span(
                  [Component.text(ent.handle)],
                  attributes: {
                    'style':
                        'font-size:11px;font-weight:bold;color:${alive ? "#f8fafc" : "#ef4444"};',
                  },
                ),
                span(
                  [
                    Component.text(
                      alive
                          ? 'ALIVE · HP ${ent.currentHp}/${ent.maxHp} · Tile ${ent.gridPos ?? "-"}'
                          : 'DEAD IN CANONICAL WORLD · Tile ${ent.gridPos ?? "-"}',
                    ),
                  ],
                  attributes: {
                    'style':
                        'font-size:9px;color:${alive ? "#00FF41" : "#f87171"};',
                  },
                ),
              ],
            ),
          ],
        ),
      );
    }

    for (final prop in room.objects) {
      if (encounter.featuredPropIds.isNotEmpty &&
          !encounter.featuredPropIds.contains(prop.id)) {
        continue;
      }
      final asset = KenneyAssetCatalog.getOrFallback(prop.kenneyAssetId);
      String statusLine = asset.kenneyKit;
      if (prop.state.containsKey('stock')) {
        statusLine =
            'Stock: ${prop.state['stock']} left · ${prop.state['priceCredits']}c ea';
      } else if (prop.state.containsKey('plays')) {
        statusLine = 'Street Plays: ${prop.state['plays']}';
      } else if (prop.state.containsKey('locked')) {
        statusLine = prop.state['locked'] == true
            ? 'KEYPAD LOCKED (4-digit)'
            : 'UNLOCKED & LOOTED';
      }

      cards.add(
        div(
          attributes: const {
            'style':
                'display:flex;align-items:center;gap:8px;padding:7px 9px;background:#050811;border:1px solid #1e293b;border-radius:6px;min-width:190px;flex:1;',
          },
          [
            img(
              src: asset.sprite2dPath,
              attributes: const {
                'style':
                    'width:34px;height:34px;image-rendering:pixelated;border-radius:4px;flex-shrink:0;',
              },
            ),
            div(
              attributes: const {
                'style': 'display:flex;flex-direction:column;gap:2px;min-width:0;',
              },
              [
                span(
                  [Component.text(prop.name)],
                  attributes: const {
                    'style': 'font-size:11px;font-weight:bold;color:#e2e8f0;',
                  },
                ),
                span(
                  [Component.text(statusLine)],
                  attributes: const {'style': 'font-size:9px;color:#38bdf8;'},
                ),
              ],
            ),
          ],
        ),
      );
    }

    return div(
      attributes: const {
        'style': 'display:flex;flex-wrap:wrap;gap:6px;',
      },
      cards,
    );
  }

  Component _buildActionButton(
    PageEncounter encounter,
    TerminalPageAction action,
  ) {
    final bool isKill = action.type == TerminalActionType.attackActor;
    final bool isAr = action.type == TerminalActionType.scanArTabletop;
    final String bg = isKill
        ? 'rgba(239,68,68,0.16)'
        : isAr
            ? 'rgba(236,72,153,0.18)'
            : 'rgba(0,255,65,0.12)';
    final String border = isKill
        ? '#ef4444'
        : isAr
            ? '#ec4899'
            : '#00FF41';
    final String fg = isKill
        ? '#fca5a5'
        : isAr
            ? '#f9a8d4'
            : '#00FF41';

    return button(
      [
        span(
          [Component.text(action.label)],
          attributes: const {'style': 'font-weight:bold;text-align:left;'},
        ),
        span(
          [Component.text('cmd: ${action.commandEquivalent}')],
          attributes: const {'style': 'font-size:9px;opacity:0.75;'},
        ),
      ],
      attributes: {
        'type': 'button',
        'style':
            'display:flex;justify-content:space-between;align-items:center;gap:8px;width:100%;padding:8px 10px;background:$bg;border:1px solid $border;color:$fg;border-radius:6px;font-family:monospace;font-size:11px;cursor:pointer;',
        if (_isBusy) 'disabled': 'true',
      },
      events: {
        'click': (_) => _handleEncounterAction(encounter, action),
      },
    );
  }

  Component _buildUnlockActionRow(
    PageEncounter encounter,
    TerminalPageAction action,
    WorldRoom? room,
  ) {
    final locker = room?.objects
        .where((o) => o.id == action.targetPropId)
        .firstOrNull;
    final bool isLocked = locker == null || locker.state['locked'] == true;

    return div(
      attributes: const {
        'style': 'display:flex;gap:6px;align-items:center;width:100%;',
      },
      [
        input(
          attributes: {
            'type': 'text',
            'maxlength': '6',
            'placeholder': isLocked
                ? '4-digit locker code (e.g. from mixtape)...'
                : 'Locker #42 already unlocked',
            'value': _lockerCodeInput,
            'style':
                'flex:1;padding:7px 9px;background:#050811;border:1px solid #38bdf8;color:#38bdf8;font-family:monospace;font-size:11px;border-radius:5px;outline:none;',
            if (!isLocked) 'disabled': 'true',
          },
          events: {
            'input': (e) =>
                setState(() => _lockerCodeInput = getInputValue(e)),
          },
        ),
        button(
          [Component.text(isLocked ? 'UNLOCK #42' : 'OPENED')],
          attributes: {
            'type': 'button',
            'style':
                'padding:7px 11px;background:${isLocked ? "#38bdf8" : "#1e293b"};color:#050811;border:none;border-radius:5px;font-family:monospace;font-size:11px;font-weight:bold;cursor:pointer;',
            if (!isLocked || _isBusy) 'disabled': 'true',
          },
          events: {
            'click': (_) => _handleEncounterAction(encounter, action),
          },
        ),
      ],
    );
  }

  // --- TAB 2: SMARTPHONE WEBAR TABLETOP (`1 Positional Anchor + Max 5 Scan-Once QR`) ---

  Component _buildWebArTabletopView(
    PageEncounter encounter,
    WorldRoom? room,
  ) {
    final sessionId = _activeSessionId(encounter);
    final session = _worldState.arSessions[sessionId];
    final int scannedCount = session?.ingestedQrCodes.length ?? 0;
    final grid = room?.gridSpec;

    // Collect all units currently placed on the grid
    final unitIds = <String>{
      ...?room?.occupantIds,
      ...?session?.unitPositions.keys,
    };

    const demoQrPresets = [
      ('7GDS01', 'Crew Dossier'),
      ('NYX-02', 'Runner Nyx'),
      ('VEX-03', 'Fixer Vex'),
      ('KAI-04', 'Netrunner Kai'),
      ('ZED-05', 'Solo Zed'),
      ('SIX-06', '6th Test (Cap)'),
    ];

    return div(
      attributes: const {
        'style': 'display:flex;flex-direction:column;gap:10px;',
      },
      [
        // 1. Anchor Tracking Header
        div(
          attributes: const {
            'style':
                'display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px;padding:7px 10px;background:#0f172a;border:1px solid #ec4899;border-radius:6px;font-size:10px;',
          },
          [
            span(
              [
                Component.text(
                  '1 POSITIONAL ANCHOR: ${grid?.anchorMarkerId ?? encounter.shortCode} (${grid?.width ?? 8}×${grid?.height ?? 10} Kenney .GLB Grid)',
                ),
              ],
              attributes: const {
                'style': 'color:#f9a8d4;font-weight:bold;',
              },
            ),
            span(
              [
                Component.text(
                  'SCAN-ONCE ROSTER: $scannedCount / ${TabletopArSession.maxScannedParticipants} QR',
                ),
              ],
              attributes: {
                'style':
                    'font-weight:bold;color:${scannedCount >= TabletopArSession.maxScannedParticipants ? "#facc15" : "#00FF41"};',
              },
            ),
          ],
        ),

        // 2. Live Smartphone Camera + Three.js Kenney `.glb` Viewport Container
        div(
          id: _webarContainerId,
          attributes: {
            'style':
                'width:100%;height:${component.isCompactDrawer ? "270px" : "330px"};border-radius:8px;border:1px solid #00FF41;overflow:hidden;position:relative;background:#050811;',
          },
          const [],
        ),

        // 3. Scan-Once (+5 QR) Camera & Shortcode Roster Controls
        div(
          attributes: const {
            'style':
                'padding:9px 10px;background:#0f172a;border:1px solid #1e293b;border-radius:6px;display:flex;flex-direction:column;gap:7px;',
          },
          [
            div(
              attributes: const {
                'style':
                    'display:flex;justify-content:space-between;align-items:center;gap:6px;flex-wrap:wrap;',
              },
              [
                span(
                  [
                    Component.text(
                      'SCAN-ONCE PLAYER / PAGE INGEST (MAX 5 QR — NO MULTI-QR POSE JITTER)',
                    ),
                  ],
                  attributes: const {
                    'style': 'font-size:9px;font-weight:bold;color:#cbd5e1;',
                  },
                ),
                button(
                  [
                    Component.text(
                      _isCameraQrScanning
                          ? '● CANCEL CAMERA SCAN'
                          : '📷 SCAN QR WITH CAMERA',
                    ),
                  ],
                  attributes: {
                    'type': 'button',
                    'style':
                        'padding:4px 8px;background:${_isCameraQrScanning ? "#ef4444" : "#ec4899"};color:#fff;border:none;border-radius:4px;font-family:monospace;font-size:10px;font-weight:bold;cursor:pointer;',
                  },
                  events: {
                    'click': (_) {
                      final next = !_isCameraQrScanning;
                      setState(() => _isCameraQrScanning = next);
                      setTerminalWebArScanMode(_webarContainerId, next);
                    },
                  },
                ),
              ],
            ),
            div(
              attributes: const {'style': 'display:flex;gap:6px;'},
              [
                input(
                  attributes: {
                    'type': 'text',
                    'placeholder': 'Or enter printed QR shortcode (e.g. 7GDS01)...',
                    'value': _qrScanInput,
                    'style':
                        'flex:1;padding:6px 8px;background:#050811;border:1px solid #334155;color:#f8fafc;font-family:monospace;font-size:11px;border-radius:4px;outline:none;',
                  },
                  events: {
                    'input': (e) =>
                        setState(() => _qrScanInput = getInputValue(e)),
                  },
                ),
                button(
                  [Component.text('+ INGEST QR')],
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding:6px 10px;background:#00FF41;color:#050811;border:none;border-radius:4px;font-family:monospace;font-size:10px;font-weight:bold;cursor:pointer;',
                  },
                  events: {
                    'click': (_) => _handleIngestQrCode(_qrScanInput),
                  },
                ),
              ],
            ),
            // Quick-tap tabletop scenario QR chips for instant testing
            div(
              attributes: const {
                'style': 'display:flex;flex-wrap:wrap;gap:4px;',
              },
              [
                for (final (qr, handle) in demoQrPresets)
                  button(
                    [Component.text('+$qr')],
                    attributes: {
                      'type': 'button',
                      'title': 'Scan $handle ($qr) once into tabletop grid',
                      'style':
                          'padding:2px 6px;background:#080c14;border:1px solid #334155;color:#38bdf8;border-radius:3px;font-family:monospace;font-size:9px;cursor:pointer;',
                    },
                    events: {
                      'click': (_) =>
                          _handleIngestQrCode(qr, fallbackHandle: handle),
                    },
                  ),
              ],
            ),
          ],
        ),

        // 4. Active Tabletop Miniatures & Tap / D-Pad Tactical Movement
        div(
          attributes: const {
            'style':
                'display:flex;flex-direction:column;gap:6px;padding:8px 10px;background:#050811;border:1px solid #1e293b;border-radius:6px;',
          },
          [
            div(
              attributes: const {
                'style':
                    'display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px;',
              },
              [
                span(
                  [
                    Component.text(
                      'SELECT MINIATURE (THEN TAP 3D GRID OR STEP):',
                    ),
                  ],
                  attributes: const {
                    'style': 'font-size:9px;font-weight:bold;color:#94a3b8;',
                  },
                ),
                div(
                  attributes: const {'style': 'display:flex;gap:4px;'},
                  [
                    _buildStepBtn('← W', -1, 0),
                    _buildStepBtn('↑ N', 0, -1),
                    _buildStepBtn('↓ S', 0, 1),
                    _buildStepBtn('E →', 1, 0),
                  ],
                ),
              ],
            ),
            div(
              attributes: const {
                'style': 'display:flex;flex-wrap:wrap;gap:5px;',
              },
              [
                for (final id in unitIds)
                  if (_worldState.entities[id] != null)
                    _buildMiniatureChip(
                      _worldState.entities[id]!,
                      session?.unitPositions[id] ??
                          _worldState.entities[id]!.gridPos,
                    ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Component _buildStepBtn(String label, int dx, int dy) {
    return button(
      [Component.text(label)],
      attributes: const {
        'type': 'button',
        'style':
            'padding:3px 7px;background:#0f172a;border:1px solid #00FF41;color:#00FF41;border-radius:4px;font-family:monospace;font-size:10px;font-weight:bold;cursor:pointer;',
      },
      events: {
        'click': (_) => _handleStepSelectedUnit(dx, dy),
      },
    );
  }

  Component _buildMiniatureChip(WorldEntity ent, GridCoordinate? pos) {
    final bool selected = ent.id == _selectedArEntityId;
    final asset = KenneyAssetCatalog.getOrFallback(ent.kenneyCharacterId);
    return button(
      [
        img(
          src: asset.sprite2dPath,
          attributes: const {
            'style':
                'width:16px;height:16px;image-rendering:pixelated;border-radius:2px;',
          },
        ),
        span([
          Component.text(
            '${ent.handle} ${pos ?? ""}${ent.isAlive ? "" : " [DEAD]"}',
          ),
        ]),
      ],
      attributes: {
        'type': 'button',
        'style':
            'display:flex;align-items:center;gap:5px;padding:4px 8px;border-radius:4px;font-family:monospace;font-size:10px;cursor:pointer;border:1px solid ${selected ? "#00FF41" : "#334155"};background:${selected ? "rgba(0,255,65,0.18)" : "#0f172a"};color:${!ent.isAlive ? "#ef4444" : (selected ? "#00FF41" : "#e2e8f0")};',
      },
      events: {
        'click': (_) {
          setState(() => _selectedArEntityId = ent.id);
          _syncWebArViewport();
        },
      },
    );
  }

  // --- TAB 3: REAL-TIME MULTIPLAYER TERMINAL CONSOLE (PHASE 2 BLOWTORCH UI) ---

  Component _buildSubnetConsoleView(
    WorldRoom? room, {
    bool isFullscreen = false,
  }) {
    final exits = room?.exits.keys.map((e) => e.toLowerCase()).toSet() ??
        const <String>{};
    final onlinePlayers = _activeOnlinePlayers();
    final isSignedIn = (getCurrentUserId() ?? '').isNotEmpty;
    const compassDirs = [
      ('N', 'north'),
      ('S', 'south'),
      ('E', 'east'),
      ('W', 'west'),
      ('IN', 'in'),
      ('OUT', 'out'),
    ];
    final macroCmds = <String>[
      'look',
      'who',
      'map',
      'inventory',
      'status',
      'examine crate',
      'help',
    ];

    final logBoxStyle = isFullscreen
        ? 'flex:1;min-height:0;overflow-y:auto;background:#02040a;border:1px solid #005522;padding:10px 28px 10px 12px;border-radius:6px;display:flex;flex-direction:column;gap:4px;font-size:13px;line-height:1.48;-webkit-overflow-scrolling:touch;'
        : 'height:${component.isCompactDrawer ? "240px" : "calc(100vh - 300px)"};min-height:${component.isCompactDrawer ? "240px" : "360px"};max-height:${component.isCompactDrawer ? "300px" : "680px"};overflow-y:auto;background:#03060c;border:1px solid #005522;padding:10px;border-radius:6px;display:flex;flex-direction:column;gap:4px;font-size:11.5px;line-height:1.44;-webkit-overflow-scrolling:touch;';

    return div(
      attributes: {
        'style': isFullscreen
            ? 'flex:1;min-height:0;display:flex;flex-direction:column;gap:6px;'
            : 'display:flex;flex-direction:column;gap:8px;',
      },
      [
        // Docked Room Status Bar + Online Pill + Fullscreen Toggle (hidden in fullscreen)
        if (!isFullscreen)
          div(
            attributes: const {
              'style':
                  'display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px;',
            },
            [
              div(
                attributes: const {
                  'style':
                      'display:flex;align-items:center;gap:6px;min-width:0;flex:1;',
                },
                [
                  span(
                    [
                      Component.text(
                        room != null
                            ? 'ROOM: ${room.title}'
                            : 'ROOM: $_currentRoomId',
                      ),
                    ],
                    attributes: const {
                      'style':
                          'font-size:10px;color:#38bdf8;font-weight:bold;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;',
                    },
                  ),
                ],
              ),
              div(
                attributes: const {
                  'style':
                      'display:flex;align-items:center;gap:6px;flex-shrink:0;',
                },
                [
                  span(
                    [
                      Component.text(
                        'ONLINE: ${onlinePlayers.length}${isSignedIn ? "" : " (RO)"}',
                      ),
                    ],
                    attributes: {
                      'style':
                          'font-size:9px;padding:2px 6px;border-radius:3px;font-weight:bold;border:1px solid ${onlinePlayers.isNotEmpty ? "#00FF41" : "#334155"};color:${onlinePlayers.isNotEmpty ? "#00FF41" : "#94a3b8"};background:${onlinePlayers.isNotEmpty ? "rgba(0,255,65,0.12)" : "#0f172a"};',
                    },
                  ),
                  button(
                    [Component.text('⛶ FULLSCREEN')],
                    attributes: const {
                      'type': 'button',
                      'style':
                          'font-size:9px;padding:3px 8px;border-radius:4px;font-family:monospace;font-weight:bold;cursor:pointer;border:1px solid #38bdf8;background:rgba(56,189,248,0.14);color:#38bdf8;',
                    },
                    events: {
                      'click': (_) => _setConsoleFullscreen(true),
                    },
                  ),
                ],
              ),
            ],
          ),

        // Scrollback Container + Floating Jump-to-Latest Pill (+ subtle corner exit in fullscreen)
        div(
          attributes: {
            'style': isFullscreen
                ? 'flex:1;min-height:0;position:relative;display:flex;flex-direction:column;'
                : 'position:relative;display:flex;flex-direction:column;',
          },
          [
            // Zero-setState Bubble Tea-style ASCII / Braille FX banner
            pre(
              id: _consoleFxId,
              attributes: const {
                'aria-live': 'polite',
                'style':
                    'display:none;margin:0 0 4px 0;padding:4px 8px;background:rgba(2,6,14,0.94);border:1px solid rgba(0,255,65,0.35);border-radius:4px;font-family:"JetBrains Mono","Courier New",Courier,monospace;font-variant-ligatures:none;font-feature-settings:"liga" 0,"calt" 0;font-size:11px;font-weight:bold;letter-spacing:0.6px;white-space:pre;overflow:hidden;text-overflow:ellipsis;flex-shrink:0;',
              },
              const [],
            ),
            div(
              id: _consoleLogId,
              attributes: {'style': logBoxStyle},
              events: {
                'scroll': (_) {
                  if (_hasUnreadBelow &&
                      isContainerNearBottom(_consoleLogId)) {
                    setState(() => _hasUnreadBelow = false);
                  }
                },
              },
              [
                for (final line in _consoleLogs)
                  if (line.contains('\n'))
                    pre(
                      [Component.text(line)],
                      classes: 'terminal-ascii-block',
                      attributes: {
                        'style': 'color:${_logColor(line)};',
                      },
                    )
                  else
                    div(
                      [Component.text(line)],
                      attributes: {
                        'style':
                            'color:${_logColor(line)};white-space:pre-wrap;word-break:break-word;',
                      },
                    ),
              ],
            ),
            if (isFullscreen)
              button(
                [Component.text('✕')],
                attributes: const {
                  'type': 'button',
                  'aria-label': 'Exit fullscreen',
                  'title': 'Exit fullscreen',
                  'style':
                      'position:absolute;top:6px;right:6px;width:24px;height:24px;padding:0;border-radius:4px;background:rgba(15,23,42,0.72);color:#94a3b8;border:1px solid rgba(148,163,184,0.28);font-family:monospace;font-size:12px;line-height:1;cursor:pointer;',
                },
                events: {
                  'click': (_) => _setConsoleFullscreen(false),
                },
              ),
            if (_hasUnreadBelow)
              button(
                [Component.text('↓ NEW')],
                attributes: const {
                  'type': 'button',
                  'style':
                      'position:absolute;right:12px;bottom:10px;padding:4px 10px;border-radius:999px;background:#00FF41;color:#050811;border:none;font-family:monospace;font-size:10px;font-weight:bold;cursor:pointer;box-shadow:0 2px 10px rgba(0,0,0,0.6);',
                },
                events: {
                  'click': (_) {
                    setState(() => _hasUnreadBelow = false);
                    _scheduleConsoleScrollBottom(smooth: true);
                  },
                },
              ),
          ],
        ),

        // Compass + Quick Macro Bar (docked mode only — hidden in minimal fullscreen)
        if (!isFullscreen)
          div(
            attributes: const {
              'style':
                  'display:flex;flex-wrap:wrap;align-items:center;gap:4px;',
            },
            [
              if (_awaitingCloneStarterChoice)
                for (final opt in _pendingCloneStarters)
                  button(
                    [Component.text('${opt.code}) ${opt.templateNpc?.handle ?? opt.exitRoom.title}')],
                    attributes: const {
                      'type': 'button',
                      'style':
                          'min-height:24px;padding:0 10px;background:rgba(0,255,65,0.18);border:1px solid #00FF41;color:#00FF41;border-radius:4px;font-family:"JetBrains Mono",monospace;font-size:9.5px;font-weight:bold;cursor:pointer;',
                    },
                    events: {
                      'click': (_) => _handleConsoleSubmit(opt.code),
                    },
                  ),
              for (final (shortLabel, dir) in compassDirs)
                if (!_awaitingCloneStarterChoice && exits.contains(dir))
                  button(
                    [Component.text(shortLabel)],
                    attributes: const {
                      'type': 'button',
                      'style':
                          'min-width:34px;min-height:24px;padding:0 7px;background:rgba(0,255,65,0.16);border:1px solid #00FF41;color:#00FF41;border-radius:4px;font-family:monospace;font-size:9px;font-weight:bold;cursor:pointer;',
                    },
                    events: {
                      'click': (_) => _handleConsoleSubmit('go $dir'),
                    },
                  ),
              for (final cmd in macroCmds)
                button(
                  [Component.text(cmd)],
                  attributes: const {
                    'type': 'button',
                    'style':
                        'min-height:22px;padding:0 8px;background:#0f172a;border:1px solid #1e293b;color:#cbd5e1;border-radius:4px;font-family:monospace;font-size:9px;cursor:pointer;',
                  },
                  events: {
                    'click': (_) => _handleConsoleSubmit(cmd),
                  },
                ),
            ],
          ),

        // Bottom Command Input Bar (flush to keyboard, equal-height input & SEND, no leading >)
        form(
          attributes: const {
            'autocomplete': 'off',
            'style':
                'display:flex;gap:6px;align-items:stretch;flex-shrink:0;margin:0;padding:0;',
          },
          events: {
            'submit': (e) {
              e.preventDefault();
              _handleConsoleSubmit();
            },
          },
          [
            input(
              id: _consoleInputId,
              attributes: {
                'type': 'search',
                'name': 'terminal_cmd',
                'autocomplete': 'off',
                'autocorrect': 'off',
                'autocapitalize': 'off',
                'spellcheck': 'false',
                'data-lpignore': 'true',
                'data-1p-ignore': 'true',
                'data-form-type': 'other',
                'enterkeyhint': 'send',
                'placeholder': isSignedIn
                    ? 'Say ("hi), :emote, look, who, go south...'
                    : 'Sign in to chat/move (look, who, help)...',
                'value': _consoleInput,
                'style':
                    'flex:1;min-width:0;height:${isFullscreen ? "44px" : "34px"};margin:0;padding:0 11px;box-sizing:border-box;background:#03060c;border:1px solid #00FF41;color:#00FF41;font-family:"JetBrains Mono","Courier New",Courier,monospace;font-variant-ligatures:none;font-feature-settings:"liga" 0,"calt" 0;font-size:${(isFullscreen || component.isCompactDrawer) ? "16px" : "12px"};line-height:1;border-radius:5px;outline:none;-webkit-appearance:none;appearance:none;',
              },
              events: {
                'input': (e) {
                  _historyIndex = -1;
                  setState(() => _consoleInput = getInputValue(e));
                },
                'keydown': _handleConsoleKeyDown,
              },
            ),
            button(
              [Component.text('SEND')],
              attributes: {
                'type': 'submit',
                'style':
                    'height:${isFullscreen ? "44px" : "34px"};margin:0;padding:0 ${isFullscreen ? "14px" : "12px"};box-sizing:border-box;display:flex;align-items:center;justify-content:center;background:#00FF41;color:#050811;border:1px solid #00FF41;border-radius:5px;font-family:"JetBrains Mono","Courier New",Courier,monospace;font-size:12px;font-weight:bold;line-height:1;cursor:pointer;flex-shrink:0;',
                if (_isBusy) 'disabled': 'true',
              },
            ),
          ],
        ),
      ],
    );
  }

  String _logColor(String line) {
    if (line.contains('TARGET DOWN') ||
        line.contains('DEAD') ||
        line.contains('DENIED') ||
        line.contains('SOLD OUT')) {
      return '#f87171';
    }
    if (line.startsWith('>')) {
      return '#38bdf8';
    }
    if (line.startsWith('== ')) {
      return '#e2e8f0';
    }
    if (line.contains(' says, "') || line.startsWith('You say, "')) {
      return '#fde047';
    }
    if (line.endsWith(' arrives.') ||
        line.contains(' arrives from ') ||
        line.endsWith(' leaves.') ||
        line.contains(' leaves ')) {
      return '#94a3b8';
    }
    if (line.contains('NOW PLAYING') || line.contains('WEBAR')) {
      return '#f472b6';
    }
    if (line.contains('CLACK-HISS') || line.contains('Purchased')) {
      return '#00FF41';
    }
    return '#a7f3d0';
  }
}
