import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../../utils/web_utils.dart';

/// Admin CRUD, street-grid building placement, live ASCII city map preview,
/// and interactive WebAR Tactical Grid Painter for canonical + live [WorldRoom]s.
class TerminalAdminRoomsView extends StatefulComponent {
  final WorldStateSnapshot worldState;
  final Map<String, WorldRoom> liveRooms;
  final void Function(WorldStateSnapshot next, String summary) onCommitWorld;
  final Future<void> Function(WorldRoom room, String summary)? onUpsertLiveRoom;
  final Future<void> Function(String roomId, String title)? onDeleteLiveRoom;
  final Future<void> Function(
    String oldRoomId,
    WorldRoom newRoom,
    String summary,
  )? onRenameLiveRoom;

  const TerminalAdminRoomsView({
    required this.worldState,
    required this.onCommitWorld,
    this.liveRooms = const {},
    this.onUpsertLiveRoom,
    this.onDeleteLiveRoom,
    this.onRenameLiveRoom,
    super.key,
  });

  @override
  State<TerminalAdminRoomsView> createState() => _TerminalAdminRoomsViewState();
}

class _TerminalAdminRoomsViewState extends State<TerminalAdminRoomsView> {
  bool _showCreateForm = false;
  bool _showCityMapPreview = true;
  String? _editingRoomId;
  String? _paintingGridRoomId;
  String _selectedBrushAssetId = 'tile_wall_reinforced';
  String? _confirmDeleteRoomId;

  // Room form state
  String _rId = '';
  String? _rIdError;
  String _rSectorId = 'sector_7g';
  String _rTitle = '';
  String _rDescription = '';
  String _rOwnerCrewId = '';
  String _rExitsSpec = '';
  bool _rHasGrid = true;
  String _rGridW = '8';
  String _rGridH = '10';
  String _rAnchorId = '';

  // Multiselect Room Features (4 toggleable capabilities)
  bool _rSafeZone = false;
  bool _rHasLockingDoor = false;
  bool _rIsCloneVatExit = false;
  bool _rIsCubeHotelLobby = false;

  // Street Grid Placement state (building entrance link only; neighbors stay independent)
  bool _rOnStreetGrid = false;
  int _rBlockX = 0;
  int _rBlockY = 0;
  int _rLotX = 0;
  int _rLotY = 0;
  String _rStreetFacing = 'north';
  String _rMapLabel = '';

  CityGridMap _currentCityMap(Iterable<WorldRoom> rooms) =>
      CityGridMap.createSector7GSeed().withRoomPlacements(rooms);

  Map<String, WorldRoom> _mergedRooms() => {
        ...component.worldState.rooms,
        ...component.liveRooms,
      };

  void _openCreateForm() {
    final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
    setState(() {
      _showCreateForm = true;
      _editingRoomId = null;
      _rId = 'room_node_$stamp';
      _rIdError = null;
      _rSectorId = 'sector_7g';
      _rTitle = '';
      _rDescription = '';
      _rOwnerCrewId = '';
      _rExitsSpec = 'out=${TerminalWorldEngine.alleyRoomId}';
      _rHasGrid = true;
      _rGridW = '8';
      _rGridH = '10';
      _rAnchorId = 'QR-RM-$stamp';
      _rSafeZone = false;
      _rHasLockingDoor = false;
      _rIsCloneVatExit = false;
      _rIsCubeHotelLobby = false;
      _rOnStreetGrid = false;
      _rBlockX = 0;
      _rBlockY = 0;
      _rLotX = 0;
      _rLotY = 0;
      _rStreetFacing = 'north';
      _rMapLabel = '';
    });
  }

  void _openEditForm(WorldRoom room) {
    final baseMap = CityGridMap.createSector7GSeed();
    int bx = 0;
    int by = 0;
    int lx = 0;
    int ly = 0;
    if (room.isOnStreetGrid) {
      final info = baseMap.describeCell(room.cityX!, room.cityY!);
      bx = (info.blockX ?? 0).clamp(0, baseMap.blockCols - 1);
      by = (info.blockY ?? 0).clamp(0, baseMap.blockRows - 1);
      lx = (info.lotX ?? 0).clamp(0, CityGridMap.blockSize - 1);
      ly = (info.lotY ?? 0).clamp(0, CityGridMap.blockSize - 1);
    }

    setState(() {
      _showCreateForm = false;
      _editingRoomId = room.id;
      _rId = room.id;
      _rIdError = null;
      _rSectorId = room.sectorId;
      _rTitle = room.title;
      _rDescription = room.description;
      _rOwnerCrewId = room.ownerCrewId ?? '';
      _rExitsSpec = room.exits.entries
          .map((e) => '${e.key}=${e.value}')
          .join(', ');
      _rHasGrid = room.gridSpec != null;
      _rGridW = (room.gridSpec?.width ?? 8).toString();
      _rGridH = (room.gridSpec?.height ?? 10).toString();
      _rAnchorId =
          room.gridSpec?.anchorMarkerId ?? 'QR-${room.id.toUpperCase()}';
      _rSafeZone = room.safeZone;
      _rHasLockingDoor = room.hasLockingDoor;
      _rIsCloneVatExit = room.isCloneVatExit;
      _rIsCubeHotelLobby = room.isCubeHotelLobby;
      _rOnStreetGrid = room.isOnStreetGrid;
      _rBlockX = bx;
      _rBlockY = by;
      _rLotX = lx;
      _rLotY = ly;
      _rStreetFacing = room.streetFacing ?? 'north';
      _rMapLabel = room.mapLabel ?? '';
    });
  }

  Map<String, String> _parseExits(String raw) {
    final map = <String, String>{};
    for (final part in raw.split(',')) {
      final eq = part.indexOf('=');
      if (eq > 0) {
        final dir = part.substring(0, eq).trim().toLowerCase();
        final target = part.substring(eq + 1).trim();
        if (dir.isNotEmpty && target.isNotEmpty) {
          map[dir] = target;
        }
      }
    }
    return map;
  }

