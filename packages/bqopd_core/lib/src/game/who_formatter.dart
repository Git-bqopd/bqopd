import '../models/game_models.dart';

/// Pure-Dart formatter for the three `who` console views:
/// - `who day` (default): today's activity timeline (configurable bucket count)
/// - `who week`: 7-day timeline broken into 14 half-days (default) or 28 quarter-days
/// - `who tags`: player names paired with their custom `@tag` (no idle column)
class WhoFormatter {
  const WhoFormatter._();

  static const int _nameColWidth = 19;
  static const String _footerViews =
      'Views: who day (default) · who week · who tags | Set tag: @tag <text>';

  static const List<String> _weekdayShort = [
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
    'SUN',
  ];

  /// Converts a [DateTime] to a UTC epoch hour bucket (`ms ~/ 3600000`).
  static int epochHourUtc(DateTime dt) =>
      dt.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerHour;

  /// Converts a UTC epoch hour bucket back to a local (or UTC if [asUtc]) [DateTime].
  static DateTime dateTimeFromEpochHour(int epochHour, {bool asUtc = false}) {
    final utc = DateTime.fromMillisecondsSinceEpoch(
      epochHour * Duration.millisecondsPerHour,
      isUtc: true,
    );
    return asUtc ? utc : utc.toLocal();
  }

  /// Appends [epochHour] to [existing] (deduplicated, sorted) and prunes entries
  /// older than [maxAgeHours] (defaults to 7 days = 168 hours).
  static List<int> mergeActivityHour(
    List<int> existing,
    int epochHour, {
    int maxAgeHours = 168,
  }) {
    final minHour = epochHour - (maxAgeHours - 1);
    final set = <int>{
      for (final h in existing)
        if (h >= minHour && h <= epochHour + 1) h,
      epochHour,
    };
    final out = set.toList()..sort();
    if (out.length > maxAgeHours) {
      return out.sublist(out.length - maxAgeHours);
    }
    return out;
  }

  /// Parses the optional argument after `who` into a normalized mode:
  /// `'day'`, `'week'`, `'week_quarter'`, or `'tags'`.
  static String parseWhoMode(String rawArg) {
    final arg = rawArg.trim().toLowerCase();
    if (arg == 'tags' || arg == 'tag' || arg == 't') return 'tags';
    if (arg == 'week' || arg == 'w' || arg == 'week 14' || arg == 'week half') {
      return 'week';
    }
    if (arg == 'week 28' ||
        arg == 'week quarter' ||
        arg == 'week q' ||
        arg == 'w28') {
      return 'week_quarter';
    }
    return 'day';
  }

  /// Renders `who tags` — player names alongside their `@tag` (no Idle column).
  static String formatTags(
    List<TerminalPlayerSession> sessions, {
    String? viewerUid,
  }) {
    final sorted = List<TerminalPlayerSession>.from(sessions)
      ..sort(
        (a, b) => a.handle.toLowerCase().compareTo(b.handle.toLowerCase()),
      );

    final lines = <String>[
      'TERMINAL // WHO [TAGS]',
      '═' * 76,
      '${'PLAYER'.padRight(_nameColWidth)}  @TAG',
      '─' * 76,
    ];

    if (sorted.isEmpty) {
      lines.add('  (No players recorded yet.)');
    } else {
      for (final s in sorted) {
        final label = s.uid == viewerUid ? '${s.handle} (you)' : s.handle;
        final nameCell = _clipAndPad(label, _nameColWidth);
        final tagText = s.tag.trim().isEmpty ? '(no tag set)' : s.tag.trim();
        lines.add('$nameCell  $tagText');
      }
    }

    lines.add('─' * 76);
    lines.add('${sorted.length} citizens | $_footerViews');
    return lines.join('\n');
  }

