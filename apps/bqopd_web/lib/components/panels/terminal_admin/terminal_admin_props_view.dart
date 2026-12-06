import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../../utils/web_utils.dart';

/// Admin CRUD editor for interactive stateful room props ([MooObject] / [WorldProp])
/// with `KenneyAssetCatalog` 2D/3D asset selection, verbs, and JSON state.
class TerminalAdminPropsView extends StatefulComponent {
  final WorldStateSnapshot worldState;
  final void Function(WorldStateSnapshot next, String summary) onCommitWorld;

  const TerminalAdminPropsView({
    required this.worldState,
    required this.onCommitWorld,
    super.key,
  });

  @override
  State<TerminalAdminPropsView> createState() => _TerminalAdminPropsViewState();
}

class _TerminalAdminPropsViewState extends State<TerminalAdminPropsView> {
  String _selectedRoomFilter = 'all';
  bool _showCreateForm = false;
  String? _editingPropKey; // '$roomId::$propId'
  String? _formError;

  // Prop form fields
  String _pRoomId = TerminalWorldEngine.warehouseRoomId;
  String _pId = '';
  String _pName = '';
  String _pAliases = '';
  String _pDescription = '';
  String _pKenneyAssetId = 'prop_crate_grenades';
  String _pGridX = '4';
  String _pGridY = '4';
  String _pVerbs = 'look, buy';
  String _pStateJson = '{"stock": 6, "priceCredits": 50, "itemName": "M99 Street Frag Grenade"}';

  void _openCreateForm() {
    final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
    final defaultRoom = _selectedRoomFilter != 'all' &&
            component.worldState.rooms.containsKey(_selectedRoomFilter)
        ? _selectedRoomFilter
        : (component.worldState.rooms.keys.firstOrNull ??
            TerminalWorldEngine.warehouseRoomId);
    setState(() {
      _showCreateForm = true;
      _editingPropKey = null;
      _formError = null;
      _pRoomId = defaultRoom;
      _pId = 'prop_$stamp';
      _pName = '';
      _pAliases = 'crate, stash';
      _pDescription = '';
      _pKenneyAssetId = 'prop_crate_grenades';
      _pGridX = '4';
      _pGridY = '4';
      _pVerbs = 'look, buy';
      _pStateJson = const JsonEncoder.withIndent('  ').convert({
        'stock': 5,
        'priceCredits': 50,
        'itemName': 'M99 Street Frag Grenade',
        'itemId': 'item_m99_frag',
        'kenneyItemAssetId': 'weapon_frag_grenade',
      });
    });
  }

  void _openEditForm(String roomId, MooObject prop) {
    setState(() {
      _showCreateForm = false;
      _editingPropKey = '$roomId::${prop.id}';
      _formError = null;
      _pRoomId = roomId;
      _pId = prop.id;
      _pName = prop.name;
      _pAliases = prop.aliases.join(', ');
      _pDescription = prop.description;
      _pKenneyAssetId = prop.kenneyAssetId;
      _pGridX = prop.gridPos?.x.toString() ?? '';
      _pGridY = prop.gridPos?.y.toString() ?? '';
      _pVerbs = prop.verbs.join(', ');
      _pStateJson = const JsonEncoder.withIndent('  ').convert(prop.state);
    });
  }

  void _saveProp({String? originalRoomId, MooObject? existing}) {
    final cleanId = (existing?.id ?? _pId).trim();
    final cleanName = _pName.trim();
    if (cleanId.isEmpty || cleanName.isEmpty) {
      setState(() => _formError = 'Prop ID and Name are required.');
      return;
    }

    Map<String, dynamic> parsedState = {};
    if (_pStateJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(_pStateJson);
        if (decoded is Map) {
          parsedState = Map<String, dynamic>.from(decoded);
        } else {
          setState(() => _formError = 'Prop state must be a JSON object {}.');
          return;
        }
      } catch (e) {
        setState(() => _formError = 'Invalid JSON in State: $e');
        return;
      }
    }

    final gx = int.tryParse(_pGridX.trim());
    final gy = int.tryParse(_pGridY.trim());
    final coord = (gx != null && gy != null) ? GridCoordinate(gx, gy) : null;

    final aliases = _pAliases
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final verbs = _pVerbs
        .split(',')
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toList();

    final prop = MooObject(
      id: cleanId,
      name: cleanName,
      aliases: aliases,
      description: _pDescription.trim(),
      kenneyAssetId: _pKenneyAssetId,
      gridPos: coord,
      verbs: verbs.isEmpty ? const ['look'] : verbs,
      state: parsedState,
    );