  void _saveRoomForm({WorldRoom? existing}) {
    final oldId = existing?.id;
    final cleanId = _rId.trim();
    final cleanTitle = _rTitle.trim();
    final allIds = {
      ...component.worldState.rooms.keys,
      ...component.liveRooms.keys,
    };
    final idErr = TerminalAdminEngine.validateRoomId(
      cleanId,
      existingRoomIds: allIds,
      currentRoomId: oldId,
    );
    if (idErr != null) {
      setState(() => _rIdError = idErr);
      return;
    }
    if (cleanTitle.isEmpty) return;

    OverheadGridSpec? gridSpec;
    if (_rHasGrid) {
      final w = (int.tryParse(_rGridW) ?? 8).clamp(4, 16);
      final h = (int.tryParse(_rGridH) ?? 10).clamp(4, 16);
      final existingTiles = (existing?.gridSpec?.tiles ?? const [])
          .where((t) => t.coord.x < w && t.coord.y < h)
          .toList();
      gridSpec = OverheadGridSpec(
        width: w,
        height: h,
        anchorMarkerId: _rAnchorId.trim().isEmpty
            ? 'QR-${cleanId.toUpperCase()}'
            : _rAnchorId.trim(),
        tiles: existingTiles,
        visitorSpawnPoints: existing?.gridSpec?.visitorSpawnPoints ??
            const [GridCoordinate(3, 8), GridCoordinate(4, 8)],
      );
    }

    final int? cityX = _rOnStreetGrid
        ? CityGridMap.lotCoord(_rBlockX, _rLotX)
        : null;
    final int? cityY = _rOnStreetGrid
        ? CityGridMap.lotCoord(_rBlockY, _rLotY)
        : null;
    final String? streetFacing = _rOnStreetGrid ? _rStreetFacing : null;
    final String? mapLabel = _rOnStreetGrid && _rMapLabel.trim().isNotEmpty
        ? _rMapLabel.trim()
        : null;

    final nextExits = _parseExits(_rExitsSpec);
    final reconciledExitDoors = <String, String>{};
    if (_rHasLockingDoor && existing != null && existing.exitDoors.isNotEmpty) {
      // Track which door belonged to each target room so moving an exit
      // (e.g. north=room_apt_201 -> west=room_apt_201) moves its door binding,
      // while removing an exit drops the stale door instead of blocking a new exit.
      final doorByTargetRoom = <String, String>{};
      existing.exitDoors.forEach((oldDir, doorId) {
        final oldTarget = existing.exits[oldDir];
        if (oldTarget != null && oldTarget.isNotEmpty) {
          doorByTargetRoom[oldTarget] = doorId;
        }
      });
      nextExits.forEach((dir, target) {
        final oldTarget = existing.exits[dir];
        if (oldTarget == target && existing.exitDoors.containsKey(dir)) {
          reconciledExitDoors[dir] = existing.exitDoors[dir]!;
        } else if (doorByTargetRoom.containsKey(target)) {
          reconciledExitDoors[dir] = doorByTargetRoom[target]!;
        }
      });
    }

    // Preserve predefined special access modes (`private_owner`, `one_way_spawn`)
    // on cubes/vats while letting standard rooms toggle `locked_door` vs `public`.
    final existingMode = existing?.accessMode ?? 'public';
    final nextAccessMode = (existingMode == 'private_owner' ||
            existingMode == 'one_way_spawn')
        ? existingMode
        : (_rHasLockingDoor ? 'locked_door' : 'public');

    final room = WorldRoom(
      id: cleanId,
      sectorId: _rSectorId.trim().isEmpty ? 'sector_7g' : _rSectorId.trim(),
      title: cleanTitle,
      description: _rDescription.trim(),
      exits: nextExits,
      linkedPageIds: existing?.linkedPageIds ?? const [],
      gridSpec: gridSpec,
      objects: existing?.objects ?? const [],
      occupantIds: existing?.occupantIds ?? const [],
      ownerCrewId: _rOwnerCrewId.trim().isEmpty ? null : _rOwnerCrewId.trim(),
      accessMode: nextAccessMode,
      safeZone: _rSafeZone,
      reentryBlocked: existing?.reentryBlocked ?? false,
      ownerId: existing?.ownerId,
      doorObjectId: _rHasLockingDoor ? existing?.doorObjectId : null,
      exitDoors: reconciledExitDoors,
      cityX: cityX,
      cityY: cityY,
      streetFacing: streetFacing,
      mapLabel: mapLabel,
      isCloneVatExit: _rIsCloneVatExit,
      isCubeHotelLobby: _rIsCubeHotelLobby,
    );

    final isRenamed = oldId != null && oldId != cleanId;
    final wasCanonical =
        oldId != null && component.worldState.rooms.containsKey(oldId);
    final wasLive =
        oldId != null && component.liveRooms.containsKey(oldId);

    setState(() {
      _showCreateForm = false;
      _editingRoomId = null;
      _rIdError = null;
    });

    if (wasLive && !wasCanonical) {
      if (isRenamed && component.onRenameLiveRoom != null) {
        component.onRenameLiveRoom!(
          oldId,
          room,
          'Renamed live room "$oldId" → "$cleanId"',
        );
      } else if (component.onUpsertLiveRoom != null) {
        component.onUpsertLiveRoom!(
          room,
          'Updated live room "${room.title}"',
        );
      }
      return;
    }

    if (isRenamed) {
      final renamed = TerminalAdminEngine.renameRoom(
        component.worldState,
        oldRoomId: oldId,
        newRoomId: cleanId,
        updatedRoom: room,
        extraExistingIds: component.liveRooms.keys.toSet(),
      );
      if (renamed.error != null) {
        setState(() {
          _editingRoomId = oldId;
          _rIdError = renamed.error;
        });
        return;
      }
      var renamedState = renamed.state;
      var summary = 'Renamed room "$oldId" → "$cleanId"';
      if (room.isCloneVatExit) {
        final tplRes =
            TerminalAdminEngine.ensureCloneTemplateNpc(renamedState, room);
        renamedState = tplRes.state;
        if (tplRes.created) {
          summary = '$summary (+ clone template NPC)';
        }
      }
      component.onCommitWorld(renamedState, summary);
      if (wasLive && component.onRenameLiveRoom != null) {
        component.onRenameLiveRoom!(
          oldId,
          room,
          'Synced renamed live room "$oldId" → "$cleanId"',
        );
      }
      return;
    }

    var next = TerminalAdminEngine.upsertRoom(component.worldState, room);
    var summary = existing == null
        ? 'Created room "${room.title}"'
        : 'Updated room "${room.title}"';
    if (room.isCloneVatExit) {
      final tplRes = TerminalAdminEngine.ensureCloneTemplateNpc(next, room);
      next = tplRes.state;
      if (tplRes.created) {
        summary = '$summary (+ clone template NPC)';
      }
    }
    component.onCommitWorld(next, summary);
    // Keep live room override in sync if the room exists in both places.
    if (wasLive && component.onUpsertLiveRoom != null) {
      component.onUpsertLiveRoom!(
        room,
        'Synced live room "${room.title}"',
      );
    }
  }