  /// Renders `who day` (default) — players who connected today with a timeline.
  ///
  /// [timelineSlots] controls how many columns span the 24-hour day (and
  /// therefore how much time each `X` covers). Defaults to `24` (1 hour/slot).
  /// Valid clean divisors include `24` (1h), `12` (2h), `8` (3h), `6` (4h), `4` (6h).
  static String formatDay(
    List<TerminalPlayerSession> sessions, {
    DateTime? now,
    String? viewerUid,
    int timelineSlots = 24,
    bool useUtc = false,
  }) {
    final ref = now ?? DateTime.now();
    final localRef = useUtc ? ref.toUtc() : ref.toLocal();
    final dayStart = DateTime(localRef.year, localRef.month, localRef.day);
    final dayStartUtc = useUtc
        ? DateTime.utc(localRef.year, localRef.month, localRef.day)
        : dayStart;

    final slots = timelineSlots.clamp(4, 24);
    final hoursPerSlot = 24 / slots;

    // Collect active slot indices per player for today.
    final activeRows = <({TerminalPlayerSession session, Set<int> hitSlots})>[];
    for (final s in sessions) {
      final hits = <int>{};
      for (final h in s.seenHoursUtc) {
        final dt = dateTimeFromEpochHour(h, asUtc: useUtc);
        if (dt.year == dayStartUtc.year &&
            dt.month == dayStartUtc.month &&
            dt.day == dayStartUtc.day) {
          final slot = (dt.hour / hoursPerSlot).floor().clamp(0, slots - 1);
          hits.add(slot);
        }
      }
      if (hits.isNotEmpty) {
        activeRows.add((session: s, hitSlots: hits));
      }
    }

    activeRows.sort(
      (a, b) => a.session.handle
          .toLowerCase()
          .compareTo(b.session.handle.toLowerCase()),
    );

    final dateLabel =
        '${localRef.year}-${localRef.month.toString().padLeft(2, '0')}-${localRef.day.toString().padLeft(2, '0')}';
    final incrementLabel = hoursPerSlot == hoursPerSlot.roundToDouble()
        ? '${hoursPerSlot.toInt()}h'
        : '${hoursPerSlot.toStringAsFixed(1)}h';

    // Build AM / PM split header for clean readability.
    final halfSlots = slots ~/ 2;
    final headerBuf = StringBuffer('│');
    final amPmBuf = StringBuffer('│');
    for (var i = 0; i < slots; i++) {
      final hour24 = (i * hoursPerSlot).floor();
      final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
      headerBuf.write(hour12.toString().padLeft(2));
      if (i == halfSlots - 1 && slots % 2 == 0) {
        headerBuf.write('│');
      }
    }
    headerBuf.write('│');

    if (slots % 2 == 0) {
      amPmBuf.write('AM'.padRight(halfSlots * 2));
      amPmBuf.write('│');
      amPmBuf.write('PM'.padRight((slots - halfSlots) * 2));
      amPmBuf.write('│');
    } else {
      amPmBuf.write('HOURS (12am → 11pm)'.padRight(slots * 2));
      amPmBuf.write('│');
    }

    final totalWidth = _nameColWidth + headerBuf.length;
    final lines = <String>[
      'TERMINAL // WHO [DAY · $dateLabel]  (1 slot = $incrementLabel)',
      '═' * totalWidth,
      '${'PLAYER'.padRight(_nameColWidth)}$headerBuf',
      '${' '.padRight(_nameColWidth)}$amPmBuf',
      '─' * totalWidth,
    ];

    if (activeRows.isEmpty) {
      lines.add('  (No players logged in today yet.)');
    } else {
      for (final row in activeRows) {
        final label = row.session.uid == viewerUid
            ? '${row.session.handle} (you)'
            : row.session.handle;
        final buf = StringBuffer(_clipAndPad(label, _nameColWidth));
        buf.write('│');
        for (var i = 0; i < slots; i++) {
          buf.write(row.hitSlots.contains(i) ? ' X' : ' ·');
          if (i == halfSlots - 1 && slots % 2 == 0) {
            buf.write('│');
          }
        }
        buf.write('│');
        lines.add(buf.toString());
      }
    }

    lines.add('─' * totalWidth);
    lines.add('${activeRows.length} seen today | $_footerViews');
    return lines.join('\n');
  }

