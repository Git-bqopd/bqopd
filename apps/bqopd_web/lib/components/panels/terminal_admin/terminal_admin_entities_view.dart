import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../../utils/web_utils.dart';

/// Admin inspector and full CRUD editor for Players (`EntityRole.player`) and
/// NPCs / Hired Gang Members (`hiredThug`, `vendor`, `npc`), including their
/// live stats, room/grid coordinates, weekly orders, and `InventoryItem` possessions.
class TerminalAdminEntitiesView extends StatefulComponent {
  final WorldStateSnapshot worldState;
  final bool playersOnly;
  final void Function(WorldStateSnapshot next, String summary) onCommitWorld;

  const TerminalAdminEntitiesView({
    required this.worldState,
    required this.playersOnly,
    required this.onCommitWorld,
    super.key,
  });

  @override
  State<TerminalAdminEntitiesView> createState() =>
      _TerminalAdminEntitiesViewState();
}

class _TerminalAdminEntitiesViewState extends State<TerminalAdminEntitiesView> {
  String _searchQuery = '';
  bool _showCreateForm = false;
  String? _editingEntityId;
  String? _confirmDeleteEntityId;

  // Entity Create / Edit form fields
  String _fId = '';
  String _fOwnerId = '';
  String _fHandle = '';
  String _fBio = '';
  EntityRole _fRole = EntityRole.player;
  EntityCondition _fCondition = EntityCondition.alive;
  String _fRoomId = TerminalWorldEngine.warehouseRoomId;
  String _fGridX = '3';
  String _fGridY = '8';
  String _fKenneyCharId = 'char_player_runner';
  String _fStr = '11';
  String _fDex = '12';
  String _fCon = '11';
  String _fCurrentHp = '30';
  String _fMaxHp = '30';
  String _fCredits = '200';
  String _fWins = '0';
  String _fLosses = '0';
  String _fFaction = 'independent';
  String _fDialogue = '';
  String _fMixtapeTitle = '';
  String _fPendingOrder = '';
  String _fKnownCodes = '';

  // Per-entity "Grant Possession" inline form state
  String? _addingPossessionForEntityId;
  String _itemPresetKey = 'm99_frag';
  String _itemId = 'item_m99_frag';
  String _itemName = 'M99 Street Frag Grenade';
  String _itemQty = '1';
  String _itemKenneyId = 'weapon_frag_grenade';