  @override
  Component build(BuildContext context) {
    final merged = _mergedRooms();
    final rooms = merged.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final cityMap = _currentCityMap(rooms);
    final grouped = _groupRoomsIntoBuildings(merged);

    final canonicalCount = component.worldState.rooms.length;
    final liveOnlyCount = component.liveRooms.keys
        .where((id) => !component.worldState.rooms.containsKey(id))
        .length;

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 10px; width: 100%;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap;',
          },
          [
            div([
              span(
                [Component.text('WORLD ROOMS & MAP (${rooms.length})')],
                attributes: const {
                  'style':
                      'font-size: 10px; font-weight: 900; color: #475569; letter-spacing: 0.6px; display: block;',
                },
              ),
              span(
                [
                  Component.text(
                    '$canonicalCount canonical · $liveOnlyCount live-only · ${grouped.buildings.length} building${grouped.buildings.length == 1 ? "" : "s"}',
                  ),
                ],
                attributes: const {
                  'style': 'font-size: 9px; color: #64748b;',
                },
              ),
            ]),
            div(
              attributes: const {'style': 'display: flex; gap: 6px;'},
              [
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 5px 9px; font-size: 10px; font-weight: bold; background: #f1f5f9; '
                        'color: #0f172a; border: 1px solid #cbd5e1; border-radius: 6px; cursor: pointer;',
                  },
                  events: {
                    'click': (_) =>
                        setState(() => _showCityMapPreview = !_showCityMapPreview),
                  },
                  [
                    Component.text(
                      _showCityMapPreview ? 'hide map' : 'show map',
                    ),
                  ],
                ),
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 5px 10px; font-size: 11px; font-weight: bold; background: #0f172a; '
                        'color: #00FF41; border: none; border-radius: 6px; cursor: pointer;',
                  },
                  events: {
                    'click': (e) => _showCreateForm
                        ? setState(() => _showCreateForm = false)
                        : _openCreateForm(),
                  },
                  [Component.text(_showCreateForm ? 'cancel' : '+ new room')],
                ),
              ],
            ),
          ],
        ),

        if (_showCityMapPreview)
          pre(
            [Component.text(cityMap.renderAscii())],
            classes: 'terminal-ascii-block',
            attributes: const {
              'style': 'color: #00FF41; max-height: 300px;',
            },
          ),

        if (_showCreateForm) _buildRoomEditorCard(existing: null, cityMap: cityMap),

        for (final building in grouped.buildings)
          _buildBuildingContainer(building, cityMap: cityMap),

        if (grouped.standalone.isNotEmpty) ...[
          if (grouped.buildings.isNotEmpty)
            span(
              [
                Component.text(
                  'UNPLACED / STANDALONE ROOMS (${grouped.standalone.length})',
                ),
              ],
              attributes: const {
                'style':
                    'font-size: 9px; font-weight: 900; color: #64748b; letter-spacing: 0.6px; margin-top: 4px;',
              },
            ),
          for (final room in grouped.standalone)
            _editingRoomId == room.id
                ? _buildRoomEditorCard(existing: room, cityMap: cityMap)
                : _buildRoomCard(room, cityMap: cityMap),
        ],
      ],
    );
  }

  /// Groups rooms connected to the street grid into building "folders".
  ///
  /// Each room with `isOnStreetGrid == true` becomes the top entrance card of its
  /// own container. Multi-source BFS assigns every reachable interior room to
  /// the nearest building entrance (stopping at other street-connected entrances
  /// and ignoring temporary `cube_*` / `vat_*` / synthesized `street_*` rooms).
  ({
    List<({WorldRoom entrance, List<WorldRoom> interiors})> buildings,
    List<WorldRoom> standalone,
  }) _groupRoomsIntoBuildings(Map<String, WorldRoom> merged) {
    final entrances = merged.values
        .where((r) => r.isOnStreetGrid)
        .toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

    final entranceIds = entrances.map((r) => r.id).toSet();
    final ownerByRoomId = <String, String>{};
    final queue = <({String roomId, String buildingId})>[];

    for (final ent in entrances) {
      ownerByRoomId[ent.id] = ent.id;
      queue.add((roomId: ent.id, buildingId: ent.id));
    }

    // Also include reverse links (e.g., if room X exits into entrance E, it belongs
    // to E's building even when E only links one way or exits were edited partially).
    var head = 0;
    while (head < queue.length) {
      final item = queue[head++];
      final curr = merged[item.roomId];
      if (curr == null) continue;
      for (final targetId in curr.exits.values) {
        if (targetId.isEmpty ||
            targetId.startsWith('street_') ||
            targetId.startsWith('cube_') ||
            targetId.startsWith('vat_')) {
          continue;
        }
        if (entranceIds.contains(targetId)) continue;
        if (!merged.containsKey(targetId)) continue;
        if (ownerByRoomId.containsKey(targetId)) continue;
        ownerByRoomId[targetId] = item.buildingId;
        queue.add((roomId: targetId, buildingId: item.buildingId));
      }
    }

    // Nest temporary sleeper cubes (`cube_*`) with their hotel lobby's building,
    // and Clone Vats (`vat_*`) with their exit room's building.
    for (final room in merged.values) {
      if (entranceIds.contains(room.id) || ownerByRoomId.containsKey(room.id)) {
        continue;
      }
      if (!room.id.startsWith('cube_') && !room.id.startsWith('vat_')) {
        continue;
      }
      final preferredTargets = room.id.startsWith('cube_')
          ? [room.exits['lobby'], room.exits['out'], ...room.exits.values]
          : [room.exits['out'], room.exits['exit'], ...room.exits.values];
      for (final targetId in preferredTargets) {
        if (targetId == null || targetId.isEmpty) continue;
        final ownerBuildingId = ownerByRoomId[targetId];
        if (ownerBuildingId != null) {
          ownerByRoomId[room.id] = ownerBuildingId;
          break;
        }
      }
    }

    final interiorsByBuilding = <String, List<WorldRoom>>{
      for (final ent in entrances) ent.id: <WorldRoom>[],
    };
    final standalone = <WorldRoom>[];

    for (final room in merged.values) {
      if (entranceIds.contains(room.id)) continue;
      final bId = ownerByRoomId[room.id];
      if (bId != null) {
        interiorsByBuilding[bId]!.add(room);
      } else {
        standalone.add(room);
      }
    }

    for (final list in interiorsByBuilding.values) {
      list.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    }
    standalone.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );

    return (
      buildings: [
        for (final ent in entrances)
          (entrance: ent, interiors: interiorsByBuilding[ent.id]!),
      ],
      standalone: standalone,
    );
  }

  Component _buildBuildingContainer(
    ({WorldRoom entrance, List<WorldRoom> interiors}) building, {
    required CityGridMap cityMap,
  }) {
    final ent = building.entrance;
    final interiors = building.interiors;
    final totalCount = 1 + interiors.length;
    final rawLabel = (ent.mapLabel ?? '').trim();
    final buildingName = rawLabel.isNotEmpty ? rawLabel : ent.title;
    final addr = cityMap.addressSummary(ent.cityX!, ent.cityY!);
    final facing = (ent.streetFacing ?? 'north').toUpperCase();

    return div(
      attributes: const {
        'style':
            'background: #f0f9ff; border: 2px solid #0284c7; border-radius: 10px; '
            'padding: 8px; display: flex; flex-direction: column; gap: 6px;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; padding: 0 2px;',
          },
          [
            span(
              [
                Component.text('BUILDING: $buildingName'),
              ],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 900; color: #0369a1; letter-spacing: 0.4px;',
              },
            ),
            span(
              [
                Component.text(
                  '$addr · Facing $facing · $totalCount room${totalCount == 1 ? "" : "s"}',
                ),
              ],
              attributes: const {
                'style':
                    'font-size: 9px; font-weight: bold; color: #0c4a6e; font-family: "JetBrains Mono", monospace;',
              },
            ),
          ],
        ),

        // Entrance room is always first at the top of the building container
        _editingRoomId == ent.id
            ? _buildRoomEditorCard(existing: ent, cityMap: cityMap)
            : _buildRoomCard(ent, cityMap: cityMap, isBuildingEntrance: true),

        // Connected interior rooms nested visually inside the building folder
        if (interiors.isNotEmpty)
          div(
            attributes: const {
              'style':
                  'display: flex; flex-direction: column; gap: 6px; margin-left: 12px; '
                  'padding-left: 10px; border-left: 2px dashed #7dd3fc;',
            },
            [
              for (final room in interiors)
                _editingRoomId == room.id
                    ? _buildRoomEditorCard(existing: room, cityMap: cityMap)
                    : _buildRoomCard(room, cityMap: cityMap),
            ],
          ),
      ],
    );
  }

  Component _buildRoomCard(
    WorldRoom room, {
    required CityGridMap cityMap,
    bool isBuildingEntrance = false,
  }) {
    final isPainting = _paintingGridRoomId == room.id;
    final isCanonical = component.worldState.rooms.containsKey(room.id);
    final isLive = component.liveRooms.containsKey(room.id);
    final canPaintCanonical = isCanonical && room.gridSpec != null;
    final canDelete = isCanonical
        ? component.worldState.rooms.length > 1
        : (isLive && component.onDeleteLiveRoom != null);

    return div(
      attributes: const {
        'style':
            'background: white; border: 1px solid #cbd5e1; border-radius: 8px; padding: 12px; '
            'display: flex; flex-direction: column; gap: 8px;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: flex-start; gap: 8px;',
          },
          [
            div([
              div(
                attributes: const {
                  'style': 'display: flex; align-items: center; gap: 5px; flex-wrap: wrap;',
                },
                [
                  span(
                    [Component.text(room.title)],
                    attributes: const {
                      'style': 'font-size: 13px; font-weight: 800; color: #0f172a;',
                    },
                  ),
                  if (isBuildingEntrance)
                    span(
                      [Component.text('ENTRANCE')],
                      attributes: const {
                        'style':
                            'font-size: 8px; font-weight: 900; padding: 1px 5px; border-radius: 3px; '
                            'background: #0284c7; color: #ffffff;',
                      },
                    ),
                  if (isCanonical)
                    span(
                      [Component.text('CANONICAL')],
                      attributes: const {
                        'style':
                            'font-size: 8px; font-weight: 900; padding: 1px 5px; border-radius: 3px; '
                            'background: #e2e8f0; color: #334155;',
                      },
                    ),
                  if (isLive)
                    span(
                      [Component.text('LIVE')],
                      attributes: const {
                        'style':
                            'font-size: 8px; font-weight: 900; padding: 1px 5px; border-radius: 3px; '
                            'background: #dbeafe; color: #1d4ed8;',
                      },
                    ),
                ],
              ),
              span(
                [
                  Component.text(
                    'ID: ${room.id} · Sector: ${room.sectorId} · Occupants: ${room.occupantIds.length} · Props: ${room.objects.length}',
                  ),
                ],
                attributes: const {
                  'style':
                      'font-size: 10px; color: #64748b; display: block; margin-top: 2px;',
                },
              ),
            ]),
            div(
              attributes: const {'style': 'display: flex; gap: 4px;'},
              [
                if (canPaintCanonical)
                  button(
                    attributes: {
                      'type': 'button',
                      'style':
                          'padding: 3px 8px; font-size: 10px; font-weight: bold; '
                          'background: ${isPainting ? "#0f172a" : "#f3f0fb"}; '
                          'color: ${isPainting ? "#00FF41" : "#6750A4"}; '
                          'border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer;',
                    },
                    events: {
                      'click': (e) => setState(
                        () => _paintingGridRoomId = isPainting ? null : room.id,
                      ),
                    },
                    [Component.text(isPainting ? 'done grid' : 'paint grid')],
                  ),
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 3px 8px; font-size: 10px; font-weight: bold; background: #f8fafc; '
                        'color: #334155; border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer;',
                  },
                  events: {'click': (e) => _openEditForm(room)},
                  [Component.text('edit')],
                ),
                if (canDelete)
                  if (_confirmDeleteRoomId == room.id)
                    button(
                      attributes: const {
                        'type': 'button',
                        'style':
                            'padding: 3px 8px; font-size: 10px; font-weight: bold; background: #dc2626; '
                            'color: white; border: none; border-radius: 4px; cursor: pointer;',
                      },
                      events: {
                        'click': (e) {
                          setState(() => _confirmDeleteRoomId = null);
                          if (isCanonical) {
                            final next = TerminalAdminEngine.deleteRoom(
                              component.worldState,
                              room.id,
                            );
                            component.onCommitWorld(
                              next,
                              'Deleted room "${room.title}"',
                            );
                          } else if (isLive &&
                              component.onDeleteLiveRoom != null) {
                            component.onDeleteLiveRoom!(room.id, room.title);
                          }
                        },
                      },
                      [Component.text('confirm')],
                    )
                  else
                    button(
                      attributes: const {
                        'type': 'button',
                        'style':
                            'padding: 3px 8px; font-size: 10px; font-weight: bold; background: #fff1f2; '
                            'color: #be123c; border: 1px solid #fecdd3; border-radius: 4px; cursor: pointer;',
                      },
                      events: {
                        'click': (e) =>
                            setState(() => _confirmDeleteRoomId = room.id),
                      },
                      [Component.text('delete')],
                    ),
              ],
            ),
          ],
        ),

        if (room.description.isNotEmpty)
          span(
            [Component.text(room.description)],
            attributes: const {
              'style': 'font-size: 11px; color: #475569; line-height: 1.35;',
            },
          ),

        div(
          attributes: const {
            'style':
                'display: flex; gap: 6px; flex-wrap: wrap; font-size: 10px; color: #334155;',
          },
          [
            span(
              [
                Component.text(
                  room.exits.isEmpty
                      ? 'Exits: none'
                      : 'Exits: ${room.exits.entries.map((e) => "${e.key} → ${e.value}").join(" | ")}',
                ),
              ],
              attributes: const {
                'style':
                    'background: #f1f5f9; padding: 2px 6px; border-radius: 4px;',
              },
            ),
            if (room.isOnStreetGrid)
              span(
                [
                  Component.text(
                    'Map: ${cityMap.addressSummary(room.cityX!, room.cityY!)} · (${room.cityX}, ${room.cityY}) · Facing ${(room.streetFacing ?? "north").toUpperCase()}',
                  ),
                ],
                attributes: const {
                  'style':
                      'background: #e0f2fe; color: #0369a1; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
                },
              ),
            if (room.gridSpec != null)
              span(
                [
                  Component.text(
                    'Grid: ${room.gridSpec!.width}×${room.gridSpec!.height} · Anchor: ${room.gridSpec!.anchorMarkerId}',
                  ),
                ],
                attributes: const {
                  'style':
                      'background: #ecfdf5; color: #065f46; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
                },
              ),
            if (room.safeZone)
              span(
                [Component.text('SAFE ZONE')],
                attributes: const {
                  'style':
                      'background: #fef9c3; color: #854d0e; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
                },
              ),
            if (room.hasLockingDoor)
              span(
                [Component.text('LOCKING DOOR')],
                attributes: const {
                  'style':
                      'background: #fee2e2; color: #991b1b; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
                },
              ),
            if (room.isCloneVatExit)
              span(
                [Component.text('CLONE VAT EXIT')],
                attributes: const {
                  'style':
                      'background: #dcfce7; color: #166534; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
                },
              ),
            if (room.isCubeHotelLobby)
              span(
                [Component.text('CUBE LOBBY')],
                attributes: const {
                  'style':
                      'background: #f3e8ff; color: #6b21a8; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
                },
              ),
          ],
        ),

        if (isPainting && canPaintCanonical) _buildInteractiveGridPainter(room),
      ],
    );
  }

  Component _buildInteractiveGridPainter(WorldRoom room) {
    final grid = room.gridSpec!;
    const brushes = <String, String>{
      'tile_wall_reinforced': '██ Wall',
      'tile_door_roll_shutter': '== Shutter Door',
      'prop_cargo_pallet': '[] Cargo Cover',
      'prop_cyberdeck_desk': 'PC Subnet Desk',
      'tile_floor_concrete': '·· Clear Floor',
    };

    return div(
      attributes: const {
        'style':
            'background: #0f172a; color: #f8fafc; border-radius: 8px; padding: 10px; '
            'display: flex; flex-direction: column; gap: 8px;',
      },
      [
        span(
          [
            Component.text(
              'CLICK TILES TO PAINT (${grid.width}×${grid.height}) — UPDATES SPREAD LIVE:',
            ),
          ],
          attributes: const {
            'style': 'font-size: 10px; font-weight: bold; color: #00FF41;',
          },
        ),
        div(
          attributes: const {'style': 'display: flex; gap: 4px; flex-wrap: wrap;'},
          [
            for (final entry in brushes.entries)
              button(
                attributes: {
                  'type': 'button',
                  'style':
                      'padding: 3px 7px; font-size: 10px; font-weight: bold; border-radius: 4px; cursor: pointer; '
                      'background: ${_selectedBrushAssetId == entry.key ? "#00FF41" : "#1e293b"}; '
                      'color: ${_selectedBrushAssetId == entry.key ? "#0f172a" : "#e2e8f0"}; '
                      'border: 1px solid #334155;',
                },
                events: {
                  'click': (e) =>
                      setState(() => _selectedBrushAssetId = entry.key),
                },
                [Component.text(entry.value)],
              ),
          ],
        ),
        div(
          attributes: {
            'style':
                'display: grid; grid-template-columns: repeat(${grid.width}, 28px); gap: 2px; justify-content: center;',
          },
          [
            for (int y = 0; y < grid.height; y++)
              for (int x = 0; x < grid.width; x++)
                _buildGridCellButton(room, GridCoordinate(x, y)),
          ],
        ),
      ],
    );
  }

  Component _buildGridCellButton(WorldRoom room, GridCoordinate coord) {
    final tile = room.gridSpec!.tileAt(coord);
    String glyph = tile != null
        ? KenneyAssetCatalog.getOrFallback(tile.kenneyAssetId).printGlyph
        : '·';
    for (final p in room.objects) {
      if (p.gridPos == coord) {
        glyph = KenneyAssetCatalog.getOrFallback(p.kenneyAssetId).printGlyph;
      }
    }
    for (final occId in room.occupantIds) {
      final ent = component.worldState.entities[occId];
      if (ent?.gridPos == coord) {
        glyph =
            KenneyAssetCatalog.getOrFallback(ent!.kenneyCharacterId).printGlyph;
      }
    }

    final isWall = tile?.kenneyAssetId == 'tile_wall_reinforced';
    return button(
      attributes: {
        'type': 'button',
        'title': '(${coord.x}, ${coord.y})',
        'style':
            'width: 28px; height: 26px; padding: 0; font-family: monospace; font-size: 10px; font-weight: bold; '
            'background: ${isWall ? "#334155" : "#020617"}; color: ${isWall ? "#f8fafc" : "#00FF41"}; '
            'border: 1px solid #1e293b; border-radius: 3px; cursor: pointer;',
      },
      events: {
        'click': (e) {
          final next = TerminalAdminEngine.setRoomGridTile(
            component.worldState,
            roomId: room.id,
            coord: coord,
            kenneyAssetId: _selectedBrushAssetId,
          );
          component.onCommitWorld(
            next,
            'Updated tile $coord in ${room.title}',
          );
        },
      },
      [Component.text(glyph)],
    );
  }

  Component _buildRoomFeaturesSection() {
    Component featureItem({
      required String idKey,
      required String label,
      required String description,
      required bool checked,
      required void Function(bool) onToggle,
    }) {
      final roomTag = _editingRoomId ?? 'new';
      return div(
        attributes: {
          'style':
              'display: flex; align-items: flex-start; gap: 7px; padding: 5px 7px; '
              'border-radius: 5px; '
              'background: ${checked ? "#ecfdf5" : "#f8fafc"}; '
              'border: 1px solid ${checked ? "#6ee7b7" : "#e2e8f0"}; cursor: pointer;',
        },
        events: {'click': (_) => onToggle(!checked)},
        [
          input(
            key: ValueKey('room-feature-$roomTag-$idKey-$checked'),
            type: InputType.checkbox,
            attributes: {
              'id': 'room-feature-$idKey',
              if (checked) 'checked': 'true',
              'style': 'margin-top: 2px; cursor: pointer;',
            },
            events: {
              'click': (e) {
                e.stopPropagation();
              },
              'change': (_) => onToggle(!checked),
            },
          ),
          div([
            span(
              [Component.text(label)],
              attributes: const {
                'style':
                    'font-size: 10.5px; font-weight: bold; color: #0f172a; display: block;',
              },
            ),
            span(
              [Component.text(description)],
              attributes: const {
                'style': 'font-size: 9px; color: #64748b; display: block;',
              },
            ),
          ]),
        ],
      );
    }

    return div(
      attributes: const {
        'style':
            'background: #ffffff; border: 1px solid #cbd5e1; border-radius: 6px; padding: 9px; '
            'display: flex; flex-direction: column; gap: 6px;',
      },
      [
        span(
          [Component.text('ROOM FEATURES (MULTISELECT)')],
          attributes: const {
            'style':
                'font-size: 9px; font-weight: 900; color: #475569; letter-spacing: 0.5px;',
          },
        ),
        div(
          attributes: const {
            'style':
                'display: grid; grid-template-columns: repeat(auto-fit, minmax(175px, 1fr)); gap: 6px;',
          },
          [
            featureItem(
              idKey: 'safe_zone',
              label: 'Safe zone',
              description: 'Weapons & PvP locked out inside this room.',
              checked: _rSafeZone,
              onToggle: (v) => setState(() => _rSafeZone = v),
            ),
            featureItem(
              idKey: 'locking_door',
              label: 'Locking door',
              description: 'Room uses lockable door/keypad access control.',
              checked: _rHasLockingDoor,
              onToggle: (v) => setState(() => _rHasLockingDoor = v),
            ),
            featureItem(
              idKey: 'clone_vat_exit',
              label: 'Clone vat exit',
              description: 'Clone vats can decant players into this room.',
              checked: _rIsCloneVatExit,
              onToggle: (v) => setState(() => _rIsCloneVatExit = v),
            ),
            featureItem(
              idKey: 'cube_hotel_lobby',
              label: 'Cube hotel lobby',
              description: 'Players can rent, enter & check out of cubes here.',
              checked: _rIsCubeHotelLobby,
              onToggle: (v) => setState(() => _rIsCubeHotelLobby = v),
            ),
          ],
        ),
      ],
    );
  }

  Component _buildStreetGridSection({required CityGridMap cityMap}) {
    final computedX = CityGridMap.lotCoord(_rBlockX, _rLotX);
    final computedY = CityGridMap.lotCoord(_rBlockY, _rLotY);
    final nStreet = _rBlockY < cityMap.horizontalStreets.length
        ? cityMap.horizontalStreets[_rBlockY]
        : '';
    final sStreet = _rBlockY + 1 < cityMap.horizontalStreets.length
        ? cityMap.horizontalStreets[_rBlockY + 1]
        : '';
    final wStreet = _rBlockX < cityMap.verticalStreets.length
        ? cityMap.verticalStreets[_rBlockX]
        : '';
    final eStreet = _rBlockX + 1 < cityMap.verticalStreets.length
        ? cityMap.verticalStreets[_rBlockX + 1]
        : '';

    return div(
      attributes: const {
        'style':
            'background: #ffffff; border: 1px solid #bae6fd; border-radius: 6px; padding: 9px; '
            'display: flex; flex-direction: column; gap: 7px;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap;',
          },
          [
            button(
              attributes: {
                'type': 'button',
                'style':
                    'padding: 4px 8px; font-size: 10px; font-weight: bold; border-radius: 4px; cursor: pointer; '
                    'background: ${_rOnStreetGrid ? "#0ea5e9" : "#f1f5f9"}; '
                    'color: ${_rOnStreetGrid ? "#ffffff" : "#475569"}; '
                    'border: 1px solid ${_rOnStreetGrid ? "#0284c7" : "#cbd5e1"};',
              },
              events: {
                'click': (_) => setState(() => _rOnStreetGrid = !_rOnStreetGrid),
              },
              [
                Component.text(
                  _rOnStreetGrid
                      ? '✓ Connected to Street Grid'
                      : '+ Connect to Street Grid (Building Entrance)',
                ),
              ],
            ),
            if (_rOnStreetGrid)
              span(
                [
                  Component.text(
                    'Coord: ($computedX, $computedY) · ${cityMap.addressSummary(computedX, computedY)}',
                  ),
                ],
                attributes: const {
                  'style':
                      'font-size: 9px; font-weight: bold; color: #0369a1; font-family: "JetBrains Mono", monospace;',
                },
              ),
          ],
        ),
        if (_rOnStreetGrid) ...[
          span(
            [
              Component.text(
                'Links only this building\'s street entrance to the map. Neighboring lots on the same block stay independent — add interior rooms freely via exits.',
              ),
            ],
            attributes: const {
              'style': 'font-size: 9.5px; color: #475569; line-height: 1.35;',
            },
          ),
          div(
            attributes: const {
              'style': 'display: flex; gap: 10px; flex-wrap: wrap; align-items: flex-start;',
            },
            [
              // Block selector + Street facing + Legend label
              div(
                attributes: const {
                  'style': 'flex: 1; min-width: 190px; display: flex; flex-direction: column; gap: 6px;',
                },
                [
                  div(
                    attributes: const {'style': 'display: flex; gap: 6px;'},
                    [
                      _numberStepper(
                        'Block Col (W→E)',
                        _rBlockX,
                        cityMap.blockCols - 1,
                        (v) => setState(() => _rBlockX = v),
                      ),
                      _numberStepper(
                        'Block Row (N→S)',
                        _rBlockY,
                        cityMap.blockRows - 1,
                        (v) => setState(() => _rBlockY = v),
                      ),
                    ],
                  ),
                  div(
                    [
                      span(
                        [Component.text('Street Entrance Facing')],
                        attributes: const {
                          'style':
                              'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 3px;',
                        },
                      ),
                      div(
                        attributes: const {'style': 'display: flex; gap: 4px;'},
                        [
                          for (final dir in const ['north', 'south', 'east', 'west'])
                            button(
                              attributes: {
                                'type': 'button',
                                'style':
                                    'flex: 1; padding: 4px 6px; font-size: 9px; font-weight: bold; text-transform: uppercase; border-radius: 4px; cursor: pointer; '
                                    'background: ${_rStreetFacing == dir ? "#0f172a" : "#f8fafc"}; '
                                    'color: ${_rStreetFacing == dir ? "#00FF41" : "#475569"}; '
                                    'border: 1px solid #cbd5e1;',
                              },
                              events: {
                                'click': (_) =>
                                    setState(() => _rStreetFacing = dir),
                              },
                              [Component.text(dir)],
                            ),
                        ],
                      ),
                    ],
                  ),
                  _inputField(
                    'Map Legend Label (optional — defaults to Room Title)',
                    _rMapLabel,
                    (v) => setState(() => _rMapLabel = v),
                    placeholder: _rTitle.isEmpty ? 'Short map name' : _rTitle,
                  ),
                ],
              ),

              // Visual 3×3 block lot picker surrounded by street names
              div(
                attributes: const {
                  'style':
                      'background: #0f172a; padding: 8px; border-radius: 6px; display: flex; flex-direction: column; align-items: center; gap: 4px;',
                },
                [
                  span(
                    [Component.text(nStreet)],
                    attributes: const {
                      'style': 'font-size: 8px; color: #7dd3fc; font-weight: bold;',
                    },
                  ),
                  div(
                    attributes: const {
                      'style': 'display: flex; align-items: center; gap: 4px;',
                    },
                    [
                      span(
                        [Component.text(wStreet)],
                        attributes: const {
                          'style':
                              'font-size: 8px; color: #7dd3fc; font-weight: bold; writing-mode: vertical-rl; transform: rotate(180deg);',
                        },
                      ),
                      div(
                        attributes: const {
                          'style':
                              'display: grid; grid-template-columns: repeat(3, 30px); gap: 3px;',
                        },
                        [
                          for (int ly = 0; ly < CityGridMap.blockSize; ly++)
                            for (int lx = 0; lx < CityGridMap.blockSize; lx++)
                              _lotPickerCell(lx, ly),
                        ],
                      ),
                      span(
                        [Component.text(eStreet)],
                        attributes: const {
                          'style':
                              'font-size: 8px; color: #7dd3fc; font-weight: bold; writing-mode: vertical-rl;',
                        },
                      ),
                    ],
                  ),
                  span(
                    [Component.text(sStreet)],
                    attributes: const {
                      'style': 'font-size: 8px; color: #7dd3fc; font-weight: bold;',
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ],
    );
  }

  Component _lotPickerCell(int lx, int ly) {
    final selected = _rLotX == lx && _rLotY == ly;
    return button(
      attributes: {
        'type': 'button',
        'title': 'Lot ($lx, $ly) -> (${CityGridMap.lotCoord(_rBlockX, lx)}, ${CityGridMap.lotCoord(_rBlockY, ly)})',
        'style':
            'width: 30px; height: 26px; padding: 0; font-size: 9px; font-weight: bold; font-family: "JetBrains Mono", monospace; border-radius: 3px; cursor: pointer; '
            'background: ${selected ? "#00FF41" : "#1e293b"}; '
            'color: ${selected ? "#0f172a" : "#94a3b8"}; '
            'border: 1px solid ${selected ? "#00FF41" : "#334155"};',
      },
      events: {
        'click': (_) => setState(() {
          _rLotX = lx;
          _rLotY = ly;
        }),
      },
      [Component.text('$lx,$ly')],
    );
  }

  Component _numberStepper(
    String label,
    int value,
    int maxVal,
    void Function(int) onChanged,
  ) {
    return div(
      attributes: const {'style': 'flex: 1;'},
      [
        span(
          [Component.text(label)],
          attributes: const {
            'style':
                'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 2px;',
          },
        ),
        div(
          attributes: const {'style': 'display: flex; align-items: center; gap: 4px;'},
          [
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'width: 24px; height: 24px; padding: 0; border: 1px solid #cbd5e1; border-radius: 4px; background: white; cursor: pointer; font-weight: bold;',
              },
              events: {
                'click': (_) => onChanged((value - 1).clamp(0, maxVal)),
              },
              [Component.text('−')],
            ),
            span(
              [Component.text('$value')],
              attributes: const {
                'style':
                    'flex: 1; text-align: center; font-size: 11px; font-weight: bold; font-family: "JetBrains Mono", monospace;',
              },
            ),
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'width: 24px; height: 24px; padding: 0; border: 1px solid #cbd5e1; border-radius: 4px; background: white; cursor: pointer; font-weight: bold;',
              },
              events: {
                'click': (_) => onChanged((value + 1).clamp(0, maxVal)),
              },
              [Component.text('+')],
            ),
          ],
        ),
      ],
    );
  }

  Component _buildRoomEditorCard({
    required WorldRoom? existing,
    required CityGridMap cityMap,
  }) {
    return div(
      attributes: const {
        'style':
            'background: #f8fafc; border: 2px solid #0f172a; border-radius: 8px; padding: 12px; '
            'display: flex; flex-direction: column; gap: 8px;',
      },
      [
        span(
          [
            Component.text(
              existing == null ? 'CREATE WORLD ROOM' : 'EDIT ROOM: ${existing.id}',
            ),
          ],
          attributes: const {
            'style': 'font-size: 11px; font-weight: 900; color: #0f172a;',
          },
        ),
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            _inputField(
              'Room ID *',
              _rId,
              (v) {
                final allIds = {
                  ...component.worldState.rooms.keys,
                  ...component.liveRooms.keys,
                };
                setState(() {
                  _rId = v;
                  _rIdError = TerminalAdminEngine.validateRoomId(
                    v,
                    existingRoomIds: allIds,
                    currentRoomId: existing?.id,
                  );
                });
              },
              placeholder: 'room_my_place',
            ),
            _inputField(
              'Sector ID',
              _rSectorId,
              (v) => setState(() => _rSectorId = v),
            ),
            _inputField(
              'Owner Crew UID',
              _rOwnerCrewId,
              (v) => setState(() => _rOwnerCrewId = v),
            ),
          ],
        ),
        if (_rIdError != null)
          span(
            [Component.text('✕ $_rIdError')],
            attributes: const {
              'style':
                  'font-size: 10px; font-weight: bold; color: #b91c1c; background: #fef2f2; '
                  'border: 1px solid #fecaca; border-radius: 4px; padding: 4px 7px;',
            },
          ),
        _inputField(
          'Room Title *',
          _rTitle,
          (v) => setState(() => _rTitle = v),
          placeholder: 'Sector 7G · Neon Noodle Bar',
        ),
        _inputField(
          'Description',
          _rDescription,
          (v) => setState(() => _rDescription = v),
        ),
        _inputField(
          'Exits (direction=room_id, comma-separated)',
          _rExitsSpec,
          (v) => setState(() => _rExitsSpec = v),
          placeholder: 'south=room_alley_7g_south, out=room_alley_7g_south',
        ),

        // Multiselect Room Features (any combination allowed)
        _buildRoomFeaturesSection(),

        // Street Grid Building Placement
        _buildStreetGridSection(cityMap: cityMap),

        div(
          attributes: const {
            'style': 'display: flex; align-items: center; gap: 8px;',
          },
          [
            button(
              attributes: {
                'type': 'button',
                'style':
                    'padding: 4px 8px; font-size: 10px; font-weight: bold; border-radius: 4px; cursor: pointer; '
                    'background: ${_rHasGrid ? "#dcfce7" : "#f1f5f9"}; color: ${_rHasGrid ? "#166534" : "#475569"}; '
                    'border: 1px solid #cbd5e1;',
              },
              events: {'click': (e) => setState(() => _rHasGrid = !_rHasGrid)},
              [
                Component.text(
                  _rHasGrid
                      ? '✓ Has Overhead WebAR Tactical Grid'
                      : 'No Tactical Grid (Text Room Only)',
                ),
              ],
            ),
            if (_rHasGrid) ...[
              _inputField('W', _rGridW, (v) => setState(() => _rGridW = v)),
              _inputField('H', _rGridH, (v) => setState(() => _rGridH = v)),
              _inputField(
                'WebAR Marker ID',
                _rAnchorId,
                (v) => setState(() => _rAnchorId = v),
              ),
            ],
          ],
        ),
        div(
          attributes: const {
            'style': 'display: flex; justify-content: flex-end; gap: 6px;',
          },
          [
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'padding: 5px 10px; font-size: 11px; background: white; border: 1px solid #cbd5e1; border-radius: 6px; cursor: pointer;',
              },
              events: {
                'click': (e) => setState(() {
                  _showCreateForm = false;
                  _editingRoomId = null;
                }),
              },
              [Component.text('cancel')],
            ),
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'padding: 5px 12px; font-size: 11px; font-weight: bold; background: #0f172a; color: #00FF41; border: none; border-radius: 6px; cursor: pointer;',
              },
              events: {'click': (e) => _saveRoomForm(existing: existing)},
              [Component.text(existing == null ? 'create room' : 'save room')],
            ),
          ],
        ),
      ],
    );
  }

  Component _inputField(
    String label,
    String val,
    void Function(String) onChanged, {
    String? placeholder,
  }) {
    return div(
      attributes: const {'style': 'flex: 1; min-width: 44px;'},
      [
        span(
          [Component.text(label)],
          attributes: const {
            'style':
                'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 2px;',
          },
        ),
        input(
          attributes: {
            'type': 'text',
            'value': val,
            if (placeholder != null) 'placeholder': placeholder,
            'style':
                'width: 100%; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white; box-sizing: border-box;',
          },
          events: {'input': (e) => onChanged(getInputValue(e))},
        ),
      ],
    );
  }
}