  /// Renders `who week` — 7-day rolling timeline ending today.
  ///
  /// When [quarterDays] is `false` (default): **14 half-days** (`a` = AM, `p` = PM).
  /// When [quarterDays] is `true`: **28 quarter-days** (`1`–`4` = 6h blocks).
  static String formatWeek(
    List<TerminalPlayerSession> sessions, {
    DateTime? now,
    String? viewerUid,
    bool quarterDays = false,
    bool useUtc = false,
  }) {
    final ref = (now ?? DateTime.now());
    final localRef = useUtc ? ref.toUtc() : ref.toLocal();
    final todayDate = DateTime(localRef.year, localRef.month, localRef.day);
    final days = [
      for (var offset = 6; offset >= 0; offset--)
        todayDate.subtract(Duration(days: offset)),
    ];
    final bucketsPerDay = quarterDays ? 4 : 2;
    final hoursPerBucket = 24 ~/ bucketsPerDay;
    final dayKeyIndex = <(int, int, int), int>{
      for (var d = 0; d < days.length; d++)
        (days[d].year, days[d].month, days[d].day): d,
    };

    final activeRows = <({TerminalPlayerSession session, Set<int> hitSlots})>[];
    for (final s in sessions) {
      final hits = <int>{};
      for (final h in s.seenHoursUtc) {
        final dt = dateTimeFromEpochHour(h, asUtc: useUtc);
        final dayIdx = dayKeyIndex[(dt.year, dt.month, dt.day)];
        if (dayIdx != null) {
          final bucket = dt.hour ~/ hoursPerBucket;
          hits.add(dayIdx * bucketsPerDay + bucket);
        }
      }
      if (hits.isNotEmpty) {
        activeRows.add((session: s, hitSlots: hits));
      }
    }

    activeRows.sort(
      (a, b) => a.session.handle
          .toLowerCase()
          .compareTo(b.session.handle.toLowerCase()),
    );

    final dayCellWidth = quarterDays ? 4 : 4; // 'MON ' or 'a  p' / '1234'
    final dayHeaderBuf = StringBuffer('│');
    final subHeaderBuf = StringBuffer('│');
    for (final d in days) {
      final label = _weekdayShort[d.weekday - 1];
      dayHeaderBuf.write(label.padRight(dayCellWidth));
      dayHeaderBuf.write('│');
      subHeaderBuf.write(quarterDays ? '1234' : 'a  p');
      subHeaderBuf.write('│');
    }

    final totalWidth = _nameColWidth + dayHeaderBuf.length;
    final modeTitle = quarterDays
        ? '28 QUARTER-DAYS]  (1 slot = 6h: 1=00-06 2=06-12 3=12-18 4=18-24)'
        : '14 HALF-DAYS]  (1 slot = 12h: a=AM, p=PM · try "who week 28")';

    final lines = <String>[
      'TERMINAL // WHO [WEEK · $modeTitle',
      '═' * totalWidth,
      '${'PLAYER'.padRight(_nameColWidth)}$dayHeaderBuf',
      '${' '.padRight(_nameColWidth)}$subHeaderBuf',
      '─' * totalWidth,
    ];

    if (activeRows.isEmpty) {
      lines.add('  (No players logged in during the last 7 days.)');
    } else {
      for (final row in activeRows) {
        final label = row.session.uid == viewerUid
            ? '${row.session.handle} (you)'
            : row.session.handle;
        final buf = StringBuffer(_clipAndPad(label, _nameColWidth));
        buf.write('│');
        for (var d = 0; d < days.length; d++) {
          if (quarterDays) {
            for (var b = 0; b < 4; b++) {
              final slot = d * 4 + b;
              buf.write(row.hitSlots.contains(slot) ? 'X' : '·');
            }
          } else {
            final am = row.hitSlots.contains(d * 2) ? 'X' : '·';
            final pm = row.hitSlots.contains(d * 2 + 1) ? 'X' : '·';
            buf.write('$am  $pm');
          }
          buf.write('│');
        }
        lines.add(buf.toString());
      }
    }

    lines.add('─' * totalWidth);
    lines.add('${activeRows.length} seen this week | $_footerViews');
    return lines.join('\n');
  }

  /// Dispatches to [formatDay], [formatWeek], or [formatTags] for [rawArg].
  static String format(
    List<TerminalPlayerSession> sessions, {
    String rawArg = '',
    DateTime? now,
    String? viewerUid,
    int dayTimelineSlots = 24,
    bool useUtc = false,
  }) {
    switch (parseWhoMode(rawArg)) {
      case 'tags':
        return formatTags(sessions, viewerUid: viewerUid);
      case 'week':
        return formatWeek(
          sessions,
          now: now,
          viewerUid: viewerUid,
          quarterDays: false,
          useUtc: useUtc,
        );
      case 'week_quarter':
        return formatWeek(
          sessions,
          now: now,
          viewerUid: viewerUid,
          quarterDays: true,
          useUtc: useUtc,
        );
      case 'day':
      default:
        return formatDay(
          sessions,
          now: now,
          viewerUid: viewerUid,
          timelineSlots: dayTimelineSlots,
          useUtc: useUtc,
        );
    }
  }

  static String _clipAndPad(String text, int width) {
    final clipped =
        text.length > width - 1 ? text.substring(0, width - 1) : text;
    return clipped.padRight(width);
  }
}
