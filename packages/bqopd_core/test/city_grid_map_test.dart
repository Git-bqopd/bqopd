import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('CityGridMap 5x5 repeating grid', () {
    final map = CityGridMap.createSector7GSeed();

    test('computes dimensions using 5x5 unit stride plus closing street', () {
      expect(CityGridMap.streetLanes, equals(2));
      expect(CityGridMap.blockSize, equals(3));
      expect(CityGridMap.unitStride, equals(5));
      expect(map.gridWidth, equals(4 * 5 + 2)); // 22
      expect(map.gridHeight, equals(3 * 5 + 2)); // 17
    });

    test('east walk cycle crosses Street A -> 3 lots -> Street B', () {
      final y = CityGridMap.lotCoord(0, 0); // inside Block row 0
      final seq = [for (var x = 0; x <= 6; x++) map.describeCell(x, y)];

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
      final seq = [for (var y = 0; y <= 6; y++) map.describeCell(x, y)];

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
          final cell = map.describeCell(x, y);
          expect(cell.kind, equals(CityCellKind.intersection));
          expect(cell.verticalStreet, equals('HARBOR AVE'));
          expect(cell.horizontalStreet, equals('SEAWALL RD'));
        }
      }
    });

    test('renders street names and legend for occupied lots without counters',
        () {
      final output = map.renderAscii();
      expect(output, contains('HARBOR AVE'));
      expect(output, contains('DOCK ST'));
      expect(output, contains('SEAWALL RD'));
      expect(output, contains('DOCKSIDE'));
      expect(output, contains('LEGEND'));
      expect(output, contains('East Dock Warehouse'));
      expect(output, contains('Neon Cube Hotel'));
      expect(output, isNot(contains('+--2--3--')));
    });

    test('supports scrolled sub-window rendering', () {
      final slice = map.renderAscii(
        startBlockX: 1,
        startBlockY: 0,
        visibleBlockCols: 1,
        visibleBlockRows: 1,
      );
      expect(slice, contains('DOCK ST'));
      expect(slice, contains('CANAL BLVD'));
      expect(slice, contains('East Dock Warehouse'));
      expect(slice, isNot(contains('HARBOR AVE')));
      expect(slice, isNot(contains('Arcadia Arcade')));
    });

    test('parseConsoleCommand recognizes map and help map', () {
      expect(
        TerminalWorldEngine.parseConsoleCommand('map'),
        equals((verb: 'map', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('help map'),
        equals((verb: 'help', arg: 'map')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('?'),
        equals((verb: 'help', arg: '')),
      );
    });
  });
}
