import 'package:equatable/equatable.dart';
import '../models/game_models.dart';

/// A business, landmark, or room occupying a coordinate on a [CityGridMap].
class CityLotOccupant extends Equatable {
  /// Global grid X coordinate (`0 .. gridWidth - 1`).
  final int x;

  /// Global grid Y coordinate (`0 .. gridHeight - 1`).
  final int y;

  /// Display name shown in the legend below the map.
  final String name;

  /// Optional linked canonical `WorldRoom.id`.
  final String? roomId;

  /// Optional category tag (e.g. `'business'`, `'hotel'`, `'warehouse'`).
  final String? category;

  const CityLotOccupant({
    required this.x,
    required this.y,
    required this.name,
    this.roomId,
    this.category,
  });

  @override
  List<Object?> get props => [x, y, name, roomId, category];
}

/// Structural classification of a coordinate inside a 5x5 repeating city grid.
enum CityCellKind {
  intersection,
  verticalStreet,
  horizontalStreet,
  blockLot,
}

/// Semantic address information for a single walkable coordinate on a [CityGridMap].
class CityCellInfo extends Equatable {
  final int x;
  final int y;
  final CityCellKind kind;

  /// Horizontal block index (when on a block lot or aligned with a block span).
  final int? blockX;

  /// Vertical block index (when on a block lot or aligned with a block span).
  final int? blockY;

  /// Lot index within the 3x3 block (`0..2`) for X/Y, when [kind] is [CityCellKind.blockLot].
  final int? lotX;
  final int? lotY;

  /// Vertical street name when on a vertical street or intersection.
  final String? verticalStreet;

  /// Side of the vertical street (`'west'` or `'east'`).
  final String? verticalSide;

  /// Horizontal street name when on a horizontal street or intersection.
  final String? horizontalStreet;

  /// Side of the horizontal street (`'north'` or `'south'`).
  final String? horizontalSide;

  /// Occupant placed at this coordinate, if any.
  final CityLotOccupant? occupant;

  const CityCellInfo({
    required this.x,
    required this.y,
    required this.kind,
    this.blockX,
    this.blockY,
    this.lotX,
    this.lotY,
    this.verticalStreet,
    this.verticalSide,
    this.horizontalStreet,
    this.horizontalSide,
    this.occupant,
  });

  @override
  List<Object?> get props => [
        x,
        y,
        kind,
        blockX,
        blockY,
        lotX,
        lotY,
        verticalStreet,
        verticalSide,
        horizontalStreet,
        horizontalSide,
        occupant,
      ];
}

/// Fixed-width ASCII city grid model where every repeating unit is **5 × 5**:
/// - 2 street lanes (west/east side for vertical streets; north/south side for horizontal streets)
/// - 3 lot cells per block side (3 × 3 lots inside each block)
///
/// Walking east from the west side of Street A to the east side of Street B:
/// `A(west) -> A(east) -> lot 0 -> lot 1 -> lot 2 -> B(west) -> B(east)`.
/// The same 5-cell repeating stride applies north-to-south.
///
/// Total walkable dimensions for `[blockCols] × [blockRows]` blocks are
/// `(blockCols * 5 + 2) × (blockRows * 5 + 2)` so the outer boundary streets
/// retain both sides.
class CityGridMap {
  static const int streetLanes = 2;
  static const int blockSize = 3;
  static const int unitStride = streetLanes + blockSize; // 5

  // Character widths for fixed-width ASCII rendering:
  // - Street span: lane0 (3) + centerline ':' (1) + lane1 (3) = 7 chars
  // - Block span:  curb '│' (1) + 3 lots * 3 chars (9) + curb '│' (1) = 11 chars
  static const int _cellWidth = 3;
  static const int _streetRenderWidth = _cellWidth * 2 + 1; // 7
  static const int _blockRenderWidth = blockSize * _cellWidth + 2; // 11
  static const int _unitRenderWidth = _streetRenderWidth + _blockRenderWidth; // 18

