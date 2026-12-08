import 'package:equatable/equatable.dart';

/// Categories of standardized Kenney (`kenney.nl`) CC0 assets used across
/// 2D printed fanzine layouts and 3D `.glb` Smartphone WebAR overlays.
enum KenneyAssetCategory {
  tile,
  prop,
  character,
  weapon,
}

/// Maps a single canonical `terminal` asset ID to both:
/// 1. Its 2D top-down fanzine print representation (sprite path + high-contrast vector glyph), and
/// 2. Its 3D `.glb` (`glTF 2.0`) model path for Smartphone WebAR tabletop projection.
class KenneyAssetDef extends Equatable {
  final String id;
  final String name;
  final String kenneyKit;
  final KenneyAssetCategory category;
  final String sprite2dPath;
  final String model3dGlbPath;

  /// High-contrast 2-character blueprint symbol used on printed 2000x3200 grid maps.
  final String printGlyph;
  final bool blocksMovement;
  final bool providesCover;

  const KenneyAssetDef({
    required this.id,
    required this.name,
    required this.kenneyKit,
    required this.category,
    required this.sprite2dPath,
    required this.model3dGlbPath,
    required this.printGlyph,
    this.blocksMovement = false,
    this.providesCover = false,
  });

  @override
  List<Object?> get props => [
    id,
    name,
    kenneyKit,
    category,
    sprite2dPath,
    model3dGlbPath,
    printGlyph,
    blocksMovement,
    providesCover,
  ];
}

/// Central catalog of CC0 public-domain assets from `kenney.nl` standardized for `terminal`.
///
/// Maps each canonical ID to:
/// - Authentic 2D top-down sprites in `assets/terminal/kenney/2d/tile_XXXX.png`
/// - Authentic 3D `.glb` models in `assets/terminal/kenney/3d/{city_roads,city_industrial,conveyor_kit,space_kit,furniture_kit,blaster_kit,blocky_characters}/`
class KenneyAssetCatalog {
  const KenneyAssetCatalog._();

