import '../models/fanzine_page.dart';
import '../models/game_models.dart';
import '../utils/text_html_renderer.dart';
import 'terminal_world_engine.dart';

/// Pure-Dart CRUD & live Fanzine preview engine for the `/terminal` game administration portal.
///
/// Every mutation returns a new deterministic [WorldStateSnapshot] with incremented [WorldStateSnapshot.tick]
/// and synchronized room occupant lists, exits, encounters, and WebAR unit coordinates.
class TerminalAdminEngine {
  const TerminalAdminEngine._();

  // ===========================================================================
  // 1. PLAYERS & NPCS (`WorldEntity`) + POSSESSIONS (`InventoryItem`) CRUD
  // ===========================================================================

  /// Creates or updates a [WorldEntity] (Player, Hired Thug, Vendor, or NPC),
  /// automatically synchronizing room `occupantIds` and active WebAR `unitPositions`.
  static WorldStateSnapshot upsertEntity(
    WorldStateSnapshot state,
    WorldEntity entity,
  ) {
    final cleanId = entity.id.trim();
    if (cleanId.isEmpty) return state;

    final normalizedCondition = entity.currentHp <= 0
        ? EntityCondition.dead
        : (entity.condition == EntityCondition.dead
              ? EntityCondition.alive
              : entity.condition);

    final savedEntity = entity.copyWith(
      id: cleanId,
      condition: normalizedCondition,
    );

    final updatedEntities = Map<String, WorldEntity>.from(state.entities)
      ..[cleanId] = savedEntity;

    // Synchronize room occupant lists across all rooms
    final updatedRooms = <String, WorldRoom>{};
    state.rooms.forEach((roomId, room) {
      final without = room.occupantIds.where((id) => id != cleanId).toList();
      if (roomId == savedEntity.currentRoomId) {
        updatedRooms[roomId] = room.copyWith(
          occupantIds: [...without, cleanId],
        );
      } else if (without.length != room.occupantIds.length) {
        updatedRooms[roomId] = room.copyWith(occupantIds: without);
      } else {
        updatedRooms[roomId] = room;
      }
    });

    // Synchronize active WebAR tabletop unit positions if present
    final updatedSessions = <String, TabletopArSession>{};
    state.arSessions.forEach((sid, session) {
      if (session.roomId == savedEntity.currentRoomId &&
          savedEntity.gridPos != null &&
          session.unitPositions.containsKey(cleanId)) {
        final nextPos = Map<String, GridCoordinate>.from(session.unitPositions)
          ..[cleanId] = savedEntity.gridPos!;
        updatedSessions[sid] = session.copyWith(unitPositions: nextPos);
      } else {
        updatedSessions[sid] = session;
      }
    });

    return state.copyWith(
      tick: state.tick + 1,
      entities: updatedEntities,
      rooms: updatedRooms,
      arSessions: updatedSessions,
    );
  }

  /// Deletes a [WorldEntity] and cleans up references in rooms, encounters, and WebAR sessions.
  static WorldStateSnapshot deleteEntity(
    WorldStateSnapshot state,
    String entityId,
  ) {
    if (!state.entities.containsKey(entityId)) return state;

    final updatedEntities = Map<String, WorldEntity>.from(state.entities)
      ..remove(entityId);

    final updatedRooms = state.rooms.map(
      (roomId, room) => MapEntry(
        roomId,
        room.copyWith(
          occupantIds: room.occupantIds.where((id) => id != entityId).toList(),
        ),
      ),
    );

    final updatedEncounters = state.encounters.map(
      (encId, enc) => MapEntry(
        encId,
        enc.copyWith(
          featuredEntityIds: enc.featuredEntityIds
              .where((id) => id != entityId)
              .toList(),
        ),
      ),
    );

    final updatedSessions = state.arSessions.map((sid, session) {
      final nextPos = Map<String, GridCoordinate>.from(session.unitPositions)
        ..remove(entityId);
      return MapEntry(
        sid,
        session.copyWith(
          ingestedEntityIds: session.ingestedEntityIds
              .where((id) => id != entityId)
              .toList(),
          unitPositions: nextPos,
        ),
      );
    });

    return state.copyWith(
      tick: state.tick + 1,
      entities: updatedEntities,
      rooms: updatedRooms,
      encounters: updatedEncounters,
      arSessions: updatedSessions,
    );
  }

