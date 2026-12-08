import 'dart:convert';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import '../config/kenney_asset_catalog.dart';

/// Describes a colored low-poly cuboid part inside a Kenney-style `.glb` miniature.
class GlbBoxPart {
  final double minX;
  final double minY;
  final double minZ;
  final double maxX;
  final double maxY;
  final double maxZ;
  final List<double> rgba;
  final double metallic;
  final double roughness;

  const GlbBoxPart({
    required this.minX,
    required this.minY,
    required this.minZ,
    required this.maxX,
    required this.maxY,
    required this.maxZ,
    required this.rgba,
    this.metallic = 0.15,
    this.roughness = 0.65,
  });
}

/// Pure-Dart synthesizer for standardized `KenneyAssetCatalog` CC0 assets.
///
/// Generates spec-compliant `glTF 2.0` binary (`.glb`) low-poly multi-part 3D models
/// and crisp `64x64` top-down 2D `.png` tiles matching every path in [KenneyAssetCatalog].
/// Drop-in replacement `.glb` files downloaded from `kenney.nl` can overwrite any file
/// at the exact same relative path with zero code changes.
class KenneyGlbSynthesizer {
  const KenneyGlbSynthesizer._();

  /// Synthesizes a valid `glTF 2.0` binary (`.glb`) buffer for [assetId].
  static Uint8List buildGlbForAsset(String assetId) {
    final parts = _partsForAsset(assetId);
    return buildGlbFromBoxes(name: assetId, parts: parts);
  }

