import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../../utils/web_utils.dart';

/// Admin CRUD editor for Digital Twin [PageEncounter]s, `[terminal]` social button
/// [TerminalPageAction]s, and Canonical [WorldEvent] / Screamsheet headlines.
class TerminalAdminEncountersView extends StatefulComponent {
  final WorldStateSnapshot worldState;
  final void Function(WorldStateSnapshot next, String summary) onCommitWorld;

  const TerminalAdminEncountersView({
    required this.worldState,
    required this.onCommitWorld,
    super.key,
  });

  @override
  State<TerminalAdminEncountersView> createState() =>
      _TerminalAdminEncountersViewState();
}

class _TerminalAdminEncountersViewState
    extends State<TerminalAdminEncountersView> {
  bool _showCreateEncounter = false;
  String? _editingEncounterId;

  // Encounter form state
  String _eImageId = '';
  String _eShortCode = '';
  String _eTemplateId = 'terminal_drama_ad';
  String _eRoomId = TerminalWorldEngine.warehouseRoomId;
  String _eOwnerId = 'user_crew_lead';
  bool _eIsPublic = true;
  String _eTitle = '';
  String _eSubtitle = '';
  List<TerminalPageAction> _eActions = [];

  // Inline new action builder inside encounter form
  String _actLabel = '';
  TerminalActionType _actType = TerminalActionType.buyItem;
  String _actCmd = 'buy grenade';
  String _actTargetEntity = '';
  String _actTargetProp = '';
  String _actCost = '50';

  // World Event / Headline injector form
  bool _showNewEventForm = false;
  String _evHeadline = '';
  String _evNarrative = '';
  bool _evHeadlineWorthy = true;

  static const List<String> _templates = [
    'terminal_drama_ad',
    'terminal_grid_map',
    'terminal_dossier',
    'terminal_screamsheet',
  ];

  void _openCreateEncounter() {
    final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
    final room = component.worldState.rooms.keys.firstOrNull ??
        TerminalWorldEngine.warehouseRoomId;
    setState(() {
      _showCreateEncounter = true;
      _editingEncounterId = null;
      _eImageId = 'ad_terminal_$stamp';
      _eShortCode = ShortcodeGenerator.generateStandardCode();
      _eTemplateId = 'terminal_drama_ad';
      _eRoomId = room;
      _eOwnerId = 'gm_world';
      _eIsPublic = true;
      _eTitle = '';
      _eSubtitle = '';
      _eActions = const [];
    });
  }

  void _openEditEncounter(PageEncounter enc) {
    setState(() {
      _showCreateEncounter = false;
      _editingEncounterId = enc.imageId;
      _eImageId = enc.imageId;
      _eShortCode = enc.shortCode;
      _eTemplateId = enc.templateId;
      _eRoomId = enc.roomId;
      _eOwnerId = enc.ownerUserId;
      _eIsPublic = enc.isPublic;
      _eTitle = enc.title;
      _eSubtitle = enc.subtitle;
      _eActions = List<TerminalPageAction>.from(enc.actions);
    });
  }

  void _addDraftAction() {
    if (_actLabel.trim().isEmpty) return;
    final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
    setState(() {
      _eActions = [
        ..._eActions,
        TerminalPageAction(
          id: 'act_$stamp',
          label: _actLabel.trim(),
          type: _actType,
          commandEquivalent:
              _actCmd.trim().isEmpty ? 'look' : _actCmd.trim(),
          targetEntityId:
              _actTargetEntity.trim().isEmpty ? null : _actTargetEntity.trim(),
          targetPropId:
              _actTargetProp.trim().isEmpty ? null : _actTargetProp.trim(),
          costCredits: int.tryParse(_actCost.trim()) ?? 0,
        ),
      ];
      _actLabel = '';
    });
  }

  void _saveEncounter({PageEncounter? existing}) {
    final cleanId = (existing?.imageId ?? _eImageId).trim();
    final cleanTitle = _eTitle.trim();
    if (cleanId.isEmpty || cleanTitle.isEmpty) return;

    final enc = PageEncounter(
      imageId: cleanId,
      shortCode: _eShortCode.trim().isEmpty
          ? ShortcodeGenerator.generateStandardCode()
          : _eShortCode.trim().toUpperCase(),
      templateId: _eTemplateId,
      roomId: _eRoomId,
      ownerUserId: _eOwnerId.trim(),
      isPublic: _eIsPublic,
      title: cleanTitle,
      subtitle: _eSubtitle.trim(),
      featuredEntityIds: existing?.featuredEntityIds ?? const [],
      featuredPropIds: existing?.featuredPropIds ?? const [],
      actions: _eActions,
      createdWeekId:
          existing?.createdWeekId ?? component.worldState.currentWeekId,
    );

    final next = TerminalAdminEngine.upsertEncounter(component.worldState, enc);
    setState(() {
      _showCreateEncounter = false;
      _editingEncounterId = null;
    });
    component.onCommitWorld(
      next,
      existing == null
          ? 'Created encounter "${enc.title}"'
          : 'Updated encounter "${enc.title}"',
    );
  }

  void _injectWorldEvent() {
    if (_evNarrative.trim().isEmpty) return;
    final evt = WorldEvent(
      id: 'evt_${component.worldState.tick + 1}_${DateTime.now().millisecondsSinceEpoch % 1000}',
      timestamp: DateTime.now().toUtc(),
      weekId: component.worldState.currentWeekId,
      roomId: component.worldState.rooms.keys.firstOrNull ??
          TerminalWorldEngine.warehouseRoomId,
      verb: 'gm_broadcast',
      isHeadlineWorthy: _evHeadlineWorthy,
      headline: _evHeadline.trim().isEmpty ? null : _evHeadline.trim(),
      narrative: _evNarrative.trim(),
    );
    final next = TerminalAdminEngine.appendWorldEvent(
      component.worldState,
      evt,
    );
    setState(() {
      _showNewEventForm = false;
      _evHeadline = '';
      _evNarrative = '';
    });
    component.onCommitWorld(next, 'Broadcast canonical world event');
  }

  @override
  Component build(BuildContext context) {
    final encounters = component.worldState.encounters.values.toList();
    final events = component.worldState.events.reversed.toList();

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 12px; width: 100%;',
      },
      [
        // 1. Page Encounters & 1p Drama Ads Section
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center;',
          },
          [
            span(
              [
                Component.text(
                  'DIGITAL TWIN ENCOUNTERS & ADS (${encounters.length})',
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
                'click': (e) => _showCreateEncounter
                    ? setState(() => _showCreateEncounter = false)
                    : _openCreateEncounter(),
              },
              [
                Component.text(
                  _showCreateEncounter ? 'cancel' : '+ new encounter / ad',
                ),
              ],
            ),
          ],
        ),

        if (_showCreateEncounter) _buildEncounterEditorCard(existing: null),

        for (final enc in encounters)
          _editingEncounterId == enc.imageId
              ? _buildEncounterEditorCard(existing: enc)
              : _buildEncounterCard(enc),

        // 2. Canonical World Events & Screamsheet Headlines
        div(
          attributes: const {
            'style':
                'border-top: 1px solid #cbd5e1; padding-top: 10px; display: flex; flex-direction: column; gap: 8px;',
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
                      'CANONICAL WORLD EVENTS & SCREAMSHEET (${events.length})',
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
                        'padding: 4px 8px; font-size: 10px; font-weight: bold; background: #f3f0fb; '
                        'color: #6750A4; border: 1px solid #d8b4fe; border-radius: 4px; cursor: pointer;',
                  },
                  events: {
                    'click': (e) =>
                        setState(() => _showNewEventForm = !_showNewEventForm),
                  },
                  [
                    Component.text(
                      _showNewEventForm ? 'cancel' : '+ post headline',
                    ),
                  ],
                ),
              ],
            ),

            if (_showNewEventForm)
              div(
                attributes: const {
                  'style':
                      'background: #faf5ff; border: 1px solid #d8b4fe; border-radius: 6px; padding: 8px; '
                      'display: flex; flex-direction: column; gap: 6px;',
                },
                [
                  _field(
                    'Screamsheet Headline (Optional)',
                    _evHeadline,
                    (v) => setState(() => _evHeadline = v),
                    placeholder: 'TURF WAR ERUPTS AT SECTOR 7G DOCKS',
                  ),
                  _field(
                    'Canonical Event Narrative *',
                    _evNarrative,
                    (v) => setState(() => _evNarrative = v),
                    placeholder: 'Describe what happened in the single world...',
                  ),
                  div(
                    attributes: const {
                      'style':
                          'display: flex; justify-content: space-between; align-items: center;',
                    },
                    [
                      button(
                        attributes: {
                          'type': 'button',
                          'style':
                              'padding: 3px 8px; font-size: 10px; font-weight: bold; border-radius: 4px; cursor: pointer; '
                              'background: ${_evHeadlineWorthy ? "#dcfce7" : "white"}; border: 1px solid #cbd5e1;',
                        },
                        events: {
                          'click': (e) => setState(
                            () => _evHeadlineWorthy = !_evHeadlineWorthy,
                          ),
                        },
                        [
                          Component.text(
                            _evHeadlineWorthy
                                ? '✓ Print in Weekly Screamsheet'
                                : 'Room Log Only',
                          ),
                        ],
                      ),
                      button(
                        attributes: const {
                          'type': 'button',
                          'style':
                              'padding: 5px 12px; font-size: 11px; font-weight: bold; background: #6750A4; color: white; border: none; border-radius: 4px; cursor: pointer;',
                        },
                        events: {'click': (e) => _injectWorldEvent()},
                        [Component.text('publish event')],
                      ),
                    ],
                  ),
                ],
              ),

            for (final ev in events.take(15))
              div(
                attributes: const {
                  'style':
                      'background: white; border: 1px solid #e2e8f0; border-radius: 6px; padding: 8px; '
                      'display: flex; justify-content: space-between; align-items: flex-start; gap: 8px;',
                },
                [
                  div([
                    if (ev.headline != null && ev.headline!.isNotEmpty)
                      span(
                        [Component.text('📰 ${ev.headline!}')],
                        attributes: const {
                          'style':
                              'font-size: 10px; font-weight: 900; color: #0f172a; display: block;',
                        },
                      ),
                    span(
                      [Component.text(ev.narrative)],
                      attributes: const {
                        'style': 'font-size: 11px; color: #334155;',
                      },
                    ),
                  ]),
                  button(
                    attributes: const {
                      'type': 'button',
                      'style':
                          'padding: 2px 6px; font-size: 10px; background: #fff1f2; color: #be123c; '
                          'border: 1px solid #fecdd3; border-radius: 4px; cursor: pointer;',
                    },
                    events: {
                      'click': (e) {
                        final next = TerminalAdminEngine.deleteWorldEvent(
                          component.worldState,
                          ev.id,
                        );
                        component.onCommitWorld(next, 'Deleted world event');
                      },
                    },
                    [Component.text('×')],
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Component _buildEncounterCard(PageEncounter enc) {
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
            div([
              div(
                attributes: const {
                  'style':
                      'display: flex; align-items: center; gap: 6px; flex-wrap: wrap;',
                },
                [
                  span(
                    [Component.text(enc.title)],
                    attributes: const {
                      'style':
                          'font-size: 12px; font-weight: 800; color: #0f172a;',
                    },
                  ),
                  span(
                    [Component.text('QR: ${enc.shortCode}')],
                    attributes: const {
                      'style':
                          'font-size: 9px; font-weight: 900; background: #0f172a; color: #00FF41; padding: 1px 6px; border-radius: 4px; font-family: monospace;',
                    },
                  ),
                  span(
                    [
                      Component.text(
                        enc.isPublic ? 'PUBLIC FOREVER' : 'PRIVATE TURN',
                      ),
                    ],
                    attributes: {
                      'style':
                          'font-size: 9px; font-weight: bold; padding: 1px 6px; border-radius: 4px; '
                          'background: ${enc.isPublic ? "#dcfce7" : "#fef9c3"}; '
                          'color: ${enc.isPublic ? "#166534" : "#854d0e"};',
                    },
                  ),
                ],
              ),
              span(
                [
                  Component.text(
                    'imageId: ${enc.imageId} · ${enc.templateId} · Room: ${enc.roomId}',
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
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 3px 8px; font-size: 10px; font-weight: bold; background: #f8fafc; '
                        'border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer;',
                  },
                  events: {'click': (e) => _openEditEncounter(enc)},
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
                      final next = TerminalAdminEngine.deleteEncounter(
                        component.worldState,
                        enc.imageId,
                      );
                      component.onCommitWorld(
                        next,
                        'Deleted encounter "${enc.title}"',
                      );
                    },
                  },
                  [Component.text('delete')],
                ),
              ],
            ),
          ],
        ),
        if (enc.subtitle.isNotEmpty)
          span(
            [Component.text(enc.subtitle)],
            attributes: const {'style': 'font-size: 11px; color: #475569;'},
          ),
        if (enc.actions.isNotEmpty)
          div(
            attributes: const {
              'style': 'display: flex; flex-wrap: wrap; gap: 4px;',
            },
            [
              for (final a in enc.actions)
                span(
                  [Component.text('⚡ ${a.label}')],
                  attributes: const {
                    'style':
                        'font-size: 10px; background: #f1f5f9; color: #1e293b; padding: 2px 6px; border-radius: 4px;',
                  },
                ),
            ],
          ),
      ],
    );
  }

  Component _buildEncounterEditorCard({required PageEncounter? existing}) {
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
              existing == null
                  ? 'CREATE PAGE ENCOUNTER / DRAMA AD'
                  : 'EDIT ENCOUNTER: ${existing.imageId}',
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
              _field(
                'Page imageId *',
                _eImageId,
                (v) => setState(() => _eImageId = v),
              ),
            _field(
              'QR Shortcode *',
              _eShortCode,
              (v) => setState(() => _eShortCode = v),
            ),
            div(
              attributes: const {'style': 'flex: 1;'},
              [
                span(
                  [Component.text('Visibility')],
                  attributes: const {
                    'style':
                        'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 2px;',
                  },
                ),
                button(
                  attributes: {
                    'type': 'button',
                    'style':
                        'width: 100%; padding: 5px 6px; font-size: 10px; font-weight: bold; border-radius: 4px; cursor: pointer; '
                        'background: ${_eIsPublic ? "#dcfce7" : "#fef9c3"}; border: 1px solid #cbd5e1;',
                  },
                  events: {
                    'click': (e) => setState(() => _eIsPublic = !_eIsPublic),
                  },
                  [
                    Component.text(
                      _eIsPublic ? 'Public Forever' : 'Private Mailed Turn',
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        div(
          attributes: const {'style': 'display: flex; gap: 6px;'},
          [
            div(
              attributes: const {'style': 'flex: 1;'},
              [
                span(
                  [Component.text('Template')],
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
                        setState(() => _eTemplateId = getInputValue(e)),
                  },
                  [
                    for (final t in _templates)
                      option(
                        attributes: {
                          'value': t,
                          if (_eTemplateId == t) 'selected': 'true',
                        },
                        [Component.text(t)],
                      ),
                  ],
                ),
              ],
            ),
            div(
              attributes: const {'style': 'flex: 1;'},
              [
                span(
                  [Component.text('Bound Room')],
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
                        setState(() => _eRoomId = getInputValue(e)),
                  },
                  [
                    for (final rm in component.worldState.rooms.values)
                      option(
                        attributes: {
                          'value': rm.id,
                          if (_eRoomId == rm.id) 'selected': 'true',
                        },
                        [Component.text(rm.title)],
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
        _field('Title *', _eTitle, (v) => setState(() => _eTitle = v)),
        _field('Subtitle', _eSubtitle, (v) => setState(() => _eSubtitle = v)),

        // Contextual `[terminal]` Social Button Actions List
        div(
          attributes: const {
            'style':
                'background: white; border: 1px solid #e2e8f0; border-radius: 6px; padding: 8px; '
                'display: flex; flex-direction: column; gap: 6px;',
          },
          [
            span(
              [
                Component.text(
                  '[TERMINAL] SOCIAL BUTTON OPTIONS (${_eActions.length})',
                ),
              ],
              attributes: const {
                'style': 'font-size: 9px; font-weight: 900; color: #475569;',
              },
            ),
            for (int i = 0; i < _eActions.length; i++)
              div(
                attributes: const {
                  'style':
                      'display: flex; justify-content: space-between; align-items: center; font-size: 10px; '
                      'background: #f8fafc; padding: 4px 6px; border-radius: 4px;',
                },
                [
                  span([
                    Component.text(
                      '${_eActions[i].label} [${_eActions[i].type.name} · ${_eActions[i].commandEquivalent}]',
                    ),
                  ]),
                  button(
                    attributes: const {
                      'type': 'button',
                      'style':
                          'border: none; background: transparent; color: #dc2626; font-weight: bold; cursor: pointer;',
                    },
                    events: {
                      'click': (e) => setState(() {
                        final copy = List<TerminalPageAction>.from(_eActions)
                          ..removeAt(i);
                        _eActions = copy;
                      }),
                    },
                    [Component.text('×')],
                  ),
                ],
              ),
            div(
              attributes: const {'style': 'display: flex; gap: 4px;'},
              [
                _field(
                  'Button Label',
                  _actLabel,
                  (v) => setState(() => _actLabel = v),
                  placeholder: 'Buy hand grenades (50c)',
                ),
                div(
                  attributes: const {'style': 'flex: 1;'},
                  [
                    span(
                      [Component.text('Action Type')],
                      attributes: const {
                        'style':
                            'font-size: 9px; font-weight: bold; color: #475569; display: block; margin-bottom: 2px;',
                      },
                    ),
                    select(
                      attributes: const {
                        'style':
                            'width: 100%; padding: 5px 4px; border: 1px solid #cbd5e1; border-radius: 4px; font-size: 10px; background: white;',
                      },
                      events: {
                        'change': (e) => setState(
                          () => _actType =
                              TerminalActionType.fromString(getInputValue(e)),
                        ),
                      },
                      [
                        for (final t in TerminalActionType.values)
                          option(
                            attributes: {
                              'value': t.name,
                              if (_actType == t) 'selected': 'true',
                            },
                            [Component.text(t.name)],
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            div(
              attributes: const {
                'style': 'display: flex; gap: 4px; align-items: flex-end;',
              },
              [
                _field(
                  'SSH Cmd',
                  _actCmd,
                  (v) => setState(() => _actCmd = v),
                ),
                _field(
                  'Target Entity ID',
                  _actTargetEntity,
                  (v) => setState(() => _actTargetEntity = v),
                ),
                _field(
                  'Target Prop ID',
                  _actTargetProp,
                  (v) => setState(() => _actTargetProp = v),
                ),
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 5px 8px; font-size: 10px; font-weight: bold; background: #6750A4; color: white; border: none; border-radius: 4px; cursor: pointer;',
                  },
                  events: {'click': (e) => _addDraftAction()},
                  [Component.text('+ add')],
                ),
              ],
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
                    'padding: 5px 10px; font-size: 11px; background: white; border: 1px solid #cbd5e1; border-radius: 6px; cursor: pointer;',
              },
              events: {
                'click': (e) => setState(() {
                  _showCreateEncounter = false;
                  _editingEncounterId = null;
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
              events: {'click': (e) => _saveEncounter(existing: existing)},
              [
                Component.text(
                  existing == null ? 'create encounter' : 'save encounter',
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Component _field(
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