  /// Adds or replaces an [InventoryItem] possession on [entityId].
  /// If [item.quantity] <= 0, removes the possession.
  static WorldStateSnapshot upsertEntityPossession(
    WorldStateSnapshot state,
    String entityId,
    InventoryItem item,
  ) {
    final entity = state.entities[entityId];
    if (entity == null || item.id.trim().isEmpty) return state;

    if (item.quantity <= 0) {
      return removeEntityPossession(state, entityId, item.id);
    }

    final items = List<InventoryItem>.from(entity.inventory);
    final idx = items.indexWhere((i) => i.id == item.id.trim());
    final cleanItem = item.copyWith(id: item.id.trim());
    if (idx >= 0) {
      items[idx] = cleanItem;
    } else {
      items.add(cleanItem);
    }

    return upsertEntity(state, entity.copyWith(inventory: items));
  }

  /// Increments or decrements the quantity of [itemId] in [entityId]'s possessions,
  /// removing the item if quantity reaches 0.
  static WorldStateSnapshot adjustEntityPossessionQty(
    WorldStateSnapshot state,
    String entityId,
    String itemId,
    int delta,
  ) {
    final entity = state.entities[entityId];
    if (entity == null) return state;

    final idx = entity.inventory.indexWhere((i) => i.id == itemId);
    if (idx < 0) return state;

    final current = entity.inventory[idx];
    final nextQty = current.quantity + delta;
    if (nextQty <= 0) {
      return removeEntityPossession(state, entityId, itemId);
    }
    return upsertEntityPossession(
      state,
      entityId,
      current.copyWith(quantity: nextQty),
    );
  }

  /// Removes a possession [itemId] from [entityId]'s inventory.
  static WorldStateSnapshot removeEntityPossession(
    WorldStateSnapshot state,
    String entityId,
    String itemId,
  ) {
    final entity = state.entities[entityId];
    if (entity == null) return state;

    final items = entity.inventory.where((i) => i.id != itemId).toList();
    return upsertEntity(state, entity.copyWith(inventory: items));
  }

  // ===========================================================================
  // 2. WORLD ROOMS & OVERHEAD TACTICAL GRIDS (`WorldRoom` / `OverheadGridSpec`)
  // ===========================================================================

  /// Creates or updates a [WorldRoom] in the canonical world.
  static WorldStateSnapshot upsertRoom(
    WorldStateSnapshot state,
    WorldRoom room,
  ) {
    final cleanId = room.id.trim();
    if (cleanId.isEmpty) return state;

    // Preserve valid occupantIds for entities currently assigned to this room
    final occupants = state.entities.values
        .where((e) => e.currentRoomId == cleanId)
        .map((e) => e.id)
        .toList();

    final mergedOccupants = <String>{
      ...room.occupantIds.where((id) => state.entities.containsKey(id)),
      ...occupants,
    }.toList();

    final updatedRooms = Map<String, WorldRoom>.from(state.rooms)
      ..[cleanId] = room.copyWith(id: cleanId, occupantIds: mergedOccupants);

    return state.copyWith(
      tick: state.tick + 1,
      rooms: updatedRooms,
    );
  }

  /// Deterministic entity ID for a Clone Vat exit room's editable starter NPC template.
  static String cloneTemplateNpcId(String vatExitRoomId) =>
      'npc_clone_tpl_$vatExitRoomId';

  /// Ensures a [WorldRoom] marked with `isCloneVatExit == true` has a matching
  /// starter template NPC in `state.entities` (shown in `/terminal`'s `npcs` tab).
  ///
  /// Existing templates are never overwritten so admins/gangs can freely tune
  /// starter stats, bio, dialogue, factionId, and inventory in the `npcs` tab.
  static ({WorldStateSnapshot state, bool created}) ensureCloneTemplateNpc(
    WorldStateSnapshot state,
    WorldRoom vatExitRoom,
  ) {
    if (!vatExitRoom.isCloneVatExit) {
      return (state: state, created: false);
    }
    final tplId = cloneTemplateNpcId(vatExitRoom.id);
    if (state.entities.containsKey(tplId)) {
      return (state: state, created: false);
    }
    final rawLabel = (vatExitRoom.mapLabel ?? '').trim();
    final label = rawLabel.isNotEmpty ? rawLabel : vatExitRoom.title;
    final tpl = WorldEntity(
      id: tplId,
      ownerId: 'gm_world',
      handle: '$label Clone Template',
      bio:
          'Level 1 disposable guest clone template for ${vatExitRoom.title}. Edit faction, stats, bio, dialogue, or starter gear in the NPCs tab.',
      role: EntityRole.npc,
      condition: EntityCondition.alive,
      currentRoomId: vatExitRoom.id,
      kenneyCharacterId: 'char_gang_thug',
      str: 10,
      dex: 10,
      con: 10,
      maxHp: 18,
      currentHp: 18,
      credits: 15,
      factionId: 'gang_${vatExitRoom.id}',
    );
    return (
      state: state.copyWith(
        tick: state.tick + 1,
        entities: {
          ...state.entities,
          tplId: tpl,
        },
      ),
      created: true,
    );
  }

