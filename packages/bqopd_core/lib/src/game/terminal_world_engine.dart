import 'dart:math' as math;
import 'package:equatable/equatable.dart';
import '../config/kenney_asset_catalog.dart';
import '../config/kenney_2d_tile_data_uris.dart';
import '../layout/fanzine_blueprint_engine.dart';
import '../models/game_models.dart';
import '../models/publisher_models.dart';
import 'city_grid_map.dart';

/// Deterministic result returned by every operation on [TerminalWorldEngine].
///
/// Because `terminal` is a single canonical world with zero shards, every
/// social-button click, WebAR tabletop move, and SSH command transforms
/// [WorldStateSnapshot] and emits append-only [WorldEvent] records.
class TerminalEngineResult extends Equatable {
  final WorldStateSnapshot state;
  final List<String> outputLines;
  final List<WorldEvent> emittedEvents;

  const TerminalEngineResult({
    required this.state,
    required this.outputLines,
    this.emittedEvents = const [],
  });

  @override
  List<Object?> get props => [state, outputLines, emittedEvents];
}

/// Pure-Dart single-world engine for `terminal`.
///
/// Unifies:
/// 1. Contextual `terminal` social-button actions on any fanzine page/ad (`2026 -> 2099`),
/// 2. Smartphone WebAR Tabletop sessions (`1 Positional Anchor + up to 5 Scan-Once QR`),
/// 3. Real-time SSH / MOO text commands (`look`, `buy`, `listen`, `kill`, `unlock`, `go`, `say`),
/// 4. Weekly 4-page `TerminalTurnPacket` + spin-off 1p Drama Ad generation for `/publisher`.
class TerminalWorldEngine {
  const TerminalWorldEngine._();

  // Canonical IDs for the seeded Sector 7G Warehouse & Gang Ad scenario
  static const String warehouseRoomId = 'room_warehouse_7g_east';
  static const String alleyRoomId = 'room_alley_7g_south';
  static const String cubeLobbyRoomId = 'room_cube_lobby';
  static const String aptHallwayRoomId = 'room_apt_hallway';
  static const String apt201RoomId = 'room_apt_201';
  static const String apt202RoomId = 'room_apt_202';
  static const String doorApt201Id = 'door_apt_201';
  static const String doorApt202Id = 'door_apt_202';
  static const String hiredThugId = 'thug_razor_7g';
  static const String grenadeCrateId = 'crate_frag_01';
  static const String boomboxPropId = 'boombox_7g_01';
  static const String lockerPropId = 'locker_dead_drop_42';
  static const String gangDramaAdPageId = 'ad_7g_grenades_mixtape';
  static const String warehouseGridPageId = 'turn_7g_grid_map';
  static const String ownerDossierPageId = 'turn_7g_dossier';

  // ===========================================================================
  // 1. CANONICAL SCENARIO SEED: SECTOR 7G WAREHOUSE & GANG DRAMA AD
  // ===========================================================================