  /// Synthesizes a `64x64` top-down 2D `.png` tile/icon for [assetId].
  static Uint8List buildPng2dForAsset(String assetId) {
    final canvas = img.Image(width: 64, height: 64);

    // Base dark slate background
    img.fill(canvas, color: img.ColorRgba8(15, 23, 42, 255));

    // Outer beveled frame
    img.drawRect(
      canvas,
      x1: 1,
      y1: 1,
      x2: 62,
      y2: 62,
      color: img.ColorRgba8(51, 65, 85, 255),
      thickness: 2,
    );

    switch (assetId) {
      case 'tile_floor_concrete':
        img.fillRect(
          canvas,
          x1: 4,
          y1: 4,
          x2: 59,
          y2: 59,
          color: img.ColorRgba8(38, 46, 62, 255),
        );
        img.drawLine(
          canvas,
          x1: 32,
          y1: 4,
          x2: 32,
          y2: 59,
          color: img.ColorRgba8(58, 70, 94, 255),
        );
        img.drawLine(
          canvas,
          x1: 4,
          y1: 32,
          x2: 59,
          y2: 32,
          color: img.ColorRgba8(58, 70, 94, 255),
        );
        for (final pt in const [(10, 10), (53, 10), (10, 53), (53, 53)]) {
          img.fillCircle(
            canvas,
            x: pt.$1,
            y: pt.$2,
            radius: 2,
            color: img.ColorRgba8(100, 116, 139, 255),
          );
        }
        break;

      case 'tile_wall_reinforced':
        img.fillRect(
          canvas,
          x1: 4,
          y1: 4,
          x2: 59,
          y2: 59,
          color: img.ColorRgba8(51, 65, 85, 255),
        );
        img.fillRect(
          canvas,
          x1: 8,
          y1: 8,
          x2: 55,
          y2: 55,
          color: img.ColorRgba8(71, 85, 105, 255),
        );
        img.fillRect(
          canvas,
          x1: 8,
          y1: 25,
          x2: 55,
          y2: 38,
          color: img.ColorRgba8(245, 158, 11, 255),
        );
        img.fillRect(
          canvas,
          x1: 16,
          y1: 25,
          x2: 24,
          y2: 38,
          color: img.ColorRgba8(15, 23, 42, 255),
        );
        img.fillRect(
          canvas,
          x1: 36,
          y1: 25,
          x2: 44,
          y2: 38,
          color: img.ColorRgba8(15, 23, 42, 255),
        );
        break;

      case 'tile_door_roll_shutter':
        for (int y = 8; y <= 52; y += 9) {
          img.fillRect(
            canvas,
            x1: 7,
            y1: y,
            x2: 56,
            y2: y + 5,
            color: img.ColorRgba8(56, 189, 248, 255),
          );
        }
        img.fillRect(
          canvas,
          x1: 24,
          y1: 48,
          x2: 39,
          y2: 55,
          color: img.ColorRgba8(250, 204, 21, 255),
        );
        break;

      case 'prop_crate_grenades':
        img.fillRect(
          canvas,
          x1: 8,
          y1: 14,
          x2: 55,
          y2: 51,
          color: img.ColorRgba8(63, 98, 18, 255),
        );
        img.drawRect(
          canvas,
          x1: 8,
          y1: 14,
          x2: 55,
          y2: 51,
          color: img.ColorRgba8(163, 230, 53, 255),
          thickness: 2,
        );
        img.fillRect(
          canvas,
          x1: 14,
          y1: 14,
          x2: 18,
          y2: 51,
          color: img.ColorRgba8(30, 41, 59, 255),
        );
        img.fillRect(
          canvas,
          x1: 45,
          y1: 14,
          x2: 49,
          y2: 51,
          color: img.ColorRgba8(30, 41, 59, 255),
        );
        img.fillCircle(
          canvas,
          x: 32,
          y: 33,
          radius: 8,
          color: img.ColorRgba8(236, 72, 153, 255),
        );
        img.fillRect(
          canvas,
          x1: 29,
          y1: 21,
          x2: 35,
          y2: 26,
          color: img.ColorRgba8(250, 204, 21, 255),
        );
        break;

      case 'prop_boombox_mixtape':
        img.drawRect(
          canvas,
          x1: 18,
          y1: 12,
          x2: 45,
          y2: 22,
          color: img.ColorRgba8(203, 213, 225, 255),
          thickness: 3,
        );
        img.fillRect(
          canvas,
          x1: 7,
          y1: 21,
          x2: 56,
          y2: 50,
          color: img.ColorRgba8(148, 163, 184, 255),
        );
        img.fillCircle(
          canvas,
          x: 18,
          y: 36,
          radius: 9,
          color: img.ColorRgba8(15, 23, 42, 255),
        );
        img.fillCircle(
          canvas,
          x: 18,
          y: 36,
          radius: 3,
          color: img.ColorRgba8(56, 189, 248, 255),
        );
        img.fillCircle(
          canvas,
          x: 46,
          y: 36,
          radius: 9,
          color: img.ColorRgba8(15, 23, 42, 255),
        );
        img.fillCircle(
          canvas,
          x: 46,
          y: 36,
          radius: 3,
          color: img.ColorRgba8(56, 189, 248, 255),
        );
        img.fillRect(
          canvas,
          x1: 28,
          y1: 30,
          x2: 36,
          y2: 42,
          color: img.ColorRgba8(236, 72, 153, 255),
        );
        break;

      case 'prop_dead_drop_locker':
        img.fillRect(
          canvas,
          x1: 14,
          y1: 7,
          x2: 49,
          y2: 56,
          color: img.ColorRgba8(100, 116, 139, 255),
        );
        img.drawRect(
          canvas,
          x1: 14,
          y1: 7,
          x2: 49,
          y2: 56,
          color: img.ColorRgba8(203, 213, 225, 255),
          thickness: 2,
        );
        img.drawLine(
          canvas,
          x1: 31,
          y1: 9,
          x2: 31,
          y2: 54,
          color: img.ColorRgba8(30, 41, 59, 255),
        );
        img.fillRect(
          canvas,
          x1: 35,
          y1: 24,
          x2: 44,
          y2: 36,
          color: img.ColorRgba8(0, 255, 65, 255),
        );
        break;

      case 'prop_cyberdeck_desk':
        img.fillRect(
          canvas,
          x1: 7,
          y1: 12,
          x2: 56,
          y2: 51,
          color: img.ColorRgba8(51, 65, 85, 255),
        );
        img.fillRect(
          canvas,
          x1: 13,
          y1: 16,
          x2: 50,
          y2: 34,
          color: img.ColorRgba8(2, 6, 23, 255),
        );
        img.drawRect(
          canvas,
          x1: 13,
          y1: 16,
          x2: 50,
          y2: 34,
          color: img.ColorRgba8(0, 255, 65, 255),
          thickness: 2,
        );
        img.fillRect(
          canvas,
          x1: 18,
          y1: 21,
          x2: 40,
          y2: 24,
          color: img.ColorRgba8(0, 255, 65, 255),
        );
        img.fillRect(
          canvas,
          x1: 16,
          y1: 39,
          x2: 47,
          y2: 46,
          color: img.ColorRgba8(148, 163, 184, 255),
        );
        break;

      case 'prop_cargo_pallet':
        img.fillRect(
          canvas,
          x1: 9,
          y1: 9,
          x2: 54,
          y2: 54,
          color: img.ColorRgba8(180, 83, 9, 255),
        );
        img.fillRect(
          canvas,
          x1: 13,
          y1: 13,
          x2: 34,
          y2: 34,
          color: img.ColorRgba8(217, 119, 6, 255),
        );
        img.fillRect(
          canvas,
          x1: 29,
          y1: 28,
          x2: 50,
          y2: 49,
          color: img.ColorRgba8(245, 158, 11, 255),
        );
        break;

      case 'char_player_runner':
        img.fillRect(
          canvas,
          x1: 12,
          y1: 35,
          x2: 51,
          y2: 56,
          color: img.ColorRgba8(5, 150, 105, 255),
        );
        img.fillCircle(
          canvas,
          x: 32,
          y: 26,
          radius: 14,
          color: img.ColorRgba8(0, 255, 65, 255),
        );
        img.fillRect(
          canvas,
          x1: 20,
          y1: 21,
          x2: 44,
          y2: 28,
          color: img.ColorRgba8(14, 165, 233, 255),
        );
        img.fillRect(
          canvas,
          x1: 23,
          y1: 23,
          x2: 41,
          y2: 26,
          color: img.ColorRgba8(224, 242, 254, 255),
        );
        break;

      case 'char_hired_thug':
        img.fillRect(
          canvas,
          x1: 12,
          y1: 35,
          x2: 51,
          y2: 56,
          color: img.ColorRgba8(153, 27, 27, 255),
        );
        img.fillCircle(
          canvas,
          x: 32,
          y: 27,
          radius: 14,
          color: img.ColorRgba8(239, 68, 68, 255),
        );
        img.fillRect(
          canvas,
          x1: 28,
          y1: 7,
          x2: 36,
          y2: 24,
          color: img.ColorRgba8(236, 72, 153, 255),
        );
        img.fillRect(
          canvas,
          x1: 21,
          y1: 24,
          x2: 43,
          y2: 29,
          color: img.ColorRgba8(15, 23, 42, 255),
        );
        break;

      case 'char_fixer_vendor':
        img.fillRect(
          canvas,
          x1: 12,
          y1: 35,
          x2: 51,
          y2: 56,
          color: img.ColorRgba8(180, 83, 9, 255),
        );
        img.fillCircle(
          canvas,
          x: 32,
          y: 26,
          radius: 14,
          color: img.ColorRgba8(250, 204, 21, 255),
        );
        img.fillRect(
          canvas,
          x1: 21,
          y1: 22,
          x2: 43,
          y2: 28,
          color: img.ColorRgba8(15, 23, 42, 255),
        );
        break;

      case 'weapon_frag_grenade':
        img.fillCircle(
          canvas,
          x: 32,
          y: 36,
          radius: 15,
          color: img.ColorRgba8(101, 163, 13, 255),
        );
        img.drawCircle(
          canvas,
          x: 32,
          y: 36,
          radius: 15,
          color: img.ColorRgba8(190, 242, 100, 255),
        );
        img.fillRect(
          canvas,
          x1: 27,
          y1: 12,
          x2: 37,
          y2: 21,
          color: img.ColorRgba8(250, 204, 21, 255),
        );
        img.drawCircle(
          canvas,
          x: 41,
          y: 16,
          radius: 5,
          color: img.ColorRgba8(226, 232, 240, 255),
        );
        break;

      case 'weapon_smg_blaster':
      default:
        img.fillRect(
          canvas,
          x1: 9,
          y1: 20,
          x2: 55,
          y2: 31,
          color: img.ColorRgba8(56, 189, 248, 255),
        );
        img.fillRect(
          canvas,
          x1: 50,
          y1: 22,
          x2: 59,
          y2: 29,
          color: img.ColorRgba8(226, 232, 240, 255),
        );
        img.fillRect(
          canvas,
          x1: 24,
          y1: 14,
          x2: 38,
          y2: 20,
          color: img.ColorRgba8(0, 255, 65, 255),
        );
        img.fillRect(
          canvas,
          x1: 16,
          y1: 31,
          x2: 25,
          y2: 49,
          color: img.ColorRgba8(148, 163, 184, 255),
        );
        img.fillRect(
          canvas,
          x1: 35,
          y1: 31,
          x2: 43,
          y2: 51,
          color: img.ColorRgba8(245, 158, 11, 255),
        );
        break;
    }

    return Uint8List.fromList(img.encodePng(canvas));
  }