  /// Deletes [roomId], cleans dangling exits in other rooms, and relocates any
  /// occupants to a surviving room if one exists.
  static WorldStateSnapshot deleteRoom(
    WorldStateSnapshot state,
    String roomId,
  ) {
    if (!state.rooms.containsKey(roomId)) return state;
    if (state.rooms.length <= 1) {
      // Always keep at least 1 canonical room so actors have a valid location
      return state;
    }

    final remainingRooms = Map<String, WorldRoom>.from(state.rooms)
      ..remove(roomId);
    final fallbackRoomId = remainingRooms.keys.first;

    // Clean exits pointing to the deleted room
    remainingRooms.updateAll((id, rm) {
      final cleanedExits = Map<String, String>.from(rm.exits)
        ..removeWhere((_, targetId) => targetId == roomId);
      return rm.copyWith(exits: cleanedExits);
    });

    // Relocate entities that were in the deleted room
    final updatedEntities = <String, WorldEntity>{};
    final relocatedIds = <String>[];
    state.entities.forEach((eid, ent) {
      if (ent.currentRoomId == roomId) {
        updatedEntities[eid] = ent.copyWith(currentRoomId: fallbackRoomId);
        relocatedIds.add(eid);
      } else {
        updatedEntities[eid] = ent;
      }
    });

    if (relocatedIds.isNotEmpty) {
      final fb = remainingRooms[fallbackRoomId]!;
      remainingRooms[fallbackRoomId] = fb.copyWith(
        occupantIds: {...fb.occupantIds, ...relocatedIds}.toList(),
      );
    }

    // Rebind encounters that pointed to the deleted room
    final updatedEncounters = state.encounters.map(
      (k, enc) => MapEntry(
        k,
        enc.roomId == roomId ? enc.copyWith(roomId: fallbackRoomId) : enc,
      ),
    );

    return state.copyWith(
      tick: state.tick + 1,
      rooms: remainingRooms,
      entities: updatedEntities,
      encounters: updatedEncounters,
    );
  }

  /// Validates a candidate `room_id` against slug rules, reserved prefixes
  /// (`street_`, `cube_`, `vat_`), and uniqueness across [existingRoomIds].
  /// Returns `null` if valid, or a user-facing error message if invalid.
  static String? validateRoomId(
    String candidate, {
    required Set<String> existingRoomIds,
    String? currentRoomId,
  }) {
    final clean = candidate.trim();
    if (clean.isEmpty) {
      return 'Room ID is required.';
    }
    if (clean.length > 80) {
      return 'Room ID must be 80 characters or fewer.';
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(clean)) {
      return 'Use lowercase letters, numbers, underscores, or hyphens (no spaces or "/").';
    }
    if (clean.startsWith('street_') ||
        clean.startsWith('cube_') ||
        clean.startsWith('vat_')) {
      return 'Prefixes "street_", "cube_", and "vat_" are reserved.';
    }
    if (clean != currentRoomId && existingRoomIds.contains(clean)) {
      return 'Room ID "$clean" is already in use.';
    }
    return null;
  }

