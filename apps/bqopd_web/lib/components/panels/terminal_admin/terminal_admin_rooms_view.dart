import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../../utils/web_utils.dart';

/// Admin CRUD and interactive 8x10 WebAR Tactical Grid Painter for [WorldRoom]s.
class TerminalAdminRoomsView extends StatefulComponent {
  final WorldStateSnapshot worldState;
  final void Function(WorldStateSnapshot next, String summary) onCommitWorld;

  const TerminalAdminRoomsView({
    required this.worldState,
    required this.onCommitWorld,
    super.key,
  });

  @override
  State<TerminalAdminRoomsView> createState() => _TerminalAdminRoomsViewState();
}

class _TerminalAdminRoomsViewState extends State<TerminalAdminRoomsView> {
  bool _showCreateForm = false;
  String? _editingRoomId;
  String? _paintingGridRoomId;
  String _selectedBrushAssetId = 'tile_wall_reinforced';
  String? _confirmDeleteRoomId;

  // Room form state
  String _rId = '';
  String _rSectorId = 'sector_7g';
  String _rTitle = '';
  String _rDescription = '';
  String _rOwnerCrewId = '';
  String _rExitsSpec = '';
  bool _rHasGrid = true;
  String _rGridW = '8';
  String _rGridH = '10';
  String _rAnchorId = '';

  void _openCreateForm() {
    final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
    setState(() {
      _showCreateForm = true;
      _editingRoomId = null;
      _rId = 'room_node_$stamp';
      _rSectorId = 'sector_7g';
      _rTitle = '';
      _rDescription = '';
      _rOwnerCrewId = '';
      _rExitsSpec = 'out=${TerminalWorldEngine.alleyRoomId}';
      _rHasGrid = true;
      _rGridW = '8';
      _rGridH = '10';
      _rAnchorId = 'QR-RM-$stamp';
    });
  }

  void _openEditForm(WorldRoom room) {
    setState(() {
      _showCreateForm = false;
      _editingRoomId = room.id;
      _rId = room.id;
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
    final cleanId = (existing?.id ?? _rId).trim();
    final cleanTitle = _rTitle.trim();
    if (cleanId.isEmpty || cleanTitle.isEmpty) return;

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

    final room = WorldRoom(
      id: cleanId,
      sectorId: _rSectorId.trim().isEmpty ? 'sector_7g' : _rSectorId.trim(),
      title: cleanTitle,
      description: _rDescription.trim(),
      exits: _parseExits(_rExitsSpec),
      linkedPageIds: existing?.linkedPageIds ?? const [],
      gridSpec: gridSpec,
      objects: existing?.objects ?? const [],
      occupantIds: existing?.occupantIds ?? const [],
      ownerCrewId: _rOwnerCrewId.trim().isEmpty ? null : _rOwnerCrewId.trim(),
    );

    final next = TerminalAdminEngine.upsertRoom(component.worldState, room);
    setState(() {
      _showCreateForm = false;
      _editingRoomId = null;
    });
    component.onCommitWorld(
      next,
      existing == null
          ? 'Created room "${room.title}"'
          : 'Updated room "${room.title}"',
    );
  }

  @override
  Component build(BuildContext context) {
    final rooms = component.worldState.rooms.values.toList();

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 10px; width: 100%;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center;',
          },
          [
            span(
              [Component.text('WORLD ROOMS & TACTICAL GRIDS (${rooms.length})')],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 900; color: #475569; letter-spacing: 0.6px;',
              },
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

        if (_showCreateForm) _buildRoomEditorCard(existing: null),

        for (final room in rooms)
          _editingRoomId == room.id
              ? _buildRoomEditorCard(existing: room)
              : _buildRoomCard(room),
      ],
    );
  }

  Component _buildRoomCard(WorldRoom room) {
    final isPainting = _paintingGridRoomId == room.id;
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
              span(
                [Component.text(room.title)],
                attributes: const {
                  'style': 'font-size: 13px; font-weight: 800; color: #0f172a;',
                },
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
                if (room.gridSpec != null)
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
                if (component.worldState.rooms.length > 1)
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
                          final next = TerminalAdminEngine.deleteRoom(
                            component.worldState,
                            room.id,
                          );
                          setState(() => _confirmDeleteRoomId = null);
                          component.onCommitWorld(
                            next,
                            'Deleted room "${room.title}"',
                          );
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
          ],
        ),

        if (isPainting && room.gridSpec != null) _buildInteractiveGridPainter(room),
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

  Component _buildRoomEditorCard({required WorldRoom? existing}) {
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
            if (existing == null)
              _inputField('Room ID *', _rId, (v) => setState(() => _rId = v)),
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
