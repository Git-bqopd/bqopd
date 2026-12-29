import 'dart:async';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../repositories/repositories.dart';
import '../../utils/unsaved_fanzine_registry.dart';
import '../../utils/web_utils.dart';
import 'terminal_admin/terminal_admin_characterbook_view.dart';
import 'terminal_admin/terminal_admin_entities_view.dart';
import 'terminal_admin/terminal_admin_rooms_view.dart';
import 'terminal_admin/terminal_admin_props_view.dart';
import 'terminal_admin/terminal_admin_encounters_view.dart';
import 'terminal_admin/terminal_admin_assets_view.dart';

enum _AdminTab {
  characterbook,
  players,
  npcs,
  rooms,
  props,
  encounters,
  assets,
}

/// Central Column 3 coordinator for the `/terminal` game studio & administration portal.
///
/// Mirrors the architecture of [PublisherColumnPanel] (`/publisher`), featuring:
/// - **Characterbook (24p):** Live authoring & flatplan builder for `"The [Character Name] Characterbook"`
///   displayed in Columns 1 & 2 (`pp. 1..24`, Centerfold Character Sheet on `pp. 12–13`).
/// - **World Admin Tabs:** Full CRUD for Players, NPCs, Rooms/Grids, Props, Ads/Encounters, and Assets.
class TerminalAdminColumnPanel extends StatefulComponent {
  const TerminalAdminColumnPanel({super.key});

  @override
  State<TerminalAdminColumnPanel> createState() =>
      _TerminalAdminColumnPanelState();
}

class _TerminalAdminColumnPanelState extends State<TerminalAdminColumnPanel> {
  late final IGameService _gameService;
  StreamSubscription<WorldStateSnapshot>? _worldSub;
  StreamSubscription<Map<String, WorldRoom>>? _liveRoomsSub;

  WorldStateSnapshot _worldState = TerminalWorldEngine.seedSector7G();
  Map<String, WorldRoom> _liveRooms = const {};
  _AdminTab _activeTab = _AdminTab.characterbook;
  bool _previewCharacterbook = true;
  late CharacterbookDraft _characterbookDraft;
  bool _editingWeekId = false;
  String _weekDraft = '2026-W44';
  String? _statusToast;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _gameService = createGameService();
    _weekDraft = _worldState.currentWeekId;
    _characterbookDraft =
        UnsavedFanzineRegistry.activeTerminalCharacterbook ??
        _buildDefaultDraft(_worldState);
    UnsavedFanzineRegistry.setActiveTerminalCharacterbook(_characterbookDraft);