  @override
  void didUpdateComponent(TerminalAdminEntitiesView oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.playersOnly != component.playersOnly) {
      _showCreateForm = false;
      _editingEntityId = null;
      _confirmDeleteEntityId = null;
    }
  }

  void _openCreateForm() {
    final defaultRoom = component.worldState.rooms.keys.firstOrNull ??
        TerminalWorldEngine.warehouseRoomId;
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    setState(() {
      _showCreateForm = true;
      _editingEntityId = null;
      _fId = component.playersOnly ? 'player_$stamp' : 'npc_$stamp';
      _fOwnerId = component.playersOnly ? 'user_$stamp' : 'gm_world';
      _fHandle = '';
      _fBio = component.playersOnly
          ? 'Street runner active in Terminal, CA.'
          : 'Hired street operative.';
      _fRole = component.playersOnly ? EntityRole.player : EntityRole.hiredThug;
      _fCondition = EntityCondition.alive;
      _fRoomId = defaultRoom;
      _fGridX = '3';
      _fGridY = '6';
      _fKenneyCharId =
          component.playersOnly ? 'char_player_runner' : 'char_hired_thug';
      _fStr = '12';
      _fDex = '12';
      _fCon = '12';
      _fCurrentHp = '32';
      _fMaxHp = '32';
      _fCredits = component.playersOnly ? '250' : '100';
      _fWins = '0';
      _fLosses = '0';
      _fFaction = 'independent';
      _fDialogue = '';
      _fMixtapeTitle = '';
      _fPendingOrder = '';
      _fKnownCodes = '';
    });
  }

  void _openEditForm(WorldEntity e) {
    setState(() {
      _showCreateForm = false;
      _editingEntityId = e.id;
      _fId = e.id;
      _fOwnerId = e.ownerId;
      _fHandle = e.handle;
      _fBio = e.bio;
      _fRole = e.role;
      _fCondition = e.condition;
      _fRoomId = e.currentRoomId;
      _fGridX = e.gridPos?.x.toString() ?? '';
      _fGridY = e.gridPos?.y.toString() ?? '';
      _fKenneyCharId = e.kenneyCharacterId;
      _fStr = e.str.toString();
      _fDex = e.dex.toString();
      _fCon = e.con.toString();
      _fCurrentHp = e.currentHp.toString();
      _fMaxHp = e.maxHp.toString();
      _fCredits = e.credits.toString();
      _fWins = e.wins.toString();
      _fLosses = e.losses.toString();
      _fFaction = e.factionId;
      _fDialogue = e.dialogue ?? '';
      _fMixtapeTitle = e.mixtapeTitle ?? '';
      _fPendingOrder = e.pendingWeeklyOrder ?? '';
      _fKnownCodes = e.knownCodes.join(', ');
    });
  }

  void _saveEntityForm({WorldEntity? existing}) {
    final cleanId = (existing?.id ?? _fId).trim();
    final cleanHandle = _fHandle.trim();
    if (cleanId.isEmpty || cleanHandle.isEmpty) return;

    final int? gx = int.tryParse(_fGridX.trim());
    final int? gy = int.tryParse(_fGridY.trim());
    final GridCoordinate? coord =
        (gx != null && gy != null) ? GridCoordinate(gx, gy) : null;

    final int maxHp = (int.tryParse(_fMaxHp) ?? 30).clamp(1, 999);
    final int curHp = (int.tryParse(_fCurrentHp) ?? maxHp).clamp(0, maxHp);
    final codes = _fKnownCodes
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final entity = WorldEntity(
      id: cleanId,
      ownerId: _fOwnerId.trim().isEmpty ? cleanId : _fOwnerId.trim(),
      handle: cleanHandle,
      bio: _fBio.trim(),
      role: _fRole,
      condition: curHp <= 0 ? EntityCondition.dead : _fCondition,
      currentRoomId: _fRoomId,
      gridPos: coord,
      kenneyCharacterId: _fKenneyCharId,
      str: (int.tryParse(_fStr) ?? 10).clamp(1, 30),
      dex: (int.tryParse(_fDex) ?? 10).clamp(1, 30),
      con: (int.tryParse(_fCon) ?? 10).clamp(1, 30),
      maxHp: maxHp,
      currentHp: curHp,
      credits: int.tryParse(_fCredits) ?? 0,
      wins: int.tryParse(_fWins) ?? 0,
      losses: int.tryParse(_fLosses) ?? 0,
      factionId: _fFaction.trim().isEmpty ? 'independent' : _fFaction.trim(),
      dialogue: _fDialogue.trim().isEmpty ? null : _fDialogue.trim(),
      mixtapeTitle:
          _fMixtapeTitle.trim().isEmpty ? null : _fMixtapeTitle.trim(),
      mixtapeUrl: existing?.mixtapeUrl,
      inventory: existing?.inventory ?? const [],
      knownCodes: codes,
      pendingWeeklyOrder:
          _fPendingOrder.trim().isEmpty ? null : _fPendingOrder.trim(),
    );

    final next = TerminalAdminEngine.upsertEntity(component.worldState, entity);
    setState(() {
      _showCreateForm = false;
      _editingEntityId = null;
    });
    component.onCommitWorld(
      next,
      existing == null
          ? 'Created ${entity.role.name} "${entity.handle}"'
          : 'Updated "${entity.handle}"',
    );
  }

  void _applyPossessionPreset(String preset) {
    setState(() {
      _itemPresetKey = preset;
      switch (preset) {
        case 'm99_frag':
          _itemId = 'item_m99_frag';
          _itemName = 'M99 Street Frag Grenade';
          _itemKenneyId = 'weapon_frag_grenade';
          break;
        case 'flechette_smg':
          _itemId = 'item_flechette_smg';
          _itemName = 'Compact Flechette SMG';
          _itemKenneyId = 'weapon_smg_blaster';
          break;
        case 'chrome_mixtape':
          _itemId = 'item_chrome_mixtape';
          _itemName = 'Chrome Rust Vol. 4 Cassette';
          _itemKenneyId = 'prop_boombox_mixtape';
          break;
        case 'cyberdeck_rig':
          _itemId = 'item_subnet_deck';
          _itemName = 'Portable Subnet Cyberdeck';
          _itemKenneyId = 'prop_cyberdeck_desk';
          break;
        case 'custom':
        default:
          final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
          _itemId = 'item_custom_$stamp';
          _itemName = '';
          _itemKenneyId = 'weapon_frag_grenade';
          break;
      }
    });
  }

  void _grantPossession(String entityId) {
    final cleanId = _itemId.trim();
    final cleanName = _itemName.trim();
    final qty = int.tryParse(_itemQty.trim()) ?? 1;
    if (cleanId.isEmpty || cleanName.isEmpty || qty <= 0) return;

    final entity = component.worldState.entities[entityId];
    if (entity == null) return;

    final existingQty = entity.inventory
            .where((i) => i.id == cleanId)
            .map((i) => i.quantity)
            .firstOrNull ??
        0;

    final next = TerminalAdminEngine.upsertEntityPossession(
      component.worldState,
      entityId,
      InventoryItem(
        id: cleanId,
        name: cleanName,
        quantity: existingQty + qty,
        kenneyAssetId: _itemKenneyId,
      ),
    );
    setState(() {
      _addingPossessionForEntityId = null;
    });
    component.onCommitWorld(
      next,
      'Granted ${qty}x $cleanName to ${entity.handle}',
    );
  }

  @override
  Component build(BuildContext context) {
    final entities = component.worldState.entities.values.where((e) {
      final roleMatch = component.playersOnly
          ? e.role == EntityRole.player
          : e.role != EntityRole.player;
      if (!roleMatch) return false;
      if (_searchQuery.trim().isEmpty) return true;
      final q = _searchQuery.trim().toLowerCase();
      return e.handle.toLowerCase().contains(q) ||
          e.id.toLowerCase().contains(q) ||
          e.ownerId.toLowerCase().contains(q) ||
          e.factionId.toLowerCase().contains(q) ||
          e.inventory.any((i) => i.name.toLowerCase().contains(q));
    }).toList();

    final sectionLabel = component.playersOnly
        ? 'PLAYERS, STATS & POSSESSIONS (${entities.length})'
        : 'NPCS, GANG ENFORCERS & VENDORS (${entities.length})';

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 10px; width: 100%;',
      },
      [
        // Top Action & Search Bar
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap;',
          },
          [
            span(
              [Component.text(sectionLabel)],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 900; color: #475569; letter-spacing: 0.6px;',
              },
            ),
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'padding: 5px 10px; font-size: 11px; font-weight: bold; background: #0f172a; color: #00FF41; '
                    'border: 1px solid #0f172a; border-radius: 6px; cursor: pointer;',
              },
              events: {
                'click': (e) => _showCreateForm
                    ? setState(() => _showCreateForm = false)
                    : _openCreateForm(),
              },
              [
                Component.text(
                  _showCreateForm
                      ? 'cancel'
                      : (component.playersOnly ? '+ new player' : '+ new npc'),
                ),
              ],
            ),
          ],
        ),

        input(
          attributes: {
            'type': 'text',
            'placeholder': component.playersOnly
                ? 'Filter players by handle, userId, faction, or possession...'
                : 'Filter NPCs / thugs / vendors...',
            'value': _searchQuery,
            'style':
                'width: 100%; padding: 6px 10px; border: 1px solid #cbd5e1; border-radius: 6px; '
                'font-size: 11px; background: white; box-sizing: border-box;',
          },
          events: {
            'input': (e) => setState(() => _searchQuery = getInputValue(e)),
          },
        ),

        if (_showCreateForm) _buildEntityEditorCard(existing: null),

        if (entities.isEmpty)
          div(
            attributes: const {
              'style':
                  'padding: 18px; text-align: center; background: #f8fafc; border: 1px dashed #cbd5e1; border-radius: 8px; font-size: 11px; color: #64748b;',
            },
            [
              Component.text(
                component.playersOnly
                    ? 'No matching players in the canonical world yet. Click "+ new player" to register one.'
                    : 'No matching NPCs or hired gang members found.',
              ),
            ],
          ),

        for (final entity in entities)
          _editingEntityId == entity.id
              ? _buildEntityEditorCard(existing: entity)
              : _buildEntityInspectorCard(entity),
      ],
    );
  }

  Component _buildEntityInspectorCard(WorldEntity entity) {
    final kenney = KenneyAssetCatalog.getOrFallback(entity.kenneyCharacterId);
    final room = component.worldState.rooms[entity.currentRoomId];
    final ColorBadge badge = switch (entity.condition) {
      EntityCondition.alive =>
        const ColorBadge('ALIVE', '#dcfce7', '#166534', '#86efac'),
      EntityCondition.wounded =>
        const ColorBadge('WOUNDED', '#fef9c3', '#854d0e', '#fde047'),
      EntityCondition.dead =>
        const ColorBadge('DEAD', '#fee2e2', '#991b1b', '#fca5a5'),
    };

    return div(
      attributes: const {
        'style':
            'background: white; border: 1px solid #cbd5e1; border-radius: 8px; padding: 12px; '
            'display: flex; flex-direction: column; gap: 8px; box-shadow: 0 1px 2px rgba(0,0,0,0.04);',
      },
      [
        // Header Row: Kenney Sprite + Handle + Condition + Edit/Delete
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: flex-start; gap: 8px;',
          },
          [
            div(
              attributes: const {
                'style': 'display: flex; align-items: center; gap: 8px;',
              },
              [
                div(
                  attributes: const {
                    'style':
                        'width: 34px; height: 34px; border-radius: 6px; background: #0f172a; '
                        'display: flex; align-items: center; justify-content: center; flex-shrink: 0;',
                  },
                  [
                    img(
                      src: '/${kenney.sprite2dPath}',
                      attributes: const {
                        'style':
                            'width: 24px; height: 24px; image-rendering: pixelated;',
                      },
                    ),
                  ],
                ),
                div([
                  div(
                    attributes: const {
                      'style':
                          'display: flex; align-items: center; gap: 6px; flex-wrap: wrap;',
                    },
                    [
                      span(
                        [Component.text(entity.handle)],
                        attributes: const {
                          'style':
                              'font-size: 13px; font-weight: 800; color: #0f172a;',
                        },
                      ),
                      span(
                        [Component.text(badge.label)],
                        attributes: {
                          'style':
                              'font-size: 9px; font-weight: 900; padding: 1px 6px; border-radius: 99px; '
                              'background: ${badge.bg}; color: ${badge.fg}; border: 1px solid ${badge.border};',
                        },
                      ),
                      span(
                        [Component.text(entity.role.name)],
                        attributes: const {
                          'style':
                              'font-size: 9px; font-weight: bold; padding: 1px 6px; border-radius: 4px; background: #f1f5f9; color: #475569;',
                        },
                      ),
                    ],
                  ),
                  span(
                    [
                      Component.text(
                        'ID: ${entity.id} · Owner: ${entity.ownerId} · Faction: ${entity.factionId}',
                      ),
                    ],
                    attributes: const {
                      'style':
                          'font-size: 10px; color: #64748b; display: block; margin-top: 1px;',
                    },
                  ),
                ]),
              ],
            ),
            div(
              attributes: const {'style': 'display: flex; gap: 4px;'},
              [
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 3px 8px; font-size: 10px; font-weight: bold; background: #f8fafc; '
                        'color: #334155; border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer;',
                  },
                  events: {'click': (e) => _openEditForm(entity)},
                  [Component.text('edit')],
                ),
                if (_confirmDeleteEntityId == entity.id)
                  button(
                    attributes: const {
                      'type': 'button',
                      'style':
                          'padding: 3px 8px; font-size: 10px; font-weight: bold; background: #dc2626; '
                          'color: white; border: 1px solid #dc2626; border-radius: 4px; cursor: pointer;',
                    },
                    events: {
                      'click': (e) {
                        final next = TerminalAdminEngine.deleteEntity(
                          component.worldState,
                          entity.id,
                        );
                        setState(() => _confirmDeleteEntityId = null);
                        component.onCommitWorld(
                          next,
                          'Deleted "${entity.handle}"',
                        );
                      },
                    },
                    [Component.text('confirm delete')],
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
                          setState(() => _confirmDeleteEntityId = entity.id),
                    },
                    [Component.text('delete')],
                  ),
              ],
            ),
          ],
        ),

        if (entity.bio.isNotEmpty)
          span(
            [Component.text(entity.bio)],
            attributes: const {
              'style': 'font-size: 11px; color: #475569; line-height: 1.3;',
            },
          ),

        // Stats Strip + Quick Adjusters
        div(
          attributes: const {
            'style':
                'display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 6px; '
                'background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 6px; padding: 8px;',
          },
          [
            _buildStatCell(
              'HP',
              '${entity.currentHp}/${entity.maxHp}',
              accent: entity.currentHp <= 0 ? '#dc2626' : '#16a34a',
            ),
            _buildStatCell('CREDITS', '${entity.credits}c', accent: '#6750A4'),
            _buildStatCell(
              'STR/DEX/CON',
              '${entity.str}/${entity.dex}/${entity.con} (AC ${entity.armorClass})',
            ),
            _buildStatCell('COMBAT', '${entity.wins}W - ${entity.losses}L'),
          ],
        ),

        // Location & Quick Admin Actions Row
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; gap: 6px; flex-wrap: wrap; font-size: 10px; color: #334155;',
          },
          [
            span([
              Component.text(
                '📍 ${room?.title ?? entity.currentRoomId} · Grid ${entity.gridPos ?? "unplaced"}',
              ),
            ]),
            div(
              attributes: const {'style': 'display: flex; gap: 4px; flex-wrap: wrap;'},
              [
                _buildQuickActionChip(
                  entity.isAlive ? 'full heal' : 'revive',
                  onTap: () {
                    final healed = entity.copyWith(
                      currentHp: entity.maxHp,
                      condition: EntityCondition.alive,
                    );
                    component.onCommitWorld(
                      TerminalAdminEngine.upsertEntity(
                        component.worldState,
                        healed,
                      ),
                      'Restored ${entity.handle} to ${entity.maxHp} HP',
                    );
                  },
                ),
                _buildQuickActionChip(
                  '+50c',
                  onTap: () {
                    final richer =
                        entity.copyWith(credits: entity.credits + 50);
                    component.onCommitWorld(
                      TerminalAdminEngine.upsertEntity(
                        component.worldState,
                        richer,
                      ),
                      '+50c granted to ${entity.handle}',
                    );
                  },
                ),
                _buildQuickActionChip(
                  '-50c',
                  onTap: () {
                    final nextCredits =
                        (entity.credits - 50) < 0 ? 0 : (entity.credits - 50);
                    component.onCommitWorld(
                      TerminalAdminEngine.upsertEntity(
                        component.worldState,
                        entity.copyWith(credits: nextCredits),
                      ),
                      'Adjusted ${entity.handle} credits to ${nextCredits}c',
                    );
                  },
                ),
              ],
            ),
          ],
        ),

        if (entity.pendingWeeklyOrder != null || entity.knownCodes.isNotEmpty)
          div(
            attributes: const {
              'style':
                  'display: flex; gap: 8px; flex-wrap: wrap; font-size: 10px; color: #475569;',
            },
            [
              if (entity.pendingWeeklyOrder != null)
                span(
                  [
                    Component.text(
                      '📋 Pending Turn Order: ${entity.pendingWeeklyOrder}',
                    ),
                  ],
                  attributes: const {
                    'style':
                        'background: #eef2ff; color: #3730a3; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
                  },
                ),
              if (entity.knownCodes.isNotEmpty)
                span(
                  [
                    Component.text(
                      '🔑 Known Ciphers: ${entity.knownCodes.join(", ")}',
                    ),
                  ],
                  attributes: const {
                    'style':
                        'background: #ecfdf5; color: #065f46; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
                  },
                ),
            ],
          ),

        // POSSESSIONS (`List<InventoryItem>`) SECTION
        div(
          attributes: const {
            'style':
                'border-top: 1px solid #f1f5f9; padding-top: 8px; display: flex; flex-direction: column; gap: 6px;',
          },
          [
            div(
              attributes: const {
                'style':
                    'display: flex; justify-content: space-between; align-items: center;',
              },
              [
                span(
                  [
                    Component.text(
                      'POSSESSIONS & GEAR (${entity.inventory.length})',
                    ),
                  ],
                  attributes: const {
                    'style':
                        'font-size: 10px; font-weight: 900; color: #475569; letter-spacing: 0.4px;',
                  },
                ),
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 2px 8px; font-size: 10px; font-weight: bold; background: #f3f0fb; '
                        'color: #6750A4; border: 1px solid #d8b4fe; border-radius: 4px; cursor: pointer;',
                  },
                  events: {
                    'click': (e) {
                      if (_addingPossessionForEntityId == entity.id) {
                        setState(() => _addingPossessionForEntityId = null);
                      } else {
                        setState(() {
                          _addingPossessionForEntityId = entity.id;
                          _itemQty = '1';
                        });
                        _applyPossessionPreset('m99_frag');
                      }
                    },
                  },
                  [
                    Component.text(
                      _addingPossessionForEntityId == entity.id
                          ? 'close'
                          : '+ add item',
                    ),
                  ],
                ),
              ],
            ),

            if (entity.inventory.isEmpty)
              span(
                [Component.text('No possessions carried.')],
                attributes: const {
                  'style':
                      'font-size: 10px; color: #94a3b8; font-style: italic;',
                },
              )
            else
              for (final item in entity.inventory)
                _buildPossessionRow(entity, item),

            if (_addingPossessionForEntityId == entity.id)
              _buildGrantPossessionForm(entity.id),
          ],
        ),
      ],
    );
  }

  Component _buildPossessionRow(WorldEntity entity, InventoryItem item) {
    final asset = KenneyAssetCatalog.getOrFallback(item.kenneyAssetId);
    return div(
      attributes: const {
        'style':
            'display: flex; justify-content: space-between; align-items: center; gap: 8px; '
            'background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 6px; padding: 4px 8px;',
      },
      [
        div(
          attributes: const {
            'style': 'display: flex; align-items: center; gap: 6px;',
          },
          [
            img(
              src: '/${asset.sprite2dPath}',
              attributes: const {
                'style':
                    'width: 18px; height: 18px; image-rendering: pixelated;',
              },
            ),
            span(
              [Component.text(item.name)],
              attributes: const {
                'style': 'font-size: 11px; font-weight: bold; color: #1e293b;',
              },
            ),
            span(
              [Component.text('(${item.id})')],
              attributes: const {'style': 'font-size: 9px; color: #94a3b8;'},
            ),
          ],
        ),
        div(
          attributes: const {
            'style': 'display: flex; align-items: center; gap: 4px;',
          },
          [
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'width: 20px; height: 20px; font-size: 11px; font-weight: bold; background: white; '
                    'border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer; padding: 0;',
              },
              events: {
                'click': (e) {
                  final next = TerminalAdminEngine.adjustEntityPossessionQty(
                    component.worldState,
                    entity.id,
                    item.id,
                    -1,
                  );
                  component.onCommitWorld(
                    next,
                    'Updated ${item.name} quantity for ${entity.handle}',
                  );
                },
              },
              [Component.text('-')],
            ),
            span(
              [Component.text('x${item.quantity}')],
              attributes: const {
                'style':
                    'font-size: 11px; font-weight: 800; color: #0f172a; min-width: 24px; text-align: center;',
              },
            ),
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'width: 20px; height: 20px; font-size: 11px; font-weight: bold; background: white; '
                    'border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer; padding: 0;',
              },
              events: {
                'click': (e) {
                  final next = TerminalAdminEngine.adjustEntityPossessionQty(
                    component.worldState,
                    entity.id,
                    item.id,
                    1,
                  );
                  component.onCommitWorld(
                    next,
                    'Added +1 ${item.name} to ${entity.handle}',
                  );
                },
              },
              [Component.text('+')],
            ),
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'padding: 2px 6px; font-size: 10px; font-weight: bold; background: #fff1f2; '
                    'color: #be123c; border: 1px solid #fecdd3; border-radius: 4px; cursor: pointer;',
              },
              events: {
                'click': (e) {
                  final next = TerminalAdminEngine.removeEntityPossession(
                    component.worldState,
                    entity.id,
                    item.id,
                  );
                  component.onCommitWorld(
                    next,
                    'Removed ${item.name} from ${entity.handle}',
                  );
                },
              },
              [Component.text('×')],
            ),
          ],
        ),
      ],
    );
  }

  Component _buildGrantPossessionForm(String entityId) {
    return div(
      attributes: const {
        'style':
            'background: #faf5ff; border: 1px solid #d8b4fe; border-radius: 6px; padding: 8px; '
            'display: flex; flex-direction: column; gap: 6px;',
      },
      [
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            select(
              attributes: const {
                'style':
                    'flex: 2; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white;',
              },
              events: {
                'change': (e) => _applyPossessionPreset(getInputValue(e)),
              },
              [
                option(
                  attributes: {
                    'value': 'm99_frag',
                    if (_itemPresetKey == 'm99_frag') 'selected': 'true',
                  },
                  [Component.text('Preset: M99 Street Frag Grenade')],
                ),
                option(
                  attributes: {
                    'value': 'flechette_smg',
                    if (_itemPresetKey == 'flechette_smg') 'selected': 'true',
                  },
                  [Component.text('Preset: Compact Flechette SMG')],
                ),
                option(
                  attributes: {
                    'value': 'chrome_mixtape',
                    if (_itemPresetKey == 'chrome_mixtape') 'selected': 'true',
                  },
                  [Component.text('Preset: Chrome Rust Vol. 4 Cassette')],
                ),
                option(
                  attributes: {
                    'value': 'cyberdeck_rig',
                    if (_itemPresetKey == 'cyberdeck_rig') 'selected': 'true',
                  },
                  [Component.text('Preset: Portable Subnet Cyberdeck')],
                ),
                option(
                  attributes: {
                    'value': 'custom',
                    if (_itemPresetKey == 'custom') 'selected': 'true',
                  },
                  [Component.text('Custom Item...')],
                ),
              ],
            ),
            input(
              attributes: {
                'type': 'number',
                'min': '1',
                'placeholder': 'Qty',
                'value': _itemQty,
                'style':
                    'width: 58px; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white;',
              },
              events: {
                'input': (e) => setState(() => _itemQty = getInputValue(e)),
              },
            ),
          ],
        ),
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            input(
              attributes: {
                'type': 'text',
                'placeholder': 'Item Name',
                'value': _itemName,
                'style':
                    'flex: 2; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white;',
              },
              events: {
                'input': (e) => setState(() => _itemName = getInputValue(e)),
              },
            ),
            input(
              attributes: {
                'type': 'text',
                'placeholder': 'item_id',
                'value': _itemId,
                'style':
                    'flex: 1; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white;',
              },
              events: {
                'input': (e) => setState(() => _itemId = getInputValue(e)),
              },
            ),
          ],
        ),
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; gap: 6px;',
          },
          [
            select(
              attributes: const {
                'style':
                    'flex: 1; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white;',
              },
              events: {
                'change': (e) =>
                    setState(() => _itemKenneyId = getInputValue(e)),
              },
              [
                for (final asset in KenneyAssetCatalog.assets.values)
                  option(
                    attributes: {
                      'value': asset.id,
                      if (_itemKenneyId == asset.id) 'selected': 'true',
                    },
                    [Component.text('${asset.printGlyph} · ${asset.name}')],
                  ),
              ],
            ),
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'padding: 5px 12px; font-size: 11px; font-weight: bold; background: #6750A4; '
                    'color: white; border: none; border-radius: 4px; cursor: pointer;',
              },
              events: {'click': (e) => _grantPossession(entityId)},
              [Component.text('grant item')],
            ),
          ],
        ),
      ],
    );
  }

  Component _buildEntityEditorCard({required WorldEntity? existing}) {
    final charAssets =
        KenneyAssetCatalog.byCategory(KenneyAssetCategory.character);

    return div(
      attributes: const {
        'style':
            'background: #f8fafc; border: 2px solid #0f172a; border-radius: 8px; padding: 12px; '
            'display: flex; flex-direction: column; gap: 8px;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center;',
          },
          [
            span(
              [
                Component.text(
                  existing == null
                      ? 'CREATE NEW WORLD PERSONA'
                      : 'EDITING: ${existing.handle}',
                ),
              ],
              attributes: const {
                'style':
                    'font-size: 11px; font-weight: 900; color: #0f172a; letter-spacing: 0.5px;',
              },
            ),
            button(
              attributes: const {
                'type': 'button',
                'style':
                    'border: none; background: transparent; font-size: 11px; color: #64748b; cursor: pointer;',
              },
              events: {
                'click': (e) => setState(() {
                  _showCreateForm = false;
                  _editingEntityId = null;
                }),
              },
              [Component.text('cancel')],
            ),
          ],
        ),

        // Handle + Entity ID + Owner ID
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            _labeledInput(
              'Handle / Name *',
              _fHandle,
              (v) => setState(() => _fHandle = v),
              placeholder: 'ZeroCool / Razor',
            ),
            if (existing == null)
              _labeledInput(
                'Entity ID *',
                _fId,
                (v) => setState(() => _fId = v),
              ),
            _labeledInput(
              'Owner User ID',
              _fOwnerId,
              (v) => setState(() => _fOwnerId = v),
            ),
          ],
        ),

        // Role + Condition + Kenney 2D/3D Avatar
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            div(
              attributes: const {'style': 'flex: 1;'},
              [
                _fieldLabel('Role'),
                select(
                  attributes: _selectStyle,
                  events: {
                    'change': (e) => setState(
                      () => _fRole = EntityRole.fromString(getInputValue(e)),
                    ),
                  },
                  [
                    for (final r in EntityRole.values)
                      option(
                        attributes: {
                          'value': r.name,
                          if (_fRole == r) 'selected': 'true',
                        },
                        [Component.text(r.name)],
                      ),
                  ],
                ),
              ],
            ),
            div(
              attributes: const {'style': 'flex: 1;'},
              [
                _fieldLabel('Condition'),
                select(
                  attributes: _selectStyle,
                  events: {
                    'change': (e) => setState(
                      () => _fCondition =
                          EntityCondition.fromString(getInputValue(e)),
                    ),
                  },
                  [
                    for (final c in EntityCondition.values)
                      option(
                        attributes: {
                          'value': c.name,
                          if (_fCondition == c) 'selected': 'true',
                        },
                        [Component.text(c.name)],
                      ),
                  ],
                ),
              ],
            ),
            div(
              attributes: const {'style': 'flex: 1.4;'},
              [
                _fieldLabel('Kenney 2D/3D Model'),
                select(
                  attributes: _selectStyle,
                  events: {
                    'change': (e) =>
                        setState(() => _fKenneyCharId = getInputValue(e)),
                  },
                  [
                    for (final a in charAssets)
                      option(
                        attributes: {
                          'value': a.id,
                          if (_fKenneyCharId == a.id) 'selected': 'true',
                        },
                        [Component.text('${a.printGlyph} ${a.name}')],
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),

        // Room + Grid X / Y + Faction
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            div(
              attributes: const {'style': 'flex: 2;'},
              [
                _fieldLabel('Current Room'),
                select(
                  attributes: _selectStyle,
                  events: {
                    'change': (e) =>
                        setState(() => _fRoomId = getInputValue(e)),
                  },
                  [
                    for (final rm in component.worldState.rooms.values)
                      option(
                        attributes: {
                          'value': rm.id,
                          if (_fRoomId == rm.id) 'selected': 'true',
                        },
                        [Component.text(rm.title)],
                      ),
                  ],
                ),
              ],
            ),
            _labeledInput(
              'Grid X',
              _fGridX,
              (v) => setState(() => _fGridX = v),
            ),
            _labeledInput(
              'Grid Y',
              _fGridY,
              (v) => setState(() => _fGridY = v),
            ),
            _labeledInput(
              'Faction',
              _fFaction,
              (v) => setState(() => _fFaction = v),
            ),
          ],
        ),

        // Core Stats Row: HP, MaxHP, Credits, STR, DEX, CON
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            _labeledInput(
              'HP',
              _fCurrentHp,
              (v) => setState(() => _fCurrentHp = v),
            ),
            _labeledInput(
              'Max HP',
              _fMaxHp,
              (v) => setState(() => _fMaxHp = v),
            ),
            _labeledInput(
              'Credits',
              _fCredits,
              (v) => setState(() => _fCredits = v),
            ),
            _labeledInput('STR', _fStr, (v) => setState(() => _fStr = v)),
            _labeledInput('DEX', _fDex, (v) => setState(() => _fDex = v)),
            _labeledInput('CON', _fCon, (v) => setState(() => _fCon = v)),
          ],
        ),

        // Wins / Losses / Pending Weekly Order / Cipher Codes
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            _labeledInput('Wins', _fWins, (v) => setState(() => _fWins = v)),
            _labeledInput(
              'Losses',
              _fLosses,
              (v) => setState(() => _fLosses = v),
            ),
            _labeledInput(
              'Pending Turn Order',
              _fPendingOrder,
              (v) => setState(() => _fPendingOrder = v),
              placeholder: 'reinforce_shutters',
            ),
            _labeledInput(
              'Known Codes (CSV)',
              _fKnownCodes,
              (v) => setState(() => _fKnownCodes = v),
              placeholder: '7742',
            ),
          ],
        ),

        // Bio & NPC Dialogue / Mixtape
        _labeledInput(
          'Bio / Description',
          _fBio,
          (v) => setState(() => _fBio = v),
        ),
        if (_fRole != EntityRole.player)
          div(
            attributes: const {'style': 'display: flex; gap: 6px;'},
            [
              _labeledInput(
                'NPC Dialogue Quote',
                _fDialogue,
                (v) => setState(() => _fDialogue = v),
              ),
              _labeledInput(
                'Mixtape Title',
                _fMixtapeTitle,
                (v) => setState(() => _fMixtapeTitle = v),
              ),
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
                    'padding: 6px 14px; font-size: 11px; font-weight: bold; background: #0f172a; '
                    'color: #00FF41; border: none; border-radius: 6px; cursor: pointer;',
              },
              events: {'click': (e) => _saveEntityForm(existing: existing)},
              [
                Component.text(
                  existing == null ? 'create persona' : 'save changes',
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  static const Map<String, String> _selectStyle = {
    'style':
        'width: 100%; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white; box-sizing: border-box;',
  };

  Component _fieldLabel(String label) {
    return span(
      [Component.text(label)],
      attributes: const {
        'style':
            'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 2px;',
      },
    );
  }

  Component _labeledInput(
    String label,
    String val,
    void Function(String) onChanged, {
    String? placeholder,
  }) {
    return div(
      attributes: const {'style': 'flex: 1; min-width: 48px;'},
      [
        _fieldLabel(label),
        input(
          attributes: {
            'type': 'text',
            'value': val,
            if (placeholder != null) 'placeholder': placeholder,
            'style':
                'width: 100%; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; '
                'font-size: 11px; background: white; box-sizing: border-box;',
          },
          events: {'input': (e) => onChanged(getInputValue(e))},
        ),
      ],
    );
  }

  Component _buildStatCell(String label, String value, {String? accent}) {
    return div([
      span(
        [Component.text(label)],
        attributes: const {
          'style':
              'font-size: 8px; font-weight: 900; color: #64748b; display: block; letter-spacing: 0.4px;',
        },
      ),
      span(
        [Component.text(value)],
        attributes: {
          'style':
              'font-size: 11px; font-weight: 800; color: ${accent ?? "#0f172a"};',
        },
      ),
    ]);
  }

  Component _buildQuickActionChip(String label, {required void Function() onTap}) {
    return button(
      attributes: const {
        'type': 'button',
        'style':
            'padding: 2px 6px; font-size: 10px; font-weight: bold; background: white; '
            'color: #0f172a; border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer;',
      },
      events: {'click': (e) => onTap()},
      [Component.text(label)],
    );
  }
}

class ColorBadge {
  final String label;
  final String bg;
  final String fg;
  final String border;
  const ColorBadge(this.label, this.bg, this.fg, this.border);
}
