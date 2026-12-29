import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('WhoFormatter', () {
    final now = DateTime.utc(2026, 4, 3, 18, 0); // Friday 18:00 UTC

    int hourAt(int daysAgo, int hour) => WhoFormatter.epochHourUtc(
      DateTime.utc(2026, 4, 3 - daysAgo, hour),
    );

    final sessions = [
      TerminalPlayerSession(
        uid: 'u1',
        handle: 'Razor',
        currentRoomId: 'room_warehouse_7g_east',
        updatedAtMs: now.millisecondsSinceEpoch,
        tag: 'Arms & synth-tape dealer.',
        seenHoursUtc: [
          hourAt(3, 9),
          hourAt(2, 15),
          hourAt(0, 8),
          hourAt(0, 9),
          hourAt(0, 14),
        ],
      ),
      TerminalPlayerSession(
        uid: 'u2',
        handle: 'Glaive',
        currentRoomId: 'room_alley_7g_south',
        updatedAtMs: now.millisecondsSinceEpoch,
        tag: '',
        seenHoursUtc: [
          hourAt(6, 20),
          hourAt(0, 12),
          hourAt(0, 13),
        ],
      ),
      TerminalPlayerSession(
        uid: 'u3',
        handle: 'Ghost',
        currentRoomId: 'room_cube_lobby',
        updatedAtMs: now.millisecondsSinceEpoch,
        tag: 'Only seen yesterday.',
        seenHoursUtc: [
          hourAt(1, 22),
        ],
      ),
    ];

    test('parseWhoMode defaults to day and supports tags/week/week 28', () {
      expect(WhoFormatter.parseWhoMode(''), equals('day'));
      expect(WhoFormatter.parseWhoMode('day'), equals('day'));
      expect(WhoFormatter.parseWhoMode('tags'), equals('tags'));
      expect(WhoFormatter.parseWhoMode('tag'), equals('tags'));
      expect(WhoFormatter.parseWhoMode('week'), equals('week'));
      expect(WhoFormatter.parseWhoMode('week 14'), equals('week'));
      expect(WhoFormatter.parseWhoMode('week 28'), equals('week_quarter'));
      expect(WhoFormatter.parseWhoMode('week quarter'), equals('week_quarter'));
    });

    test('who tags shows names and @tag with no Idle column and 3-option footer',
        () {
      final out = WhoFormatter.formatTags(sessions, viewerUid: 'u1');
      expect(out, contains('WHO [TAGS]'));
      expect(out, contains('@TAG'));
      expect(out, isNot(contains('Idle')));
      expect(out, contains('Razor (you)'));
      expect(out, contains('Arms & synth-tape dealer.'));
      expect(out, contains('(no tag set)'));
      expect(out, contains('who day'));
      expect(out, contains('who week'));
      expect(out, contains('who tags'));
    });

    test('who day (default) shows only players active today with AM/PM timeline',
        () {
      final out = WhoFormatter.format(
        sessions,
        now: now,
        viewerUid: 'u1',
        useUtc: true,
      );
      expect(out, contains('WHO [DAY · 2026-04-03]'));
      expect(out, contains('1 slot = 1h'));
      expect(out, contains('Razor (you)'));
      expect(out, contains('Glaive'));
      expect(out, isNot(contains('Ghost'))); // yesterday only
      expect(out, contains('X'));
      expect(out, contains('who day (default)'));
      expect(out, contains('who week'));
      expect(out, contains('who tags'));
    });

    test('who day adjusts slot duration when timelineSlots changes', () {
      final out = WhoFormatter.formatDay(
        sessions,
        now: now,
        timelineSlots: 12,
        useUtc: true,
      );
      expect(out, contains('1 slot = 2h'));
      expect(out, contains('X'));
    });

    test('who week supports 14 half-days and 28 quarter-days', () {
      final half = WhoFormatter.formatWeek(
        sessions,
        now: now,
        quarterDays: false,
        useUtc: true,
      );
      expect(half, contains('14 HALF-DAYS'));
      expect(half, contains('a  p'));
      expect(half, contains('Razor'));
      expect(half, contains('Glaive'));
      expect(half, contains('Ghost'));

      final quarter = WhoFormatter.formatWeek(
        sessions,
        now: now,
        quarterDays: true,
        useUtc: true,
      );
      expect(quarter, contains('28 QUARTER-DAYS'));
      expect(quarter, contains('1234'));
      expect(quarter, contains('X'));
    });

    test('mergeActivityHour deduplicates, sorts, and prunes older than 168h', () {
      final merged = WhoFormatter.mergeActivityHour(
        [100, 290, 295, 295, 300],
        300,
      );
      expect(merged.contains(100), isFalse);
      expect(merged, equals([290, 295, 300]));
    });

    test('parseConsoleCommand recognizes who variants and @tag', () {
      expect(
        TerminalWorldEngine.parseConsoleCommand('who'),
        equals((verb: 'who', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('who tags'),
        equals((verb: 'who', arg: 'tags')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('who week 28'),
        equals((verb: 'who', arg: 'week 28')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('@tag Neon courier.'),
        equals((verb: '@tag', arg: 'Neon courier.')),
      );
    });
  });
}