  final String title;
  final int blockCols;
  final int blockRows;

  /// Names of vertical (north-south) streets. Must contain `blockCols + 1` entries.
  final List<String> verticalStreets;

  /// Names of horizontal (east-west) streets. Must contain `blockRows + 1` entries.
  final List<String> horizontalStreets;

  /// Occupied business/location coordinates that populate the legend below the map.
  final List<CityLotOccupant> occupants;

  const CityGridMap({
    required this.title,
    required this.blockCols,
    required this.blockRows,
    required this.verticalStreets,
    required this.horizontalStreets,
    this.occupants = const [],
  });

  /// Total walkable X coordinates (includes both lanes of every vertical street).
  int get gridWidth => blockCols * unitStride + streetLanes;

  /// Total walkable Y coordinates (includes both lanes of every horizontal street).
  int get gridHeight => blockRows * unitStride + streetLanes;

  /// Converts a block index + lot offset (`0..2`) to its global X coordinate.
  static int lotCoord(int blockIndex, int lotOffset) {
    assert(lotOffset >= 0 && lotOffset < blockSize);
    return blockIndex * unitStride + streetLanes + lotOffset;
  }

  /// Converts a street index + lane offset (`0` = west/north, `1` = east/south) to a global coordinate.
  static int streetCoord(int streetIndex, int laneOffset) {
    assert(laneOffset == 0 || laneOffset == 1);
    return streetIndex * unitStride + laneOffset;
  }