  /// Renames [oldRoomId] to [newRoomId] (after validating uniqueness against
  /// [state.rooms] and [extraExistingIds]), cascading the ID change through
  /// room exits, embedded object references, entity locations, and encounters.
  static ({WorldStateSnapshot state, String? error}) renameRoom(
    WorldStateSnapshot state, {
    required String oldRoomId,
    required String newRoomId,
    WorldRoom? updatedRoom,
    Set<String> extraExistingIds = const {},
  }) {
    final cleanNew = newRoomId.trim();
    final err = validateRoomId(
      cleanNew,
      existingRoomIds: {...state.rooms.keys, ...extraExistingIds},
      currentRoomId: oldRoomId,
    );
    if (err != null) {
      return (state: state, error: err);
    }
    if (oldRoomId == cleanNew) {
      final target = updatedRoom ?? state.rooms[oldRoomId];
      if (target == null) {
        return (state: state, error: 'Room "$oldRoomId" not found.');
      }
      return (state: upsertRoom(state, target), error: null);
    }
    final baseRoom = updatedRoom ?? state.rooms[oldRoomId];
    if (baseRoom == null) {
      return (state: state, error: 'Room "$oldRoomId" not found.');
    }

    final updatedRooms = <String, WorldRoom>{};
    state.rooms.forEach((id, r) {
      final effective = id == oldRoomId ? baseRoom.copyWith(id: cleanNew) : r;
      final remappedExits = effective.exits.map(
        (dir, target) => MapEntry(dir, target == oldRoomId ? cleanNew : target),
      );
      final remappedObjects = effective.objects.map((o) {
        final nextState = Map<String, dynamic>.from(o.state);
        if (nextState['linkedRoomId']?.toString() == oldRoomId) {
          nextState['linkedRoomId'] = cleanNew;
        }
        return o.copyWith(
          roomId: o.roomId == oldRoomId ? cleanNew : o.roomId,
          state: nextState,
        );
      }).toList();
      final nextId = id == oldRoomId ? cleanNew : id;
      updatedRooms[nextId] = effective.copyWith(
        id: nextId,
        exits: remappedExits,
        objects: remappedObjects,
      );
    });

    final updatedEntities = state.entities.map(
      (eid, ent) => MapEntry(
        eid,
        ent.currentRoomId == oldRoomId
            ? ent.copyWith(currentRoomId: cleanNew)
            : ent,
      ),
    );

    final updatedEncounters = state.encounters.map(
      (kid, enc) => MapEntry(
        kid,
        enc.roomId == oldRoomId ? enc.copyWith(roomId: cleanNew) : enc,
      ),
    );

    return (
      state: state.copyWith(
        tick: state.tick + 1,
        rooms: updatedRooms,
        entities: updatedEntities,
        encounters: updatedEncounters,
      ),
      error: null,
    );
  }

  /// Non-destructively merges missing seeded Sector 7G rooms (and any missing
  /// default `exits` / `exitDoors` entries on existing seeded rooms) into [state]
  /// without overwriting custom edits, entities, props, encounters, or events.
  static ({WorldStateSnapshot state, int addedRooms, int addedExits})
      mergeMissingSeedRooms(WorldStateSnapshot state) {
    final seed = TerminalWorldEngine.seedSector7G();
    final updatedRooms = Map<String, WorldRoom>.from(state.rooms);
    int addedRooms = 0;
    int addedExits = 0;

    seed.rooms.forEach((roomId, seedRoom) {
      final existing = updatedRooms[roomId];
      if (existing == null) {
        updatedRooms[roomId] = seedRoom;
        addedRooms++;
        return;
      }

      final mergedExits = Map<String, String>.from(existing.exits);
      bool roomChanged = false;
      seedRoom.exits.forEach((dir, target) {
        if (!mergedExits.containsKey(dir)) {
          mergedExits[dir] = target;
          addedExits++;
          roomChanged = true;
        }
      });

      final mergedDoors = Map<String, String>.from(existing.exitDoors);
      seedRoom.exitDoors.forEach((dir, doorId) {
        if (!mergedDoors.containsKey(dir)) {
          mergedDoors[dir] = doorId;
          roomChanged = true;
        }
      });

      final needsPlacement = !existing.isOnStreetGrid && seedRoom.isOnStreetGrid;
      if (roomChanged || needsPlacement) {
        if (needsPlacement) addedExits++;
        updatedRooms[roomId] = existing.copyWith(
          exits: mergedExits,
          exitDoors: mergedDoors,
          cityX: existing.isOnStreetGrid ? existing.cityX : seedRoom.cityX,
          cityY: existing.isOnStreetGrid ? existing.cityY : seedRoom.cityY,
          streetFacing:
              existing.isOnStreetGrid ? existing.streetFacing : seedRoom.streetFacing,
          mapLabel:
              existing.isOnStreetGrid ? existing.mapLabel : seedRoom.mapLabel,
        );
      }
    });

    if (addedRooms == 0 && addedExits == 0) {
      return (state: state, addedRooms: 0, addedExits: 0);
    }

    return (
      state: state.copyWith(
        tick: state.tick + 1,
        rooms: updatedRooms,
      ),
      addedRooms: addedRooms,
      addedExits: addedExits,
    );
  }