  /// Seeds the initial canonical **Sector 7G East Dock Warehouse & HQ Overhead Grid + Gang Ad**
  /// using standardized `KenneyAssetCatalog` 2D/3D kit assets.
  static WorldStateSnapshot seedSector7G({
    String weekId = '2026-W44',
    String ownerUserId = 'user_crew_lead',
    String ownerHandle = 'ZeroCool',
    DateTime? seedTimestamp,
  }) {
    final now = seedTimestamp ?? DateTime.utc(2026, 10, 31, 12, 0);
    const String ownerEntityId = 'entity_owner_7g';

    // Build an 8x10 industrial warehouse grid with perimeter walls, south shutter door, and cover pallets
    final List<GridTileNode> gridTiles = [];
    for (int x = 0; x < 8; x++) {
      for (int y = 0; y < 10; y++) {
        final bool isPerimeter = x == 0 || x == 7 || y == 0 || y == 9;
        final bool isSouthDoor = (y == 9 && (x == 3 || x == 4));
        if (isSouthDoor) {
          gridTiles.add(
            GridTileNode(
              coord: GridCoordinate(x, y),
              kenneyAssetId: 'tile_door_roll_shutter',
              label: 'Roll-Up Shutter Door (To South Alley)',
            ),
          );
        } else if (isPerimeter) {
          gridTiles.add(
            GridTileNode(
              coord: GridCoordinate(x, y),
              kenneyAssetId: 'tile_wall_reinforced',
            ),
          );
        }
      }
    }

    // Interior tactical cover & workstation props
    gridTiles.addAll(const [
      GridTileNode(
        coord: GridCoordinate(2, 5),
        kenneyAssetId: 'prop_cargo_pallet',
        label: 'Cargo Cover Stack West',
      ),
      GridTileNode(
        coord: GridCoordinate(5, 6),
        kenneyAssetId: 'prop_cargo_pallet',
        label: 'Cargo Cover Stack East',
      ),
      GridTileNode(
        coord: GridCoordinate(1, 2),
        kenneyAssetId: 'prop_cyberdeck_desk',
        label: 'HQ Subnet Terminal Desk',
      ),
    ]);

    final gridSpec = OverheadGridSpec(
      width: 8,
      height: 10,
      cellSizeMeters: 1.5,
      anchorMarkerId: 'QR-7G-WH01',
      tiles: gridTiles,
      visitorSpawnPoints: const [
        GridCoordinate(3, 8),
        GridCoordinate(4, 8),
        GridCoordinate(2, 8),
        GridCoordinate(5, 8),
        GridCoordinate(3, 7),
        GridCoordinate(4, 7),
      ],
    );

    final warehouseProps = <MooObject>[
      const MooObject(
        id: grenadeCrateId,
        name: 'Surplus Frag Grenade Crate',
        aliases: ['crate', 'grenades', 'grenade', 'ammo'],
        description:
            'Olive-drab military crate stamped SECTOR 7G SURPLUS. Packed with live M99 frag grenades.',
        kenneyAssetId: 'prop_crate_grenades',
        gridPos: GridCoordinate(5, 3),
        verbs: ['look', 'buy'],
        parentId: 'proto_vendor',
        ownerId: 'gm_world',
        state: {
          'stock': 6,
          'priceCredits': 50,
          'itemName': 'M99 Street Frag Grenade',
          'itemId': 'item_m99_frag',
          'kenneyItemAssetId': 'weapon_frag_grenade',
        },
      ),
      const MooObject(
        id: boomboxPropId,
        name: 'Chrome-Plated Street Boombox',
        aliases: ['boombox', 'mixtape', 'radio', 'tape', 'deck'],
        description:
            'Battered dual-cassette deck looping Razor\'s underground synth-punk tape.',
        kenneyAssetId: 'prop_boombox_mixtape',
        gridPos: GridCoordinate(3, 2),
        verbs: ['look', 'listen'],
        parentId: 'proto_audio_deck',
        ownerId: 'gm_world',
        state: {
          'mixtapeTitle': 'CHROME RUST VOL. 4 — EAST DOCK SESSIONS',
          'plays': 14,
          'secretHint': 'Track B3 whispers dead-drop locker code: 7742',
        },
      ),
      const MooObject(
        id: lockerPropId,
        name: 'Encrypted Dead-Drop Locker #42',
        aliases: ['locker', 'dead_drop', 'cabinet', '42'],
        description:
            'Heavy steel locker bolted to the north wall with a 4-digit keypad.',
        kenneyAssetId: 'prop_dead_drop_locker',
        gridPos: GridCoordinate(6, 1),
        verbs: ['look', 'unlock'],
        parentId: 'proto_lockable',
        ownerId: 'gm_world',
        state: {
          'locked': true,
          'passcode': '7742',
          'creditsStash': 150,
        },
      ),
    ];

    final warehouseRoom = WorldRoom(
      id: warehouseRoomId,
      sectorId: 'sector_7g',
      title: 'Sector 7G · East Dock Rented Warehouse',
      description:
          'Corrugated steel warehouse leased by @$ownerHandle\'s crew. Neon rain leaks under the south roll-up shutter. Near the back pallets, hired enforcer Razor leans against a crate of surplus frag grenades while a boombox hisses.',
      exits: const {
        'south': alleyRoomId,
        'out': alleyRoomId,
        'alley': alleyRoomId,
      },
      linkedPageIds: const [
        warehouseGridPageId,
        ownerDossierPageId,
        gangDramaAdPageId,
      ],
      gridSpec: gridSpec,
      objects: warehouseProps,
      occupantIds: const [ownerEntityId, hiredThugId],
      ownerCrewId: ownerUserId,
      cityX: 7,
      cityY: 2,
      streetFacing: 'north',
      mapLabel: 'East Dock Warehouse',
    );

    const alleyRoom = WorldRoom(
      id: alleyRoomId,
      sectorId: 'sector_7g',
      title: 'Sector 7G · Rain-Slick Dockside Alley',
      description:
          'Narrow service alley behind the East Dock piers. Power cables hum toward the warehouse shutter to the north. A glowing magenta neon sign marks the Cube Hotel to the east, and a rusted stairwell leads west into the Dockside Apartments.',
      exits: {
        'north': warehouseRoomId,
        'in': warehouseRoomId,
        'warehouse': warehouseRoomId,
        'east': cubeLobbyRoomId,
        'hotel': cubeLobbyRoomId,
        'west': aptHallwayRoomId,
        'apartments': aptHallwayRoomId,
      },
      objects: [
        MooObject(
          id: 'dumpster_7g_alley',
          name: 'Overflowing Industrial Dumpster',
          aliases: ['dumpster', 'bin', 'trash'],
          description:
              'Rusted green dumpster from City Roads kit tucked against the alley brickwork.',
          kenneyAssetId: 'prop_city_dumpster',
          gridPos: GridCoordinate(1, 4),
          verbs: ['look'],
        ),
        MooObject(
          id: 'container_7g_dock',
          name: 'East Dock Shipping Container',
          aliases: ['container', 'cargo'],
          description:
              'Weathered corrugated shipping container from City Industrial kit.',
          kenneyAssetId: 'prop_shipping_container',
          gridPos: GridCoordinate(6, 3),
          verbs: ['look'],
        ),
        MooObject(
          id: 'barrier_7g_road',
          name: 'Striped Sector Barricade',
          aliases: ['barrier', 'barricade'],
          description: 'Hazard-striped road barrier blocking vehicle access.',
          kenneyAssetId: 'prop_road_barrier',
          gridPos: GridCoordinate(3, 6),
          verbs: ['look'],
        ),
      ],
      occupantIds: [],
      isCloneVatExit: true,
      cityX: 3,
      cityY: 4,
      streetFacing: 'south',
      mapLabel: 'Rain-Slick Alley',
    );

    const cubeLobbyRoom = WorldRoom(
      id: cubeLobbyRoomId,
      sectorId: 'sector_7g',
      title: 'Sector 7G · Neon Cube Hotel Lobby',
      description:
          'Cramped linoleum lobby buzzing with ozone and cheap synth muzak. Rows of stacked coffin-cube sleep pods disappear down a dimly lit corridor behind a bulletproof check-in kiosk. No weapons allowed inside.',
      exits: {
        'west': alleyRoomId,
        'out': alleyRoomId,
        'alley': alleyRoomId,
      },
      safeZone: true,
      objects: [
        MooObject(
          id: 'kiosk_cube_checkin',
          name: 'Automated Cube Check-In Kiosk',
          aliases: ['kiosk', 'desk', 'terminal', 'checkin'],
          description:
              'Blinking CRT terminal behind scuffed plexiglass: "PRIVATE SLEEPER CUBES — 25c, SAFE LOGOUT. Commands: rent cube · enter cube · checkout."',
          kenneyAssetId: 'prop_cargo_pallet',
          parentId: 'proto_prop',
          ownerId: 'gm_world',
          roomId: cubeLobbyRoomId,
          verbs: ['look'],
        ),
      ],
      occupantIds: [],
      isCubeHotelLobby: true,
      cityX: 4,
      cityY: 4,
      streetFacing: 'south',
      mapLabel: 'Neon Cube Hotel',
    );

    const doorApt201 = MooObject(
      id: doorApt201Id,
      name: 'Apt 201 Steel Door',
      aliases: ['201', 'apt201', 'north', 'door201'],
      description: 'Reinforced apartment door stamped "201" with a mag-lock keypad.',
      kenneyAssetId: 'prop_dead_drop_locker',
      verbs: ['look', 'open', 'close', 'lock', 'unlock', 'knock'],
      parentId: 'proto_door',
      ownerId: 'gm_world',
      roomId: aptHallwayRoomId,
      state: {
        'locked': true,
        'open': false,
        'passcode': '2010',
        'linkedRoomId': apt201RoomId,
        'keyholders': <String>[],
      },
    );

    const doorApt202 = MooObject(
      id: doorApt202Id,
      name: 'Apt 202 Steel Door',
      aliases: ['202', 'apt202', 'south', 'door202'],
      description: 'Scratched steel apartment door stamped "202" with a mag-lock keypad.',
      kenneyAssetId: 'prop_dead_drop_locker',
      verbs: ['look', 'open', 'close', 'lock', 'unlock', 'knock'],
      parentId: 'proto_door',
      ownerId: 'gm_world',
      roomId: aptHallwayRoomId,
      state: {
        'locked': true,
        'open': false,
        'passcode': '2020',
        'linkedRoomId': apt202RoomId,
        'keyholders': <String>[],
      },
    );

    const aptHallwayRoom = WorldRoom(
      id: aptHallwayRoomId,
      sectorId: 'sector_7g',
      title: 'Sector 7G · Dockside Apartments (2F Hallway)',
      description:
          'Narrow corridor with flickering fluorescent tubes and peeling concrete paint. Steel apartment doors face each other: Apt 201 to the north, Apt 202 to the south. The stairwell back to the alley lies east.',
      exits: {
        'east': alleyRoomId,
        'out': alleyRoomId,
        'alley': alleyRoomId,
        'north': apt201RoomId,
        'apt201': apt201RoomId,
        'south': apt202RoomId,
        'apt202': apt202RoomId,
      },
      exitDoors: {
        'north': doorApt201Id,
        'apt201': doorApt201Id,
        'south': doorApt202Id,
        'apt202': doorApt202Id,
      },
      objects: [doorApt201, doorApt202],
      occupantIds: [],
      cityX: 2,
      cityY: 4,
      streetFacing: 'south',
      mapLabel: 'Dockside Apts',
    );

    const apt201Room = WorldRoom(
      id: apt201RoomId,
      sectorId: 'sector_7g',
      title: 'Sector 7G · Apartment 201 (Neon Studio)',
      description:
          'A compact concrete studio overlooking the rainy dockyard. A bare mattress, a milk crate, and a buzzing window AC unit give it just enough warmth to feel like home.',
      exits: {
        'south': aptHallwayRoomId,
        'out': aptHallwayRoomId,
        'hallway': aptHallwayRoomId,
      },
      accessMode: 'locked_door',
      safeZone: true,
      doorObjectId: doorApt201Id,
      exitDoors: {
        'south': doorApt201Id,
        'out': doorApt201Id,
        'hallway': doorApt201Id,
      },
      objects: [doorApt201],
      occupantIds: [],
    );

    const apt202Room = WorldRoom(
      id: apt202RoomId,
      sectorId: 'sector_7g',
      title: 'Sector 7G · Apartment 202 (Rain Loft)',
      description:
          'A narrow loft lit by amber sodium vapor leaking through wired glass. Exposed conduit runs along the ceiling toward a bolted steel door facing the hallway.',
      exits: {
        'north': aptHallwayRoomId,
        'out': aptHallwayRoomId,
        'hallway': aptHallwayRoomId,
      },
      accessMode: 'locked_door',
      safeZone: true,
      doorObjectId: doorApt202Id,
      exitDoors: {
        'north': doorApt202Id,
        'out': doorApt202Id,
        'hallway': doorApt202Id,
      },
      objects: [doorApt202],
      occupantIds: [],
    );

    final ownerEntity = WorldEntity(
      id: ownerEntityId,
      ownerId: ownerUserId,
      handle: ownerHandle,
      bio: 'Leaseholder of the East Dock Warehouse in Sector 7G.',
      role: EntityRole.player,
      condition: EntityCondition.alive,
      currentRoomId: warehouseRoomId,
      gridPos: const GridCoordinate(2, 2),
      kenneyCharacterId: 'char_player_runner',
      str: 12,
      dex: 14,
      con: 12,
      maxHp: 36,
      currentHp: 36,
      credits: 320,
      factionId: 'east_dock_crew',
      inventory: const [
        InventoryItem(
          id: 'item_flechette_smg',
          name: 'Compact Flechette SMG',
          quantity: 1,
          kenneyAssetId: 'weapon_smg_blaster',
        ),
      ],
    );

    const hiredThug = WorldEntity(
      id: hiredThugId,
      ownerId: 'crew_7g_npc',
      handle: 'Razor (Dock Gang Enforcer)',
      bio: 'Hired muscle guarding the Sector 7G warehouse grenade stash and pushing his synth-punk mixtape.',
      role: EntityRole.hiredThug,
      condition: EntityCondition.alive,
      currentRoomId: warehouseRoomId,
      gridPos: GridCoordinate(4, 3),
      kenneyCharacterId: 'char_hired_thug',
      str: 13,
      dex: 11,
      con: 12,
      maxHp: 28,
      currentHp: 28,
      credits: 95,
      factionId: 'east_dock_crew',
      mixtapeTitle: 'CHROME RUST VOL. 4 — EAST DOCK SESSIONS',
      mixtapeUrl: 'https://bqopd.com/audio/chrome-rust-vol4',
      dialogue:
          '"Fifty creds a frag, choom. Or press play on the tape before you catch lead."',
      inventory: [
        InventoryItem(
          id: 'item_smg_thug',
          name: 'Sawed-Off Flechette Piece',
          quantity: 1,
          kenneyAssetId: 'weapon_smg_blaster',
        ),
      ],
    );

    // Core contextual actions shared by the Warehouse Turn Page & 1-Page Gang Drama Ad
    const warehouseActions = <TerminalPageAction>[
      TerminalPageAction(
        id: 'buy_grenades',
        label: 'Buy hand grenades from gang member (50c)',
        type: TerminalActionType.buyItem,
        commandEquivalent: 'buy grenade',
        targetEntityId: hiredThugId,
        targetPropId: grenadeCrateId,
        costCredits: 50,
      ),
      TerminalPageAction(
        id: 'listen_mixtape',
        label: "Listen to gang member's mixtape",
        type: TerminalActionType.playMedia,
        commandEquivalent: 'listen mixtape',
        targetEntityId: hiredThugId,
        targetPropId: boomboxPropId,
      ),
      TerminalPageAction(
        id: 'kill_gang_member',
        label: 'Kill gang member',
        type: TerminalActionType.attackActor,
        commandEquivalent: 'kill razor',
        targetEntityId: hiredThugId,
      ),
      TerminalPageAction(
        id: 'unlock_dead_drop',
        label: 'Unlock Dead-Drop Locker #42 (4-Digit Code)',
        type: TerminalActionType.unlockCode,
        commandEquivalent: 'unlock locker',
        targetPropId: lockerPropId,
      ),
      TerminalPageAction(
        id: 'scan_tabletop_ar',
        label: 'Launch Smartphone WebAR Tabletop Grid',
        type: TerminalActionType.scanArTabletop,
        commandEquivalent: 'look',
      ),
    ];

    final gangAdEncounter = PageEncounter(
      imageId: gangDramaAdPageId,
      shortCode: '7GAD01',
      templateId: 'terminal_drama_ad',
      roomId: warehouseRoomId,
      ownerUserId: ownerUserId,
      isPublic: true, // Ads packed into other readers' zines are immediately live!
      title: 'SECTOR 7G SURPLUS: FRAG GRENADES & CHROME RUST MIXTAPE',
      subtitle: 'East Dock Warehouse · Ask for RAZOR · No Corp Badges',
      featuredEntityIds: const [hiredThugId],
      featuredPropIds: const [grenadeCrateId, boomboxPropId],
      actions: warehouseActions,
      createdWeekId: weekId,
    );

    final gridMapEncounter = PageEncounter(
      imageId: warehouseGridPageId,
      shortCode: '7GWH01',
      templateId: 'terminal_grid_map',
      roomId: warehouseRoomId,
      ownerUserId: ownerUserId,
      isPublic: false, // Private mailed turn until owner flips fanzine public!
      title: 'EAST DOCK WAREHOUSE · OVERHEAD TACTICAL GRID',
      subtitle: '8x10 Kenney Blueprint · Positional WebAR Anchor QR-7G-WH01',
      featuredEntityIds: const [ownerEntityId, hiredThugId],
      featuredPropIds: const [grenadeCrateId, boomboxPropId, lockerPropId],
      actions: warehouseActions,
      createdWeekId: weekId,
    );

    final dossierEncounter = PageEncounter(
      imageId: ownerDossierPageId,
      shortCode: '7GDS01',
      templateId: 'terminal_dossier',
      roomId: warehouseRoomId,
      ownerUserId: ownerUserId,
      isPublic: false,
      title: 'CREW DOSSIER: @$ownerHandle',
      subtitle: 'Weekly Turf Ledger & Next-Turn Orders',
      featuredEntityIds: const [ownerEntityId, hiredThugId],
      actions: const [
        TerminalPageAction(
          id: 'order_reinforce_turf',
          label: 'Submit Weekly Order: Reinforce Warehouse Shutters',
          type: TerminalActionType.submitTurnOrder,
          commandEquivalent: 'order reinforce_shutters',
          payload: {'order': 'reinforce_shutters'},
        ),
        TerminalPageAction(
          id: 'order_restock_grenades',
          label: 'Submit Weekly Order: Restock Surplus Grenade Crate',
          type: TerminalActionType.submitTurnOrder,
          commandEquivalent: 'order restock_grenades',
          payload: {'order': 'restock_grenades'},
        ),
      ],
      createdWeekId: weekId,
    );

    final initialEvents = <WorldEvent>[
      WorldEvent(
        id: 'evt_seed_1',
        timestamp: now,
        weekId: weekId,
        roomId: warehouseRoomId,
        sourcePageId: warehouseGridPageId,
        actorIds: const [ownerEntityId, hiredThugId],
        verb: 'lease_warehouse',
        isHeadlineWorthy: true,
        headline:
            'EAST DOCK WAREHOUSE LEASED BY @$ownerHandle; SURPLUS ORDNANCE MOVED IN',
        narrative:
            '@$ownerHandle secured the Sector 7G East Dock Warehouse and stationed hired enforcer Razor beside 6 crates of M99 frag grenades.',
      ),
    ];

    return WorldStateSnapshot(
      worldId: 'terminal_canonical_prime',
      currentWeekId: weekId,
      tick: 1,
      rooms: {
        warehouseRoomId: warehouseRoom,
        alleyRoomId: alleyRoom,
        cubeLobbyRoomId: cubeLobbyRoom,
        aptHallwayRoomId: aptHallwayRoom,
        apt201RoomId: apt201Room,
        apt202RoomId: apt202Room,
      },
      entities: {
        ownerEntityId: ownerEntity,
        hiredThugId: hiredThug,
      },
      encounters: {
        gangDramaAdPageId: gangAdEncounter,
        warehouseGridPageId: gridMapEncounter,
        ownerDossierPageId: dossierEncounter,
      },
      events: initialEvents,
    );
  }

  /// Ensures a reader/visitor interacting via the `terminal` button or QR scan
  /// has a canonical [WorldEntity] in [state] if they aren't registered yet.
  static WorldStateSnapshot ensureActorEntity(
    WorldStateSnapshot state, {
    required String actorEntityId,
    required String ownerUserId,
    required String handle,
    String roomId = warehouseRoomId,
  }) {
    if (state.entities.containsKey(actorEntityId)) return state;

    final actor = WorldEntity(
      id: actorEntityId,
      ownerId: ownerUserId,
      handle: handle,
      bio: 'Street correspondent jacked into Sector 7G.',
      role: EntityRole.player,
      currentRoomId: roomId,
      gridPos: const GridCoordinate(3, 8),
      kenneyCharacterId: 'char_player_runner',
      str: 11,
      dex: 12,
      con: 11,
      maxHp: 30,
      currentHp: 30,
      credits: 200,
    );

    final updatedEntities = Map<String, WorldEntity>.from(state.entities)
      ..[actorEntityId] = actor;
    final updatedRooms = Map<String, WorldRoom>.from(state.rooms);
    final room = updatedRooms[roomId];
    if (room != null && !room.occupantIds.contains(actorEntityId)) {
      updatedRooms[roomId] = room.copyWith(
        occupantIds: [...room.occupantIds, actorEntityId],
      );
    }

    return state.copyWith(entities: updatedEntities, rooms: updatedRooms);
  }

  // ===========================================================================
  // 2. CONTEXTUAL `terminal` SOCIAL BUTTON PAGE ACTIONS (2026 -> 2099 EVERGREEN)
  // ===========================================================================