  /// Compiles a list of [GlbBoxPart] cuboids into a spec-compliant `glTF 2.0` binary `.glb`.
  static Uint8List buildGlbFromBoxes({
    required String name,
    required List<GlbBoxPart> parts,
  }) {
    final materials = <Map<String, dynamic>>[];
    final primitives = <Map<String, dynamic>>[];
    final bufferViews = <Map<String, dynamic>>[];
    final accessors = <Map<String, dynamic>>[];
    final binBuilder = BytesBuilder(copy: false);

    for (int i = 0; i < parts.length; i++) {
      final p = parts[i];
      materials.add({
        'name': '${name}_mat_$i',
        'pbrMetallicRoughness': {
          'baseColorFactor': p.rgba,
          'metallicFactor': p.metallic,
          'roughnessFactor': p.roughness,
        },
      });

      final geo = _buildBoxGeometry(p);

      // 1. Positions (24 * 3 floats = 288 bytes)
      final posOffset = binBuilder.length;
      final posBytes = geo.positions.buffer.asUint8List();
      binBuilder.add(posBytes);
      final posViewIdx = bufferViews.length;
      bufferViews.add({
        'buffer': 0,
        'byteOffset': posOffset,
        'byteLength': posBytes.length,
        'target': 34962, // ARRAY_BUFFER
      });
      final posAccIdx = accessors.length;
      accessors.add({
        'bufferView': posViewIdx,
        'componentType': 5126, // FLOAT
        'count': 24,
        'type': 'VEC3',
        'min': [p.minX, p.minY, p.minZ],
        'max': [p.maxX, p.maxY, p.maxZ],
      });

      // 2. Normals (24 * 3 floats = 288 bytes)
      final normOffset = binBuilder.length;
      final normBytes = geo.normals.buffer.asUint8List();
      binBuilder.add(normBytes);
      final normViewIdx = bufferViews.length;
      bufferViews.add({
        'buffer': 0,
        'byteOffset': normOffset,
        'byteLength': normBytes.length,
        'target': 34962, // ARRAY_BUFFER
      });
      final normAccIdx = accessors.length;
      accessors.add({
        'bufferView': normViewIdx,
        'componentType': 5126, // FLOAT
        'count': 24,
        'type': 'VEC3',
      });

      // 3. Indices (36 * uint16 = 72 bytes, already 4-byte aligned!)
      final idxOffset = binBuilder.length;
      final idxBytes = geo.indices.buffer.asUint8List();
      binBuilder.add(idxBytes);
      final idxViewIdx = bufferViews.length;
      bufferViews.add({
        'buffer': 0,
        'byteOffset': idxOffset,
        'byteLength': idxBytes.length,
        'target': 34963, // ELEMENT_ARRAY_BUFFER
      });
      final idxAccIdx = accessors.length;
      accessors.add({
        'bufferView': idxViewIdx,
        'componentType': 5123, // UNSIGNED_SHORT
        'count': 36,
        'type': 'SCALAR',
      });

      primitives.add({
        'attributes': {
          'POSITION': posAccIdx,
          'NORMAL': normAccIdx,
        },
        'indices': idxAccIdx,
        'material': i,
      });
    }

    // Pad binary buffer to 4-byte boundary with 0x00
    while (binBuilder.length % 4 != 0) {
      binBuilder.addByte(0);
    }
    final binBytes = binBuilder.toBytes();

    final gltfJson = <String, dynamic>{
      'asset': {
        'version': '2.0',
        'generator': 'bqopd_core KenneyGlbSynthesizer (CC0 kenney.nl schema)',
      },
      'scene': 0,
      'scenes': [
        {
          'name': '${name}_scene',
          'nodes': [0],
        },
      ],
      'nodes': [
        {
          'name': name,
          'mesh': 0,
        },
      ],
      'meshes': [
        {
          'name': '${name}_mesh',
          'primitives': primitives,
        },
      ],
      'materials': materials,
      'accessors': accessors,
      'bufferViews': bufferViews,
      'buffers': [
        {
          'byteLength': binBytes.length,
        },
      ],
    };

    final rawJsonBytes = utf8.encode(jsonEncode(gltfJson));
    final jsonPadCount = (4 - (rawJsonBytes.length % 4)) % 4;
    final jsonBuilder = BytesBuilder(copy: false)..add(rawJsonBytes);
    for (int i = 0; i < jsonPadCount; i++) {
      jsonBuilder.addByte(0x20); // Pad JSON chunk with ASCII space
    }
    final jsonBytes = jsonBuilder.toBytes();

    final totalLength = 12 + 8 + jsonBytes.length + 8 + binBytes.length;
    final out = ByteData(totalLength);
    int offset = 0;

    // 12-byte GLB Header
    out.setUint32(offset, 0x46546C67, Endian.little); // 'glTF'
    offset += 4;
    out.setUint32(offset, 2, Endian.little); // version 2
    offset += 4;
    out.setUint32(offset, totalLength, Endian.little);
    offset += 4;

    // Chunk 0: JSON
    out.setUint32(offset, jsonBytes.length, Endian.little);
    offset += 4;
    out.setUint32(offset, 0x4E4F534A, Endian.little); // 'JSON'
    offset += 4;
    final result = out.buffer.asUint8List();
    result.setRange(offset, offset + jsonBytes.length, jsonBytes);
    offset += jsonBytes.length;

    // Chunk 1: BIN
    out.setUint32(offset, binBytes.length, Endian.little);
    offset += 4;
    out.setUint32(offset, 0x004E4942, Endian.little); // 'BIN\0'
    offset += 4;
    result.setRange(offset, offset + binBytes.length, binBytes);

    return result;
  }

