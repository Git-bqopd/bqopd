import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../../utils/web_utils.dart';

/// Sub-view in `/terminal` for inspecting all 13 `KenneyAssetCatalog` 2D `.png`
/// sprites and 3D `glTF 2.0` (`.glb`) miniatures, testing them in the live
/// Three.js WebAR viewport, and importing external packs from `kenney.nl`.
class TerminalAdminAssetsView extends StatefulComponent {
  final WorldStateSnapshot worldState;

  const TerminalAdminAssetsView({
    required this.worldState,
    super.key,
  });

  @override
  State<TerminalAdminAssetsView> createState() =>
      _TerminalAdminAssetsViewState();
}

class _TerminalAdminAssetsViewState extends State<TerminalAdminAssetsView> {
  static const String _previewCanvasId = 'terminal-admin-kenney-3d-canvas';
  bool _preview3dOpen = false;

  @override
  void dispose() {
    if (_preview3dOpen && kIsWeb) {
      disposeTerminalWebAr(_previewCanvasId);
    }
    super.dispose();
  }

  String _buildPreviewSceneJson() {
    final room = component.worldState.rooms[TerminalWorldEngine.warehouseRoomId] ??
        component.worldState.rooms.values.first;
    final grid = room.gridSpec;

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

    final unitsJson = <Map<String, dynamic>>[];
    for (final entId in room.occupantIds) {
      final ent = component.worldState.entities[entId];
      if (ent == null || ent.gridPos == null) continue;
      final def = KenneyAssetCatalog.getOrFallback(ent.kenneyCharacterId);
      unitsJson.add({
        'id': ent.id,
        'handle': ent.handle,
        'x': ent.gridPos!.x,
        'y': ent.gridPos!.y,
        'glbPath': def.model3dGlbPath,
        'isAlive': ent.isAlive,
        'isHostile': ent.role == EntityRole.hiredThug,
        'isSelected': false,
      });
    }

    return jsonEncode({
      'roomId': room.id,
      'width': grid?.width ?? 8,
      'height': grid?.height ?? 10,
      'anchorMarkerId': grid?.anchorMarkerId ?? 'QR-7G-WH01',
      'anchorShortCode': '7GWH01',
      'tiles': tilesJson,
      'props': propsJson,
      'units': unitsJson,
    });
  }

  Future<void> _toggle3dPreview() async {
    if (_preview3dOpen) {
      if (kIsWeb) {
        disposeTerminalWebAr(_previewCanvasId);
      }
      setState(() => _preview3dOpen = false);
      return;
    }

    setState(() => _preview3dOpen = true);
    final sceneJson = _buildPreviewSceneJson();
    Future.delayed(const Duration(milliseconds: 80), () {
      if (mounted && _preview3dOpen && kIsWeb) {
        mountTerminalWebAr(
          containerId: _previewCanvasId,
          sceneJson: sceneJson,
          onQrDetected: (_) {},
          onTileTapped: (_, _) {},
        );
      }
    });
  }