  /// Executes a contextual [actionId] bound to fanzine page [imageId] (or [shortCode]).
  static TerminalEngineResult executePageAction({
    required WorldStateSnapshot state,
    required String imageId,
    required String actorEntityId,
    required String actionId,
    String? inputCode,
    math.Random? rng,
    DateTime? timestamp,
  }) {
    final encounter = _findEncounter(state, imageId);
    if (encounter == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          'No canonical terminal node bound to page "$imageId".',
        ],
      );
    }

    final actor = state.entities[actorEntityId];
    if (actor == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Persona "$actorEntityId" not found in canonical world.'],
      );
    }

    TerminalPageAction? action;
    for (final a in encounter.actions) {
      if (a.id == actionId) {
        action = a;
        break;
      }
    }
    if (action == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Action "$actionId" is not available on ${encounter.title}.'],
      );
    }

    final now = timestamp ?? DateTime.now().toUtc();
    final rand = rng ?? math.Random();

    switch (action.type) {
      case TerminalActionType.buyItem:
        return _resolveBuyFromCrate(
          state: state,
          actor: actor,
          roomId: encounter.roomId,
          propId: action.targetPropId ?? grenadeCrateId,
          vendorEntityId: action.targetEntityId,
          sourcePageId: encounter.imageId,
          now: now,
        );

      case TerminalActionType.playMedia:
        return _resolveListenMixtape(
          state: state,
          actor: actor,
          roomId: encounter.roomId,
          propId: action.targetPropId ?? boomboxPropId,
          vendorEntityId: action.targetEntityId,
          sourcePageId: encounter.imageId,
          now: now,
        );

      case TerminalActionType.attackActor:
        return _resolveAttackEntity(
          state: state,
          attacker: actor,
          roomId: encounter.roomId,
          targetEntityId: action.targetEntityId ?? hiredThugId,
          sourcePageId: encounter.imageId,
          rand: rand,
          now: now,
        );

      case TerminalActionType.unlockCode:
        return _resolveUnlockProp(
          state: state,
          actor: actor,
          roomId: encounter.roomId,
          propId: action.targetPropId ?? lockerPropId,
          code: inputCode ?? '',
          sourcePageId: encounter.imageId,
          now: now,
        );

      case TerminalActionType.submitTurnOrder:
        final orderCode =
            action.payload['order']?.toString() ?? action.commandEquivalent;
        final updatedActor = actor.copyWith(pendingWeeklyOrder: orderCode);
        final updatedEntities = Map<String, WorldEntity>.from(state.entities)
          ..[actor.id] = updatedActor;
        final evt = WorldEvent(
          id: 'evt_${state.tick + 1}',
          timestamp: now,
          weekId: state.currentWeekId,
          roomId: encounter.roomId,
          sourcePageId: encounter.imageId,
          actorIds: [actor.id],
          verb: 'submit_turn_order',
          narrative:
              '${actor.handle} queued weekly turn order "$orderCode" for ${state.currentWeekId}.',
        );
        return TerminalEngineResult(
          state: state.copyWith(
            tick: state.tick + 1,
            entities: updatedEntities,
            events: [...state.events, evt],
          ),
          outputLines: [
            '[TURN ORDER LOCKED] Queued "$orderCode" for next print run (${state.currentWeekId}).',
          ],
          emittedEvents: [evt],
        );

      case TerminalActionType.scanArTabletop:
        return startTabletopArSession(
          state: state,
          anchorPageId: encounter.imageId,
          hostUserId: actor.ownerId,
          sessionId: 'ar_${encounter.shortCode.toLowerCase()}',
        );
    }
  }

  // ===========================================================================
  // 3. SMARTPHONE WEBAR TABLETOP ("1 POSITIONAL ANCHOR + UP TO 5 SCAN-ONCE QR")
  // ===========================================================================

  /// Starts or refreshes a Smartphone WebAR Tabletop session anchored to a single
  /// Overhead Grid Map page laid flat on the table.
  static TerminalEngineResult startTabletopArSession({
    required WorldStateSnapshot state,
    required String anchorPageId,
    required String hostUserId,
    String? sessionId,
  }) {
    final encounter = _findEncounter(state, anchorPageId);
    final String roomId = encounter?.roomId ?? warehouseRoomId;
    final room = state.rooms[roomId];
    if (room == null || room.gridSpec == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          'Page "$anchorPageId" does not have an OverheadGridSpec for positional WebAR.',
        ],
      );
    }

    final resolvedSessionId = sessionId ?? 'ar_${room.id}';
    final unitPositions = <String, GridCoordinate>{};
    for (final occId in room.occupantIds) {
      final ent = state.entities[occId];
      if (ent != null && ent.gridPos != null) {
        unitPositions[ent.id] = ent.gridPos!;
      }
    }

    final arSession = TabletopArSession(
      sessionId: resolvedSessionId,
      anchorPageId: encounter?.imageId ?? anchorPageId,
      roomId: room.id,
      hostUserId: hostUserId,
      unitPositions: unitPositions,
    );

    final updatedSessions =
        Map<String, TabletopArSession>.from(state.arSessions)
          ..[resolvedSessionId] = arSession;

    return TerminalEngineResult(
      state: state.copyWith(
        tick: state.tick + 1,
        arSessions: updatedSessions,
      ),
      outputLines: [
        '[WEBAR ANCHOR LOCKED] Tracking ${room.title} (${room.gridSpec!.width}x${room.gridSpec!.height} grid, marker ${room.gridSpec!.anchorMarkerId}).',
        'Scan up to ${TabletopArSession.maxScannedParticipants} player/page QR codes once to assemble your tabletop scenario.',
      ],
    );
  }

  /// Scans a secondary player/character/ad QR code **once** into [sessionId]
  /// ("learning about them" and spawning them onto the grid without multi-QR pose tracking).
  static TerminalEngineResult ingestQrIntoArSession({
    required WorldStateSnapshot state,
    required String sessionId,
    required String scannedQrCode,
    String? fallbackEntityHandle,
  }) {
    final session = state.arSessions[sessionId];
    if (session == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['WebAR session "$sessionId" not found.'],
      );
    }

    final cleanCode = scannedQrCode.trim();
    if (session.ingestedQrCodes.contains(cleanCode)) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['QR "$cleanCode" is already active in this tabletop scenario.'],
      );
    }

    if (!session.canIngestMore) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          'Tabletop roster full (maximum ${TabletopArSession.maxScannedParticipants} scan-once QR participants reached alongside the 1 tracked anchor).',
        ],
      );
    }

    final room = state.rooms[session.roomId];
    final grid = room?.gridSpec;
    if (room == null || grid == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Anchor room grid missing for WebAR session.'],
      );
    }

    // Resolve QR code -> either an existing entity, a PageEncounter's featured entity, or a new guest runner
    WorldStateSnapshot workingState = state;
    String? resolvedEntityId;

    if (workingState.entities.containsKey(cleanCode)) {
      resolvedEntityId = cleanCode;
    } else {
      final pageEnc = _findEncounter(workingState, cleanCode);
      if (pageEnc != null && pageEnc.featuredEntityIds.isNotEmpty) {
        resolvedEntityId = pageEnc.featuredEntityIds.first;
      } else {
        resolvedEntityId = 'qr_runner_${cleanCode.toLowerCase()}';
        workingState = ensureActorEntity(
          workingState,
          actorEntityId: resolvedEntityId,
          ownerUserId: 'owner_$cleanCode',
          handle: fallbackEntityHandle ?? 'Runner[$cleanCode]',
          roomId: room.id,
        );
      }
    }

    // Pick first unoccupied walkable visitor spawn tile
    final occupied = session.unitPositions.values.toSet();
    GridCoordinate spawnCoord = const GridCoordinate(3, 8);
    for (final candidate in grid.visitorSpawnPoints) {
      if (grid.isWalkable(candidate) && !occupied.contains(candidate)) {
        spawnCoord = candidate;
        break;
      }
    }

    final entity = workingState.entities[resolvedEntityId]!;
    final movedEntity = entity.copyWith(
      currentRoomId: room.id,
      gridPos: spawnCoord,
    );

    final updatedEntities = Map<String, WorldEntity>.from(workingState.entities)
      ..[entity.id] = movedEntity;

    final updatedRooms = Map<String, WorldRoom>.from(workingState.rooms);
    if (!room.occupantIds.contains(entity.id)) {
      updatedRooms[room.id] = room.copyWith(
        occupantIds: [...room.occupantIds, entity.id],
      );
    }

    final updatedPositions =
        Map<String, GridCoordinate>.from(session.unitPositions)
          ..[entity.id] = spawnCoord;

    final updatedSession = session.copyWith(
      ingestedQrCodes: [...session.ingestedQrCodes, cleanCode],
      ingestedEntityIds: [...session.ingestedEntityIds, entity.id],
      unitPositions: updatedPositions,
    );

    final updatedSessions =
        Map<String, TabletopArSession>.from(workingState.arSessions)
          ..[sessionId] = updatedSession;

    return TerminalEngineResult(
      state: workingState.copyWith(
        tick: workingState.tick + 1,
        entities: updatedEntities,
        rooms: updatedRooms,
        arSessions: updatedSessions,
      ),
      outputLines: [
        '[QR INGESTED ${updatedSession.ingestedQrCodes.length}/${TabletopArSession.maxScannedParticipants}] Loaded ${movedEntity.handle} (${movedEntity.kenneyCharacterId}) onto grid tile $spawnCoord.',
      ],
    );
  }

  /// Moves a unit across the tactical [OverheadGridSpec] during a WebAR tabletop turn,
  /// updating both the AR session overlay and the canonical [WorldEntity.gridPos].
  static TerminalEngineResult moveTabletopUnit({
    required WorldStateSnapshot state,
    required String sessionId,
    required String entityId,
    required GridCoordinate targetCoord,
  }) {
    final session = state.arSessions[sessionId];
    if (session == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['WebAR session "$sessionId" not found.'],
      );
    }
    final room = state.rooms[session.roomId];
    final grid = room?.gridSpec;
    final entity = state.entities[entityId];
    if (room == null || grid == null || entity == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Invalid room grid or entity for tabletop move.'],
      );
    }
    if (!entity.isAlive) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['${entity.handle} is incapacitated and cannot move.'],
      );
    }
    if (!grid.isWalkable(targetCoord)) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          'Tile $targetCoord is blocked by walls or warehouse cover.',
        ],
      );
    }

    final updatedEntity = entity.copyWith(gridPos: targetCoord);
    final updatedEntities = Map<String, WorldEntity>.from(state.entities)
      ..[entityId] = updatedEntity;
    final updatedPositions =
        Map<String, GridCoordinate>.from(session.unitPositions)
          ..[entityId] = targetCoord;
    final updatedSessions =
        Map<String, TabletopArSession>.from(state.arSessions)
          ..[sessionId] = session.copyWith(unitPositions: updatedPositions);

    return TerminalEngineResult(
      state: state.copyWith(
        tick: state.tick + 1,
        entities: updatedEntities,
        arSessions: updatedSessions,
      ),
      outputLines: [
        '${entity.handle} moved to grid tile $targetCoord.',
      ],
    );
  }

  // ===========================================================================
  // 4. REAL-TIME MOO / SSH TEXT COMMAND ROUTER
  // ===========================================================================

  /// Processes a real-time text command (`look`, `examine`, `go`, `buy`, `listen`,
  /// `kill`, `unlock`, `say`, `inventory`, `status`, `help`) against [state].
  static TerminalEngineResult executeCommand({
    required WorldStateSnapshot state,
    required String actorEntityId,
    required String rawCommand,
    math.Random? rng,
    DateTime? timestamp,
  }) {
    final actor = state.entities[actorEntityId];
    if (actor == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Unknown persona "$actorEntityId".'],
      );
    }

    final room = state.rooms[actor.currentRoomId];
    if (room == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Current room "${actor.currentRoomId}" is offline.'],
      );
    }

    final trimmed = rawCommand.trim();
    if (trimmed.isEmpty) {
      return TerminalEngineResult(state: state, outputLines: const []);
    }

    final parts = trimmed.split(RegExp(r'\s+'));
    final verb = parts.first.toLowerCase();
    final rest = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    final now = timestamp ?? DateTime.now().toUtc();
    final rand = rng ?? math.Random();

    switch (verb) {
      case 'look':
      case 'l':
        return TerminalEngineResult(
          state: state,
          outputLines: _describeRoom(state, room, viewerId: actor.id),
        );

      case 'examine':
      case 'x':
      case 'inspect':
        return TerminalEngineResult(
          state: state,
          outputLines: _examineTarget(state, room, rest),
        );

      case 'go':
      case 'move':
      case 'walk':
      case 'north':
      case 'south':
      case 'east':
      case 'west':
      case 'in':
      case 'out':
        final rawDir = (verb == 'go' || verb == 'move' || verb == 'walk')
            ? rest
            : verb;
        final steps = parseMoveSteps(rawDir);
        if (steps.length <= 1) {
          return _moveBetweenRooms(
            state: state,
            actor: actor,
            currentRoom: room,
            direction: steps.isEmpty ? '' : steps.first,
            now: now,
          );
        }
        var currentState = state;
        var currentActor = actor;
        var currentRoom = room;
        final completed = <String>[];
        final allEvents = <WorldEvent>[];
        String? stopReason;
        for (final step in steps) {
          final res = _moveBetweenRooms(
            state: currentState,
            actor: currentActor,
            currentRoom: currentRoom,
            direction: step,
            now: now,
          );
          final moved = res.state.entities[actor.id]?.currentRoomId !=
              currentRoom.id;
          if (!moved) {
            stopReason = res.outputLines.isNotEmpty
                ? res.outputLines.first
                : 'Stopped at "$step".';
            break;
          }
          currentState = res.state;
          currentActor = currentState.entities[actor.id] ?? currentActor;
          currentRoom = currentState.rooms[currentActor.currentRoomId] ??
              currentRoom;
          completed.add(step);
          allEvents.addAll(res.emittedEvents);
        }
        final lines = <String>[
          if (completed.isNotEmpty)
            'Walked ${completed.length} step${completed.length == 1 ? "" : "s"} (${completed.join(" → ")}).',
          if (stopReason != null) stopReason,
          if (completed.isNotEmpty)
            ..._describeRoom(currentState, currentRoom, viewerId: actor.id),
        ];
        return TerminalEngineResult(
          state: currentState,
          outputLines: lines,
          emittedEvents: allEvents,
        );

      case 'buy':
      case 'purchase':
        MooObject? targetProp;
        for (final p in room.objects) {
          if (p.verbs.contains('buy') &&
              (rest.isEmpty || p.matchesTarget(rest))) {
            targetProp = p;
            break;
          }
        }
        if (targetProp == null) {
          return TerminalEngineResult(
            state: state,
            outputLines: ['Nothing matching "$rest" is for sale here.'],
          );
        }
        return _resolveBuyFromCrate(
          state: state,
          actor: actor,
          roomId: room.id,
          propId: targetProp.id,
          vendorEntityId: hiredThugId,
          sourcePageId: null,
          now: now,
        );

      case 'listen':
      case 'play':
        MooObject? targetProp;
        for (final p in room.objects) {
          if (p.verbs.contains('listen') &&
              (rest.isEmpty || p.matchesTarget(rest))) {
            targetProp = p;
            break;
          }
        }
        if (targetProp == null) {
          return TerminalEngineResult(
            state: state,
            outputLines: ['No audio deck or mixtape playing here.'],
          );
        }
        return _resolveListenMixtape(
          state: state,
          actor: actor,
          roomId: room.id,
          propId: targetProp.id,
          vendorEntityId: hiredThugId,
          sourcePageId: null,
          now: now,
        );

      case 'kill':
      case 'attack':
      case 'k':
      case 'fight':
        WorldEntity? target;
        for (final occId in room.occupantIds) {
          if (occId == actor.id) continue;
          final candidate = state.entities[occId];
          if (candidate != null &&
              (rest.isEmpty ||
                  candidate.handle.toLowerCase().contains(rest.toLowerCase()) ||
                  candidate.id.toLowerCase().contains(rest.toLowerCase()))) {
            target = candidate;
            break;
          }
        }
        if (target == null) {
          return TerminalEngineResult(
            state: state,
            outputLines: ['No target matching "$rest" in ${room.title}.'],
          );
        }
        return _resolveAttackEntity(
          state: state,
          attacker: actor,
          roomId: room.id,
          targetEntityId: target.id,
          sourcePageId: null,
          rand: rand,
          now: now,
        );

      case 'unlock':
        final unlockTokens = rest.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
        final code = unlockTokens.isNotEmpty ? unlockTokens.last : '';
        MooObject? lockProp;
        for (final p in room.objects) {
          if (p.verbs.contains('unlock')) {
            lockProp = p;
            break;
          }
        }
        if (lockProp == null) {
          return TerminalEngineResult(
            state: state,
            outputLines: ['Nothing locked here requires a keypad code.'],
          );
        }
        return _resolveUnlockProp(
          state: state,
          actor: actor,
          roomId: room.id,
          propId: lockProp.id,
          code: code,
          sourcePageId: null,
          now: now,
        );

      case 'say':
        if (rest.isEmpty) {
          return TerminalEngineResult(
            state: state,
            outputLines: ['Say what?'],
          );
        }
        final evt = WorldEvent(
          id: 'evt_${state.tick + 1}',
          timestamp: now,
          weekId: state.currentWeekId,
          roomId: room.id,
          actorIds: [actor.id],
          verb: 'say',
          narrative: '${actor.handle} says: "$rest"',
        );
        return TerminalEngineResult(
          state: state.copyWith(
            tick: state.tick + 1,
            events: [...state.events, evt],
          ),
          outputLines: ['You say: "$rest"'],
          emittedEvents: [evt],
        );

      case 'inventory':
      case 'inv':
      case 'i':
        final items = actor.inventory.isEmpty
            ? '  (empty)'
            : actor.inventory
                .map((it) => '  • ${it.name} x${it.quantity}')
                .join('\n');
        return TerminalEngineResult(
          state: state,
          outputLines: [
            'INVENTORY // ${actor.handle} (${actor.credits}c):',
            items,
          ],
        );

      case 'status':
      case 'stat':
        return TerminalEngineResult(
          state: state,
          outputLines: [
            'PERSONA: ${actor.handle} [${actor.condition.name.toUpperCase()}]',
            'HP: ${actor.currentHp}/${actor.maxHp} | STR:${actor.str} DEX:${actor.dex} CON:${actor.con} | CREDITS: ${actor.credits}c',
            'ROOM: ${room.title} @ ${actor.gridPos ?? "unplaced"}',
          ],
        );

      case 'map':
        return TerminalEngineResult(
          state: state,
          outputLines: [CityGridMap.createSector7GSeed().renderAscii()],
        );

      case 'help':
      case '?':
        if (rest.trim().toLowerCase() == 'map') {
          return TerminalEngineResult(
            state: state,
            outputLines: [CityGridMap.createSector7GSeed().renderAscii()],
          );
        }
        return TerminalEngineResult(
          state: state,
          outputLines: const [
            'TERMINAL // CONSOLE COMMAND REFERENCE:',
            '  say <msg> ("<msg>)    - Speak live to everyone in the room',
            '  emote <msg> (:<msg>)  - Perform an action emote for the room',
            '  who [day|week|tags]   - Activity timeline (default: day) or @tags',
            '  @tag <text>           - Set your public tag shown in "who tags"',
            '  map (help map)        - View the Sector 7G 5x5 city grid & legend',
            '  look (l)              - Inspect current room, exits, props & people',
            '  go <dir...> (n/s/e/w) - Move 1+ steps (e.g. go s s e n, out, in)',
            '  examine <target> (x)  - Inspect a prop (crate, boombox, locker) or actor',
            '  buy grenade           - Buy contraband from an active room crate/vendor',
            '  listen                - Play the room boombox mixtape',
            '  unlock locker <code>  - Enter a 4-digit cipher code from a fanzine page',
            '  kill <target>              - Ambush an actor in the room',
            '  inventory (i) / status     - Check gear, HP, and credits',
            'MOO OBJECT BUILDER:',
            '  @parents                   - List parent prototypes & editable slots',
            '  @clone <parent> as <name>  - Create a child object in this room',
            '  @messages <obj> (@msgs)    - View inherited, custom & locked msgs',
            '  @setmsg <obj> <key>=<text> - Customize an allowed message slot',
            '  @clearmsg <obj> <key>      - Revert a slot back to its parent',
            '  @describe <obj>=<text>     - Set an owned object description',
            '  @rename <obj>=<new name>   - Rename an owned child object',
            '  @note <title>=<text>       - Quick-create a readable note in this room',
            '  @destroy <obj>             - Remove an owned child object',
            '  exits                      - List exits from this room',
            '  unlock <target> <code>     - Unlock a locker or door with a keypad/key',
            '  lock <door>                - Bolt a door you own or hold a key for',
            '  knock <door>               - Knock on a door (heard on both sides)',
            '  open / close <door>        - Open or shut an unlocked door',
            '  rent cube / enter cube     - Rent or enter your private solo Cube Hotel pod (25c)',
            '  checkout                   - Release your sleeper cube & return to lobby',
            '  read <note>                - Read a note/dead-drop in the room',
          ],
        );

      default:
        return TerminalEngineResult(
          state: state,
          outputLines: [
            'Unknown command "$verb". Type "help" for available commands.',
          ],
        );
    }
  }

  // ===========================================================================
  // 4B. LIVE MULTIPLAYER CONSOLE PARSING & MUD-STYLE FORMATTING (PHASE 1)
  // ===========================================================================

  /// Splits and expands a movement sequence such as `'s s s e e n'` into
  /// canonical direction verbs (`['south', 'south', 'south', 'east', 'east', 'north']`).
  /// Caps length at [maxSteps] to guard against runaway speedwalk strings.
  static List<String> parseMoveSteps(String rawArg, {int maxSteps = 50}) {
    final trimmed = rawArg.trim();
    if (trimmed.isEmpty) return const [];
    final tokens = trimmed.split(RegExp(r'\s+'));
    final steps = <String>[];
    for (final raw in tokens) {
      if (raw.isEmpty) continue;
      if (steps.length >= maxSteps) break;
      final t = raw.toLowerCase();
      switch (t) {
        case 'n':
          steps.add('north');
        case 's':
          steps.add('south');
        case 'e':
          steps.add('east');
        case 'w':
          steps.add('west');
        case 'exit':
          steps.add('out');
        default:
          steps.add(t);
      }
    }
    return steps;
  }

  /// Expands classic MUD/MOO shorthands (`"hi` → `say hi`, `:waves` → `emote waves`,
  /// `n` → `go north`, etc.) into a canonical `(verb, arg)` pair.
  static ({String verb, String arg}) parseConsoleCommand(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return (verb: '', arg: '');

    if (trimmed.startsWith('"') || trimmed.startsWith("'")) {
      return (verb: 'say', arg: trimmed.substring(1).trim());
    }
    if (trimmed.startsWith(':')) {
      return (verb: 'emote', arg: trimmed.substring(1).trim());
    }

    final parts = trimmed.split(RegExp(r'\s+'));
    final first = parts.first.toLowerCase();
    final rest = parts.length > 1 ? parts.sublist(1).join(' ').trim() : '';

    switch (first) {
      case 'l':
      case 'look':
        return (verb: 'look', arg: rest);
      case 'w':
        return rest.isEmpty
            ? (verb: 'go', arg: 'west')
            : (verb: first, arg: rest);
      case 'n':
        return (verb: 'go', arg: 'north');
      case 's':
        return (verb: 'go', arg: 'south');
      case 'e':
        return (verb: 'go', arg: 'east');
      case 'north':
      case 'south':
      case 'east':
      case 'west':
      case 'in':
      case 'out':
        return (verb: 'go', arg: first);
      case 'exit':
        return (verb: 'go', arg: 'out');
      case 'go':
      case 'move':
      case 'walk':
        return (verb: 'go', arg: rest.toLowerCase());
      case 'say':
        return (verb: 'say', arg: rest);
      case 'emote':
      case 'me':
        return (verb: 'emote', arg: rest);
      case 'who':
      case 'users':
      case 'players':
        return (verb: 'who', arg: rest.toLowerCase());
      case '@tag':
        return (verb: '@tag', arg: rest);
      case 'x':
      case 'examine':
      case 'inspect':
        return (verb: 'examine', arg: rest);
      case 'read':
        return (verb: 'read', arg: rest);
      case '@parents':
      case '@protos':
        return (verb: '@parents', arg: '');
      case '@clone':
      case '@create':
        return (verb: '@clone', arg: rest);
      case '@messages':
      case '@msgs':
        return (verb: '@messages', arg: rest);
      case '@setmsg':
      case '@msg':
        return (verb: '@setmsg', arg: rest);
      case '@clearmsg':
        return (verb: '@clearmsg', arg: rest);
      case '@describe':
      case '@desc':
        return (verb: '@describe', arg: rest);
      case '@rename':
        return (verb: '@rename', arg: rest);
      case '@note':
      case '@graffiti':
        return (verb: '@note', arg: rest);
      case '@destroy':
      case '@recycle':
        return (verb: '@destroy', arg: rest);
      case 'exits':
        return (verb: 'exits', arg: '');
      case 'lock':
      case 'unlock':
      case 'knock':
      case 'open':
      case 'close':
        return (verb: first, arg: rest);
      case 'rent':
        return (verb: 'rent_cube', arg: rest);
      case 'cube':
        return (verb: 'enter_cube', arg: '');
      case 'enter':
        if (rest.toLowerCase().contains('cube')) {
          return (verb: 'enter_cube', arg: '');
        }
        return (verb: 'go', arg: rest.toLowerCase());
      case 'checkout':
        return (verb: 'checkout_cube', arg: '');
      case 'check':
        if (rest.toLowerCase() == 'out') {
          return (verb: 'checkout_cube', arg: '');
        }
        return (verb: first, arg: rest);
      case 'map':
        return (verb: 'map', arg: rest.toLowerCase());
      case 'help':
      case '?':
        return (verb: 'help', arg: rest.toLowerCase());
      default:
        return (verb: first, arg: rest);
    }
  }

  /// Formats a [RoomChatEvent] as a classic MUD/MOO line for [viewerId].
  static String formatRoomChatEvent(
    RoomChatEvent event, {
    required String viewerId,
  }) {
    final isSelf = event.actorId == viewerId;
    final name = event.actorHandle;
    switch (event.verb) {
      case 'say':
        return isSelf
            ? 'You say, "${event.text}"'
            : '$name says, "${event.text}"';
      case 'emote':
        return '$name ${event.text}';
      case 'arrive':
        final dir = event.direction;
        if (dir != null && dir.isNotEmpty) {
          return '$name arrives from $dir.';
        }
        return '$name arrives.';
      case 'leave':
        final dir = event.direction;
        if (dir != null && dir.isNotEmpty) {
          return '$name leaves $dir.';
        }
        return '$name leaves.';
      default:
        return event.text.isNotEmpty ? event.text : '$name: ${event.verb}';
    }
  }

  /// Resolves the opposite compass/door direction for arrival narrative messages.
  /// E.g. walking `south` enters the destination room from `the north`.
  static String oppositeDirection(String direction) {
    switch (direction.toLowerCase()) {
      case 'north':
      case 'n':
        return 'the south';
      case 'south':
      case 's':
        return 'the north';
      case 'east':
      case 'e':
        return 'the west';
      case 'west':
      case 'w':
        return 'the east';
      case 'in':
        return 'outside';
      case 'out':
        return 'inside';
      default:
        return '';
    }
  }

  /// Formats a live room description including exits, props, live MOO objects,
  /// NPCs, and currently online players.
  static List<String> describeLiveRoom({
    required WorldRoom room,
    required List<RoomPresence> onlinePlayers,
    required String viewerId,
    Map<String, WorldEntity> entities = const {},
    List<MooObject> liveObjects = const [],
  }) {
    final lines = <String>[
      '== ${room.title.toUpperCase()} ==',
      room.description,
    ];
    final exits = room.exits.keys.toList();
    lines.add(
      exits.isEmpty
          ? 'Exits: none'
          : 'Exits: ${exits.join(', ')}',
    );
    final combinedNames = <String>[
      ...room.objects.map((o) => o.name),
      ...liveObjects.where((o) => !o.isPrototype).map((o) => o.name),
    ];
    if (combinedNames.isNotEmpty) {
      lines.add('Here: ${combinedNames.join(', ')}');
    }
    final npcs = room.occupantIds
        .map((id) => entities[id])
        .whereType<WorldEntity>()
        .where((e) =>
            e.role != EntityRole.player && !e.id.startsWith('npc_clone_tpl_'))
        .map((e) => e.isAlive ? e.handle : '${e.handle} [DEAD]')
        .toList();
    if (npcs.isNotEmpty) {
      lines.add('NPCs: ${npcs.join(', ')}');
    }
    final playerNames = onlinePlayers
        .map((p) => p.uid == viewerId ? '${p.handle} (you)' : p.handle)
        .toList();
    if (playerNames.isNotEmpty) {
      lines.add('Online here: ${playerNames.join(', ')}');
    }
    return lines;
  }

  /// Evaluates whether [viewerUid] may move from [origin] via [direction] into
  /// [destination], honoring `reentryBlocked`, `private_owner`, and any locked
  /// `proto_door` referenced by `origin.exitDoors[direction]` or `destination.doorObjectId`.
  static ({bool allowed, String reason, String? blockingDoorId}) canEnterRoom({
    required WorldRoom destination,
    required WorldRoom? origin,
    required String direction,
    required String? viewerUid,
    required Map<String, MooObject> catalog,
  }) {
    if (destination.reentryBlocked) {
      return (
        allowed: false,
        reason: 'That doorway is sealed one-way — you cannot go back inside.',
        blockingDoorId: null,
      );
    }
    if (destination.accessMode == 'private_owner' &&
        (viewerUid == null ||
            viewerUid.isEmpty ||
            (destination.ownerId != null &&
                destination.ownerId!.isNotEmpty &&
                destination.ownerId != viewerUid))) {
      return (
        allowed: false,
        reason: '${destination.title} is private — only the occupant can enter.',
        blockingDoorId: null,
      );
    }
    final dirKey = direction.trim().toLowerCase();
    final doorId = origin?.exitDoors[dirKey] ?? destination.doorObjectId;
    if (doorId != null && doorId.isNotEmpty) {
      final door = catalog[doorId];
      // Guard against stale `exitDoors` entries pointing a door for Room A
      // at a different destination (e.g. after remapping an exit to the street).
      final linkedRoomId = door?.state['linkedRoomId']?.toString() ?? '';
      final doorApplies = linkedRoomId.isEmpty ||
          destination.id == linkedRoomId ||
          origin?.id == linkedRoomId;
      if (door != null && doorApplies && door.state['locked'] == true) {
        return (
          allowed: false,
          reason:
              '${door.name} is locked. Try: unlock ${door.id} <code> or knock ${door.id}.',
          blockingDoorId: door.id,
        );
      }
    }
    return (allowed: true, reason: '', blockingDoorId: null);
  }

  // ===========================================================================
  // 5. WEEKLY GAME TURN COMPILER (FOR `/publisher` 24-PAGE BLUEPRINTS)
  // ===========================================================================

  /// Compiles a player's canonical 4-page weekly `TerminalTurnPacket` plus
  /// spin-off 1-page `terminal_drama_ad` pages for `/publisher`.
  static TerminalTurnPacket compileWeeklyTurnPacket({
    required WorldStateSnapshot state,
    required String userId,
    required String playerName,
    String? weekId,
  }) {
    final effectiveWeek = weekId ?? state.currentWeekId;
    final seededFallback = seedSector7G(weekId: effectiveWeek);
    final room = state.rooms[warehouseRoomId] ??
        state.rooms.values.firstOrNull ??
        seededFallback.rooms[warehouseRoomId]!;
    final thug = state.entities[hiredThugId];
    final crate = room.objects.where((p) => p.id == grenadeCrateId).firstOrNull;
    final boombox = room.objects.where((p) => p.id == boomboxPropId).firstOrNull;

    final int stock = (crate?.state['stock'] as num?)?.toInt() ?? 0;
    final int plays = (boombox?.state['plays'] as num?)?.toInt() ?? 0;
    final String thugStatus = thug == null
        ? 'ABSENT'
        : '${thug.condition.name.toUpperCase()} (${thug.currentHp}/${thug.maxHp} HP)';

    final gridEncounter = state.encounters[warehouseGridPageId] ??
        seededFallback.encounters[warehouseGridPageId]!;
    final dossierEncounter = state.encounters[ownerDossierPageId] ??
        seededFallback.encounters[ownerDossierPageId]!;
    final adEncounter = state.encounters[gangDramaAdPageId] ??
        seededFallback.encounters[gangDramaAdPageId]!;

    // Page 1 (Left/Even Facing): Overhead Tactical Grid Map
    final gridPage = TerminalTurnPageSpec(
      imageId: '${warehouseGridPageId}_$effectiveWeek',
      shortCode: gridEncounter.shortCode,
      templateId: 'terminal_grid_map',
      title: 'SECTOR 7G WAREHOUSE · OVERHEAD GRID',
      sidePreference: 'left',
      hashtags: const ['terminal', 'combat-terminal', 'webar-grid'],
      encounter: gridEncounter,
      previewSvgDataUri: _buildOverheadGridSvgDataUri(
        room: room,
        state: state,
        shortCode: gridEncounter.shortCode,
      ),
      bodyMarkdown:
          '# ${room.title.toUpperCase()}\n'
          '## POSITIONAL WEBAR ANCHOR · QR ${gridEncounter.shortCode}\n\n'
          'Lay this page flat on the table and tap the **terminal** button on your smartphone browser to project Kenney 3D `.glb` room props and scan up to 5 visiting players.\n\n'
          '* **Enforcer Guard (${thug?.handle ?? "Razor"}):** $thugStatus @ ${thug?.gridPos}\n'
          '* **Surplus Grenade Crate:** $stock x M99 Frag Grenades remaining @ (5, 3)\n'
          '* **Chrome Boombox:** $plays street plays logged @ (3, 2)',
    );

    // Page 2 (Right/Odd Facing): Persona & Crew Dossier
    final recentRoomLogs = state.events
        .where((e) => e.roomId == room.id)
        .toList()
        .reversed
        .take(4)
        .map((e) => '* ${e.narrative}')
        .join('\n');

    final dossierPage = TerminalTurnPageSpec(
      imageId: '${ownerDossierPageId}_$effectiveWeek',
      shortCode: dossierEncounter.shortCode,
      templateId: 'terminal_dossier',
      title: 'CREW DOSSIER · ${playerName.toUpperCase()}',
      sidePreference: 'right',
      hashtags: const ['terminal', 'combat-terminal', 'dossier'],
      encounter: dossierEncounter,
      previewSvgDataUri: _buildTerminalCardSvgDataUri(
        badge: 'TERMINAL DOSSIER · QR ${dossierEncounter.shortCode}',
        headline: 'CREW DOSSIER: ${playerName.toUpperCase()}',
        subhead: 'EAST DOCK WAREHOUSE · GUARD: $thugStatus',
        heroAssetId: 'char_player_runner',
        showcaseAssetIds: const [
          'weapon_smg_blaster',
          'prop_crate_grenades',
          'prop_boombox_mixtape',
          'prop_cyberdeck_desk',
        ],
        lines: [
          'GRENADE CRATE STOCK: $stock FRAGS @ 50c',
          'MIXTAPE PLAYS: $plays ("CHROME RUST VOL. 4")',
          'SCAN QR AT ANY FRIEND\'S TABLE TO JOIN SCENARIO',
          'USE TERMINAL BUTTON TO QUEUE NEXT WEEK\'S ORDER',
        ],
      ),
      bodyMarkdown:
          '# CREW DOSSIER: $playerName\n'
          '## TURN LEDGER ($effectiveWeek) · PARTICIPANT QR ${dossierEncounter.shortCode}\n\n'
          'Scan this page once into any host\'s Tabletop WebAR session to drop your persona onto their grid.\n\n'
          '### RECENT TURF ACTIVITY\n'
          '${recentRoomLogs.isEmpty ? "* Quiet night on the East Dock." : recentRoomLogs}\n\n'
          '### NEXT WEEK DOWNTIME ORDERS\n'
          '* `[1]` Reinforce Warehouse Roll-Up Shutters\n'
          '* `[2]` Restock M99 Frag Grenade Crate',
    );

    // Page 3: Canonical Street Screamsheet
    final headlines = state.events
        .where((e) => e.isHeadlineWorthy && (e.headline?.isNotEmpty ?? false))
        .toList()
        .reversed
        .take(3)
        .toList();
    final leadHeadline = headlines.isNotEmpty
        ? headlines.first.headline!
        : 'SECTOR 7G DOCKS TENSE AS CREWS FORTIFY WAREHOUSES';

    final screamsheetEncounter = PageEncounter(
      imageId: 'turn_7g_screamsheet_$effectiveWeek',
      shortCode: '7GNS01',
      templateId: 'terminal_screamsheet',
      roomId: warehouseRoomId,
      ownerUserId: userId,
      isPublic: true,
      title: 'TERMINAL SCREAMSHEET · $effectiveWeek',
      subtitle: leadHeadline,
      createdWeekId: effectiveWeek,
    );

    final screamsheetPage = TerminalTurnPageSpec(
      imageId: screamsheetEncounter.imageId,
      shortCode: screamsheetEncounter.shortCode,
      templateId: 'terminal_screamsheet',
      title: 'SECTOR 7G SCREAMSHEET · $effectiveWeek',
      sidePreference: 'either',
      hashtags: const ['terminal', 'combat-terminal', 'screamsheet'],
      encounter: screamsheetEncounter,
      previewSvgDataUri: _buildTerminalCardSvgDataUri(
        badge: 'STREET SCREAMSHEET · $effectiveWeek',
        headline: leadHeadline,
        subhead: 'CANONICAL SINGLE-WORLD WIRE · ZERO SHARDS',
        heroAssetId: 'prop_traffic_light',
        showcaseAssetIds: const [
          'char_player_runner',
          'char_hired_thug',
          'prop_shipping_container',
          'prop_city_dumpster',
        ],
        lines: state.events.reversed
            .take(4)
            .map((e) => e.narrative)
            .toList(),
      ),
      bodyMarkdown:
          '# TERMINAL, CA SCREAMSHEET\n'
          '## $leadHeadline\n\n'
          '${state.events.reversed.take(5).map((e) => "* ${e.narrative}").join("\n")}',
    );

    // Page 4 & Spin-Off Pool Item: 1-Page Gang Contraband & Mixtape Drama Ad
    final dramaAdPage = TerminalTurnPageSpec(
      imageId: gangDramaAdPageId,
      shortCode: adEncounter.shortCode,
      templateId: 'terminal_drama_ad',
      title: 'SECTOR 7G SURPLUS: GRENADES & MIXTAPE',
      sidePreference: 'either',
      hashtags: const ['terminal', 'combat-terminal', 'contraband'],
      encounter: adEncounter,
      previewSvgDataUri: _buildTerminalCardSvgDataUri(
        badge: '1P TERMINAL DRAMA AD · QR ${adEncounter.shortCode}',
        headline: 'FRAG GRENADES 50c // HEAR THE TAPE',
        subhead: 'EAST DOCK WAREHOUSE · ASK FOR RAZOR ($thugStatus)',
        heroAssetId: 'char_hired_thug',
        showcaseAssetIds: const [
          'prop_crate_grenades',
          'weapon_frag_grenade',
          'prop_boombox_mixtape',
          'prop_dead_drop_locker',
        ],
        lines: [
          '[1] BUY HAND GRENADES FROM GANG MEMBER ($stock LEFT)',
          '[2] LISTEN TO GANG MEMBER\'S MIXTAPE ($plays PLAYS)',
          '[3] KILL GANG MEMBER (HIGH RISK / BOUNTY HEAT)',
          'PRESS THE [TERMINAL] BUTTON BELOW TO INTERACT LIVE',
        ],
      ),
      bodyMarkdown:
          '# SECTOR 7G SURPLUS ORDNANCE & SOUND\n'
          '## EAST DOCK WAREHOUSE · ASK FOR RAZOR\n\n'
          '* **M99 Street Frag Grenades:** 50c each ($stock in crate)\n'
          '* **Bootleg Cassette:** *CHROME RUST VOL. 4* ($plays street plays)\n'
          '* **Guard Status:** $thugStatus\n\n'
          'Tap the **terminal** social button below to buy grenades, play the mixtape, or ambush Razor in the canonical world.',
    );

    return TerminalTurnPacket(
      userId: userId,
      weekId: effectiveWeek,
      turnPages: [
        gridPage,
        dossierPage,
        screamsheetPage,
        dramaAdPage,
      ],
      spinOffDramaAds: [dramaAdPage],
    );
  }

  /// Converts a [TerminalTurnPacket] into [BlueprintCandidateItem] entries ready
  /// for `FanzineBlueprintEngine` slot packing and 1-page Ad gap backfilling.
  static List<BlueprintCandidateItem> toBlueprintCandidates(
    TerminalTurnPacket packet, {
    required String creatorName,
  }) {
    final items = <BlueprintCandidateItem>[];
    for (final p in packet.turnPages) {
      items.add(
        BlueprintCandidateItem(
          id: p.imageId,
          title: p.title,
          creatorName: creatorName,
          creatorId: packet.userId,
          sourceType: BlueprintSlotSource.terminalTurn,
          pageSpan: 1,
          sidePreference: p.sidePreference,
          hashtags: p.hashtags,
          likeCount: 45,
          imageUrl: p.previewSvgDataUri,
          gridUrl: p.previewSvgDataUri,
          listUrl: p.previewSvgDataUri,
          bodyMarkdown: p.bodyMarkdown,
        ),
      );
    }

    // Also expose spin-off drama ads as `sponsorAd` candidates so non-players or
    // 1-page pagination alignment gaps get live playable `terminal` mini-game ads!
    for (final ad in packet.spinOffDramaAds) {
      items.add(
        BlueprintCandidateItem(
          id: '${ad.imageId}_backfill',
          title: ad.title,
          creatorName: 'Sector 7G Classifieds',
          creatorId: packet.userId,
          sourceType: BlueprintSlotSource.sponsorAd,
          pageSpan: 1,
          sidePreference: 'either',
          hashtags: ad.hashtags,
          likeCount: 38,
          imageUrl: ad.previewSvgDataUri,
          gridUrl: ad.previewSvgDataUri,
          listUrl: ad.previewSvgDataUri,
          bodyMarkdown: ad.bodyMarkdown,
        ),
      );
    }
    return items;
  }

  // ===========================================================================
  // INTERNAL RESOLUTION & SVG BLUEPRINT HELPERS
  // ===========================================================================

  /// Looks up a [PageEncounter] by exact `imageId`, weekly suffixed `imageId`,
  /// `_backfill` ad ID, or case-insensitive printed `shortCode` (e.g. `7GAD01`).
  static PageEncounter? findEncounter(WorldStateSnapshot state, String query) =>
      _findEncounter(state, query);

  static PageEncounter? _findEncounter(WorldStateSnapshot state, String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return null;
    if (state.encounters.containsKey(trimmed)) {
      return state.encounters[trimmed];
    }
    final upper = trimmed.toUpperCase();
    for (final enc in state.encounters.values) {
      if (enc.shortCode.toUpperCase() == upper ||
          trimmed.startsWith('${enc.imageId}_')) {
        return enc;
      }
    }
    return null;
  }

  static TerminalEngineResult _resolveBuyFromCrate({
    required WorldStateSnapshot state,
    required WorldEntity actor,
    required String roomId,
    required String propId,
    required String? vendorEntityId,
    required String? sourcePageId,
    required DateTime now,
  }) {
    final room = state.rooms[roomId];
    if (room == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Warehouse room is unreachable.'],
      );
    }

    final vendor =
        vendorEntityId != null ? state.entities[vendorEntityId] : null;
    if (vendor != null && !vendor.isAlive) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          '${vendor.handle} is dead on the warehouse floor. Nobody is tending the grenade crate (jack in via SSH to loot the ruins directly).',
        ],
      );
    }

    final propIndex = room.objects.indexWhere((p) => p.id == propId);
    if (propIndex < 0) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Contraband crate is missing from ${room.title}.'],
      );
    }

    final crate = room.objects[propIndex];
    final int stock = (crate.state['stock'] as num?)?.toInt() ?? 0;
    final int price = (crate.state['priceCredits'] as num?)?.toInt() ?? 50;
    final String itemName =
        crate.state['itemName']?.toString() ?? 'M99 Street Frag Grenade';
    final String itemId =
        crate.state['itemId']?.toString() ?? 'item_m99_frag';
    final String kenneyAsset =
        crate.state['kenneyItemAssetId']?.toString() ?? 'weapon_frag_grenade';

    if (stock <= 0) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          'SOLD OUT: The ${crate.name} is completely empty (0 grenades left).',
        ],
      );
    }
    if (actor.credits < price) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          'Insufficient credits: $itemName costs ${price}c (you have ${actor.credits}c).',
        ],
      );
    }

    // Update crate stock
    final updatedCrate = crate.copyWith(
      state: {...crate.state, 'stock': stock - 1},
    );
    final updatedProps = List<MooObject>.from(room.objects)
      ..[propIndex] = updatedCrate;
    final updatedRooms = Map<String, WorldRoom>.from(state.rooms)
      ..[room.id] = room.copyWith(objects: updatedProps);

    // Update buyer inventory & credits (and vendor credits if present)
    final updatedInventory = List<InventoryItem>.from(actor.inventory);
    final existingIdx = updatedInventory.indexWhere((i) => i.id == itemId);
    if (existingIdx >= 0) {
      final existing = updatedInventory[existingIdx];
      updatedInventory[existingIdx] = existing.copyWith(
        quantity: existing.quantity + 1,
      );
    } else {
      updatedInventory.add(
        InventoryItem(
          id: itemId,
          name: itemName,
          quantity: 1,
          kenneyAssetId: kenneyAsset,
        ),
      );
    }

    final updatedEntities = Map<String, WorldEntity>.from(state.entities);
    updatedEntities[actor.id] = actor.copyWith(
      credits: actor.credits - price,
      inventory: updatedInventory,
    );
    if (vendor != null) {
      updatedEntities[vendor.id] = vendor.copyWith(
        credits: vendor.credits + price,
      );
    }

    final bool emptiedCrate = (stock - 1) == 0;
    final evt = WorldEvent(
      id: 'evt_${state.tick + 1}',
      timestamp: now,
      weekId: state.currentWeekId,
      roomId: room.id,
      sourcePageId: sourcePageId,
      actorIds: [actor.id, if (vendor != null) vendor.id],
      verb: 'buy_contraband',
      isHeadlineWorthy: emptiedCrate,
      headline: emptiedCrate
          ? 'SECTOR 7G GRENADE STASH BOUGHT OUT AT EAST DOCK WAREHOUSE'
          : null,
      narrative:
          '${actor.handle} bought 1x $itemName for ${price}c in ${room.title} (${stock - 1} left in crate).',
    );

    return TerminalEngineResult(
      state: state.copyWith(
        tick: state.tick + 1,
        rooms: updatedRooms,
        entities: updatedEntities,
        events: [...state.events, evt],
      ),
      outputLines: [
        'Purchased 1x $itemName for ${price}c! (${stock - 1} remaining in ${crate.name}).',
        if (vendor != null)
          '${vendor.handle}: "Watch the pin on that M99, choom."',
      ],
      emittedEvents: [evt],
    );
  }

  static TerminalEngineResult _resolveListenMixtape({
    required WorldStateSnapshot state,
    required WorldEntity actor,
    required String roomId,
    required String propId,
    required String? vendorEntityId,
    required String? sourcePageId,
    required DateTime now,
  }) {
    final room = state.rooms[roomId];
    if (room == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Room offline.'],
      );
    }

    final propIndex = room.objects.indexWhere((p) => p.id == propId);
    if (propIndex < 0) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Boombox is missing.'],
      );
    }

    final boombox = room.objects[propIndex];
    final int plays = ((boombox.state['plays'] as num?)?.toInt() ?? 0) + 1;
    final String title =
        boombox.state['mixtapeTitle']?.toString() ?? 'UNKNOWN TAPE';
    final String secretHint = boombox.state['secretHint']?.toString() ?? '';

    final updatedBoombox = boombox.copyWith(
      state: {...boombox.state, 'plays': plays},
    );
    final updatedProps = List<MooObject>.from(room.objects)
      ..[propIndex] = updatedBoombox;
    final updatedRooms = Map<String, WorldRoom>.from(state.rooms)
      ..[room.id] = room.copyWith(objects: updatedProps);

    final vendor =
        vendorEntityId != null ? state.entities[vendorEntityId] : null;
    final evt = WorldEvent(
      id: 'evt_${state.tick + 1}',
      timestamp: now,
      weekId: state.currentWeekId,
      roomId: room.id,
      sourcePageId: sourcePageId,
      actorIds: [actor.id],
      verb: 'listen_mixtape',
      narrative:
          '${actor.handle} spun "$title" on the warehouse boombox (Play #$plays).',
    );

    return TerminalEngineResult(
      state: state.copyWith(
        tick: state.tick + 1,
        rooms: updatedRooms,
        events: [...state.events, evt],
      ),
      outputLines: [
        '♪ NOW PLAYING: "$title" [Street Play #$plays]',
        if (secretHint.isNotEmpty) '  [AUDIO INTERCEPT]: $secretHint',
        if (vendor != null && vendor.isAlive)
          '${vendor.handle} nods along to the bassline.',
        if (vendor != null && !vendor.isAlive)
          'The tape loops eerily beside ${vendor.handle}\'s body.',
      ],
      emittedEvents: [evt],
    );
  }

  static TerminalEngineResult _resolveAttackEntity({
    required WorldStateSnapshot state,
    required WorldEntity attacker,
    required String roomId,
    required String targetEntityId,
    required String? sourcePageId,
    required math.Random rand,
    required DateTime now,
  }) {
    final target = state.entities[targetEntityId];
    if (target == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Target is no longer in the canonical world.'],
      );
    }
    if (!target.isAlive) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          '${target.handle} is already dead on tile ${target.gridPos ?? "(floor)"}.',
        ],
      );
    }

    final lines = <String>[
      '>>> AMBUSH INITIATED: ${attacker.handle} vs ${target.handle}!',
    ];

    int attackerHp = attacker.currentHp;
    int targetHp = target.currentHp;

    // Resolve a brisk 3-exchange street firefight so a single click/command feels decisive
    for (int round = 1; round <= 3 && attackerHp > 0 && targetHp > 0; round++) {
      final atkRoll = rand.nextInt(20) + 1 + ((attacker.str - 10) ~/ 2) + 2;
      if (atkRoll >= target.armorClass) {
        final dmg = rand.nextInt(8) + 4 + ((attacker.str - 10) ~/ 2);
        targetHp = math.max(0, targetHp - dmg);
        lines.add(
          '[R$round] You hit ${target.handle} for $dmg dmg! (${target.handle} HP: $targetHp/${target.maxHp})',
        );
      } else {
        lines.add('[R$round] Your shot sparks off warehouse steel!');
      }

      if (targetHp <= 0) break;

      final defRoll = rand.nextInt(20) + 1 + ((target.str - 10) ~/ 2);
      if (defRoll >= attacker.armorClass) {
        final dmg = rand.nextInt(6) + 2;
        attackerHp = math.max(1, attackerHp - dmg); // Leave caller conscious at 1 HP min on street graze
        lines.add(
          '[R$round] ${target.handle} returns fire for $dmg dmg! (Your HP: $attackerHp/${attacker.maxHp})',
        );
      } else {
        lines.add('[R$round] ${target.handle} misses you in the neon haze!');
      }
    }

    final bool killedTarget = targetHp <= 0;
    final EntityCondition newTargetCond = killedTarget
        ? EntityCondition.dead
        : (targetHp < target.maxHp ? EntityCondition.wounded : target.condition);

    if (killedTarget) {
      lines.add(
        '>>> TARGET DOWN: ${target.handle} has been killed in the canonical world!',
      );
    } else {
      lines.add(
        '>>> SKIRMISH BREAKS OFF: ${target.handle} falls back wounded ($targetHp/${target.maxHp} HP).',
      );
    }

    final updatedEntities = Map<String, WorldEntity>.from(state.entities)
      ..[attacker.id] = attacker.copyWith(
        currentHp: attackerHp,
        wins: killedTarget ? attacker.wins + 1 : attacker.wins,
      )
      ..[target.id] = target.copyWith(
        currentHp: targetHp,
        condition: newTargetCond,
        losses: killedTarget ? target.losses + 1 : target.losses,
      );

    final evt = WorldEvent(
      id: 'evt_${state.tick + 1}',
      timestamp: now,
      weekId: state.currentWeekId,
      roomId: roomId,
      sourcePageId: sourcePageId,
      actorIds: [attacker.id, target.id],
      verb: killedTarget ? 'kill_actor' : 'skirmish',
      isHeadlineWorthy: true,
      headline: killedTarget
          ? 'GUNFIRE AT SECTOR 7G WAREHOUSE: ${target.handle.toUpperCase()} GUNNED DOWN BY ${attacker.handle.toUpperCase()}'
          : 'SHOTS FIRED AT EAST DOCK WAREHOUSE; ${target.handle.toUpperCase()} WOUNDED',
      narrative: killedTarget
          ? '${attacker.handle} killed ${target.handle} inside Sector 7G East Dock Warehouse.'
          : '${attacker.handle} traded fire with ${target.handle}, leaving them at $targetHp/${target.maxHp} HP.',
    );

    return TerminalEngineResult(
      state: state.copyWith(
        tick: state.tick + 1,
        entities: updatedEntities,
        events: [...state.events, evt],
      ),
      outputLines: lines,
      emittedEvents: [evt],
    );
  }

  static TerminalEngineResult _resolveUnlockProp({
    required WorldStateSnapshot state,
    required WorldEntity actor,
    required String roomId,
    required String propId,
    required String code,
    required String? sourcePageId,
    required DateTime now,
  }) {
    final room = state.rooms[roomId];
    if (room == null) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Room offline.'],
      );
    }
    final idx = room.objects.indexWhere((p) => p.id == propId);
    if (idx < 0) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['Locker not found.'],
      );
    }
    final locker = room.objects[idx];
    final bool isLocked = locker.state['locked'] == true;
    if (!isLocked) {
      return TerminalEngineResult(
        state: state,
        outputLines: ['${locker.name} already stands wide open and empty.'],
      );
    }

    final String expected = locker.state['passcode']?.toString() ?? '';
    if (code.trim() != expected) {
      return TerminalEngineResult(
        state: state,
        outputLines: [
          'ACCESS DENIED: Keypad flashes red on "${code.trim()}". (Hint: check fanzine cipher or mixtape audio).',
        ],
      );
    }

    final int reward = (locker.state['creditsStash'] as num?)?.toInt() ?? 0;
    final updatedLocker = locker.copyWith(
      state: {...locker.state, 'locked': false, 'creditsStash': 0},
    );
    final updatedProps = List<MooObject>.from(room.objects)
      ..[idx] = updatedLocker;
    final updatedRooms = Map<String, WorldRoom>.from(state.rooms)
      ..[room.id] = room.copyWith(objects: updatedProps);
    final updatedEntities = Map<String, WorldEntity>.from(state.entities)
      ..[actor.id] = actor.copyWith(
        credits: actor.credits + reward,
        knownCodes: {...actor.knownCodes, expected}.toList(),
      );

    final evt = WorldEvent(
      id: 'evt_${state.tick + 1}',
      timestamp: now,
      weekId: state.currentWeekId,
      roomId: room.id,
      sourcePageId: sourcePageId,
      actorIds: [actor.id],
      verb: 'unlock_dead_drop',
      isHeadlineWorthy: true,
      headline:
          'DEAD-DROP LOCKER #42 CRACKED IN SECTOR 7G BY ${actor.handle.toUpperCase()}',
      narrative:
          '${actor.handle} unlocked ${locker.name} using code $expected and claimed ${reward}c.',
    );

    return TerminalEngineResult(
      state: state.copyWith(
        tick: state.tick + 1,
        rooms: updatedRooms,
        entities: updatedEntities,
        events: [...state.events, evt],
      ),
      outputLines: [
        'CLACK-HISS! ${locker.name} unlocks! You claim ${reward}c from the dead-drop.',
      ],
      emittedEvents: [evt],
    );
  }

  static TerminalEngineResult _moveBetweenRooms({
    required WorldStateSnapshot state,
    required WorldEntity actor,
    required WorldRoom currentRoom,
    required String direction,
    required DateTime now,
  }) {
    final targetRoomId = currentRoom.exits[direction];
    if (targetRoomId == null || !state.rooms.containsKey(targetRoomId)) {
      final validExits = currentRoom.exits.keys.join(', ');
      return TerminalEngineResult(
        state: state,
        outputLines: [
          'Cannot go "$direction". Available exits: ${validExits.isEmpty ? "none" : validExits}.',
        ],
      );
    }

    final nextRoom = state.rooms[targetRoomId]!;
    final updatedRooms = Map<String, WorldRoom>.from(state.rooms)
      ..[currentRoom.id] = currentRoom.copyWith(
        occupantIds:
            currentRoom.occupantIds.where((id) => id != actor.id).toList(),
      )
      ..[nextRoom.id] = nextRoom.copyWith(
        occupantIds: {
          ...nextRoom.occupantIds,
          actor.id,
        }.toList(),
      );

    final updatedActor = actor.copyWith(currentRoomId: nextRoom.id);
    final updatedEntities = Map<String, WorldEntity>.from(state.entities)
      ..[actor.id] = updatedActor;

    final nextState = state.copyWith(
      tick: state.tick + 1,
      rooms: updatedRooms,
      entities: updatedEntities,
    );

    return TerminalEngineResult(
      state: nextState,
      outputLines: _describeRoom(nextState, updatedRooms[nextRoom.id]!, viewerId: actor.id),
    );
  }

  static List<String> _describeRoom(
    WorldStateSnapshot state,
    WorldRoom room, {
    required String viewerId,
  }) {
    final lines = <String>[
      '=== ${room.title.toUpperCase()} ===',
      room.description,
    ];
    if (room.objects.isNotEmpty) {
      lines.add(
        'PROPS: ${room.objects.map((p) => "${p.name} [${p.id}]").join(" | ")}',
      );
    }
    final others = room.occupantIds
        .where((id) => id != viewerId)
        .map((id) => state.entities[id])
        .whereType<WorldEntity>()
        .map((e) => '${e.handle} (${e.condition.name})')
        .toList();
    if (others.isNotEmpty) {
      lines.add('PRESENT: ${others.join(", ")}');
    }
    if (room.exits.isNotEmpty) {
      lines.add('EXITS: ${room.exits.keys.join(", ")}');
    }
    return lines;
  }

  static List<String> _examineTarget(
    WorldStateSnapshot state,
    WorldRoom room,
    String query,
  ) {
    if (query.trim().isEmpty) {
      return _describeRoom(state, room, viewerId: '');
    }
    for (final p in room.objects) {
      if (p.matchesTarget(query)) {
        return [
          '${p.name} (${KenneyAssetCatalog.getOrFallback(p.kenneyAssetId).kenneyKit}):',
          '  ${p.description}',
          '  STATE: ${p.state}',
        ];
      }
    }
    for (final occId in room.occupantIds) {
      final ent = state.entities[occId];
      if (ent != null &&
          (ent.handle.toLowerCase().contains(query.toLowerCase()) ||
              ent.id.toLowerCase().contains(query.toLowerCase()))) {
        return [
          '${ent.handle} [${ent.condition.name.toUpperCase()} · HP ${ent.currentHp}/${ent.maxHp}]',
          '  ${ent.bio}',
          if (ent.dialogue != null) '  ${ent.dialogue}',
        ];
      }
    }
    return ['Nothing matching "$query" spotted in ${room.title}.'];
  }

  /// Renders a 5:8 overhead tactical grid fanzine page (`terminal_grid_map`)
  /// using the authentic `kenney.nl` 2D tile sprites (`tile_XXXX.png`) and QR fiducial markers.
  static String buildOverheadGridSvgDataUri({
    required WorldRoom room,
    required WorldStateSnapshot state,
    required String shortCode,
  }) =>
      _buildOverheadGridSvgDataUri(
        room: room,
        state: state,
        shortCode: shortCode,
      );

  /// Renders a 5:8 `terminal` dossier/room/ad/screamsheet fanzine page SVG data URI
  /// illustrated with authentic `kenney.nl` 2D pixel-art sprites (`tile_XXXX.png`).
  static String buildTerminalCardSvgDataUri({
    required String badge,
    required String headline,
    required String subhead,
    required List<String> lines,
    String? heroAssetId,
    List<String>? showcaseAssetIds,
  }) =>
      _buildTerminalCardSvgDataUri(
        badge: badge,
        headline: headline,
        subhead: subhead,
        lines: lines,
        heroAssetId: heroAssetId,
        showcaseAssetIds: showcaseAssetIds,
      );

  static String _buildOverheadGridSvgDataUri({
    required WorldRoom room,
    required WorldStateSnapshot state,
    required String shortCode,
  }) {
    final grid =
        room.gridSpec ?? const OverheadGridSpec(anchorMarkerId: 'QR-ROOM');
    final cellAssetMap = <GridCoordinate, String>{};
    final cellLabelMap = <GridCoordinate, String>{};
    final deadCoordMap = <GridCoordinate, String>{};

    for (final t in grid.tiles) {
      cellAssetMap[t.coord] = t.kenneyAssetId;
      cellLabelMap[t.coord] =
          KenneyAssetCatalog.getOrFallback(t.kenneyAssetId).printGlyph;
    }
    for (final p in room.objects) {
      if (p.gridPos != null) {
        cellAssetMap[p.gridPos!] = p.kenneyAssetId;
        cellLabelMap[p.gridPos!] =
            KenneyAssetCatalog.getOrFallback(p.kenneyAssetId).printGlyph;
      }
    }
    for (final occId in room.occupantIds) {
      final ent = state.entities[occId];
      if (ent != null && ent.gridPos != null) {
        cellAssetMap[ent.gridPos!] = ent.kenneyCharacterId;
        if (ent.isAlive) {
          cellLabelMap[ent.gridPos!] =
              KenneyAssetCatalog.getOrFallback(ent.kenneyCharacterId).printGlyph;
        } else {
          deadCoordMap[ent.gridPos!] = ent.kenneyCharacterId;
          cellLabelMap[ent.gridPos!] = 'XX';
        }
      }
    }

    final cellsSvg = StringBuffer();
    const int startX = 44;
    const int startY = 124;
    const int cellSize = 51;
    final String baseFloorUri =
        Kenney2dTileDataUris.forAsset('tile_floor_concrete');

    for (int y = 0; y < grid.height; y++) {
      for (int x = 0; x < grid.width; x++) {
        final coord = GridCoordinate(x, y);
        final assetId = cellAssetMap[coord] ?? 'tile_floor_concrete';
        final glyph = cellLabelMap[coord] ?? '··';
        final isDead = deadCoordMap.containsKey(coord);
        final int px = startX + (x * cellSize);
        final int py = startY + (y * cellSize);

        // 1. Always render the authentic Kenney 2D concrete floor tile first
        cellsSvg.writeln(
          '<image x="$px" y="$py" width="$cellSize" height="$cellSize" preserveAspectRatio="none" href="$baseFloorUri"/>',
        );

        // 2. If the cell contains a wall, shutter door, prop, or character, composite its Kenney 2D sprite on top
        if (assetId != 'tile_floor_concrete') {
          final overlayUri = Kenney2dTileDataUris.forAsset(assetId);
          cellsSvg.writeln(
            '<image x="$px" y="$py" width="$cellSize" height="$cellSize" preserveAspectRatio="none" href="$overlayUri"/>',
          );
        }

        // 3. Crisp tactical grid cell border
        cellsSvg.writeln(
          '<rect x="$px" y="$py" width="$cellSize" height="$cellSize" fill="none" stroke="#0f172a" stroke-opacity="0.35" stroke-width="1"/>',
        );

        // 4. Casualty X marker if dead
        if (isDead) {
          cellsSvg.writeln(
            '<line x1="${px + 10}" y1="${py + 10}" x2="${px + 41}" y2="${py + 41}" stroke="#dc2626" stroke-width="4"/>',
          );
          cellsSvg.writeln(
            '<line x1="${px + 41}" y1="${py + 10}" x2="${px + 10}" y2="${py + 41}" stroke="#dc2626" stroke-width="4"/>',
          );
        }

        // 5. Compact tactical coordinate badge for interactive props & characters
        if (glyph != '··' && glyph != '██' && glyph != '==') {
          cellsSvg.writeln(
            '<rect x="${px + 2}" y="${py + 2}" width="17" height="11" rx="2" fill="#0f172a" fill-opacity="0.88"/>',
          );
          cellsSvg.writeln(
            '<text x="${px + 10}" y="${py + 10}" text-anchor="middle" font-family="monospace" font-size="8" font-weight="bold" fill="#00FF41">${_escapeXml(glyph)}</text>',
          );
        }
      }
    }

    // Legend sprites from authentic Kenney 2D tiles
    final runnerUri = Kenney2dTileDataUris.forAsset('char_player_runner');
    final thugUri = Kenney2dTileDataUris.forAsset('char_hired_thug');
    final crateUri = Kenney2dTileDataUris.forAsset('prop_crate_grenades');
    final boomboxUri = Kenney2dTileDataUris.forAsset('prop_boombox_mixtape');
    final lockerUri = Kenney2dTileDataUris.forAsset('prop_dead_drop_locker');
    final pcUri = Kenney2dTileDataUris.forAsset('prop_cyberdeck_desk');

    final svg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 500 800" width="500" height="800">
  <rect width="500" height="800" fill="#ffffff"/>
  <rect x="8" y="8" width="484" height="784" fill="none" stroke="#000000" stroke-width="6"/>
  <rect x="20" y="20" width="460" height="88" fill="#0f172a"/>
  <text x="34" y="52" font-family="Arial, sans-serif" font-size="19" font-weight="900" fill="#00FF41">TERMINAL // OVERHEAD TACTICAL GRID</text>
  <text x="34" y="80" font-family="monospace" font-size="12" fill="#f8fafc">${_escapeXml(room.title.toUpperCase())}</text>
  <text x="34" y="98" font-family="monospace" font-size="11" fill="#EC4899">WEBAR POSITIONAL ANCHOR · KENNEY.NL 2D/3D</text>

  <rect x="42" y="122" width="412" height="514" fill="none" stroke="#0f172a" stroke-width="4"/>
  $cellsSvg

  <!-- High-Contrast WebAR QR / Fiducial Stamp -->
  <rect x="34" y="652" width="112" height="112" fill="#ffffff" stroke="#000000" stroke-width="6"/>
  <rect x="46" y="664" width="26" height="26" fill="#000000"/>
  <rect x="108" y="664" width="26" height="26" fill="#000000"/>
  <rect x="46" y="726" width="26" height="26" fill="#000000"/>
  <rect x="79" y="697" width="22" height="22" fill="#EC4899"/>

  <text x="160" y="672" font-family="monospace" font-size="13" font-weight="bold" fill="#0f172a">QR ANCHOR: ${_escapeXml(shortCode)}</text>

  <!-- Illustrated Kenney 2D Legend -->
  <image x="160" y="682" width="20" height="20" href="$runnerUri"/>
  <text x="184" y="696" font-family="monospace" font-size="10.5" font-weight="bold" fill="#0f172a">@P Owner</text>
  <image x="252" y="682" width="20" height="20" href="$thugUri"/>
  <text x="276" y="696" font-family="monospace" font-size="10.5" font-weight="bold" fill="#0f172a">!G Enforcer</text>
  <image x="362" y="682" width="20" height="20" href="$crateUri"/>
  <text x="386" y="696" font-family="monospace" font-size="10.5" font-weight="bold" fill="#0f172a">GR Frags</text>

  <image x="160" y="708" width="20" height="20" href="$boomboxUri"/>
  <text x="184" y="722" font-family="monospace" font-size="10.5" font-weight="bold" fill="#0f172a">MX Tape</text>
  <image x="252" y="708" width="20" height="20" href="$lockerUri"/>
  <text x="276" y="722" font-family="monospace" font-size="10.5" font-weight="bold" fill="#0f172a">LK Locker</text>
  <image x="362" y="708" width="20" height="20" href="$pcUri"/>
  <text x="386" y="722" font-family="monospace" font-size="10.5" font-weight="bold" fill="#0f172a">PC Deck</text>

  <text x="160" y="752" font-family="monospace" font-size="11" font-weight="bold" fill="#EC4899">LAY FLAT &amp; TAP [TERMINAL] FOR WEBAR</text>
</svg>''';

    return 'data:image/svg+xml;utf8,${Uri.encodeComponent(svg)}';
  }

  static String _buildTerminalCardSvgDataUri({
    required String badge,
    required String headline,
    required String subhead,
    required List<String> lines,
    String? heroAssetId,
    List<String>? showcaseAssetIds,
  }) {
    final cleanHead = _escapeXml(
      headline.length > 34 ? '${headline.substring(0, 32)}…' : headline,
    );
    final cleanSub = _escapeXml(
      subhead.length > 52 ? '${subhead.substring(0, 50)}…' : subhead,
    );

    // Automatically infer Kenney 2D hero & showcase sprites if not explicitly passed
    final upper = '$badge $headline'.toUpperCase();
    final String resolvedHero = heroAssetId ??
        (upper.contains('RAZOR') || upper.contains('THUG') || upper.contains('DRAMA AD')
            ? 'char_hired_thug'
            : upper.contains('PLAYER') || upper.contains('ZEROCOOL') || upper.contains('CREW DOSSIER')
                ? 'char_player_runner'
                : upper.contains('ALLEY') || upper.contains('ROOM')
                    ? 'prop_city_dumpster'
                    : 'prop_cyberdeck_desk');

    final List<String> resolvedShowcase =
        (showcaseAssetIds != null && showcaseAssetIds.isNotEmpty)
            ? showcaseAssetIds
            : (upper.contains('ALLEY') || upper.contains('ROOM')
                ? const [
                    'tile_road_asphalt',
                    'tile_road_crosswalk',
                    'prop_city_dumpster',
                    'prop_shipping_container',
                    'prop_road_barrier',
                  ]
                : upper.contains('RAZOR') || upper.contains('DRAMA AD')
                    ? const [
                        'prop_crate_grenades',
                        'weapon_frag_grenade',
                        'prop_boombox_mixtape',
                        'prop_dead_drop_locker',
                      ]
                    : const [
                        'weapon_smg_blaster',
                        'prop_cyberdeck_desk',
                        'prop_crate_grenades',
                        'prop_boombox_mixtape',
                      ]);

    // Build the Kenney 2D Street/Warehouse Diorama Banner (x: 30..470, y: 204..344)
    final dioramaSvg = StringBuffer();
    final isStreetScene = upper.contains('ALLEY') ||
        upper.contains('ROOM') ||
        upper.contains('SCREAMSHEET');
    final bgTileUri = Kenney2dTileDataUris.forAsset(
      isStreetScene ? 'tile_road_asphalt' : 'tile_floor_concrete',
    );
    final wallTileUri = Kenney2dTileDataUris.forAsset('tile_wall_reinforced');

    // Tile background strip (8 columns x 2 rows of 55x55 Kenney 2D tiles)
    for (int col = 0; col < 8; col++) {
      final tx = 30 + (col * 55);
      dioramaSvg.writeln(
        '<image x="$tx" y="210" width="55" height="60" preserveAspectRatio="none" href="$wallTileUri"/>',
      );
      dioramaSvg.writeln(
        '<image x="$tx" y="270" width="55" height="68" preserveAspectRatio="none" href="$bgTileUri"/>',
      );
    }

    // Dark translucent vignette over the right side of the strip so showcase sprites pop
    dioramaSvg.writeln(
      '<rect x="30" y="210" width="440" height="128" fill="#0f172a" fill-opacity="0.42" stroke="#0f172a" stroke-width="3"/>',
    );

    // Left Hero Portrait Frame (96x96) with authentic Kenney 2D sprite
    final heroUri = Kenney2dTileDataUris.forAsset(resolvedHero);
    final heroDef = KenneyAssetCatalog.getOrFallback(resolvedHero);
    dioramaSvg.writeln(
      '<rect x="44" y="222" width="104" height="104" rx="6" fill="#0f172a" stroke="#00FF41" stroke-width="3"/>',
    );
    dioramaSvg.writeln(
      '<image x="52" y="226" width="88" height="84" href="$heroUri"/>',
    );
    dioramaSvg.writeln(
      '<text x="96" y="320" text-anchor="middle" font-family="monospace" font-size="8.5" font-weight="bold" fill="#00FF41">${_escapeXml(heroDef.printGlyph)} · ${_escapeXml(heroDef.id.split("_").last.toUpperCase())}</text>',
    );

    // Right Showcase Strip of Kenney 2D Tiles (up to 4 items)
    int sx = 166;
    for (final itemAssetId in resolvedShowcase.take(4)) {
      final itemDef = KenneyAssetCatalog.getOrFallback(itemAssetId);
      final itemUri = Kenney2dTileDataUris.forAsset(itemAssetId);
      final shortLabel = itemDef.name.length > 10
          ? itemDef.name.split(' ').last.toUpperCase()
          : itemDef.name.toUpperCase();
      dioramaSvg.writeln(
        '<rect x="$sx" y="232" width="68" height="84" rx="5" fill="#0f172a" fill-opacity="0.88" stroke="#cbd5e1" stroke-width="1.5"/>',
      );
      dioramaSvg.writeln(
        '<image x="${sx + 10}" y="238" width="48" height="48" href="$itemUri"/>',
      );
      dioramaSvg.writeln(
        '<text x="${sx + 34}" y="306" text-anchor="middle" font-family="monospace" font-size="8" font-weight="bold" fill="#f8fafc">${_escapeXml(shortLabel)}</text>',
      );
      sx += 74;
    }

    final lineEls = StringBuffer();
    int y = 382;
    for (final line in lines.take(5)) {
      final clipped =
          line.length > 52 ? '${line.substring(0, 50)}…' : line;
      lineEls.writeln(
        '<rect x="30" y="${y - 22}" width="440" height="34" rx="4" fill="#f8fafc" stroke="#cbd5e1" stroke-width="1"/>',
      );
      lineEls.writeln(
        '<text x="42" y="$y" font-family="monospace" font-size="11.5" font-weight="bold" fill="#0f172a">${_escapeXml(clipped)}</text>',
      );
      y += 46;
    }

    final svg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 500 800" width="500" height="800">
  <rect width="500" height="800" fill="#ffffff"/>
  <rect x="8" y="8" width="484" height="784" fill="none" stroke="#000000" stroke-width="6"/>
  <rect x="20" y="20" width="460" height="76" fill="#0f172a"/>
  <text x="36" y="52" font-family="monospace" font-size="14" font-weight="bold" fill="#00FF41">${_escapeXml(badge)}</text>
  <text x="36" y="78" font-family="monospace" font-size="12" fill="#EC4899">SINGLE CANONICAL WORLD · KENNEY.NL 2D/3D TWIN</text>

  <text x="30" y="146" font-family="Arial, sans-serif" font-size="21" font-weight="900" fill="#0f172a">$cleanHead</text>
  <text x="30" y="176" font-family="monospace" font-size="11.5" font-weight="bold" fill="#475569">$cleanSub</text>
  <line x1="30" y1="194" x2="470" y2="194" stroke="#0f172a" stroke-width="3"/>

  $dioramaSvg

  $lineEls

  <rect x="30" y="640" width="440" height="125" fill="#0f172a"/>
  <text x="50" y="682" font-family="monospace" font-size="14" font-weight="bold" fill="#00FF41">&gt; PRESS [TERMINAL] SOCIAL BUTTON BELOW</text>
  <text x="50" y="712" font-family="monospace" font-size="12" fill="#f8fafc">OR SCAN QR INTO ANY TABLETOP WEBAR SESSION</text>
  <text x="50" y="740" font-family="monospace" font-size="11" fill="#EC4899">SSH READY · ZERO SHARDS · PERMANENT DIGITAL TWIN</text>
</svg>''';

    return 'data:image/svg+xml;utf8,${Uri.encodeComponent(svg)}';
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