  static List<GlbBoxPart> _partsForAsset(String assetId) {
    switch (assetId) {
      case 'tile_floor_concrete':
        return const [
          GlbBoxPart(
            minX: -0.48,
            minY: 0.0,
            minZ: -0.48,
            maxX: 0.48,
            maxY: 0.05,
            maxZ: 0.48,
            rgba: [0.20, 0.24, 0.30, 1.0],
          ),
        ];

      case 'tile_wall_reinforced':
        return const [
          GlbBoxPart(
            minX: -0.48,
            minY: 0.0,
            minZ: -0.48,
            maxX: 0.48,
            maxY: 0.85,
            maxZ: 0.48,
            rgba: [0.28, 0.33, 0.41, 1.0],
          ),
          GlbBoxPart(
            minX: -0.50,
            minY: 0.35,
            minZ: -0.50,
            maxX: 0.50,
            maxY: 0.45,
            maxZ: 0.50,
            rgba: [0.96, 0.62, 0.04, 1.0],
          ),
        ];

      case 'tile_door_roll_shutter':
        return const [
          GlbBoxPart(
            minX: -0.48,
            minY: 0.0,
            minZ: -0.12,
            maxX: -0.34,
            maxY: 0.85,
            maxZ: 0.12,
            rgba: [0.22, 0.27, 0.34, 1.0],
          ),
          GlbBoxPart(
            minX: 0.34,
            minY: 0.0,
            minZ: -0.12,
            maxX: 0.48,
            maxY: 0.85,
            maxZ: 0.12,
            rgba: [0.22, 0.27, 0.34, 1.0],
          ),
          GlbBoxPart(
            minX: -0.48,
            minY: 0.68,
            minZ: -0.14,
            maxX: 0.48,
            maxY: 0.88,
            maxZ: 0.14,
            rgba: [0.08, 0.72, 0.95, 1.0],
          ),
        ];

      case 'prop_crate_grenades':
        return const [
          GlbBoxPart(
            minX: -0.36,
            minY: 0.0,
            minZ: -0.26,
            maxX: 0.36,
            maxY: 0.34,
            maxZ: 0.26,
            rgba: [0.30, 0.48, 0.08, 1.0],
          ),
          GlbBoxPart(
            minX: -0.38,
            minY: 0.30,
            minZ: -0.28,
            maxX: 0.38,
            maxY: 0.39,
            maxZ: 0.28,
            rgba: [0.40, 0.62, 0.12, 1.0],
          ),
          GlbBoxPart(
            minX: -0.12,
            minY: 0.14,
            minZ: 0.26,
            maxX: 0.12,
            maxY: 0.26,
            maxZ: 0.29,
            rgba: [0.98, 0.80, 0.08, 1.0],
          ),
        ];

      case 'prop_boombox_mixtape':
        return const [
          GlbBoxPart(
            minX: -0.34,
            minY: 0.0,
            minZ: -0.14,
            maxX: 0.34,
            maxY: 0.28,
            maxZ: 0.14,
            rgba: [0.72, 0.78, 0.86, 1.0],
            metallic: 0.7,
            roughness: 0.3,
          ),
          GlbBoxPart(
            minX: -0.22,
            minY: 0.28,
            minZ: -0.04,
            maxX: 0.22,
            maxY: 0.36,
            maxZ: 0.04,
            rgba: [0.15, 0.18, 0.22, 1.0],
          ),
          GlbBoxPart(
            minX: -0.08,
            minY: 0.08,
            minZ: 0.14,
            maxX: 0.08,
            maxY: 0.20,
            maxZ: 0.17,
            rgba: [0.93, 0.28, 0.60, 1.0],
          ),
        ];

      case 'prop_dead_drop_locker':
        return const [
          GlbBoxPart(
            minX: -0.26,
            minY: 0.0,
            minZ: -0.24,
            maxX: 0.26,
            maxY: 0.92,
            maxZ: 0.24,
            rgba: [0.39, 0.45, 0.55, 1.0],
            metallic: 0.55,
            roughness: 0.4,
          ),
          GlbBoxPart(
            minX: 0.08,
            minY: 0.48,
            minZ: 0.24,
            maxX: 0.20,
            maxY: 0.62,
            maxZ: 0.27,
            rgba: [0.0, 1.0, 0.25, 1.0],
          ),
        ];

      case 'prop_cyberdeck_desk':
        return const [
          GlbBoxPart(
            minX: -0.42,
            minY: 0.0,
            minZ: -0.28,
            maxX: 0.42,
            maxY: 0.42,
            maxZ: 0.28,
            rgba: [0.20, 0.25, 0.33, 1.0],
          ),
          GlbBoxPart(
            minX: -0.22,
            minY: 0.42,
            minZ: -0.10,
            maxX: 0.22,
            maxY: 0.72,
            maxZ: 0.08,
            rgba: [0.0, 1.0, 0.25, 1.0],
          ),
        ];

      case 'prop_cargo_pallet':
        return const [
          GlbBoxPart(
            minX: -0.42,
            minY: 0.0,
            minZ: -0.42,
            maxX: 0.42,
            maxY: 0.08,
            maxZ: 0.42,
            rgba: [0.55, 0.32, 0.09, 1.0],
          ),
          GlbBoxPart(
            minX: -0.34,
            minY: 0.08,
            minZ: -0.32,
            maxX: 0.08,
            maxY: 0.46,
            maxZ: 0.10,
            rgba: [0.82, 0.52, 0.12, 1.0],
          ),
          GlbBoxPart(
            minX: -0.02,
            minY: 0.08,
            minZ: -0.05,
            maxX: 0.36,
            maxY: 0.38,
            maxZ: 0.35,
            rgba: [0.92, 0.64, 0.18, 1.0],
          ),
        ];

      case 'char_player_runner':
        return _buildBlockyCharacter(
          torsoRgba: const [0.0, 0.85, 0.35, 1.0],
          accentRgba: const [0.05, 0.72, 0.98, 1.0],
        );

      case 'char_hired_thug':
        return _buildBlockyCharacter(
          torsoRgba: const [0.90, 0.20, 0.24, 1.0],
          accentRgba: const [0.93, 0.28, 0.60, 1.0],
          hasMohawk: true,
        );

      case 'char_fixer_vendor':
        return _buildBlockyCharacter(
          torsoRgba: const [0.92, 0.70, 0.05, 1.0],
          accentRgba: const [0.98, 0.98, 0.98, 1.0],
        );

      case 'weapon_frag_grenade':
        return const [
          GlbBoxPart(
            minX: -0.10,
            minY: 0.0,
            minZ: -0.10,
            maxX: 0.10,
            maxY: 0.24,
            maxZ: 0.10,
            rgba: [0.38, 0.58, 0.10, 1.0],
          ),
          GlbBoxPart(
            minX: -0.05,
            minY: 0.24,
            minZ: -0.05,
            maxX: 0.05,
            maxY: 0.31,
            maxZ: 0.05,
            rgba: [0.95, 0.78, 0.12, 1.0],
          ),
        ];

      case 'weapon_smg_blaster':
      default:
        return const [
          GlbBoxPart(
            minX: -0.06,
            minY: 0.12,
            minZ: -0.26,
            maxX: 0.06,
            maxY: 0.24,
            maxZ: 0.26,
            rgba: [0.22, 0.74, 0.97, 1.0],
          ),
          GlbBoxPart(
            minX: -0.04,
            minY: 0.0,
            minZ: -0.06,
            maxX: 0.04,
            maxY: 0.12,
            maxZ: 0.04,
            rgba: [0.58, 0.64, 0.72, 1.0],
          ),
        ];
    }
  }

