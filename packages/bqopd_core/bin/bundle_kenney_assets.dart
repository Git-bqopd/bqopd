import 'dart:convert';
import 'dart:io';
import 'package:image/image.dart' as img;
import 'package:bqopd_core/src/config/kenney_asset_catalog.dart';

/// Reads the authentic `kenney.nl` 2D (`tile_0000.png`..`tile_0485.png`) files from
/// `apps/bqopd_web/web/assets/terminal/kenney/2d/` and generates
/// `lib/src/config/kenney_2d_tile_data_uris.dart` with crisp nearest-neighbor
/// `64x64` PNG data URIs so SVG fanzine pages can embed the real 2D Kenney tiles
/// inside `<img>` tags without browser external-resource blocking or bilinear blur.
Future<void> main(List<String> args) async {
  final String webRoot = args.isNotEmpty
      ? args.first
      : '../../apps/bqopd_web/web';

  final dir2d = Directory('$webRoot/assets/terminal/kenney/2d');
  if (!dir2d.existsSync()) {
    stderr.writeln('2D directory not found: ${dir2d.path}');
    exitCode = 64;
    return;
  }

  final extraTiles = <String>[
    'assets/terminal/kenney/2d/tile_0013.png',
    'assets/terminal/kenney/2d/tile_0040.png',
    'assets/terminal/kenney/2d/tile_0068.png',
    'assets/terminal/kenney/2d/tile_0105.png',
    'assets/terminal/kenney/2d/tile_0141.png',
    'assets/terminal/kenney/2d/tile_0164.png',
    'assets/terminal/kenney/2d/tile_0186.png',
    'assets/terminal/kenney/2d/tile_0348.png',
    'assets/terminal/kenney/2d/tile_0407.png',
    'assets/terminal/kenney/2d/tile_0441.png',
    'assets/terminal/kenney/2d/tile_0462.png',
  ];

  final allSpritePaths = <String>{
    for (final def in KenneyAssetCatalog.assets.values) def.sprite2dPath,
    ...extraTiles,
  };

  final byPath = <String, String>{};
  for (final relPath in allSpritePaths) {
    final file = File('$webRoot/$relPath');
    if (!file.existsSync()) {
      stderr.writeln('Warning: missing 2D tile $relPath');
      continue;
    }
    final decoded = img.decodePng(file.readAsBytesSync());
    if (decoded == null) continue;
    final crisp64 = img.copyResize(
      decoded,
      width: 64,
      height: 64,
      interpolation: img.Interpolation.nearest,
    );
    final pngBytes = img.encodePng(crisp64, level: 9);
    byPath[relPath] = 'data:image/png;base64,${base64Encode(pngBytes)}';
  }

  final sb = StringBuffer()
    ..writeln('// GENERATED FROM AUTHENTIC KENNEY.NL 2D TILES IN web/assets/terminal/kenney/2d/')
    ..writeln('// DO NOT EDIT BY HAND.')
    ..writeln()
    ..writeln("import 'kenney_asset_catalog.dart';")
    ..writeln()
    ..writeln('/// Crisp nearest-neighbor 64x64 PNG data URIs encoded directly from the')
    ..writeln('/// authentic `kenney.nl` `tile_XXXX.png` sprites in `web/assets/terminal/kenney/2d/`.')
    ..writeln('///')
    ..writeln('/// Used inside 5:8 fanzine SVG sheets (`<img src="data:image/svg+xml;...">`)')
    ..writeln('/// where browsers prohibit external `<image href="/assets/...">` network requests.')
    ..writeln('class Kenney2dTileDataUris {')
    ..writeln('  const Kenney2dTileDataUris._();')
    ..writeln()
    ..writeln('  static const Map<String, String> bySpritePath = {');

  for (final entry in byPath.entries) {
    sb.writeln("    '${entry.key}': '${entry.value}',");
  }

  sb
    ..writeln('  };')
    ..writeln()
    ..writeln('  /// Returns the embedded PNG data URI for a `KenneyAssetCatalog` [assetId].')
    ..writeln('  static String forAsset(String? assetId) {')
    ..writeln('    final def = KenneyAssetCatalog.getOrFallback(assetId);')
    ..writeln("    return bySpritePath[def.sprite2dPath] ?? bySpritePath['assets/terminal/kenney/2d/tile_0121.png']!;")
    ..writeln('  }')
    ..writeln()
    ..writeln('  /// Returns the embedded PNG data URI for a relative `assets/terminal/kenney/2d/tile_XXXX.png` path.')
    ..writeln('  static String forSpritePath(String spritePath) {')
    ..writeln("    return bySpritePath[spritePath] ?? bySpritePath['assets/terminal/kenney/2d/tile_0121.png']!;")
    ..writeln('  }')
    ..writeln('}');

  final outFile = File('lib/src/config/kenney_2d_tile_data_uris.dart');
  outFile.writeAsStringSync(sb.toString());
  stdout.writeln(
    'Generated ${outFile.path} with ${byPath.length} authentic Kenney 2D tiles.',
  );
}
