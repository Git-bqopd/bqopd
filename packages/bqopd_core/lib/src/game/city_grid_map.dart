import 'package:equatable/equatable.dart';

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

  /// Seed Sector 7G city grid (4 × 3 blocks = 22 × 17 walkable cells) so the
  /// player can inspect the 5×5 repeating street/block geometry right away.
  static CityGridMap createSector7GSeed() {
    return CityGridMap(
      title: 'TERMINAL // SECTOR 7G CITY GRID',
      blockCols: 4,
      blockRows: 3,
      verticalStreets: const [
        'HARBOR AVE',
        'DOCK ST',
        'CANAL BLVD',
        'CHROME AVE',
        'PIER WAY',
      ],
      horizontalStreets: const [
        'SEAWALL RD',
        'DOCKSIDE',
        'MARKET ST',
        'FOUNDRY RD',
      ],
      occupants: [
        // Block (0, 0) — West Dockside
        CityLotOccupant(
          x: lotCoord(0, 0),
          y: lotCoord(0, 0),
          name: 'Harbor Pawn',
          category: 'business',
        ),
        CityLotOccupant(
          x: lotCoord(0, 2),
          y: lotCoord(0, 0),
          name: 'Noodle Stall 9',
          category: 'business',
        ),
        CityLotOccupant(
          x: lotCoord(0, 0),
          y: lotCoord(0, 2),
          name: 'Dockside Apts',
          roomId: 'room_apt_hallway',
          category: 'residential',
        ),
        CityLotOccupant(
          x: lotCoord(0, 1),
          y: lotCoord(0, 2),
          name: 'Rain-Slick Alley',
          roomId: 'room_alley_7g_south',
          category: 'alley',
        ),
        CityLotOccupant(
          x: lotCoord(0, 2),
          y: lotCoord(0, 2),
          name: 'Neon Cube Hotel',
          roomId: 'room_cube_lobby',
          category: 'hotel',
        ),

        // Block (1, 0) — East Dock
        CityLotOccupant(
          x: lotCoord(1, 0),
          y: lotCoord(0, 0),
          name: 'East Dock Warehouse',
          roomId: 'room_warehouse_7g_east',
          category: 'warehouse',
        ),
        CityLotOccupant(
          x: lotCoord(1, 2),
          y: lotCoord(0, 1),
          name: 'Razor Surplus',
          category: 'business',
        ),
        CityLotOccupant(
          x: lotCoord(1, 1),
          y: lotCoord(0, 2),
          name: 'Sub-Net Relay',
          category: 'infra',
        ),

        // Block (2, 0) — Canal Strip
        CityLotOccupant(
          x: lotCoord(2, 0),
          y: lotCoord(0, 1),
          name: 'Chrome Tattoo',
          category: 'business',
        ),
        CityLotOccupant(
          x: lotCoord(2, 2),
          y: lotCoord(0, 2),
          name: 'Canal Bar',
          category: 'business',
        ),

        // Block (3, 0) — Pier Edge
        CityLotOccupant(
          x: lotCoord(3, 1),
          y: lotCoord(0, 0),
          name: 'Drydock 4',
          category: 'industrial',
        ),

        // Block (0, 1) — South of Dockside
        CityLotOccupant(
          x: lotCoord(0, 0),
          y: lotCoord(1, 0),
          name: 'Ripperdoc Clinic',
          category: 'business',
        ),
        CityLotOccupant(
          x: lotCoord(0, 2),
          y: lotCoord(1, 2),
          name: 'Synth Laundry',
          category: 'business',
        ),

        // Block (1, 1) — Central Market
        CityLotOccupant(
          x: lotCoord(1, 0),
          y: lotCoord(1, 1),
          name: 'Optic Repair',
          category: 'business',
        ),
        CityLotOccupant(
          x: lotCoord(1, 1),
          y: lotCoord(1, 1),
          name: 'Market Plaza',
          category: 'landmark',
        ),
        CityLotOccupant(
          x: lotCoord(1, 2),
          y: lotCoord(1, 2),
          name: 'Kiosk 7G',
          category: 'business',
        ),

        // Block (2, 1) — Chrome Row
        CityLotOccupant(
          x: lotCoord(2, 1),
          y: lotCoord(1, 0),
          name: 'Cyberdeck Shop',
          category: 'business',
        ),
        CityLotOccupant(
          x: lotCoord(2, 0),
          y: lotCoord(1, 2),
          name: 'Static Records',
          category: 'business',
        ),

        // Block (3, 1)
        CityLotOccupant(
          x: lotCoord(3, 0),
          y: lotCoord(1, 1),
          name: 'Cargo Depot',
          category: 'industrial',
        ),

        // Block (0, 2) — Foundry Row
        CityLotOccupant(
          x: lotCoord(0, 1),
          y: lotCoord(2, 1),
          name: 'Auto Salvage',
          category: 'business',
        ),

        // Block (1, 2)
        CityLotOccupant(
          x: lotCoord(1, 0),
          y: lotCoord(2, 0),
          name: 'Bail Bonds',
          category: 'business',
        ),
        CityLotOccupant(
          x: lotCoord(1, 2),
          y: lotCoord(2, 2),
          name: 'Late Night Diner',
          category: 'business',
        ),

        // Block (2, 2)
        CityLotOccupant(
          x: lotCoord(2, 1),
          y: lotCoord(2, 2),
          name: 'Arcadia Arcade',
          category: 'business',
        ),

        // Block (3, 2)
        CityLotOccupant(
          x: lotCoord(3, 2),
          y: lotCoord(2, 0),
          name: 'Transit Hub',
          category: 'infra',
        ),
      ],
    );
  }
}