    if (kIsWeb) {
      _worldSub = _gameService.watchCanonicalWorld().listen((snap) {
        if (mounted) {
          setState(() {
            _worldState = snap;
            if (!_editingWeekId) {
              _weekDraft = snap.currentWeekId;
            }
          });
        }
      });
      _liveRoomsSub = _gameService.watchLiveRooms().listen((rooms) {
        if (mounted) {
          setState(() {
            _liveRooms = rooms;
          });
        }
      });
    }
  }

  CharacterbookDraft _buildDefaultDraft(WorldStateSnapshot world) {
    final preferred =
        world.entities.values
            .where((e) => e.role == EntityRole.player)
            .firstOrNull ??
        world.entities.values.firstOrNull;
    if (preferred != null) {
      return CharacterbookDraft.fromWorldEntity(preferred, world);
    }
    return const CharacterbookDraft(
      entityId: 'starter_hero',
      characterName: 'ZeroCool',
    );
  }

  void _setPreviewMode(bool showCharacterbook) {
    setState(() {
      _previewCharacterbook = showCharacterbook;
    });
    UnsavedFanzineRegistry.setActiveTerminalCharacterbook(
      showCharacterbook ? _characterbookDraft : null,
    );
  }

  void _onDraftChanged(CharacterbookDraft next) {
    setState(() {
      _characterbookDraft = next;
      _previewCharacterbook = true;
    });
    UnsavedFanzineRegistry.setActiveTerminalCharacterbook(next);
  }

  void _onSelectCharacterbookEntity(String entityId) {
    final entity = _worldState.entities[entityId];
    if (entity == null) return;
    final next = CharacterbookDraft.fromWorldEntity(
      entity,
      _worldState,
      editionNumber: _characterbookDraft.editionNumber,
    );
    _onDraftChanged(next);
  }

  @override
  void dispose() {
    _worldSub?.cancel();
    _liveRoomsSub?.cancel();
    super.dispose();
  }

  Future<void> _upsertLiveRoom(WorldRoom room, String summary) async {
    final prev = _liveRooms;
    setState(() {
      _liveRooms = {..._liveRooms, room.id: room};
      _statusIsError = false;
      _statusToast = 'Saving $summary...';
    });
    try {
      await _gameService.upsertLiveRoom(room);
      if (mounted) {
        setState(() {
          _statusIsError = false;
          _statusToast = '✓ $summary (live)';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _liveRooms = prev;
          _statusIsError = true;
          _statusToast = '✕ Save failed (not written to Firestore): $e';
        });
      }
    }
  }

  Future<void> _deleteLiveRoom(String roomId, String title) async {
    final prev = _liveRooms;
    final next = Map<String, WorldRoom>.from(_liveRooms)..remove(roomId);
    setState(() {
      _liveRooms = next;
      _statusIsError = false;
      _statusToast = 'Deleting "$title"...';
    });
    try {
      await _gameService.deleteLiveRoom(roomId);
      if (mounted) {
        setState(() {
          _statusIsError = false;
          _statusToast = '✓ Deleted live room "$title"';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _liveRooms = prev;
          _statusIsError = true;
          _statusToast = '✕ Delete failed: $e';
        });
      }
    }
  }

  Future<void> _commitWorld(WorldStateSnapshot next, String summary) async {
    final prev = _worldState;
    setState(() {
      _worldState = next;
      _statusIsError = false;
      _statusToast = 'Saving $summary...';
    });
    try {
      await _gameService.saveCanonicalWorld(next);
      if (mounted) {
        setState(() {
          _statusIsError = false;
          _statusToast = '✓ $summary (Tick #${next.tick})';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _worldState = prev;
          _statusIsError = true;
          _statusToast = '✕ Save failed (not written to Firestore): $e';
        });
      }
    }
  }

  Future<void> _syncSeedRooms() async {
    final result = TerminalAdminEngine.mergeMissingSeedRooms(_worldState);
    if (result.addedRooms == 0 && result.addedExits == 0) {
      setState(() {
        _statusIsError = false;
        _statusToast = '✓ Already up to date with Sector 7G seed rooms.';
      });
      return;
    }
    await _commitWorld(
      result.state,
      'Synced seed (+${result.addedRooms} rooms, +${result.addedExits} exits)',
    );
  }

  @override
  Component build(BuildContext context) {
    final playerCount = _worldState.entities.values
        .where((e) => e.role == EntityRole.player)
        .length;
    final npcCount = _worldState.entities.values
        .where((e) => e.role != EntityRole.player)
        .length;
    final propCount = _worldState.rooms.values.fold<int>(
      0,
      (sum, r) => sum + r.objects.length,
    );

    final mergedRoomCount = {
      ..._worldState.rooms,
      ..._liveRooms,
    }.length;

    return div(
      attributes: const {
        'style':
            'display: flex; flex-direction: column; gap: 12px; width: 100%; box-sizing: border-box;',
      },
      [
        // Top Canonical World Status Card
        div(
          attributes: const {
            'style':
                'background: #0f172a; color: #f8fafc; border-radius: 8px; padding: 12px; '
                'display: flex; flex-direction: column; gap: 8px;',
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
                    [Component.text('TERMINAL // CANONICAL WORLD ADMIN')],
                    attributes: const {
                      'style':
                          'font-size: 11px; font-weight: 900; color: #00FF41; letter-spacing: 0.6px; display: block;',
                    },
                  ),
                  span(
                    [
                      Component.text(
                        '${_worldState.worldId} · Tick #${_worldState.tick} · Zero Shards',
                      ),
                    ],
                    attributes: const {
                      'style':
                          'font-size: 10px; color: #94a3b8; font-family: monospace;',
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
                            'padding: 4px 8px; font-size: 10px; font-weight: bold; background: #1e293b; '
                            'color: #e2e8f0; border: 1px solid #334155; border-radius: 4px; cursor: pointer;',
                      },
                      events: {
                        'click': (e) => Router.of(context).push('/publisher'),
                      },
                      [Component.text('publisher ↗')],
                    ),
                    button(
                      attributes: const {
                        'type': 'button',
                        'title':
                            'Add missing seeded rooms and default exits without overwriting custom edits',
                        'style':
                            'padding: 4px 8px; font-size: 10px; font-weight: bold; background: #1e293b; '
                            'color: #00FF41; border: 1px solid #005522; border-radius: 4px; cursor: pointer;',
                      },
                      events: {'click': (e) => _syncSeedRooms()},
                      [Component.text('sync seed')],
                    ),
                  ],
                ),
              ],
            ),

            // Active Print Turn Week selector / editor
            div(
              attributes: const {
                'style':
                    'display: flex; justify-content: space-between; align-items: center; gap: 6px; '
                    'border-top: 1px solid #1e293b; padding-top: 8px; font-size: 10px;',
              },
              [
                span(
                  [Component.text('ACTIVE TURN WEEK:')],
                  attributes: const {
                    'style': 'font-weight: bold; color: #cbd5e1;',
                  },
                ),
                if (_editingWeekId)
                  div(
                    attributes: const {'style': 'display: flex; gap: 4px;'},
                    [
                      input(
                        attributes: {
                          'type': 'text',
                          'value': _weekDraft,
                          'style':
                              'width: 90px; padding: 2px 6px; font-size: 10px; border-radius: 4px; border: 1px solid #475569; background: #020617; color: #00FF41;',
                        },
                        events: {
                          'input': (e) =>
                              setState(() => _weekDraft = getInputValue(e)),
                        },
                      ),
                      button(
                        attributes: const {
                          'type': 'button',
                          'style':
                              'padding: 2px 8px; font-size: 10px; font-weight: bold; background: #00FF41; color: #0f172a; border: none; border-radius: 4px; cursor: pointer;',
                        },
                        events: {
                          'click': (e) {
                            final w = _weekDraft.trim();
                            setState(() => _editingWeekId = false);
                            if (w.isNotEmpty) {
                              _commitWorld(
                                _worldState.copyWith(
                                  currentWeekId: w,
                                  tick: _worldState.tick + 1,
                                ),
                                'Set active turn week to $w',
                              );
                            }
                          },
                        },
                        [Component.text('save')],
                      ),
                    ],
                  )
                else
                  button(
                    attributes: const {
                      'type': 'button',
                      'style':
                          'padding: 2px 8px; font-size: 10px; font-weight: bold; font-family: monospace; '
                          'background: #1e293b; color: #00FF41; border: 1px solid #334155; border-radius: 4px; cursor: pointer;',
                    },
                    events: {
                      'click': (e) => setState(() => _editingWeekId = true),
                    },
                    [Component.text('${_worldState.currentWeekId} ✎')],
                  ),
              ],
            ),

            // Columns 1 & 2 Preview Switcher (24p Characterbook vs World Atlas)
            div(
              attributes: const {
                'style':
                    'display: flex; justify-content: space-between; align-items: center; gap: 6px; '
                    'border-top: 1px solid #1e293b; padding-top: 8px; font-size: 10px;',
              },
              [
                span(
                  [Component.text('PREVIEW IN COLS 1–2:')],
                  attributes: const {
                    'style': 'font-weight: bold; color: #cbd5e1;',
                  },
                ),
                div(
                  attributes: const {'style': 'display: flex; gap: 4px;'},
                  [
                    button(
                      attributes: {
                        'type': 'button',
                        'style':
                            'padding: 3px 8px; font-size: 10px; font-weight: bold; border-radius: 4px; cursor: pointer; '
                            'background: ${_previewCharacterbook ? "#ec4899" : "#1e293b"}; '
                            'color: ${_previewCharacterbook ? "#ffffff" : "#94a3b8"}; '
                            'border: 1px solid ${_previewCharacterbook ? "#ec4899" : "#334155"};',
                      },
                      events: {'click': (e) => _setPreviewMode(true)},
                      [Component.text('characterbook (24p)')],
                    ),
                    button(
                      attributes: {
                        'type': 'button',
                        'style':
                            'padding: 3px 8px; font-size: 10px; font-weight: bold; border-radius: 4px; cursor: pointer; '
                            'background: ${!_previewCharacterbook ? "#00FF41" : "#1e293b"}; '
                            'color: ${!_previewCharacterbook ? "#0f172a" : "#94a3b8"}; '
                            'border: 1px solid ${!_previewCharacterbook ? "#00FF41" : "#334155"};',
                      },
                      events: {'click': (e) => _setPreviewMode(false)},
                      [Component.text('world atlas')],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),

        if (_statusToast != null)
          div(
            attributes: {
              'style':
                  'background: ${_statusIsError ? "#fef2f2" : "#ecfdf5"}; '
                  'color: ${_statusIsError ? "#991b1b" : "#065f46"}; '
                  'border: 1px solid ${_statusIsError ? "#fecaca" : "#a7f3d0"}; '
                  'border-radius: 6px; padding: 6px 10px; font-size: 11px; font-weight: bold; '
                  'display: flex; justify-content: space-between; align-items: center;',
            },
            [
              span([Component.text(_statusToast!)]),
              button(
                attributes: {
                  'type': 'button',
                  'style':
                      'border: none; background: transparent; color: ${_statusIsError ? "#991b1b" : "#065f46"}; cursor: pointer; font-weight: bold;',
                },
                events: {'click': (e) => setState(() => _statusToast = null)},
                [Component.text('×')],
              ),
            ],
          ),

        // 7-Tab Segmented Navigation Bar (Characterbook first, then canonical world tabs)
        div(
          attributes: const {
            'style':
                'display: flex; flex-wrap: wrap; gap: 4px; '
                'background: #f1f5f9; padding: 4px; border-radius: 8px; border: 1px solid #cbd5e1;',
          },
          [
            _buildNavTab(
              _AdminTab.characterbook,
              'characterbook (24p)',
              accentPink: true,
            ),
            _buildNavTab(_AdminTab.players, 'players ($playerCount)'),
            _buildNavTab(_AdminTab.npcs, 'npcs ($npcCount)'),
            _buildNavTab(_AdminTab.rooms, 'rooms ($mergedRoomCount)'),
            _buildNavTab(_AdminTab.props, 'props ($propCount)'),
            _buildNavTab(
              _AdminTab.encounters,
              'ads (${_worldState.encounters.length})',
            ),
            _buildNavTab(
              _AdminTab.assets,
              'assets (${KenneyAssetCatalog.assets.length})',
            ),
          ],
        ),

        // Active Admin Sub-View
        switch (_activeTab) {
          _AdminTab.characterbook => TerminalAdminCharacterbookView(
              worldState: _worldState,
              draft: _characterbookDraft,
              onDraftChanged: _onDraftChanged,
              onSelectEntityId: _onSelectCharacterbookEntity,
              onCommitWorld: _commitWorld,
            ),
          _AdminTab.players => TerminalAdminEntitiesView(
              worldState: _worldState,
              playersOnly: true,
              onCommitWorld: _commitWorld,
            ),
          _AdminTab.npcs => TerminalAdminEntitiesView(
              worldState: _worldState,
              playersOnly: false,
              onCommitWorld: _commitWorld,
            ),
          _AdminTab.rooms => TerminalAdminRoomsView(
              worldState: _worldState,
              liveRooms: _liveRooms,
              onCommitWorld: _commitWorld,
              onUpsertLiveRoom: _upsertLiveRoom,
              onDeleteLiveRoom: _deleteLiveRoom,
            ),
          _AdminTab.props => TerminalAdminPropsView(
              worldState: _worldState,
              onCommitWorld: _commitWorld,
            ),
          _AdminTab.encounters => TerminalAdminEncountersView(
              worldState: _worldState,
              onCommitWorld: _commitWorld,
            ),
          _AdminTab.assets => TerminalAdminAssetsView(
              worldState: _worldState,
            ),
        },
      ],
    );
  }

  Component _buildNavTab(
    _AdminTab tab,
    String label, {
    bool accentPink = false,
  }) {
    final active = _activeTab == tab;
    final activeBg = accentPink ? '#ec4899' : '#0f172a';
    final activeColor = accentPink ? '#ffffff' : '#00FF41';
    return button(
      attributes: {
        'type': 'button',
        'style':
            'flex: 1 1 auto; padding: 6px 7px; font-size: 10px; font-weight: ${active ? "900" : "bold"}; '
            'background: ${active ? activeBg : "transparent"}; '
            'color: ${active ? activeColor : "#475569"}; '
            'border: none; border-radius: 6px; cursor: pointer; text-align: center; white-space: nowrap;',
      },
      events: {
        'click': (e) {
          setState(() => _activeTab = tab);
          if (tab == _AdminTab.characterbook && !_previewCharacterbook) {
            _setPreviewMode(true);
          }
        },
      },
      [Component.text(label)],
    );
  }
}

typedef TerminalAdminPanel = TerminalAdminColumnPanel;