  /// Paints or clears a [GridTileNode] at [coord] on [roomId]'s [OverheadGridSpec].
  /// Passing `kenneyAssetId == 'tile_floor_concrete'` or `null` clears any obstacle tile at [coord].
  static WorldStateSnapshot setRoomGridTile(
    WorldStateSnapshot state, {
    required String roomId,
    required GridCoordinate coord,
    String? kenneyAssetId,
    String? label,
  }) {
    final room = state.rooms[roomId];
    if (room == null) return state;

    final grid =
        room.gridSpec ?? OverheadGridSpec(anchorMarkerId: 'QR-${roomId.toUpperCase()}');
    if (!grid.isInBounds(coord)) return state;

    final tiles = grid.tiles.where((t) => t.coord != coord).toList();
    if (kenneyAssetId != null &&
        kenneyAssetId.isNotEmpty &&
        kenneyAssetId != 'tile_floor_concrete') {
      tiles.add(
        GridTileNode(
          coord: coord,
          kenneyAssetId: kenneyAssetId,
          label: label,
        ),
      );
    }

    final nextGrid = OverheadGridSpec(
      width: grid.width,
      height: grid.height,
      cellSizeMeters: grid.cellSizeMeters,
      anchorMarkerId: grid.anchorMarkerId,
      tiles: tiles,
      visitorSpawnPoints: grid.visitorSpawnPoints,
    );

    return upsertRoom(state, room.copyWith(gridSpec: nextGrid));
  }

  // ===========================================================================
  // 3. INTERACTIVE ROOM PROPS (`MooObject`) CRUD
  // ===========================================================================

  /// Creates or updates a [MooObject] prop inside [roomId].
  static WorldStateSnapshot upsertRoomProp(
    WorldStateSnapshot state,
    String roomId,
    MooObject prop,
  ) {
    final room = state.rooms[roomId];
    final cleanId = prop.id.trim();
    if (room == null || cleanId.isEmpty) return state;

    final props = List<MooObject>.from(room.objects);
    final idx = props.indexWhere((p) => p.id == cleanId);
    final savedProp = prop.copyWith(id: cleanId);
    if (idx >= 0) {
      props[idx] = savedProp;
    } else {
      props.add(savedProp);
    }

    final updatedRooms = Map<String, WorldRoom>.from(state.rooms)
      ..[roomId] = room.copyWith(objects: props);

    return state.copyWith(
      tick: state.tick + 1,
      rooms: updatedRooms,
    );
  }

  /// Deletes [propId] from [roomId] and removes references from [PageEncounter.featuredPropIds].
  static WorldStateSnapshot deleteRoomProp(
    WorldStateSnapshot state,
    String roomId,
    String propId,
  ) {
    final room = state.rooms[roomId];
    if (room == null) return state;

    final props = room.objects.where((p) => p.id != propId).toList();
    final updatedRooms = Map<String, WorldRoom>.from(state.rooms)
      ..[roomId] = room.copyWith(objects: props);

    final updatedEncounters = state.encounters.map(
      (k, enc) => MapEntry(
        k,
        enc.copyWith(
          featuredPropIds: enc.featuredPropIds
              .where((id) => id != propId)
              .toList(),
        ),
      ),
    );

    return state.copyWith(
      tick: state.tick + 1,
      rooms: updatedRooms,
      encounters: updatedEncounters,
    );
  }

  // ===========================================================================
  // 4. DIGITAL TWIN PAGE ENCOUNTERS & DRAMA ADS (`PageEncounter`) CRUD
  // ===========================================================================

  /// Creates or updates a [PageEncounter] (grid map, dossier, drama ad, screamsheet)
  /// and links its `imageId` to its target [WorldRoom].
  static WorldStateSnapshot upsertEncounter(
    WorldStateSnapshot state,
    PageEncounter encounter,
  ) {
    final cleanId = encounter.imageId.trim();
    if (cleanId.isEmpty) return state;

    final saved = encounter.copyWith(imageId: cleanId);
    final updatedEncounters = Map<String, PageEncounter>.from(state.encounters)
      ..[cleanId] = saved;

    final updatedRooms = <String, WorldRoom>{};
    state.rooms.forEach((rid, rm) {
      final without = rm.linkedPageIds.where((p) => p != cleanId).toList();
      if (rid == saved.roomId) {
        updatedRooms[rid] = rm.copyWith(linkedPageIds: [...without, cleanId]);
      } else {
        updatedRooms[rid] = rm.copyWith(linkedPageIds: without);
      }
    });

    return state.copyWith(
      tick: state.tick + 1,
      encounters: updatedEncounters,
      rooms: updatedRooms,
    );
  }