  static List<GlbBoxPart> _buildBlockyCharacter({
    required List<double> torsoRgba,
    required List<double> accentRgba,
    bool hasMohawk = false,
  }) {
    return [
      // Left & Right Legs
      const GlbBoxPart(
        minX: -0.16,
        minY: 0.0,
        minZ: -0.08,
        maxX: -0.03,
        maxY: 0.34,
        maxZ: 0.08,
        rgba: [0.15, 0.20, 0.28, 1.0],
      ),
      const GlbBoxPart(
        minX: 0.03,
        minY: 0.0,
        minZ: -0.08,
        maxX: 0.16,
        maxY: 0.34,
        maxZ: 0.08,
        rgba: [0.15, 0.20, 0.28, 1.0],
      ),
      // Torso
      GlbBoxPart(
        minX: -0.19,
        minY: 0.34,
        minZ: -0.10,
        maxX: 0.19,
        maxY: 0.70,
        maxZ: 0.10,
        rgba: torsoRgba,
      ),
      // Left & Right Arms
      GlbBoxPart(
        minX: -0.29,
        minY: 0.38,
        minZ: -0.07,
        maxX: -0.19,
        maxY: 0.68,
        maxZ: 0.07,
        rgba: torsoRgba,
      ),
      GlbBoxPart(
        minX: 0.19,
        minY: 0.38,
        minZ: -0.07,
        maxX: 0.29,
        maxY: 0.68,
        maxZ: 0.07,
        rgba: torsoRgba,
      ),
      // Blocky Head
      const GlbBoxPart(
        minX: -0.15,
        minY: 0.70,
        minZ: -0.14,
        maxX: 0.15,
        maxY: 0.98,
        maxZ: 0.14,
        rgba: [0.93, 0.82, 0.72, 1.0],
      ),
      // Cybernetic Visor
      GlbBoxPart(
        minX: -0.14,
        minY: 0.80,
        minZ: 0.13,
        maxX: 0.14,
        maxY: 0.88,
        maxZ: 0.17,
        rgba: accentRgba,
      ),
      if (hasMohawk)
        GlbBoxPart(
          minX: -0.04,
          minY: 0.98,
          minZ: -0.14,
          maxX: 0.04,
          maxY: 1.12,
          maxZ: 0.12,
          rgba: accentRgba,
        ),
    ];
  }