    WorldStateSnapshot working = component.worldState;
    if (originalRoomId != null && originalRoomId != _pRoomId) {
      working = TerminalAdminEngine.deleteRoomProp(
        working,
        originalRoomId,
        cleanId,
      );
    }
    final next = TerminalAdminEngine.upsertRoomProp(working, _pRoomId, prop);

    setState(() {
      _showCreateForm = false;
      _editingPropKey = null;
      _formError = null;
    });
    component.onCommitWorld(
      next,
      existing == null
          ? 'Created prop "${prop.name}"'
          : 'Updated prop "${prop.name}"',
    );
  }

  @override
  Component build(BuildContext context) {
    final entries = <(WorldRoom, MooObject)>[];
    for (final room in component.worldState.rooms.values) {
      if (_selectedRoomFilter != 'all' && room.id != _selectedRoomFilter) {
        continue;
      }
      for (final prop in room.objects) {
        entries.add((room, prop));
      }
    }

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 10px; width: 100%;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; gap: 6px;',
          },
          [
            span(
              [
                Component.text(
                  'INTERACTIVE PROPS / MOO OBJECTS (${entries.length})',
                ),
              ],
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
              [Component.text(_showCreateForm ? 'cancel' : '+ new prop')],
            ),
          ],
        ),

        select(
          attributes: const {
            'style':
                'width: 100%; padding: 6px 8px; border: 1px solid #cbd5e1; border-radius: 6px; font-size: 11px; background: white;',
          },
          events: {
            'change': (e) =>
                setState(() => _selectedRoomFilter = getInputValue(e)),
          },
          [
            option(
              attributes: {
                'value': 'all',
                if (_selectedRoomFilter == 'all') 'selected': 'true',
              },
              [Component.text('All Rooms')],
            ),
            for (final rm in component.worldState.rooms.values)
              option(
                attributes: {
                  'value': rm.id,
                  if (_selectedRoomFilter == rm.id) 'selected': 'true',
                },
                [Component.text('${rm.title} (${rm.objects.length} props)')],
              ),
          ],
        ),

        if (_showCreateForm)
          _buildPropEditorCard(originalRoomId: null, existing: null),

        for (final pair in entries)
          _editingPropKey == '${pair.$1.id}::${pair.$2.id}'
              ? _buildPropEditorCard(
                  originalRoomId: pair.$1.id,
                  existing: pair.$2,
                )
              : _buildPropCard(pair.$1, pair.$2),
      ],
    );
  }

  Component _buildPropCard(WorldRoom room, MooObject prop) {
    final asset = KenneyAssetCatalog.getOrFallback(prop.kenneyAssetId);
    return div(
      attributes: const {
        'style':
            'background: white; border: 1px solid #cbd5e1; border-radius: 8px; padding: 12px; '
            'display: flex; flex-direction: column; gap: 6px;',
      },
      [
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
                        'width: 32px; height: 32px; border-radius: 6px; background: #0f172a; '
                        'display: flex; align-items: center; justify-content: center; flex-shrink: 0;',
                  },
                  [
                    img(
                      src: '/${asset.sprite2dPath}',
                      attributes: const {
                        'style':
                            'width: 22px; height: 22px; image-rendering: pixelated;',
                      },
                    ),
                  ],
                ),
                div([
                  span(
                    [Component.text(prop.name)],
                    attributes: const {
                      'style':
                          'font-size: 12px; font-weight: 800; color: #0f172a;',
                    },
                  ),
                  span(
                    [
                      Component.text(
                        'ID: ${prop.id} · Room: ${room.title} · Grid: ${prop.gridPos ?? "none"}',
                      ),
                    ],
                    attributes: const {
                      'style':
                          'font-size: 10px; color: #64748b; display: block;',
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
                        'border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer;',
                  },
                  events: {'click': (e) => _openEditForm(room.id, prop)},
                  [Component.text('edit')],
                ),
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 3px 8px; font-size: 10px; font-weight: bold; background: #fff1f2; '
                        'color: #be123c; border: 1px solid #fecdd3; border-radius: 4px; cursor: pointer;',
                  },
                  events: {
                    'click': (e) {
                      final next = TerminalAdminEngine.deleteRoomProp(
                        component.worldState,
                        room.id,
                        prop.id,
                      );
                      component.onCommitWorld(
                        next,
                        'Deleted prop "${prop.name}"',
                      );
                    },
                  },
                  [Component.text('delete')],
                ),
              ],
            ),
          ],
        ),
        if (prop.description.isNotEmpty)
          span(
            [Component.text(prop.description)],
            attributes: const {'style': 'font-size: 11px; color: #475569;'},
          ),
        div(
          attributes: const {
            'style':
                'display: flex; gap: 6px; flex-wrap: wrap; font-size: 10px;',
          },
          [
            span(
              [Component.text('Verbs: ${prop.verbs.join(", ")}')],
              attributes: const {
                'style':
                    'background: #eef2ff; color: #3730a3; padding: 2px 6px; border-radius: 4px; font-weight: bold;',
              },
            ),
            span(
              [Component.text('State: ${jsonEncode(prop.state)}')],
              attributes: const {
                'style':
                    'background: #f1f5f9; color: #334155; padding: 2px 6px; border-radius: 4px; font-family: monospace;',
              },
            ),
          ],
        ),
      ],
    );
  }

  Component _buildPropEditorCard({
    required String? originalRoomId,
    required MooObject? existing,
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
              existing == null ? 'CREATE MOO PROP' : 'EDIT PROP: ${existing.name}',
            ),
          ],
          attributes: const {
            'style': 'font-size: 11px; font-weight: 900; color: #0f172a;',
          },
        ),
        if (_formError != null)
          span(
            [Component.text(_formError!)],
            attributes: const {
              'style': 'font-size: 10px; font-weight: bold; color: #dc2626;',
            },
          ),
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            _field('Prop Name *', _pName, (v) => setState(() => _pName = v)),
            if (existing == null)
              _field('Prop ID *', _pId, (v) => setState(() => _pId = v)),
          ],
        ),
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            div(
              attributes: const {'style': 'flex: 2;'},
              [
                span(
                  [Component.text('Room')],
                  attributes: const {
                    'style':
                        'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 2px;',
                  },
                ),
                select(
                  attributes: const {
                    'style':
                        'width: 100%; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white;',
                  },
                  events: {
                    'change': (e) =>
                        setState(() => _pRoomId = getInputValue(e)),
                  },
                  [
                    for (final rm in component.worldState.rooms.values)
                      option(
                        attributes: {
                          'value': rm.id,
                          if (_pRoomId == rm.id) 'selected': 'true',
                        },
                        [Component.text(rm.title)],
                      ),
                  ],
                ),
              ],
            ),
            _field('Grid X', _pGridX, (v) => setState(() => _pGridX = v)),
            _field('Grid Y', _pGridY, (v) => setState(() => _pGridY = v)),
          ],
        ),
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            div(
              attributes: const {'style': 'flex: 1.5;'},
              [
                span(
                  [Component.text('Kenney 2D/3D Asset')],
                  attributes: const {
                    'style':
                        'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 2px;',
                  },
                ),
                select(
                  attributes: const {
                    'style':
                        'width: 100%; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white;',
                  },
                  events: {
                    'change': (e) =>
                        setState(() => _pKenneyAssetId = getInputValue(e)),
                  },
                  [
                    for (final a in KenneyAssetCatalog.assets.values)
                      option(
                        attributes: {
                          'value': a.id,
                          if (_pKenneyAssetId == a.id) 'selected': 'true',
                        },
                        [
                          Component.text(
                            '${a.printGlyph} · ${a.name} (${a.kenneyKit})',
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
            _field(
              'Verbs (CSV)',
              _pVerbs,
              (v) => setState(() => _pVerbs = v),
            ),
            _field(
              'Aliases (CSV)',
              _pAliases,
              (v) => setState(() => _pAliases = v),
            ),
          ],
        ),
        _field(
          'Description',
          _pDescription,
          (v) => setState(() => _pDescription = v),
        ),
        div([
          span(
            [
              Component.text(
                'State JSON (stock, priceCredits, itemName, passcode, locked, plays...)',
              ),
            ],
            attributes: const {
              'style':
                  'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 2px;',
            },
          ),
          textarea(
            attributes: const {
              'style':
                  'width: 100%; min-height: 76px; padding: 6px; border: 1px solid #cbd5e1; border-radius: 4px; '
                  'font-family: monospace; font-size: 11px; background: white; box-sizing: border-box;',
            },
            events: {
              'input': (e) => setState(() => _pStateJson = getInputValue(e)),
            },
            [Component.text(_pStateJson)],
          ),
        ]),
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
                  _editingPropKey = null;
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
              events: {
                'click': (e) => _saveProp(
                  originalRoomId: originalRoomId,
                  existing: existing,
                ),
              },
              [Component.text(existing == null ? 'create prop' : 'save prop')],
            ),
          ],
        ),
      ],
    );
  }

  Component _field(
    String label,
    String val,
    void Function(String) onChanged,
  ) {
    return div(
      attributes: const {'style': 'flex: 1; min-width: 48px;'},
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
            'style':
                'width: 100%; padding: 5px 6px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 11px; background: white; box-sizing: border-box;',
          },
          events: {'input': (e) => onChanged(getInputValue(e))},
        ),
      ],
    );
  }
}