  /// Converts a 0-based index into spreadsheet-style legend codes (`A`..`Z`, `AA`..`ZZ`).
  static String legendCodeForIndex(int index) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    if (index < 26) return alphabet[index];
    final first = (index ~/ 26) - 1;
    final second = index % 26;
    if (first < 26) return '${alphabet[first]}${alphabet[second]}';
    return '$index';
  }

  /// Returns structural & addressing metadata for coordinate ([x], [y]).
  CityCellInfo describeCell(int x, int y) {
    final xUnit = x ~/ unitStride;
    final xLocal = x % unitStride;
    final yUnit = y ~/ unitStride;
    final yLocal = y % unitStride;

    final isVStreet = xLocal < streetLanes;
    final isHStreet = yLocal < streetLanes;

    final CityCellKind kind;
    if (isVStreet && isHStreet) {
      kind = CityCellKind.intersection;
    } else if (isVStreet) {
      kind = CityCellKind.verticalStreet;
    } else if (isHStreet) {
      kind = CityCellKind.horizontalStreet;
    } else {
      kind = CityCellKind.blockLot;
    }

    final vName =
        isVStreet && xUnit >= 0 && xUnit < verticalStreets.length
            ? verticalStreets[xUnit]
            : null;
    final hName =
        isHStreet && yUnit >= 0 && yUnit < horizontalStreets.length
            ? horizontalStreets[yUnit]
            : null;

    CityLotOccupant? match;
    for (final occ in occupants) {
      if (occ.x == x && occ.y == y) {
        match = occ;
        break;
      }
    }

    return CityCellInfo(
      x: x,
      y: y,
      kind: kind,
      blockX: isVStreet ? null : xUnit,
      blockY: isHStreet ? null : yUnit,
      lotX: isVStreet ? null : xLocal - streetLanes,
      lotY: isHStreet ? null : yLocal - streetLanes,
      verticalStreet: vName,
      verticalSide: isVStreet ? (xLocal == 0 ? 'west' : 'east') : null,
      horizontalStreet: hName,
      horizontalSide: isHStreet ? (yLocal == 0 ? 'north' : 'south') : null,
      occupant: match,
    );
  }

  /// Human-readable street/block address for coordinate ([x], [y]).
  String addressSummary(int x, int y) {
    final info = describeCell(x, y);
    switch (info.kind) {
      case CityCellKind.intersection:
        return '${info.horizontalStreet ?? "Cross St"} (${info.horizontalSide}) & '
            '${info.verticalStreet ?? "Cross Ave"} (${info.verticalSide})';
      case CityCellKind.verticalStreet:
        return '${info.verticalStreet ?? "Street"} (${info.verticalSide} side)';
      case CityCellKind.horizontalStreet:
        return '${info.horizontalStreet ?? "Street"} (${info.horizontalSide} side)';
      case CityCellKind.blockLot:
        final bx = info.blockX ?? 0;
        final by = info.blockY ?? 0;
        final lx = info.lotX ?? 0;
        final ly = info.lotY ?? 0;
        final nSt = by < horizontalStreets.length ? horizontalStreets[by] : '';
        final wSt = bx < verticalStreets.length ? verticalStreets[bx] : '';
        final context = [
          if (nSt.isNotEmpty) nSt,
          if (wSt.isNotEmpty) wSt,
        ].join(' / ');
        return 'Block ($bx,$by) · Lot ($lx,$ly)'
            '${context.isNotEmpty ? " [$context]" : ""}';
    }
  }

  /// Returns a copy of this map with building rooms that have [WorldRoom.cityX]
  /// and [WorldRoom.cityY] overlaid onto the legend & grid.
  ///
  /// Placing a room on a block lot only links that building's street entrance;
  /// adjacent lots on the same block remain completely independent (no implicit
  /// exits are created between neighboring buildings).
  CityGridMap withRoomPlacements(Iterable<WorldRoom> rooms) {
    final placed = rooms.where((r) => r.isOnStreetGrid).toList();
    if (placed.isEmpty) return this;

    final placedIds = placed.map((r) => r.id).toSet();
    final placedCoords = placed.map((r) => (r.cityX!, r.cityY!)).toSet();

    final kept = occupants.where((o) {
      if (o.roomId != null && placedIds.contains(o.roomId)) return false;
      if (placedCoords.contains((o.x, o.y))) return false;
      return true;
    }).toList();

    for (final room in placed) {
      final rawLabel = (room.mapLabel ?? '').trim();
      final label = rawLabel.isNotEmpty ? rawLabel : room.title;
      kept.add(
        CityLotOccupant(
          x: room.cityX!,
          y: room.cityY!,
          name: label,
          roomId: room.id,
          category: 'room',
        ),
      );
    }

    return CityGridMap(
      title: title,
      blockCols: blockCols,
      blockRows: blockRows,
      verticalStreets: verticalStreets,
      horizontalStreets: horizontalStreets,
      occupants: kept,
    );
  }

  /// Deterministic room ID for a synthesized street/intersection coordinate.
  static String streetRoomId(int x, int y) => 'street_${x}_$y';

  /// Parses coordinates from a synthesized street room ID (`street_<x>_<y>`).
  static ({int x, int y})? parseStreetRoomId(String roomId) {
    if (!roomId.startsWith('street_')) return null;
    final parts = roomId.split('_');
    if (parts.length != 3) return null;
    final x = int.tryParse(parts[1]);
    final y = int.tryParse(parts[2]);
    if (x == null || y == null) return null;
    return (x: x, y: y);
  }

  /// Returns true when ([x], [y]) is within the map bounds and is a walkable
  /// street lane or intersection (not a building lot).
  bool isWalkableStreetCell(int x, int y) {
    if (x < 0 || x >= gridWidth || y < 0 || y >= gridHeight) return false;
    return describeCell(x, y).kind != CityCellKind.blockLot;
  }

  /// Returns the grid coordinate to show `@` for [room] — works for both
  /// synthesized `street_x_y` rooms and placed building rooms.
  ({int x, int y})? roomMapCoord(WorldRoom? room) {
    if (room == null) return null;
    final parsed = parseStreetRoomId(room.id);
    if (parsed != null) return parsed;
    if (room.isOnStreetGrid) return (x: room.cityX!, y: room.cityY!);
    return null;
  }

  /// Computes the street cell immediately outside a placed building's
  /// `streetFacing` front door (falling back to the nearest adjacent street
  /// cell if `streetFacing` is unset or points into the block interior).
  ({int x, int y})? frontDoorStreetCoord(WorldRoom room) {
    if (!room.isOnStreetGrid) return null;
    final bx = room.cityX!;
    final by = room.cityY!;

    ({int x, int y})? offsetFor(String dir) {
      switch (dir.toLowerCase()) {
        case 'north':
          return (x: bx, y: by - 1);
        case 'south':
          return (x: bx, y: by + 1);
        case 'east':
          return (x: bx + 1, y: by);
        case 'west':
          return (x: bx - 1, y: by);
        default:
          return null;
      }
    }

    final preferred = room.streetFacing;
    if (preferred != null && preferred.isNotEmpty) {
      final candidate = offsetFor(preferred);
      if (candidate != null && isWalkableStreetCell(candidate.x, candidate.y)) {
        return candidate;
      }
    }

    // Fallback: pick the first adjacent street cell (never another building lot).
    for (final dir in const ['north', 'south', 'east', 'west']) {
      final candidate = offsetFor(dir)!;
      if (isWalkableStreetCell(candidate.x, candidate.y)) {
        return candidate;
      }
    }
    return null;
  }

  /// Returns a copy of [room] with a non-destructive `'street'` exit (plus
  /// its facing direction / `'out'` if unassigned) linking to the street cell
  /// outside its front door. Existing explicit exits are never overwritten.
  WorldRoom attachStreetExit(WorldRoom room) {
    final doorStreet = frontDoorStreetCoord(room);
    if (doorStreet == null) return room;
    final targetId = streetRoomId(doorStreet.x, doorStreet.y);
    final updatedExits = Map<String, String>.from(room.exits);
    bool changed = false;

    if (!updatedExits.containsKey('street')) {
      updatedExits['street'] = targetId;
      changed = true;
    }
    final facing = (room.streetFacing ?? '').toLowerCase();
    if (facing.isNotEmpty && !updatedExits.containsKey(facing)) {
      updatedExits[facing] = targetId;
      changed = true;
    }
    if (!updatedExits.containsKey('out')) {
      updatedExits['out'] = targetId;
      changed = true;
    }

    return changed ? room.copyWith(exits: updatedExits) : room;
  }

  /// Deterministically synthesizes a walkable [WorldRoom] for street/intersection
  /// coordinate ([x], [y]), connecting adjacent street cells (`north`/`south`/
  /// `east`/`west`) and any placed building whose entrance opens onto ([x], [y]).
  ///
  /// Adjacent building lots on the same block are never linked to each other.
  WorldRoom? buildStreetRoom(
    int x,
    int y,
    Iterable<WorldRoom> placedRooms,
  ) {
    if (!isWalkableStreetCell(x, y)) return null;
    final info = describeCell(x, y);
    final exits = <String, String>{};
    final entrances = <String>[];

    void linkCardinal(String dir, int nx, int ny) {
      if (isWalkableStreetCell(nx, ny)) {
        exits[dir] = streetRoomId(nx, ny);
      }
    }

    linkCardinal('north', x, y - 1);
    linkCardinal('south', x, y + 1);
    linkCardinal('east', x + 1, y);
    linkCardinal('west', x - 1, y);

    final doorRooms = <({String dir, WorldRoom room})>[];
    for (final room in placedRooms) {
      final doorCoord = frontDoorStreetCoord(room);
      if (doorCoord == null || doorCoord.x != x || doorCoord.y != y) continue;
      final dx = room.cityX! - x;
      final dy = room.cityY! - y;
      final dir = dy == -1
          ? 'north'
          : dy == 1
              ? 'south'
              : dx == 1
                  ? 'east'
                  : 'west';
      exits[dir] = room.id;
      final shortLabel = (room.mapLabel ?? '').trim().isNotEmpty
          ? room.mapLabel!.trim()
          : room.title;
      entrances.add('$shortLabel ($dir)');
      doorRooms.add((dir: dir, room: room));
    }

    if (doorRooms.length == 1) {
      exits.putIfAbsent('in', () => doorRooms.first.room.id);
      exits.putIfAbsent('enter', () => doorRooms.first.room.id);
    }

    final address = addressSummary(x, y);
    final String descBase;
    switch (info.kind) {
      case CityCellKind.intersection:
        descBase =
            'Open rain-slicked street intersection at $address. Sodium streetlights pool across painted crosswalks.';
      case CityCellKind.verticalStreet:
        descBase =
            'The ${info.verticalSide} sidewalk along ${info.verticalStreet}. Across the dashed centerline lies the ${info.verticalSide == "west" ? "east" : "west"} side of the street.';
      case CityCellKind.horizontalStreet:
        descBase =
            'The ${info.horizontalSide} sidewalk along ${info.horizontalStreet}. Across the dashed centerline lies the ${info.horizontalSide == "north" ? "south" : "north"} side of the street.';
      case CityCellKind.blockLot:
        descBase = '';
    }

    final description = entrances.isEmpty
        ? '$descBase Empty block walls rise beside the curb. Use "map" to see the street grid.'
        : '$descBase Building entrance${entrances.length > 1 ? "s" : ""}: ${entrances.join(', ')}.';

    return WorldRoom(
      id: streetRoomId(x, y),
      sectorId: 'sector_7g',
      title: address,
      description: description,
      exits: exits,
      accessMode: 'public',
    );
  }

  /// Builds all synthesized street & intersection rooms for the current grid.
  Map<String, WorldRoom> buildStreetRooms(Iterable<WorldRoom> placedRooms) {
    final placed = placedRooms.where((r) => r.isOnStreetGrid).toList();
    final out = <String, WorldRoom>{};
    for (var y = 0; y < gridHeight; y++) {
      for (var x = 0; x < gridWidth; x++) {
        final room = buildStreetRoom(x, y, placed);
        if (room != null) {
          out[room.id] = room;
        }
      }
    }
    return out;
  }

  /// Renders the city grid (or a scrollable sub-window of blocks) as fixed-width
  /// ASCII with street names and an auto-generated legend for occupied locations.
  ///
  /// No row/column counters are rendered around the map edges.
  String renderAscii({
    int startBlockX = 0,
    int startBlockY = 0,
    int? visibleBlockCols,
    int? visibleBlockRows,
    int? playerX,
    int? playerY,
    int legendColumns = 3,
    bool includeTitle = true,
  }) {
    final safeStartX = startBlockX.clamp(0, blockCols > 0 ? blockCols - 1 : 0);
    final safeStartY = startBlockY.clamp(0, blockRows > 0 ? blockRows - 1 : 0);
    final endBlockX = visibleBlockCols == null
        ? blockCols
        : (safeStartX + visibleBlockCols).clamp(safeStartX + 1, blockCols);
    final endBlockY = visibleBlockRows == null
        ? blockRows
        : (safeStartY + visibleBlockRows).clamp(safeStartY + 1, blockRows);

    final shownCols = endBlockX - safeStartX;
    final mapWidth = shownCols * _unitRenderWidth + _streetRenderWidth;

    final minX = safeStartX * unitStride;
    final maxX = endBlockX * unitStride + streetLanes - 1;
    final minY = safeStartY * unitStride;
    final maxY = endBlockY * unitStride + streetLanes - 1;

    // Assign legend codes deterministically in reading order for occupied visible cells.
    final visibleOccupants = occupants
        .where((o) => o.x >= minX && o.x <= maxX && o.y >= minY && o.y <= maxY)
        .toList()
      ..sort((a, b) {
        final byY = a.y.compareTo(b.y);
        return byY != 0 ? byY : a.x.compareTo(b.x);
      });

    final codeByCoord = <(int, int), String>{};
    final legendEntries = <({String code, CityLotOccupant occupant})>[];
    for (var i = 0; i < visibleOccupants.length; i++) {
      final occ = visibleOccupants[i];
      final code = legendCodeForIndex(i);
      codeByCoord[(occ.x, occ.y)] = code;
      legendEntries.add((code: code, occupant: occ));
    }

    String formatCell(int x, int y, {bool isStreet = false}) {
      final isPlayer = playerX == x && playerY == y;
      final code = codeByCoord[(x, y)];
      if (isPlayer && code != null) {
        return code.length == 1 ? '@$code ' : '@$code';
      }
      if (isPlayer) return ' @ ';
      if (code != null) {
        if (code.length == 1) return ' $code ';
        if (code.length == 2) return '$code ';
        return code.substring(0, _cellWidth);
      }
      return isStreet ? ' · ' : ' · ';
    }

    String fitCenter(String text, int width, {String fill = ' '}) {
      final clipped =
          text.length > width ? text.substring(0, width) : text;
      final padTotal = width - clipped.length;
      final left = padTotal ~/ 2;
      final right = padTotal - left;
      return '${fill * left}$clipped${fill * right}';
    }

    String buildVerticalStreetHeader() {
      final buf = StringBuffer();
      for (var bx = safeStartX; bx <= endBlockX; bx++) {
        final streetName =
            bx < verticalStreets.length ? verticalStreets[bx] : '';
        if (bx < endBlockX) {
          // Allow street name up to _unitRenderWidth - 1 chars without colliding with the next street.
          final maxLabel = _unitRenderWidth - 1;
          final label = streetName.length > maxLabel
              ? streetName.substring(0, maxLabel)
              : streetName;
          buf.write(label.padRight(_unitRenderWidth));
        } else {
          // Last vertical street can display its full name without right-edge clipping.
          buf.write(streetName);
        }
      }
      return buf.toString().trimRight();
    }

    String buildHorizontalStreetRow(int y) {
      final buf = StringBuffer();
      for (var bx = safeStartX; bx <= endBlockX; bx++) {
        final sx = bx * unitStride;
        buf.write(formatCell(sx, y, isStreet: true));
        buf.write(':');
        buf.write(formatCell(sx + 1, y, isStreet: true));
        if (bx < endBlockX) {
          buf.write(' ');
          final lx = sx + streetLanes;
          for (var i = 0; i < blockSize; i++) {
            buf.write(formatCell(lx + i, y, isStreet: true));
          }
          buf.write(' ');
        }
      }
      return buf.toString();
    }

    String buildHorizontalCenterline(String streetName) {
      final buf = StringBuffer();
      final rawName = streetName.trim();
      final paddedName = rawName.isEmpty
          ? '───'
          : (rawName.length + 2 <= _blockRenderWidth
              ? ' $rawName '
              : rawName);
      final label = fitCenter(
        paddedName,
        _blockRenderWidth,
        fill: '─',
      );
      for (var bx = safeStartX; bx <= endBlockX; bx++) {
        buf.write('───┼───');
        if (bx < endBlockX) {
          buf.write(label);
        }
      }
      return buf.toString();
    }

    String buildBlockBorderRow({required bool isTop}) {
      final leftCorner = isTop ? '┌' : '└';
      final rightCorner = isTop ? '┐' : '┘';
      final buf = StringBuffer();
      for (var bx = safeStartX; bx <= endBlockX; bx++) {
        buf.write('   :   ');
        if (bx < endBlockX) {
          buf.write('$leftCorner${'─' * (blockSize * _cellWidth)}$rightCorner');
        }
      }
      return buf.toString();
    }

    String buildBlockContentRow(int y) {
      final buf = StringBuffer();
      for (var bx = safeStartX; bx <= endBlockX; bx++) {
        final sx = bx * unitStride;
        buf.write(formatCell(sx, y, isStreet: true));
        buf.write(':');
        buf.write(formatCell(sx + 1, y, isStreet: true));
        if (bx < endBlockX) {
          buf.write('│');
          final lx = sx + streetLanes;
          for (var i = 0; i < blockSize; i++) {
            buf.write(formatCell(lx + i, y));
          }
          buf.write('│');
        }
      }
      return buf.toString();
    }

    final lines = <String>[];
    if (includeTitle) {
      lines.add(title);
      lines.add('═' * mapWidth);
    }

    // Street column headers (no row/column number counters)
    lines.add(buildVerticalStreetHeader());
    lines.add('   ' + List.filled(shownCols, '▼                 ').join() + '▼');

    for (var by = safeStartY; by <= endBlockY; by++) {
      final sy = by * unitStride;
      final hName = by < horizontalStreets.length ? horizontalStreets[by] : '';

      // Horizontal street: north lane -> named centerline -> south lane
      lines.add(buildHorizontalStreetRow(sy));
      lines.add(buildHorizontalCenterline(hName));
      lines.add(buildHorizontalStreetRow(sy + 1));

      // Block interior: top curb -> 3 lot rows -> bottom curb
      if (by < endBlockY) {
        lines.add(buildBlockBorderRow(isTop: true));
        for (var lotY = 0; lotY < blockSize; lotY++) {
          lines.add(buildBlockContentRow(sy + streetLanes + lotY));
        }
        lines.add(buildBlockBorderRow(isTop: false));
      }
    }

    // Legend (only occupied locations appear)
    lines.add('');
    lines.add(fitCenter('LEGEND', mapWidth));
    lines.add('─' * mapWidth);
    if (legendEntries.isEmpty) {
      lines.add('  (No occupied lots in view)');
    } else {
      final maxColsForWidth = (mapWidth ~/ 24).clamp(1, 3);
      final cols = legendColumns.clamp(1, maxColsForWidth);
      final colWidth = cols == 1 ? mapWidth : (mapWidth ~/ cols);
      final rows = (legendEntries.length + cols - 1) ~/ cols;
      for (var r = 0; r < rows; r++) {
        final rowBuf = StringBuffer();
        for (var c = 0; c < cols; c++) {
          final idx = c * rows + r;
          if (idx >= legendEntries.length) continue;
          final entry = legendEntries[idx];
          final text = '${entry.code.padRight(2)} ${entry.occupant.name}';
          final clipped =
              text.length > colWidth - 1 ? text.substring(0, colWidth - 1) : text;
          rowBuf.write(c < cols - 1 ? clipped.padRight(colWidth) : clipped);
        }
        lines.add(rowBuf.toString().trimRight());
      }
    }

    if (playerX != null && playerY != null) {
      lines.add('');
      lines.add('  @ = Your location');
    }

    return lines.join('\n');
  }

  /// Clean Sector 7G city street grid skeleton (4 × 3 blocks = 22 × 17 walkable
  /// coordinates) with zero placeholder buildings. Real connected [WorldRoom]s
  /// are overlaid via [withRoomPlacements].
  static CityGridMap createSector7GSeed() {
    return const CityGridMap(
      title: 'TERMINAL // SECTOR 7G CITY GRID',
      blockCols: 4,
      blockRows: 3,
      verticalStreets: [
        'HARBOR AVE',
        'DOCK ST',
        'CANAL BLVD',
        'CHROME AVE',
        'PIER WAY',
      ],
      horizontalStreets: [
        'SEAWALL RD',
        'DOCKSIDE',
        'MARKET ST',
        'FOUNDRY RD',
      ],
      occupants: [],
    );
  }
}