  static ({Float32List positions, Float32List normals, Uint16List indices})
  _buildBoxGeometry(GlbBoxPart b) {
    final x0 = b.minX, y0 = b.minY, z0 = b.minZ;
    final x1 = b.maxX, y1 = b.maxY, z1 = b.maxZ;

    // 6 faces * 4 vertices = 24 vertices
    final positions = Float32List.fromList([
      // +Z (Front)
      x0, y0, z1, x1, y0, z1, x1, y1, z1, x0, y1, z1,
      // -Z (Back)
      x1, y0, z0, x0, y0, z0, x0, y1, z0, x1, y1, z0,
      // +Y (Top)
      x0, y1, z1, x1, y1, z1, x1, y1, z0, x0, y1, z0,
      // -Y (Bottom)
      x0, y0, z0, x1, y0, z0, x1, y0, z1, x0, y0, z1,
      // +X (Right)
      x1, y0, z1, x1, y0, z0, x1, y1, z0, x1, y1, z1,
      // -X (Left)
      x0, y0, z0, x0, y0, z1, x0, y1, z1, x0, y1, z0,
    ]);

    final normals = Float32List.fromList([
      // +Z
      0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1,
      // -Z
      0, 0, -1, 0, 0, -1, 0, 0, -1, 0, 0, -1,
      // +Y
      0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0,
      // -Y
      0, -1, 0, 0, -1, 0, 0, -1, 0, 0, -1, 0,
      // +X
      1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0,
      // -X
      -1, 0, 0, -1, 0, 0, -1, 0, 0, -1, 0, 0,
    ]);

    final indices = Uint16List(36);
    for (int f = 0; f < 6; f++) {
      final v = f * 4;
      final idx = f * 6;
      indices[idx + 0] = v + 0;
      indices[idx + 1] = v + 1;
      indices[idx + 2] = v + 2;
      indices[idx + 3] = v + 0;
      indices[idx + 4] = v + 2;
      indices[idx + 5] = v + 3;
    }

    return (positions: positions, normals: normals, indices: indices);
  }
}
