import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../../utils/web_utils.dart';

enum _BookSectionTab {
  flatplan,
  identity,
  rules,
  kitAndWorld,
  ads,
}

/// Interactive authoring & 24-page flatplan inspector for `"The [Character Name] Characterbook"`
/// inside the `/terminal` Column 3 workspace.
///
/// Any edit immediately emits an updated [CharacterbookDraft] so Columns 1 & 2
/// re-render the live 24-page saddle-stitched fanzine spread preview in real time.
class TerminalAdminCharacterbookView extends StatefulComponent {
  final WorldStateSnapshot worldState;
  final CharacterbookDraft draft;
  final ValueChanged<CharacterbookDraft> onDraftChanged;
  final ValueChanged<String> onSelectEntityId;
  final Future<void> Function(WorldStateSnapshot next, String summary)
      onCommitWorld;

  const TerminalAdminCharacterbookView({
    required this.worldState,
    required this.draft,
    required this.onDraftChanged,
    required this.onSelectEntityId,
    required this.onCommitWorld,
    super.key,
  });

  @override
  State<TerminalAdminCharacterbookView> createState() =>
      _TerminalAdminCharacterbookViewState();
}

class _TerminalAdminCharacterbookViewState
    extends State<TerminalAdminCharacterbookView> {
  _BookSectionTab _section = _BookSectionTab.flatplan;

  String _newAbilityName = '';
  String _newAbilityTag = '1/SESSION';
  String _newAbilitySummary = '';

  String _newContactName = '';
  String _newContactRole = 'Fixer';
  String _newContactNote = '';

  String _newRumor = '';

  CharacterbookDraft get _d => component.draft;

  void _update(CharacterbookDraft next) {
    component.onDraftChanged(next);
  }

  Future<void> _syncCoreFieldsToWorldEntity() async {
    final existing = component.worldState.entities[_d.entityId];
    if (existing == null) return;
    final updatedEntity = existing.copyWith(
      handle: _d.characterName.trim().isEmpty
          ? existing.handle
          : _d.characterName.trim(),
      bio: _d.bio,
      str: _d.str,
      dex: _d.dex,
      con: _d.con,
      maxHp: _d.maxHp,
      currentHp: _d.currentHp.clamp(0, _d.maxHp),
      credits: _d.credits,
      factionId: _d.faction,
      pendingWeeklyOrder: _d.personalHook,
    );
    final nextWorld = TerminalAdminEngine.upsertEntity(
      component.worldState,
      updatedEntity,
    );
    await component.onCommitWorld(
      nextWorld,
      'Synced "${updatedEntity.handle}" Characterbook stats & bio to canonical world',
    );
  }

  @override
  Component build(BuildContext context) {
    final entities = component.worldState.entities.values.toList()
      ..sort((a, b) {
        if (a.role == EntityRole.player && b.role != EntityRole.player) {
          return -1;
        }
        if (b.role == EntityRole.player && a.role != EntityRole.player) {
          return 1;
        }
        return a.handle.compareTo(b.handle);
      });

    final hasMatchingWorldEntity =
        component.worldState.entities.containsKey(_d.entityId);

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 10px; width: 100%;',
      },
      [
        // Header Card: Character Selector + Edition Stepper + Sync
        div(
          attributes: const {
            'style':
                'background: #faf8f2; border: 1.5px solid #111827; border-radius: 8px; padding: 10px; '
                'display: flex; flex-direction: column; gap: 8px;',
          },
          [
            div(
              attributes: const {
                'style':
                    'display: flex; justify-content: space-between; align-items: center; gap: 6px; flex-wrap: wrap;',
              },
              [
                div([
                  span(
                    [Component.text(_d.bookTitle)],
                    attributes: const {
                      'style':
                          'font-size: 13px; font-weight: 900; color: #111827; display: block;',
                    },
                  ),
                  span(
                    [
                      Component.text(
                        '24p Booklet · 1 Cover · 1 Indicia/TOC · 14 Playable · 8 Ads · Centerfold Sheet (pp. 12–13)',
                      ),
                    ],
                    attributes: const {
                      'style':
                          'font-size: 10px; color: #475569; font-family: monospace;',
                    },
                  ),
                ]),
                // Edition Stepper
                div(
                  attributes: const {
                    'style': 'display: flex; align-items: center; gap: 4px;',
                  },
                  [
                    span(
                      [Component.text('ED.')],
                      attributes: const {
                        'style':
                            'font-size: 10px; font-weight: bold; color: #475569; font-family: monospace;',
                      },
                    ),
                    _miniBtn('-', () {
                      if (_d.editionNumber > 1) {
                        _update(_d.copyWith(editionNumber: _d.editionNumber - 1));
                      }
                    }),
                    span(
                      [
                        Component.text(
                          _d.editionNumber.toString().padLeft(2, '0'),
                        ),
                      ],
                      attributes: const {
                        'style':
                            'font-size: 11px; font-weight: 900; font-family: monospace; '
                            'padding: 2px 6px; background: #111827; color: #00FF41; border-radius: 4px;',
                      },
                    ),
                    _miniBtn('+', () {
                      _update(_d.copyWith(editionNumber: _d.editionNumber + 1));
                    }),
                  ],
                ),
              ],
            ),

            // Source Character Selector + Sync button
            div(
              attributes: const {
                'style':
                    'display: flex; gap: 6px; align-items: center; flex-wrap: wrap;',
              },
              [
                select(
                  attributes: const {
                    'style':
                        'flex: 1; min-width: 140px; padding: 5px 8px; font-size: 11px; font-weight: bold; '
                        'border: 1px solid #94a3b8; border-radius: 6px; background: #ffffff; color: #0f172a;',
                  },
                  events: {
                    'change': (e) {
                      final val = getInputValue(e);
                      if (val.isNotEmpty) {
                        component.onSelectEntityId(val);
                      }
                    },
                  },
                  [
                    for (final ent in entities)
                      option(
                        attributes: {
                          'value': ent.id,
                          if (ent.id == _d.entityId) 'selected': 'true',
                        },
                        [
                          Component.text(
                            '${ent.handle} (${ent.role.name}) · ${ent.currentHp}/${ent.maxHp} HP',
                          ),
                        ],
                      ),
                  ],
                ),
                if (hasMatchingWorldEntity)
                  button(
                    attributes: const {
                      'type': 'button',
                      'style':
                          'padding: 5px 9px; font-size: 10px; font-weight: bold; background: #111827; '
                          'color: #00FF41; border: none; border-radius: 6px; cursor: pointer;',
                    },
                    events: {'click': (e) => _syncCoreFieldsToWorldEntity()},
                    [Component.text('sync to world')],
                  ),
              ],
            ),
          ],
        ),

        // Sub-section pills
        div(
          attributes: const {
            'style':
                'display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 4px; '
                'background: #e2e8f0; padding: 3px; border-radius: 6px;',
          },
          [
            _sectionTab(_BookSectionTab.flatplan, '24p map'),
            _sectionTab(_BookSectionTab.identity, 'who/stats'),
            _sectionTab(_BookSectionTab.rules, 'rules'),
            _sectionTab(_BookSectionTab.kitAndWorld, 'kit/world'),
            _sectionTab(_BookSectionTab.ads, '8 ads'),
          ],
        ),

        // Active Section Body
        switch (_section) {
          _BookSectionTab.flatplan => _buildFlatplanView(),
          _BookSectionTab.identity => _buildIdentityAndStatsView(),
          _BookSectionTab.rules => _buildRulesView(),
          _BookSectionTab.kitAndWorld => _buildKitAndWorldView(),
          _BookSectionTab.ads => _buildAdsView(),
        },
      ],
    );
  }

  // ===========================================================================
  // 1. 24-PAGE FLATPLAN OVERVIEW (13 SPREADS)
  // ===========================================================================
  Component _buildFlatplanView() {
    const plan = CharacterbookBuilder.flatplan;
    final spreadRows = <Component>[];

    // Front Cover (p. 1)
    spreadRows.add(_spreadRow('Front', 'p. 1', null, plan[0]));
    // Interior Spreads (2–3 through 22–23)
    for (int left = 2; left <= 22; left += 2) {
      final spreadNum = left ~/ 2;
      final isCenter = left == 12;
      spreadRows.add(
        _spreadRow(
          isCenter ? 'CENTER' : 'Sp. $spreadNum',
          'pp. $left–${left + 1}',
          plan[left - 1],
          plan[left],
          highlight: isCenter,
        ),
      );
    }
    // Back Cover (p. 24)
    spreadRows.add(_spreadRow('Back', 'p. 24', plan[23], null));

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 6px;',
      },
      [
        div(
          attributes: const {
            'style':
                'background: #ffffff; border: 1px solid #cbd5e1; border-radius: 6px; padding: 8px; font-size: 10.5px; color: #334155;',
          },
          [
            Component.text(
              'Columns 1 & 2 are showing all 24 pages of "${_d.bookTitle}". '
              'Toggle 2-Page Spread mode in the viewer to inspect the flat-lying Centerfold Character Sheet (pp. 12–13).',
            ),
          ],
        ),
        ...spreadRows,
      ],
    );
  }

  Component _spreadRow(
    String spreadLabel,
    String pagesLabel,
    CharacterbookSlotSpec? left,
    CharacterbookSlotSpec? right, {
    bool highlight = false,
  }) {
    return div(
      attributes: {
        'style':
            'display: grid; grid-template-columns: 58px 1fr 1fr; gap: 4px; align-items: stretch; '
            'padding: 4px; border-radius: 6px; '
            'background: ${highlight ? "#fdf2f8" : "#f8fafc"}; '
            'border: 1px solid ${highlight ? "#ec4899" : "#e2e8f0"};',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; flex-direction: column; justify-content: center; font-family: monospace;',
          },
          [
            span(
              [Component.text(spreadLabel)],
              attributes: {
                'style':
                    'font-size: 9.5px; font-weight: 900; color: ${highlight ? "#be185d" : "#0f172a"};',
              },
            ),
            span(
              [Component.text(pagesLabel)],
              attributes: const {
                'style': 'font-size: 9px; color: #64748b;',
              },
            ),
          ],
        ),
        _slotChip(left),
        _slotChip(right),
      ],
    );
  }

  Component _slotChip(CharacterbookSlotSpec? slot) {
    if (slot == null) {
      return div(
        attributes: const {
          'style':
              'background: transparent; border: 1px dashed #cbd5e1; border-radius: 4px; '
              'padding: 4px 6px; font-size: 9px; color: #94a3b8; display: flex; align-items: center; justify-content: center;',
        },
        [Component.text('—')],
      );
    }

    final (bg, fg, border) = switch (slot.kind) {
      CharacterbookSlotKind.cover => ('#111827', '#faf8f2', '#111827'),
      CharacterbookSlotKind.indiciaToc => ('#e2e8f0', '#0f172a', '#94a3b8'),
      CharacterbookSlotKind.centerfoldSheet => ('#ec4899', '#ffffff', '#be185d'),
      CharacterbookSlotKind.ad => ('#f1f5f9', '#64748b', '#cbd5e1'),
      CharacterbookSlotKind.content => ('#ffffff', '#0f172a', '#94a3b8'),
    };

    return div(
      attributes: {
        'style':
            'background: $bg; color: $fg; border: 1px solid $border; border-radius: 4px; '
            'padding: 4px 6px; display: flex; flex-direction: column; gap: 1px;',
      },
      [
        span(
          [Component.text('p.${slot.pageNumber} · ${slot.shortLabel}')],
          attributes: const {
            'style':
                'font-size: 9.5px; font-weight: bold; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;',
          },
        ),
        span(
          [Component.text(slot.contentIndexLabel ?? slot.zone)],
          attributes: const {
            'style': 'font-size: 8.5px; opacity: 0.8; font-family: monospace;',
          },
        ),
      ],
    );
  }

  // ===========================================================================
  // 2. IDENTITY, COVER & CENTERFOLD STATS
  // ===========================================================================
  Component _buildIdentityAndStatsView() {
    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 8px;',
      },
      [
        _fieldBox(
          'Character Name (Cover p. 1 & Centerfold p. 12)',
          _d.characterName,
          (v) => _update(_d.copyWith(characterName: v)),
        ),
        _fieldBox(
          'Archetype / Role',
          _d.archetype,
          (v) => _update(_d.copyWith(archetype: v)),
        ),
        div(
          attributes: const {
            'style': 'display: grid; grid-template-columns: 1fr 1fr; gap: 6px;',
          },
          [
            _fieldBox(
              'Home District (p. 15)',
              _d.homeDistrict,
              (v) => _update(_d.copyWith(homeDistrict: v)),
            ),
            _fieldBox(
              'Shortcode / QR',
              _d.shortCode,
              (v) => _update(_d.copyWith(shortCode: v.toUpperCase())),
            ),
          ],
        ),
        _textareaBox(
          'Your Story So Far (p. 4)',
          _d.bio,
          (v) => _update(_d.copyWith(bio: v)),
        ),
        _textareaBox(
          'Personal Hook / Motivation (p. 4)',
          _d.personalHook,
          (v) => _update(_d.copyWith(personalHook: v)),
        ),
        _textareaBox(
          'Scars & Roll-Up History (p. 4)',
          _d.scarsOrHistory,
          (v) => _update(_d.copyWith(scarsOrHistory: v)),
        ),

        // Core Stats for Centerfold p. 12
        div(
          attributes: const {
            'style':
                'background: #ffffff; border: 1px solid #cbd5e1; border-radius: 6px; padding: 8px;',
          },
          [
            span(
              [Component.text('CENTERFOLD STATS & VITALS (p. 12)')],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 900; color: #0f172a; font-family: monospace; display: block; margin-bottom: 6px;',
              },
            ),
            div(
              attributes: const {
                'style':
                    'display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px;',
              },
              [
                _numField('STR', _d.str, (n) => _update(_d.copyWith(str: n))),
                _numField('DEX', _d.dex, (n) => _update(_d.copyWith(dex: n))),
                _numField('CON', _d.con, (n) => _update(_d.copyWith(con: n))),
                _numField(
                  'HP',
                  _d.currentHp,
                  (n) => _update(_d.copyWith(currentHp: n)),
                ),
                _numField(
                  'MAX HP',
                  _d.maxHp,
                  (n) => _update(_d.copyWith(maxHp: n.clamp(1, 36))),
                ),
                _numField(
                  'CREDITS',
                  _d.credits,
                  (n) => _update(_d.copyWith(credits: n)),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  // ===========================================================================
  // 3. FUZZY 2-PAGE RULES SPREAD (pp. 6–7)
  // ===========================================================================
  Component _buildRulesView() {
    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 10px;',
      },
      [
        div(
          attributes: const {
            'style':
                'background: #fffbeb; border: 1px solid #fcd34d; border-radius: 6px; padding: 8px; font-size: 10.5px; color: #78350f;',
          },
          [
            Component.text(
              'One bullet per line (up to 5 boxes per page). Draft rough rules here and watch pp. 6–7 update live.',
            ),
          ],
        ),
        _textareaBox(
          'Page 6 — How to Play (Core Loop)',
          _d.howToPlayRules.join('\n'),
          (v) {
            final lines = v
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .toList();
            _update(
              _d.copyWith(
                howToPlayRules: lines.isEmpty
                    ? CharacterbookDraft.defaultHowToPlayRules
                    : lines,
              ),
            );
          },
          rows: 6,
        ),
        _textareaBox(
          'Page 7 — Conflict & Action Cheat Sheet',
          _d.conflictRules.join('\n'),
          (v) {
            final lines = v
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .toList();
            _update(
              _d.copyWith(
                conflictRules: lines.isEmpty
                    ? CharacterbookDraft.defaultConflictRules
                    : lines,
              ),
            );
          },
          rows: 6,
        ),
      ],
    );
  }

  // ===========================================================================
  // 4. ABILITIES (p. 8), CONTACTS (p. 14) & RUMORS (p. 15)
  // ===========================================================================
  Component _buildKitAndWorldView() {
    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 10px;',
      },
      [
        // Abilities (p. 8 & p. 13)
        div(
          attributes: const {
            'style':
                'background: #ffffff; border: 1px solid #cbd5e1; border-radius: 6px; padding: 8px; display: flex; flex-direction: column; gap: 6px;',
          },
          [
            span(
              [Component.text('UNIQUE ABILITIES (p. 8 & Centerfold p. 13)')],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 900; font-family: monospace; color: #0f172a;',
              },
            ),
            for (int i = 0; i < _d.abilities.length; i++)
              div(
                attributes: const {
                  'style':
                      'display: flex; justify-content: space-between; align-items: flex-start; gap: 6px; '
                      'padding: 5px; background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 4px;',
                },
                [
                  div([
                    span(
                      [
                        Component.text(
                          '${_d.abilities[i].name} [${_d.abilities[i].tag}]',
                        ),
                      ],
                      attributes: const {
                        'style':
                            'font-size: 11px; font-weight: bold; color: #0f172a; display: block;',
                      },
                    ),
                    span(
                      [Component.text(_d.abilities[i].summary)],
                      attributes: const {
                        'style': 'font-size: 10px; color: #475569;',
                      },
                    ),
                  ]),
                  _miniBtn('×', () {
                    final next = List<CharacterbookAbility>.from(_d.abilities)
                      ..removeAt(i);
                    _update(_d.copyWith(abilities: next));
                  }),
                ],
              ),
            div(
              attributes: const {
                'style': 'display: flex; flex-direction: column; gap: 4px; border-top: 1px solid #e2e8f0; padding-top: 6px;',
              },
              [
                div(
                  attributes: const {'style': 'display: flex; gap: 4px;'},
                  [
                    input(
                      attributes: {
                        'type': 'text',
                        'placeholder': 'New ability name...',
                        'value': _newAbilityName,
                        'style':
                            'flex: 2; padding: 4px 6px; font-size: 10.5px; border: 1px solid #cbd5e1; border-radius: 4px;',
                      },
                      events: {
                        'input': (e) =>
                            setState(() => _newAbilityName = getInputValue(e)),
                      },
                    ),
                    input(
                      attributes: {
                        'type': 'text',
                        'placeholder': 'Tag',
                        'value': _newAbilityTag,
                        'style':
                            'flex: 1; padding: 4px 6px; font-size: 10.5px; border: 1px solid #cbd5e1; border-radius: 4px;',
                      },
                      events: {
                        'input': (e) =>
                            setState(() => _newAbilityTag = getInputValue(e)),
                      },
                    ),
                  ],
                ),
                div(
                  attributes: const {'style': 'display: flex; gap: 4px;'},
                  [
                    input(
                      attributes: {
                        'type': 'text',
                        'placeholder': 'Short effect / rule summary...',
                        'value': _newAbilitySummary,
                        'style':
                            'flex: 1; padding: 4px 6px; font-size: 10.5px; border: 1px solid #cbd5e1; border-radius: 4px;',
                      },
                      events: {
                        'input': (e) => setState(
                          () => _newAbilitySummary = getInputValue(e),
                        ),
                      },
                    ),
                    button(
                      attributes: const {
                        'type': 'button',
                        'style':
                            'padding: 4px 8px; font-size: 10px; font-weight: bold; background: #111827; color: #00FF41; border: none; border-radius: 4px; cursor: pointer;',
                      },
                      events: {
                        'click': (e) {
                          if (_newAbilityName.trim().isEmpty) return;
                          final next = [
                            ..._d.abilities,
                            CharacterbookAbility(
                              name: _newAbilityName.trim(),
                              tag: _newAbilityTag.trim().isEmpty
                                  ? 'MOVE'
                                  : _newAbilityTag.trim().toUpperCase(),
                              summary: _newAbilitySummary.trim().isEmpty
                                  ? 'Custom character move.'
                                  : _newAbilitySummary.trim(),
                            ),
                          ];
                          setState(() {
                            _newAbilityName = '';
                            _newAbilitySummary = '';
                          });
                          _update(_d.copyWith(abilities: next));
                        },
                      },
                      [Component.text('+ add')],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),

        // Contacts (p. 14)
        div(
          attributes: const {
            'style':
                'background: #ffffff; border: 1px solid #cbd5e1; border-radius: 6px; padding: 8px; display: flex; flex-direction: column; gap: 6px;',
          },
          [
            span(
              [Component.text('PERSONAL CONTACTS (p. 14)')],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 900; font-family: monospace; color: #0f172a;',
              },
            ),
            for (int i = 0; i < _d.contacts.length; i++)
              div(
                attributes: const {
                  'style':
                      'display: flex; justify-content: space-between; align-items: flex-start; gap: 6px; '
                      'padding: 5px; background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 4px;',
                },
                [
                  div([
                    span(
                      [
                        Component.text(
                          '${_d.contacts[i].name} · ${_d.contacts[i].role}',
                        ),
                      ],
                      attributes: const {
                        'style':
                            'font-size: 11px; font-weight: bold; color: #0f172a; display: block;',
                      },
                    ),
                    span(
                      [Component.text(_d.contacts[i].note)],
                      attributes: const {
                        'style': 'font-size: 10px; color: #475569;',
                      },
                    ),
                  ]),
                  _miniBtn('×', () {
                    final next = List<CharacterbookContact>.from(_d.contacts)
                      ..removeAt(i);
                    _update(_d.copyWith(contacts: next));
                  }),
                ],
              ),
            div(
              attributes: const {
                'style': 'display: flex; flex-direction: column; gap: 4px; border-top: 1px solid #e2e8f0; padding-top: 6px;',
              },
              [
                div(
                  attributes: const {'style': 'display: flex; gap: 4px;'},
                  [
                    input(
                      attributes: {
                        'type': 'text',
                        'placeholder': 'Contact name...',
                        'value': _newContactName,
                        'style':
                            'flex: 2; padding: 4px 6px; font-size: 10.5px; border: 1px solid #cbd5e1; border-radius: 4px;',
                      },
                      events: {
                        'input': (e) =>
                            setState(() => _newContactName = getInputValue(e)),
                      },
                    ),
                    input(
                      attributes: {
                        'type': 'text',
                        'placeholder': 'Role',
                        'value': _newContactRole,
                        'style':
                            'flex: 1; padding: 4px 6px; font-size: 10.5px; border: 1px solid #cbd5e1; border-radius: 4px;',
                      },
                      events: {
                        'input': (e) =>
                            setState(() => _newContactRole = getInputValue(e)),
                      },
                    ),
                  ],
                ),
                div(
                  attributes: const {'style': 'display: flex; gap: 4px;'},
                  [
                    input(
                      attributes: {
                        'type': 'text',
                        'placeholder': 'How you know them / hook...',
                        'value': _newContactNote,
                        'style':
                            'flex: 1; padding: 4px 6px; font-size: 10.5px; border: 1px solid #cbd5e1; border-radius: 4px;',
                      },
                      events: {
                        'input': (e) =>
                            setState(() => _newContactNote = getInputValue(e)),
                      },
                    ),
                    button(
                      attributes: const {
                        'type': 'button',
                        'style':
                            'padding: 4px 8px; font-size: 10px; font-weight: bold; background: #111827; color: #00FF41; border: none; border-radius: 4px; cursor: pointer;',
                      },
                      events: {
                        'click': (e) {
                          if (_newContactName.trim().isEmpty) return;
                          final next = [
                            ..._d.contacts,
                            CharacterbookContact(
                              name: _newContactName.trim(),
                              role: _newContactRole.trim().isEmpty
                                  ? 'Contact'
                                  : _newContactRole.trim(),
                              note: _newContactNote.trim().isEmpty
                                  ? 'Met in the district.'
                                  : _newContactNote.trim(),
                            ),
                          ];
                          setState(() {
                            _newContactName = '';
                            _newContactNote = '';
                          });
                          _update(_d.copyWith(contacts: next));
                        },
                      },
                      [Component.text('+ add')],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),

        // Rumors (p. 15)
        div(
          attributes: const {
            'style':
                'background: #ffffff; border: 1px solid #cbd5e1; border-radius: 6px; padding: 8px; display: flex; flex-direction: column; gap: 6px;',
          },
          [
            span(
              [Component.text('ASYMMETRIC RUMORS (p. 15)')],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 900; font-family: monospace; color: #0f172a;',
              },
            ),
            for (int i = 0; i < _d.rumors.length; i++)
              div(
                attributes: const {
                  'style':
                      'display: flex; justify-content: space-between; align-items: center; gap: 6px; '
                      'padding: 4px 6px; background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 4px; font-size: 10.5px;',
                },
                [
                  span([Component.text(_d.rumors[i])]),
                  _miniBtn('×', () {
                    final next = List<String>.from(_d.rumors)..removeAt(i);
                    _update(_d.copyWith(rumors: next));
                  }),
                ],
              ),
            div(
              attributes: const {'style': 'display: flex; gap: 4px;'},
              [
                input(
                  attributes: {
                    'type': 'text',
                    'placeholder': 'Add a rumor only this player knows...',
                    'value': _newRumor,
                    'style':
                        'flex: 1; padding: 4px 6px; font-size: 10.5px; border: 1px solid #cbd5e1; border-radius: 4px;',
                  },
                  events: {
                    'input': (e) =>
                        setState(() => _newRumor = getInputValue(e)),
                  },
                ),
                button(
                  attributes: const {
                    'type': 'button',
                    'style':
                        'padding: 4px 8px; font-size: 10px; font-weight: bold; background: #111827; color: #00FF41; border: none; border-radius: 4px; cursor: pointer;',
                  },
                  events: {
                    'click': (e) {
                      if (_newRumor.trim().isEmpty) return;
                      final next = [..._d.rumors, _newRumor.trim()];
                      setState(() => _newRumor = '');
                      _update(_d.copyWith(rumors: next));
                    },
                  },
                  [Component.text('+ add')],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  // ===========================================================================
  // 5. 8 PRINTED AD SLOTS
  // ===========================================================================
  Component _buildAdsView() {
    const adPages = [3, 5, 9, 11, 17, 21, 23, 24];
    final currentTitles = List<String>.generate(
      8,
      (i) => i < _d.adSlotTitles.length
          ? _d.adSlotTitles[i]
          : CharacterbookDraft.defaultAdSlotTitles[i],
    );

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 6px;',
      },
      [
        div(
          attributes: const {
            'style':
                'background: #f8fafc; border: 1px solid #cbd5e1; border-radius: 6px; padding: 8px; font-size: 10.5px; color: #334155;',
          },
          [
            Component.text(
              '8 ad pages distributed across the 24p booklet with zero interior double-ad spreads. Rename any slot to test real sponsors or in-world hooks.',
            ),
          ],
        ),
        for (int i = 0; i < 8; i++)
          _fieldBox(
            'Ad #${i + 1} · Page ${adPages[i]}${adPages[i] == 24 ? " (Back Cover)" : (adPages[i] == 23 ? " (Inside Back)" : "")}',
            currentTitles[i],
            (v) {
              final next = List<String>.from(currentTitles)..[i] = v;
              _update(_d.copyWith(adSlotTitles: next));
            },
          ),
      ],
    );
  }

  // ===========================================================================
  // SMALL FORM HELPERS
  // ===========================================================================
  Component _sectionTab(_BookSectionTab tab, String label) {
    final active = _section == tab;
    return button(
      attributes: {
        'type': 'button',
        'style':
            'padding: 5px 4px; font-size: 9.5px; font-weight: ${active ? "900" : "bold"}; '
            'background: ${active ? "#111827" : "transparent"}; '
            'color: ${active ? "#faf8f2" : "#334155"}; '
            'border: none; border-radius: 4px; cursor: pointer;',
      },
      events: {'click': (e) => setState(() => _section = tab)},
      [Component.text(label)],
    );
  }

  Component _fieldBox(
    String label,
    String value,
    ValueChanged<String> onChanged,
  ) {
    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 3px;',
      },
      [
        span(
          [Component.text(label)],
          attributes: const {
            'style':
                'font-size: 9.5px; font-weight: bold; color: #475569; font-family: monospace;',
          },
        ),
        input(
          attributes: {
            'type': 'text',
            'value': value,
            'style':
                'padding: 5px 7px; font-size: 11px; border: 1px solid #cbd5e1; border-radius: 5px; background: #ffffff; color: #0f172a;',
          },
          events: {'input': (e) => onChanged(getInputValue(e))},
        ),
      ],
    );
  }

  Component _textareaBox(
    String label,
    String value,
    ValueChanged<String> onChanged, {
    int rows = 3,
  }) {
    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 3px;',
      },
      [
        span(
          [Component.text(label)],
          attributes: const {
            'style':
                'font-size: 9.5px; font-weight: bold; color: #475569; font-family: monospace;',
          },
        ),
        textarea(
          attributes: {
            'rows': '$rows',
            'style':
                'padding: 5px 7px; font-size: 11px; border: 1px solid #cbd5e1; border-radius: 5px; '
                'background: #ffffff; color: #0f172a; font-family: inherit; resize: vertical;',
          },
          events: {'input': (e) => onChanged(getInputValue(e))},
          [Component.text(value)],
        ),
      ],
    );
  }

  Component _numField(String label, int value, ValueChanged<int> onChanged) {
    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 2px;',
      },
      [
        span(
          [Component.text(label)],
          attributes: const {
            'style':
                'font-size: 9px; font-weight: bold; color: #64748b; font-family: monospace;',
          },
        ),
        input(
          attributes: {
            'type': 'number',
            'value': '$value',
            'style':
                'padding: 4px 6px; font-size: 11px; font-weight: bold; border: 1px solid #cbd5e1; border-radius: 4px; width: 100%; box-sizing: border-box;',
          },
          events: {
            'input': (e) {
              final parsed = int.tryParse(getInputValue(e));
              if (parsed != null) onChanged(parsed);
            },
          },
        ),
      ],
    );
  }

  Component _miniBtn(String label, VoidCallback onTap) {
    return button(
      attributes: const {
        'type': 'button',
        'style':
            'padding: 2px 7px; font-size: 10px; font-weight: bold; background: #e2e8f0; '
            'color: #0f172a; border: 1px solid #cbd5e1; border-radius: 4px; cursor: pointer;',
      },
      events: {'click': (e) => onTap()},
      [Component.text(label)],
    );
  }
}
