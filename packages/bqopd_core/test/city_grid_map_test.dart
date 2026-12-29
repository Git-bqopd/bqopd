import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('CityGridMap 5x5 repeating grid', () {
    final baseMap = CityGridMap.createSector7GSeed();
    final seedWorld = TerminalWorldEngine.seedSector7G();
    final populatedMap = baseMap.withRoomPlacements(seedWorld.rooms.values);

    test('createSector7GSeed has no fake placeholder buildings', () {
      expect(baseMap.occupants, isEmpty);
      final emptyOutput = baseMap.renderAscii();
      expect(emptyOutput, isNot(contains('Harbor Pawn')));
      expect(emptyOutput, isNot(contains('Noodle Stall')));
      expect(emptyOutput, isNot(contains('Arcadia Arcade')));
      expect(emptyOutput, contains('(No occupied lots in view)'));
    });

    test('computes dimensions using 5x5 unit stride plus closing street', () {
      expect(CityGridMap.streetLanes, equals(2));
      expect(CityGridMap.blockSize, equals(3));
      expect(CityGridMap.unitStride, equals(5));
      expect(baseMap.gridWidth, equals(4 * 5 + 2)); // 22
      expect(baseMap.gridHeight, equals(3 * 5 + 2)); // 17
    });

    test('east walk cycle crosses Street A -> 3 lots -> Street B', () {
      final y = CityGridMap.lotCoord(0, 0); // inside Block row 0
      final seq = [for (var x = 0; x <= 6; x++) baseMap.describeCell(x, y)];

      expect(seq[0].kind, equals(CityCellKind.verticalStreet));
      expect(seq[0].verticalStreet, equals('HARBOR AVE'));
      expect(seq[0].verticalSide, equals('west'));

      expect(seq[1].kind, equals(CityCellKind.verticalStreet));
      expect(seq[1].verticalStreet, equals('HARBOR AVE'));
      expect(seq[1].verticalSide, equals('east'));

      expect(seq[2].kind, equals(CityCellKind.blockLot));
      expect(seq[2].blockX, equals(0));
      expect(seq[2].lotX, equals(0));

      expect(seq[3].kind, equals(CityCellKind.blockLot));
      expect(seq[3].blockX, equals(0));
      expect(seq[3].lotX, equals(1));

      expect(seq[4].kind, equals(CityCellKind.blockLot));
      expect(seq[4].blockX, equals(0));
      expect(seq[4].lotX, equals(2));

      expect(seq[5].kind, equals(CityCellKind.verticalStreet));
      expect(seq[5].verticalStreet, equals('DOCK ST'));
      expect(seq[5].verticalSide, equals('west'));

      expect(seq[6].kind, equals(CityCellKind.verticalStreet));
      expect(seq[6].verticalStreet, equals('DOCK ST'));
      expect(seq[6].verticalSide, equals('east'));
    });

    test('south walk cycle crosses Street A -> 3 lots -> Street B', () {
      final x = CityGridMap.lotCoord(0, 0); // inside Block col 0
      final seq = [for (var y = 0; y <= 6; y++) baseMap.describeCell(x, y)];

      expect(seq[0].kind, equals(CityCellKind.horizontalStreet));
      expect(seq[0].horizontalStreet, equals('SEAWALL RD'));
      expect(seq[0].horizontalSide, equals('north'));

      expect(seq[1].kind, equals(CityCellKind.horizontalStreet));
      expect(seq[1].horizontalStreet, equals('SEAWALL RD'));
      expect(seq[1].horizontalSide, equals('south'));

      expect(seq[2].kind, equals(CityCellKind.blockLot));
      expect(seq[2].lotY, equals(0));
      expect(seq[3].lotY, equals(1));
      expect(seq[4].lotY, equals(2));

      expect(seq[5].kind, equals(CityCellKind.horizontalStreet));
      expect(seq[5].horizontalStreet, equals('DOCKSIDE'));
      expect(seq[5].horizontalSide, equals('north'));

      expect(seq[6].kind, equals(CityCellKind.horizontalStreet));
      expect(seq[6].horizontalStreet, equals('DOCKSIDE'));
      expect(seq[6].horizontalSide, equals('south'));
    });

    test('identifies 2x2 intersections where streets cross', () {
      for (final x in [0, 1]) {
        for (final y in [0, 1]) {
          final cell = baseMap.describeCell(x, y);
          expect(cell.kind, equals(CityCellKind.intersection));
          expect(cell.verticalStreet, equals('HARBOR AVE'));
          expect(cell.horizontalStreet, equals('SEAWALL RD'));
        }
      }
    });

    test('renders only real placed rooms and street names without counters', () {
      final output = populatedMap.renderAscii();
      expect(output, contains('HARBOR AVE'));
      expect(output, contains('DOCK ST'));
      expect(output, contains('SEAWALL RD'));
      expect(output, contains('DOCKSIDE'));
      expect(output, contains('LEGEND'));
      expect(output, contains('East Dock Warehouse'));
      expect(output, contains('Neon Cube Hotel'));
      expect(output, contains('Dockside Apts'));
      expect(output, contains('Rain-Slick Alley'));
      // Interior rooms (Apt 201 / 202) should NOT appear on the street grid.
      expect(output, isNot(contains('Apartment 201')));
      expect(output, isNot(contains('+--2--3--')));
    });

    test('supports scrolled sub-window rendering', () {
      final slice = populatedMap.renderAscii(
        startBlockX: 1,
        startBlockY: 0,
        visibleBlockCols: 1,
        visibleBlockRows: 1,
      );
      expect(slice, contains('DOCK ST'));
      expect(slice, contains('CANAL BLVD'));
      expect(slice, contains('East Dock Warehouse'));
      expect(slice, isNot(contains('HARBOR AVE')));
      expect(slice, isNot(contains('Neon Cube Hotel')));
    });

    test('synthesizes walkable street rooms connecting Warehouse to Cube Hotel',
        () {
      final streets = baseMap.buildStreetRooms(seedWorld.rooms.values);
      // 22*17 total cells - 12 blocks * 9 lots = 266 street/intersection cells.
      expect(streets.length, equals(266));

      final warehouse = baseMap.attachStreetExit(
        seedWorld.rooms[TerminalWorldEngine.warehouseRoomId]!,
      );
      final startStreetId = warehouse.exits['street'];
      expect(startStreetId, equals('street_7_1')); // SEAWALL RD south side

      // Walk west along SEAWALL RD to DOCK ST (x=6), south to DOCKSIDE (y=5),
      // then west to Neon Cube Hotel entrance at street_4_5.
      String curr = startStreetId!;
      final path = <String>[
        'west', // street_6_1
        'south', // street_6_2
        'south', // street_6_3
        'south', // street_6_4
        'south', // street_6_5
        'west', // street_5_5
        'west', // street_4_5 (outside Neon Cube Hotel)
      ];
      for (final dir in path) {
        final next = streets[curr]?.exits[dir];
        expect(next, isNotNull, reason: 'Missing $dir exit from $curr');
        curr = next!;
      }
      expect(curr, equals('street_4_5'));
      expect(
        streets[curr]!.exits['north'],
        equals(TerminalWorldEngine.cubeLobbyRoomId),
      );
      expect(
        streets[curr]!.exits['in'],
        equals(TerminalWorldEngine.cubeLobbyRoomId),
      );
      expect(baseMap.roomMapCoord(streets[curr]), equals((x: 4, y: 5)));
    });

    test('WorldRoom street placement round-trips JSON and stays independent',
        () {
      const buildingA = WorldRoom(
        id: 'room_bldg_a',
        sectorId: 'sector_7g',
        title: 'Building A',
        description: 'Lobby A',
        cityX: 2,
        cityY: 2,
        streetFacing: 'north',
        mapLabel: 'Tower A',
      );
      const buildingB = WorldRoom(
        id: 'room_bldg_b',
        sectorId: 'sector_7g',
        title: 'Building B',
        description: 'Lobby B',
        cityX: 3,
        cityY: 2,
        streetFacing: 'north',
      );

      final roundTripped = WorldRoom.fromMap(buildingA.id, buildingA.toMap());
      expect(roundTripped, equals(buildingA));
      expect(roundTripped.isOnStreetGrid, isTrue);

      final updatedMap = baseMap.withRoomPlacements([buildingA, buildingB]);
      final rendered = updatedMap.renderAscii();
      expect(rendered, contains('Tower A'));
      expect(rendered, contains('Building B'));
      // Adjacent lots on the same block must NOT auto-link exits between buildings.
      expect(buildingA.exits, isEmpty);
      expect(buildingB.exits, isEmpty);
      expect(
        updatedMap.addressSummary(2, 2),
        contains('Block (0,0) · Lot (0,0)'),
      );
    });
  });
}