  /// Deletes a [PageEncounter] by `imageId` and unlinks it from all rooms.
  static WorldStateSnapshot deleteEncounter(
    WorldStateSnapshot state,
    String imageId,
  ) {
    if (!state.encounters.containsKey(imageId)) return state;

    final updatedEncounters = Map<String, PageEncounter>.from(state.encounters)
      ..remove(imageId);

    final updatedRooms = state.rooms.map(
      (rid, rm) => MapEntry(
        rid,
        rm.copyWith(
          linkedPageIds: rm.linkedPageIds.where((p) => p != imageId).toList(),
        ),
      ),
    );

    return state.copyWith(
      tick: state.tick + 1,
      encounters: updatedEncounters,
      rooms: updatedRooms,
    );
  }

  // ===========================================================================
  // 5. WORLD EVENTS & HEADLINES CRUD
  // ===========================================================================

  /// Appends a canonical [WorldEvent] (e.g., GM world broadcast or screamsheet headline).
  static WorldStateSnapshot appendWorldEvent(
    WorldStateSnapshot state,
    WorldEvent event,
  ) {
    return state.copyWith(
      tick: state.tick + 1,
      events: [...state.events, event],
    );
  }

  /// Removes a [WorldEvent] by `eventId`.
  static WorldStateSnapshot deleteWorldEvent(
    WorldStateSnapshot state,
    String eventId,
  ) {
    return state.copyWith(
      tick: state.tick + 1,
      events: state.events.where((e) => e.id != eventId).toList(),
    );
  }

  // ===========================================================================
  // 6. LIVE 5:8 FANZINE SPREAD PREVIEW BUILDER FOR `/terminal` COLUMNS 1 & 2
  // ===========================================================================