  static const Map<String, KenneyAssetDef> assets = {
    // --- Architectural & Street Grid Tiles ---
    'tile_floor_concrete': KenneyAssetDef(
      id: 'tile_floor_concrete',
      name: 'Industrial Concrete Floor',
      kenneyKit: 'RPG Urban Pack / City Roads',
      category: KenneyAssetCategory.tile,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0121.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/city_roads/tile-low.glb',
      printGlyph: '··',
      blocksMovement: false,
    ),
    'tile_wall_reinforced': KenneyAssetDef(
      id: 'tile_wall_reinforced',
      name: 'Reinforced Warehouse Wall',
      kenneyKit: 'RPG Urban Pack / City Industrial',
      category: KenneyAssetCategory.tile,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0153.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/space_kit/wall.glb',
      printGlyph: '██',
      blocksMovement: true,
      providesCover: true,
    ),
    'tile_door_roll_shutter': KenneyAssetDef(
      id: 'tile_door_roll_shutter',
      name: 'Roll-Up Dock Shutter Door',
      kenneyKit: 'RPG Urban Pack / Conveyor Kit',
      category: KenneyAssetCategory.tile,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0281.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/conveyor_kit/doorway.glb',
      printGlyph: '==',
      blocksMovement: false,
    ),
    'tile_road_asphalt': KenneyAssetDef(
      id: 'tile_road_asphalt',
      name: 'Sector Asphalt Roadway',
      kenneyKit: 'RPG Urban Pack / City Roads',
      category: KenneyAssetCategory.tile,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0433.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/city_roads/road-straight.glb',
      printGlyph: '==',
      blocksMovement: false,
    ),
    'tile_road_crosswalk': KenneyAssetDef(
      id: 'tile_road_crosswalk',
      name: 'Dockside Street Crosswalk',
      kenneyKit: 'RPG Urban Pack / City Roads',
      category: KenneyAssetCategory.tile,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0434.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/city_roads/road-crossing.glb',
      printGlyph: '##',
      blocksMovement: false,
    ),

    // --- Interactive Room Props / MOO Objects ---
    'prop_crate_grenades': KenneyAssetDef(
      id: 'prop_crate_grenades',
      name: 'Surplus Frag Grenade Crate',
      kenneyKit: 'RPG Urban Pack / Blaster Kit',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0276.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/blaster_kit/crate_ammo.glb',
      printGlyph: 'GR',
      blocksMovement: true,
      providesCover: true,
    ),
    'prop_boombox_mixtape': KenneyAssetDef(
      id: 'prop_boombox_mixtape',
      name: 'Street Boombox Deck',
      kenneyKit: 'RPG Urban Pack / Furniture Kit',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0298.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/furniture_kit/radio.glb',
      printGlyph: 'MX',
      blocksMovement: false,
    ),
    'prop_dead_drop_locker': KenneyAssetDef(
      id: 'prop_dead_drop_locker',
      name: 'Encrypted Dead-Drop Locker #42',
      kenneyKit: 'RPG Urban Pack / Furniture Kit',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0334.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/furniture_kit/cabinetSteel.glb',
      printGlyph: 'LK',
      blocksMovement: true,
      providesCover: true,
    ),
    'prop_cyberdeck_desk': KenneyAssetDef(
      id: 'prop_cyberdeck_desk',
      name: 'Subnet Terminal Workstation',
      kenneyKit: 'RPG Urban Pack / Space Kit',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0333.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/space_kit/desk_computer.glb',
      printGlyph: 'PC',
      blocksMovement: true,
      providesCover: true,
    ),
    'prop_cargo_pallet': KenneyAssetDef(
      id: 'prop_cargo_pallet',
      name: 'Stacked Cargo Cover',
      kenneyKit: 'RPG Urban Pack / Conveyor Kit',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0274.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/conveyor_kit/boxes.glb',
      printGlyph: '[]',
      blocksMovement: true,
      providesCover: true,
    ),
    'prop_city_dumpster': KenneyAssetDef(
      id: 'prop_city_dumpster',
      name: 'Alley Industrial Dumpster',
      kenneyKit: 'RPG Urban Pack / City Roads',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0328.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/city_roads/dumpster.glb',
      printGlyph: 'DP',
      blocksMovement: true,
      providesCover: true,
    ),
    'prop_shipping_container': KenneyAssetDef(
      id: 'prop_shipping_container',
      name: 'East Dock Shipping Container',
      kenneyKit: 'RPG Urban Pack / City Industrial',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0382.png',
      model3dGlbPath:
          'assets/terminal/kenney/3d/city_industrial/shipping-container-a.glb',
      printGlyph: 'CT',
      blocksMovement: true,
      providesCover: true,
    ),
    'prop_industrial_tank': KenneyAssetDef(
      id: 'prop_industrial_tank',
      name: 'Pressurized Chemical Tank',
      kenneyKit: 'RPG Urban Pack / City Industrial',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0251.png',
      model3dGlbPath:
          'assets/terminal/kenney/3d/city_industrial/detail-tank.glb',
      printGlyph: 'TK',
      blocksMovement: true,
      providesCover: true,
    ),
    'prop_road_barrier': KenneyAssetDef(
      id: 'prop_road_barrier',
      name: 'Striped Sector Barricade',
      kenneyKit: 'RPG Urban Pack / City Roads',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0248.png',
      model3dGlbPath:
          'assets/terminal/kenney/3d/city_roads/construction-barrier.glb',
      printGlyph: '==',
      blocksMovement: true,
      providesCover: true,
    ),
    'prop_traffic_light': KenneyAssetDef(
      id: 'prop_traffic_light',
      name: 'Intersection Signal Mast',
      kenneyKit: 'RPG Urban Pack / City Roads',
      category: KenneyAssetCategory.prop,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0408.png',
      model3dGlbPath:
          'assets/terminal/kenney/3d/city_roads/traffic-light.glb',
      printGlyph: 'TL',
      blocksMovement: true,
      providesCover: false,
    ),

    // --- Characters & Gang Units ---
    'char_player_runner': KenneyAssetDef(
      id: 'char_player_runner',
      name: 'Street Runner Persona',
      kenneyKit: 'RPG Urban Pack / Blocky Characters',
      category: KenneyAssetCategory.character,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0024.png',
      model3dGlbPath:
          'assets/terminal/kenney/3d/blocky_characters/character_cyborg.glb',
      printGlyph: '@P',
    ),
    'char_hired_thug': KenneyAssetDef(
      id: 'char_hired_thug',
      name: 'Hired Dock Gang Enforcer',
      kenneyKit: 'RPG Urban Pack / Blocky Characters',
      category: KenneyAssetCategory.character,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0429.png',
      model3dGlbPath:
          'assets/terminal/kenney/3d/blocky_characters/character_criminal.glb',
      printGlyph: '!G',
    ),
    'char_fixer_vendor': KenneyAssetDef(
      id: 'char_fixer_vendor',
      name: 'Sector Fixer & Quartermaster',
      kenneyKit: 'RPG Urban Pack / Blocky Characters',
      category: KenneyAssetCategory.character,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0267.png',
      model3dGlbPath:
          'assets/terminal/kenney/3d/blocky_characters/character_skater.glb',
      printGlyph: '\$F',
    ),

    // --- Weapons & Gear ---
    'weapon_frag_grenade': KenneyAssetDef(
      id: 'weapon_frag_grenade',
      name: 'M99 Street Frag Grenade',
      kenneyKit: 'RPG Urban Pack / Blaster Kit',
      category: KenneyAssetCategory.weapon,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0301.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/blaster_kit/grenade.glb',
      printGlyph: '*G',
    ),
    'weapon_smg_blaster': KenneyAssetDef(
      id: 'weapon_smg_blaster',
      name: 'Compact Flechette SMG',
      kenneyKit: 'RPG Urban Pack / Blaster Kit',
      category: KenneyAssetCategory.weapon,
      sprite2dPath: 'assets/terminal/kenney/2d/tile_0307.png',
      model3dGlbPath: 'assets/terminal/kenney/3d/blaster_kit/blasterD.glb',
      printGlyph: '/S',
    ),
  };

  /// Looks up a [KenneyAssetDef] by [assetId], returning a concrete floor fallback if unknown.
  static KenneyAssetDef getOrFallback(String? assetId) {
    if (assetId != null && assets.containsKey(assetId)) {
      return assets[assetId]!;
    }
    return assets['tile_floor_concrete']!;
  }

  /// Returns all registered Kenney assets for a given [category].
  static List<KenneyAssetDef> byCategory(KenneyAssetCategory category) {
    return assets.values.where((a) => a.category == category).toList();
  }
}