  @override
  Component build(BuildContext context) {
    final assets = KenneyAssetCatalog.assets.values.toList();

    return div(
      attributes: const {
        'style': 'display: flex; flex-direction: column; gap: 10px;',
      },
      [
        // Header + 3D Tabletop Inspector Toggle
        div(
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap;',
          },
          [
            span(
              [
                Component.text(
                  'KENNEY.NL CC0 2D/3D ASSET CATALOG (${assets.length})',
                ),
              ],
              attributes: const {
                'style':
                    'font-size: 11px; font-weight: 900; color: #0f172a; letter-spacing: 0.5px;',
              },
            ),
            button(
              attributes: {
                'type': 'button',
                'style':
                    'padding: 5px 10px; font-size: 11px; font-weight: bold; '
                    'background: ${_preview3dOpen ? "#ec4899" : "#0f172a"}; '
                    'color: ${_preview3dOpen ? "#ffffff" : "#00FF41"}; '
                    'border: none; border-radius: 6px; cursor: pointer;',
              },
              events: {'click': (e) => _toggle3dPreview()},
              [
                Component.text(
                  _preview3dOpen
                      ? 'close 3d .glb inspector'
                      : 'inspect 3d .glb scene',
                ),
              ],
            ),
          ],
        ),

        // Interactive Three.js 3D .glb Inspector Canvas
        if (_preview3dOpen)
          div(
            id: _previewCanvasId,
            attributes: const {
              'style':
                  'width: 100%; height: 240px; border-radius: 8px; overflow: hidden; '
                  'border: 2px solid #00FF41; background: #050811;',
            },
            [],
          ),

        // CLI / Drop-in Import Guide Card
        div(
          attributes: const {
            'style':
                'background: #f8fafc; border: 1px solid #cbd5e1; border-radius: 8px; padding: 10px; '
                'display: flex; flex-direction: column; gap: 6px; font-size: 11px; color: #334155;',
          },
          [
            div(
              attributes: const {
                'style': 'font-weight: bold; color: #0f172a;',
              },
              [
                Component.text(
                  'How Kenney CC0 Assets Work (Built-In + Drop-In Override)',
                ),
              ],
            ),
            div([
              Component.text(
                'All 13 2D sprites (.png) and 3D glTF 2.0 miniatures (.glb) are bundled in ',
              ),
              code(
                [Component.text('web/assets/terminal/kenney/')],
                attributes: const {
                  'style':
                      'background: #e2e8f0; padding: 1px 4px; border-radius: 3px; font-size: 10px;',
                },
              ),
              Component.text(
                '. To replace any asset with custom downloads from kenney.nl (Conveyor Kit, Furniture Kit, Space Kit, Blocky Characters, Blaster Kit), run:',
              ),
            ]),
            code(
              [
                Component.text(
                  'dart run packages/bqopd_core/bin/bundle_kenney_assets.dart --from-dir <unzipped_kenney_folder>',
                ),
              ],
              attributes: const {
                'style':
                    'background: #0f172a; color: #00FF41; padding: 6px 8px; border-radius: 4px; '
                    'font-family: monospace; font-size: 10px; display: block; overflow-x: auto;',
              },
            ),
          ],
        ),

        // Grid of 13 Kenney Assets
        for (final def in assets)
          div(
            attributes: const {
              'style':
                  'background: #ffffff; border: 1px solid #cbd5e1; border-radius: 8px; padding: 8px 10px; '
                  'display: flex; align-items: center; justify-content: space-between; gap: 10px;',
            },
            [
              div(
                attributes: const {
                  'style': 'display: flex; align-items: center; gap: 10px;',
                },
                [
                  img(
                    src: '/${def.sprite2dPath}',
                    alt: def.id,
                    attributes: const {
                      'style':
                          'width: 40px; height: 40px; border-radius: 6px; border: 1px solid #0f172a; image-rendering: pixelated;',
                    },
                  ),
                  div([
                    div(
                      attributes: const {
                        'style':
                            'display: flex; align-items: center; gap: 6px; flex-wrap: wrap;',
                      },
                      [
                        span(
                          [Component.text(def.id)],
                          attributes: const {
                            'style':
                                'font-size: 11px; font-weight: 900; font-family: monospace; color: #0f172a;',
                          },
                        ),
                        span(
                          [Component.text('glyph: ${def.printGlyph}')],
                          attributes: const {
                            'style':
                                'font-size: 9px; font-family: monospace; background: #0f172a; color: #00FF41; '
                                'padding: 1px 5px; border-radius: 4px; font-weight: bold;',
                          },
                        ),
                        span(
                          [Component.text(def.kenneyKit)],
                          attributes: const {
                            'style':
                                'font-size: 9px; background: #f1f5f9; color: #475569; '
                                'padding: 1px 5px; border-radius: 4px; font-weight: bold;',
                          },
                        ),
                      ],
                    ),
                    div(
                      attributes: const {
                        'style':
                            'font-size: 10px; color: #64748b; font-family: monospace; margin-top: 2px;',
                      },
                      [
                        Component.text(
                          '2D: /${def.sprite2dPath} · 3D: /${def.model3dGlbPath}',
                        ),
                      ],
                    ),
                  ]),
                ],
              ),
              a(
                href: '/${def.model3dGlbPath}',
                attributes: const {
                  'download': '',
                  'style':
                      'padding: 4px 8px; font-size: 10px; font-weight: bold; background: #f1f5f9; '
                      'color: #0f172a; border: 1px solid #cbd5e1; border-radius: 4px; text-decoration: none; white-space: nowrap;',
                },
                [Component.text('.glb ⬇')],
              ),
            ],
          ),
      ],
    );
  }
}