  /// Synthesizes live 5:8 [FanzinePage] sheets for Columns 1 & 2 of `/terminal`
  /// directly from the current [WorldStateSnapshot], reflecting all admin edits
  /// to players, possessions, rooms, props, and encounters in real time!
  static List<FanzinePage> buildAdminPreviewPages(WorldStateSnapshot state) {
    final pages = <FanzinePage>[];
    int pageNum = 1;

    // 1. Cover / Canonical World Overview Sheet
    final playerCount = state.entities.values
        .where((e) => e.role == EntityRole.player)
        .length;
    final npcCount = state.entities.values
        .where((e) => e.role != EntityRole.player)
        .length;
    final totalProps = state.rooms.values.fold<int>(
      0,
      (sum, r) => sum + r.objects.length,
    );

    final coverSvg = TerminalWorldEngine.buildTerminalCardSvgDataUri(
      badge: 'TERMINAL ADMIN DESK · ${state.currentWeekId}',
      headline: 'CANONICAL WORLD: ${state.worldId.toUpperCase()}',
      subhead:
          'TICK #${state.tick} · ${state.rooms.length} ROOMS · $playerCount PLAYERS · $npcCount NPCS',
      lines: [
        'INTERACTIVE PROPS (MOO OBJECTS): $totalProps',
        'DIGITAL TWIN ENCOUNTERS & ADS: ${state.encounters.length}',
        'CANONICAL WORLD EVENTS: ${state.events.length}',
        'ACTIVE WEBAR TABLETOP SESSIONS: ${state.arSessions.length}',
        'EDIT ELEMENTS IN COL 3 TO REFRESH LIVE SHEETS',
      ],
    );
    final coverMd =
        '# TERMINAL CANONICAL WORLD ATLAS\n'
        '## ${state.worldId} · ${state.currentWeekId} (Tick #${state.tick})\n\n'
        '* **Rooms:** ${state.rooms.length}\n'
        '* **Players:** $playerCount | **NPCs & Gang Enforcers:** $npcCount\n'
        '* **Interactive Props:** $totalProps | **Page Encounters:** ${state.encounters.length}';

    pages.add(
      FanzinePage(
        id: 'admin_preview_p$pageNum',
        pageNumber: pageNum++,
        imageId: 'terminal_admin_cover',
        imageUrl: coverSvg,
        gridUrl: coverSvg,
        listUrl: coverSvg,
        status: 'ready',
        templateId: 'terminal_screamsheet',
        sidePreference: 'right',
        is5x8: true,
        text: coverMd,
        textHtml: TextHtmlRenderer.renderToHtml(coverMd),
      ),
    );

    // 2. Room Overhead Tactical Grid Sheets
    for (final room in state.rooms.values) {
      final roomEnc = state.encounters.values
          .where((e) => e.roomId == room.id && e.templateId == 'terminal_grid_map')
          .firstOrNull;
      final shortCode =
          roomEnc?.shortCode ?? room.gridSpec?.anchorMarkerId ?? 'RMGRID';
      final imageId = roomEnc?.imageId ?? 'admin_room_${room.id}';

      final roomProps = room.objects.map((o) => o.kenneyAssetId).take(4).toList();
      final svg = room.gridSpec != null
          ? TerminalWorldEngine.buildOverheadGridSvgDataUri(
              room: room,
              state: state,
              shortCode: shortCode,
            )
          : TerminalWorldEngine.buildTerminalCardSvgDataUri(
              badge: 'WORLD ROOM · ${room.sectorId.toUpperCase()}',
              headline: room.title.toUpperCase(),
              subhead: 'EXITS: ${room.exits.keys.join(", ").toUpperCase()}',
              heroAssetId: room.objects.isNotEmpty
                  ? room.objects.first.kenneyAssetId
                  : 'tile_road_asphalt',
              showcaseAssetIds: roomProps.isNotEmpty
                  ? roomProps
                  : const ['prop_city_dumpster', 'prop_shipping_container'],
              lines: [
                room.description,
                'OCCUPANTS: ${room.occupantIds.length}',
                'PROPS: ${room.objects.map((o) => o.name).join(", ")}',
              ],
            );

      final occupantSummary = room.occupantIds
          .map((id) => state.entities[id])
          .whereType<WorldEntity>()
          .map(
            (e) =>
                '* **${e.handle}** (${e.role.name}, ${e.condition.name.toUpperCase()}, ${e.currentHp}/${e.maxHp} HP, ${e.credits}c) @ ${e.gridPos ?? "unplaced"}',
          )
          .join('\n');
      final propSummary = room.objects
          .map(
            (p) =>
                '* **${p.name}** (`${p.id}`) @ ${p.gridPos ?? "room"} — verbs: `${p.verbs.join(", ")}`',
          )
          .join('\n');

      final md =
          '# ${room.title}\n'
          '## Room ID: `${room.id}` · Sector: `${room.sectorId}`\n\n'
          '${room.description}\n\n'
          '### Occupants\n'
          '${occupantSummary.isEmpty ? "* None" : occupantSummary}\n\n'
          '### Props (`MooObject`)\n'
          '${propSummary.isEmpty ? "* None" : propSummary}';

      pages.add(
        FanzinePage(
          id: 'admin_preview_p$pageNum',
          pageNumber: pageNum++,
          imageId: imageId,
          imageUrl: svg,
          gridUrl: svg,
          listUrl: svg,
          status: 'ready',
          templateId: room.gridSpec != null
              ? 'terminal_grid_map'
              : 'terminal_dossier',
          sidePreference: 'left',
          is5x8: true,
          text: md,
          textHtml: TextHtmlRenderer.renderToHtml(md),
        ),
      );
    }

    // 3. Player & Crew Roster Dossier Sheets (Stats + Possessions)
    for (final entity in state.entities.values) {
      final possessionsLine = entity.inventory.isEmpty
          ? 'POSSESSIONS: (NONE)'
          : 'GEAR: ${entity.inventory.map((i) => "${i.name} x${i.quantity}").join(", ")}';
      final showcaseAssets = entity.inventory.isNotEmpty
          ? entity.inventory.map((i) => i.kenneyAssetId).take(4).toList()
          : const ['weapon_smg_blaster', 'prop_crate_grenades'];

      final svg = TerminalWorldEngine.buildTerminalCardSvgDataUri(
        badge:
            '${entity.role.name.toUpperCase()} DOSSIER · ${entity.condition.name.toUpperCase()}',
        headline: entity.handle.toUpperCase(),
        subhead:
            'HP ${entity.currentHp}/${entity.maxHp} · STR ${entity.str} DEX ${entity.dex} CON ${entity.con} · ${entity.credits}c',
        heroAssetId: entity.kenneyCharacterId,
        showcaseAssetIds: showcaseAssets,
        lines: [
          'ROOM: ${entity.currentRoomId} @ ${entity.gridPos ?? "(floor)"}',
          'RECORD: ${entity.wins}W / ${entity.losses}L · FACTION: ${entity.factionId}',
          possessionsLine,
          if (entity.pendingWeeklyOrder != null)
            'QUEUED ORDER: ${entity.pendingWeeklyOrder!}',
          if (entity.knownCodes.isNotEmpty)
            'CIPHER CODES: ${entity.knownCodes.join(", ")}',
        ],
      );

      final invMd = entity.inventory.isEmpty
          ? '* *(No possessions)*'
          : entity.inventory
                .map(
                  (i) =>
                      '* **${i.name}** x${i.quantity} (`${i.id}` · `${i.kenneyAssetId}`)',
                )
                .join('\n');

      final md =
          '# ${entity.handle} (`${entity.id}`)\n'
          '## ${entity.role.name.toUpperCase()} · ${entity.condition.name.toUpperCase()}\n\n'
          '${entity.bio}\n\n'
          '* **Stats:** HP ${entity.currentHp}/${entity.maxHp} | STR ${entity.str} | DEX ${entity.dex} | CON ${entity.con}\n'
          '* **Credits:** ${entity.credits}c | **Combat:** ${entity.wins}W - ${entity.losses}L\n'
          '* **Location:** `${entity.currentRoomId}` @ ${entity.gridPos ?? "unplaced"}\n\n'
          '### Possessions\n$invMd';

      pages.add(
        FanzinePage(
          id: 'admin_preview_p$pageNum',
          pageNumber: pageNum++,
          imageId: 'entity_sheet_${entity.id}',
          imageUrl: svg,
          gridUrl: svg,
          listUrl: svg,
          status: 'ready',
          templateId: 'terminal_dossier',
          sidePreference: 'right',
          is5x8: true,
          text: md,
          textHtml: TextHtmlRenderer.renderToHtml(md),
        ),
      );
    }

    // 4. Digital Twin Encounters & 1-Page Drama Ads (Excluding grid maps already rendered above)
    for (final enc in state.encounters.values) {
      if (enc.templateId == 'terminal_grid_map') continue;
      final room = state.rooms[enc.roomId];
      final hero = enc.featuredEntityIds.isNotEmpty
          ? state.entities[enc.featuredEntityIds.first]?.kenneyCharacterId
          : (enc.featuredPropIds.isNotEmpty
              ? room?.objects.where((o) => o.id == enc.featuredPropIds.first).firstOrNull?.kenneyAssetId
              : null);
      final showcase = [
        ...enc.featuredPropIds.map((pid) => room?.objects.where((o) => o.id == pid).firstOrNull?.kenneyAssetId).whereType<String>(),
        ...enc.featuredEntityIds.map((eid) => state.entities[eid]?.kenneyCharacterId).whereType<String>(),
      ].take(4).toList();

      final svg = TerminalWorldEngine.buildTerminalCardSvgDataUri(
        badge:
            '${enc.templateId.toUpperCase()} · QR ${enc.shortCode} · ${enc.isPublic ? "PUBLIC" : "PRIVATE"}',
        headline: enc.title,
        subhead: enc.subtitle.isEmpty ? 'ROOM: ${enc.roomId}' : enc.subtitle,
        heroAssetId: hero,
        showcaseAssetIds: showcase.isNotEmpty ? showcase : null,
        lines: enc.actions.isEmpty
            ? const ['NO CONTEXTUAL ACTIONS CONFIGURED']
            : enc.actions
                  .map((a) => '[${a.type.name}] ${a.label}')
                  .toList(),
      );

      final actionsMd = enc.actions.isEmpty
          ? '* *(No actions)*'
          : enc.actions
                .map(
                  (a) =>
                      '* **${a.label}** (`${a.commandEquivalent}`, `${a.type.name}`)',
                )
                .join('\n');

      final md =
          '# ${enc.title}\n'
          '## Shortcode: `${enc.shortCode}` · Image ID: `${enc.imageId}`\n\n'
          '${enc.subtitle}\n\n'
          '* **Visibility:** ${enc.isPublic ? "Public Forever" : "Private Mailed Turn"}\n'
          '* **Room:** `${enc.roomId}`\n\n'
          '### `[terminal]` Button Options\n$actionsMd';

      pages.add(
        FanzinePage(
          id: 'admin_preview_p$pageNum',
          pageNumber: pageNum++,
          imageId: enc.imageId,
          imageUrl: svg,
          gridUrl: svg,
          listUrl: svg,
          status: 'ready',
          templateId: enc.templateId,
          sidePreference: 'either',
          is5x8: true,
          text: md,
          textHtml: TextHtmlRenderer.renderToHtml(md),
        ),
      );
    }

    return pages;
  }
}
