import 'dart:convert';
import 'dart:math' as math;
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/firebase_mocks.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/publisher_compiler.dart';
import '../utils/unsaved_fanzine_registry.dart';
import '../components/historical_letter_card.dart';

/// Result container holding the compiled [Fanzine] folio document, generated [FanzinePage] list,
/// and the Folio-owned [FolioManuscript] (unified Markdown + `{{imgXX}}` asset pool).
class RadiusFolioResult {
  final Fanzine fanzine;
  final List<FanzinePage> pages;
  final FolioManuscript manuscript;

  RadiusFolioResult({
    required this.fanzine,
    required this.pages,
    required this.manuscript,
  });
}

/// Resolved Firestore profile identity + structured mailing address for a historical letter writer.
class _ResolvedAuthorIdentity {
  final String? uid;
  final String? username;
  final String displayName;
  final String streetLine;
  final String cityStateZipLine;
  final String fullMailingAddress;

  const _ResolvedAuthorIdentity({
    this.uid,
    this.username,
    required this.displayName,
    this.streetLine = '',
    this.cityStateZipLine = '',
    this.fullMailingAddress = '',
  });

  bool get isLinked => uid != null && uid!.isNotEmpty;
}

/// Internal helper bundle holding a selected letter along with its distance, parsed date, and precalculated height.
class _SelectedRadiusLetter {
  final HistoricalLetterEntry entry;
  final Map<String, dynamic> raw;
  final _ResolvedAuthorIdentity author;
  final String markdown;
  final double distance;
  final DateTime publishedDate;
  final double estimatedHeight;

  _SelectedRadiusLetter({
    required this.entry,
    required this.raw,
    required this.author,
    required this.markdown,
    required this.distance,
    required this.publishedDate,
    required this.estimatedHeight,
  });
}

/// Groups letters belonging to the same physical page scan within a fanzine.
class _PageScanLetterGroup {
  final String scanKey;
  final String? pageImageUrl;
  final Map<String, dynamic>? pageMetadata;
  final int pageNumber;
  final List<_SelectedRadiusLetter> letters;

  _PageScanLetterGroup({
    required this.scanKey,
    required this.pageImageUrl,
    required this.pageMetadata,
    required this.pageNumber,
    required this.letters,
  });

  double get minDistance => letters.map((l) => l.distance).reduce(math.min);
}

/// Holds a single fanzine/comic/magazine and all selected letters from it,
/// grouped by page scan so covers and page scans are each emitted once.
class _FanzineLetterGroup {
  final String fanzineKey;
  final HistoricalLetterEntry representativeEntry;
  final Map<String, dynamic>? coverMetadata;
  final DateTime publishedDate;
  final List<_PageScanLetterGroup> scanGroups;

  _FanzineLetterGroup({
    required this.fanzineKey,
    required this.representativeEntry,
    required this.coverMetadata,
    required this.publishedDate,
    required this.scanGroups,
  });

  double get minDistance =>
      scanGroups.map((g) => g.minDistance).reduce(math.min);
}

/// Encapsulates geospatial nearest-neighbor resolution, letter querying,
/// distance calculation, ordering, fast mathematical layout fitting, and server-side compilation.
class AddressRadiusLetters {
  /// Usable height per column in pixels derived from the registered basic_text publisher template.
  static double get kColumnHeight {
    final template = PageTemplateRegistry.getTemplate('basic_text');
    final height = template?.metadata['usableColumnHeight'];
    if (height is num) return height.toDouble();
    return 3087.0;
  }

  /// Number of columns per publisher folio page derived from the registered basic_text template.
  static int get kColumnsPerPage {
    final template = PageTemplateRegistry.getTemplate('basic_text');
    final cols = template?.metadata['columnCount'];
    if (cols is int) return cols;
    return 3;
  }

  /// Total theoretical vertical pixels available per page across all columns (3 * 3087 = 9,261 px).
  static double get kTotalPageHeight => kColumnHeight * kColumnsPerPage;

  /// Normalizes a display name or handle into a lowercase underscore-delimited handle
  /// (e.g. `"Phil Seuling"` -> `"phil_seuling"`).
  static String _normalizeUnderscoreHandle(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^a-z0-9_-]'), '')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
  }

  /// Normalizes a display name or handle into a hyphenated handle candidate
  /// (e.g. `"Phil Seuling"` -> `"phil-seuling"`).
  static String _normalizeHyphenHandle(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'[^a-z0-9_-]'), '')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
  }

  /// Normalizes a display name or handle into a compact alphanumeric handle
  /// (e.g. `"Phil Seuling"` -> `"philseuling"`).
  static String _normalizeCompactHandle(String input) {
    return input.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  /// Generates all plausible handle candidates for a writer's name or handle,
  /// covering underscore (`phil_seuling`), hyphen (`phil-seuling`), compact (`philseuling`),
  /// and first+last variants when middle names/initials are present.
  static Set<String> _handleCandidatesForName(String input) {
    final clean = input.trim().replaceAll('@', '');
    if (clean.isEmpty) return const {};

    final candidates = <String>{};
    final u = _normalizeUnderscoreHandle(clean);
    final h = _normalizeHyphenHandle(clean);
    final c = _normalizeCompactHandle(clean);
    if (u.isNotEmpty) candidates.add(u);
    if (h.isNotEmpty) candidates.add(h);
    if (c.isNotEmpty) candidates.add(c);

    final words = clean
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase())
        .where((w) => w.isNotEmpty)
        .toList();

    if (words.length >= 3) {
      final firstLast = '${words.first} ${words.last}';
      candidates.add(_normalizeUnderscoreHandle(firstLast));
      candidates.add(_normalizeHyphenHandle(firstLast));
      candidates.add(_normalizeCompactHandle(firstLast));
    }

    candidates.removeWhere((s) => s.isEmpty);
    return candidates;
  }

  /// Parses historical/vintage date strings (e.g. "March 1, 1927", "January, 1971", "1935")
  /// into comparable DateTime objects for chronological ordering.
  static DateTime parseHistoricalDate(dynamic rawDate, [String? markdownContext]) {
    String text = '';
    if (rawDate != null && rawDate.toString().trim().isNotEmpty) {
      text = rawDate.toString().trim();
    } else if (markdownContext != null && markdownContext.isNotEmpty) {
      text = markdownContext;
    }
    if (text.isEmpty) {
      return DateTime(2099, 1, 1);
    }
    final tryDirect = DateTime.tryParse(text);
    if (tryDirect != null) {
      return tryDirect;
    }
    final yearMatch = RegExp(r'\b(1[89]\d\d|20\d\d)\b').firstMatch(text);
    if (yearMatch == null) {
      return DateTime(2099, 1, 1);
    }
    final int year = int.parse(yearMatch.group(1)!);
    int month = 1;
    final lower = text.toLowerCase();
    const months = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
      'spring': 3,
      'summer': 6,
      'fall': 9,
      'autumn': 9,
      'winter': 12,
    };
    for (final entry in months.entries) {
      if (RegExp('\\b${entry.key}', caseSensitive: false).hasMatch(lower)) {
        month = entry.value;
        break;
      }
    }
    int day = 1;
    final dayMatches = RegExp(r'\b([12]\d|3[01]|0?[1-9])\b').allMatches(text);
    for (final m in dayMatches) {
      final val = int.tryParse(m.group(1)!);
      if (val != null && val != year && val >= 1 && val <= 31) {
        day = val;
        break;
      }
    }
    return DateTime(year, month, day);
  }

  /// Formats an ISO date string (e.g. `"1955-07-01"`) using `publishedDateMode`
  /// (`"month"` -> `"July, 1955"`, `"year"` -> `"1955"`, `"day"` -> `"July 1, 1955"`).
  static String _formatFanzinePublishedDate(
      dynamic rawPublishedDate,
      dynamic rawMode,
      ) {
    final String raw = (rawPublishedDate ?? '').toString().trim();
    if (raw.isEmpty) return '';

    final String mode = (rawMode ?? '').toString().trim().toLowerCase();
    final isoMatch = RegExp(r'^(\d{4})(?:-(\d{1,2})(?:-(\d{1,2}))?)?').firstMatch(raw);
    if (isoMatch == null) {
      return raw;
    }

    final int year = int.parse(isoMatch.group(1)!);
    final int? month = isoMatch.group(2) != null ? int.tryParse(isoMatch.group(2)!) : null;
    final int? day = isoMatch.group(3) != null ? int.tryParse(isoMatch.group(3)!) : null;

    const monthNames = [
      '',
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];

    if (mode == 'year' || month == null || month < 1 || month > 12) {
      return '$year';
    }
    final monthName = monthNames[month];
    if (mode == 'day' && day != null && day >= 1 && day <= 31) {
      return '$monthName $day, $year';
    }
    return '$monthName, $year';
  }

  /// Calculates geodesic distance between two latitude/longitude points in miles (Haversine formula).
  static double calculateDistanceMiles(
      double lat1,
      double lon1,
      double lat2,
      double lon2,
      ) {
    const double p = 0.017453292519943295; // Math.PI / 180
    final a = 0.5 -
        math.cos((lat2 - lat1) * p) / 2 +
        math.cos(lat1 * p) *
            math.cos(lat2 * p) *
            (1.0 - math.cos((lon2 - lon1) * p)) /
            2;
    return 12742.0 *
        math.asin(math.sqrt(math.max(0.0, math.min(1.0, a)))) *
        0.621371;
  }

  /// Cleans up vintage abbreviation spellings (e.g. Wis. -> WI) and formats city, state pairs.
  static String cleanLocation(String raw) {
    var loc = raw.trim();
    loc = loc.replaceAll(RegExp(r'\bWis\b\.?', caseSensitive: false), 'WI');
    loc = loc.replaceAll(RegExp(r'\bIll\b\.?', caseSensitive: false), 'IL');
    loc = loc.replaceAll(RegExp(r'\bMich\b\.?', caseSensitive: false), 'MI');
    loc = loc.replaceAll(RegExp(r'\bMinn\b\.?', caseSensitive: false), 'MN');
    loc = loc.replaceAll(RegExp(r'\bPenn\b\.?', caseSensitive: false), 'PA');
    loc = loc.replaceAll(RegExp(r'\bN\.\s*D\b\.?', caseSensitive: false), 'ND');
    loc = loc.replaceAll(RegExp(r'\bS\.\s*D\b\.?', caseSensitive: false), 'SD');
    loc = loc.replaceAll(RegExp(r'\bCal\b\.?', caseSensitive: false), 'CA');
    loc = loc.replaceAll(RegExp(r'\bCalif\b\.?', caseSensitive: false), 'CA');
    loc = loc.replaceAll(RegExp(r'\bInd\b\.?', caseSensitive: false), 'IN');
    loc = loc.replaceAll(RegExp(r'\bMo\b\.?', caseSensitive: false), 'MO');
    loc = loc.replaceAll(RegExp(r'\bMass\b\.?', caseSensitive: false), 'MA');
    loc = loc.replaceAll(RegExp(r'\bConn\b\.?', caseSensitive: false), 'CT');
    loc = loc.replaceAll(RegExp(r'\bWash\b\.?', caseSensitive: false), 'WA');
    if (loc.contains(',')) {
      final parts = loc.split(',');
      if (parts.length >= 2) {
        final last = parts[parts.length - 1].trim();
        final secondLast = parts[parts.length - 2].trim();
        loc = '$secondLast, $last';
      }
    }
    return loc;
  }

  /// Splits a single-line formatted address (such as `geo.formatted`) into
  /// a street line and a city/state/ZIP line for envelope-style mailing display.
  static ({String streetLine, String cityStateZipLine}) _splitFormattedAddress(
      String rawFormatted,
      ) {
    var clean = rawFormatted.trim();
    if (clean.isEmpty) {
      return (streetLine: '', cityStateZipLine: '');
    }

    // Strip redundant trailing US country suffixes for clean US mailing display
    clean = clean.replaceAll(
      RegExp(r',\s*(?:USA|U\.S\.A\.|United States)\s*$', caseSensitive: false),
      '',
    ).trim();

    final parts = clean
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    if (parts.length >= 3) {
      return (
      streetLine: parts.first,
      cityStateZipLine: parts.sublist(1).join(', '),
      );
    }

    if (parts.length == 2 && RegExp(r'^\d+\s+').hasMatch(parts[0])) {
      return (
      streetLine: parts[0],
      cityStateZipLine: parts[1],
      );
    }

    return (
    streetLine: '',
    cityStateZipLine: clean,
    );
  }

  /// Extracts structured mailing address lines (`streetLine`, `cityStateZipLine`, and
  /// `fullAddress`) from a `/profiles/{uid}` document (`street1`, `street2`, `city`,
  /// `state`, `zipCode`, `geo.formatted`, `location`), falling back to the letter's
  /// cleaned location metadata when the profile has no address fields.
  static ({String streetLine, String cityStateZipLine, String fullAddress})
  _extractMailingAddressPartsFromProfile(
      Map<String, dynamic>? profileData,
      HistoricalLetterEntry entry,
      Map<String, dynamic> rawComment,
      ) {
    if (profileData != null) {
      final street1 = (profileData['street1'] ?? '').toString().trim();
      final street2 = (profileData['street2'] ?? '').toString().trim();
      final city = (profileData['city'] ?? '').toString().trim();
      final state = (profileData['state'] ?? '').toString().trim();
      final zipCode = (profileData['zipCode'] ?? '').toString().trim();
      final location = (profileData['location'] ?? '').toString().trim();
      final geo = profileData['geo'] is Map ? (profileData['geo'] as Map) : null;
      final geoFormatted = geo?['formatted']?.toString().trim() ?? '';

      final streetPart = [
        if (street1.isNotEmpty) street1,
        if (street2.isNotEmpty) street2,
      ].join(', ');

      final cityState = [
        if (city.isNotEmpty) city,
        if (state.isNotEmpty) state,
      ].join(', ');

      String cityStateZip = zipCode.isNotEmpty
          ? (cityState.isNotEmpty ? '$cityState $zipCode' : zipCode)
          : cityState;

      if (cityStateZip.isEmpty && location.isNotEmpty) {
        cityStateZip = cleanLocation(location);
      }

      if (streetPart.isNotEmpty || cityStateZip.isNotEmpty) {
        final fullParts = [
          if (streetPart.isNotEmpty) streetPart,
          if (cityStateZip.isNotEmpty) cityStateZip,
        ];
        return (
        streetLine: streetPart,
        cityStateZipLine: cityStateZip,
        fullAddress: fullParts.join(', '),
        );
      }

      if (geoFormatted.isNotEmpty) {
        final split = _splitFormattedAddress(geoFormatted);
        return (
        streetLine: split.streetLine,
        cityStateZipLine: split.cityStateZipLine,
        fullAddress: geoFormatted,
        );
      }

      if (location.isNotEmpty) {
        final cleaned = cleanLocation(location);
        return (
        streetLine: '',
        cityStateZipLine: cleaned,
        fullAddress: cleaned,
        );
      }
    }

    // Fallback to letter comment metadata if profile has no address fields yet
    final commentGeo = rawComment['geo'] is Map ? (rawComment['geo'] as Map) : null;
    final commentGeoFormatted = commentGeo?['formatted']?.toString().trim() ?? '';
    if (commentGeoFormatted.isNotEmpty) {
      final split = _splitFormattedAddress(commentGeoFormatted);
      return (
      streetLine: split.streetLine,
      cityStateZipLine: split.cityStateZipLine,
      fullAddress: commentGeoFormatted,
      );
    }

    final rawLoc = entry.location?.trim() ?? '';
    if (rawLoc.isNotEmpty) {
      final cleaned = cleanLocation(rawLoc);
      return (
      streetLine: '',
      cityStateZipLine: cleaned,
      fullAddress: cleaned,
      );
    }

    return (streetLine: '', cityStateZipLine: '', fullAddress: '');
  }

  /// Resolves the center target address into geographic coordinates using
  /// the server-verified Cloud Function endpoint with Firestore geocache caching.
  static Future<Map<String, dynamic>?> _geocodeTarget(String targetAddress) async {
    final cleanAddr = targetAddress.trim();
    if (cleanAddr.isEmpty) return null;
    final targetGeoJson = await geocodeAddress(cleanAddr);
    if (targetGeoJson != null && targetGeoJson.isNotEmpty) {
      final decoded = jsonDecode(targetGeoJson);
      if (decoded is Map && decoded['lat'] != null && decoded['lng'] != null) {
        return {
          'lat': (decoded['lat'] as num).toDouble(),
          'lng': (decoded['lng'] as num).toDouble(),
          'formatted': decoded['formatted']?.toString() ?? cleanAddr,
          'city': decoded['city']?.toString() ?? '',
          'state': decoded['state']?.toString() ?? '',
          'country': decoded['country']?.toString() ?? '',
          'geohash': decoded['geohash']?.toString() ?? '',
        };
      }
    }
    return null;
  }

  static Future<List<Map<String, dynamic>>> _fetchNearestLetters({
    required double lat,
    required double lng,
    required int limit,
    double maxRadiusMiles = 5000.0,
  }) async {
    print('[AddressRadiusLetters] Requesting $limit closest letters from Cloud Function query_nearest_letters...');
    try {
      final payload = {
        'lat': lat,
        'lng': lng,
        'limit': limit,
        'max_radius_miles': maxRadiusMiles,
      };
      final resStr = await fnCall('query_nearest_letters', jsonEncode(payload));
      final decoded = jsonDecode(resStr);
      if (decoded is Map && decoded['letters'] is List) {
        final List list = decoded['letters'];
        final letters = list.map((item) => Map<String, dynamic>.from(item as Map)).toList();
        print('[AddressRadiusLetters] Server returned ${letters.length} candidate letters.');
        return letters;
      }
    } catch (e) {
      print('[AddressRadiusLetters] Server callable query_nearest_letters fallback: $e');
    }
    return _fallbackBoundedLetters(lat, lng, limit, maxRadiusMiles);
  }

  static Future<List<Map<String, dynamic>>> _fallbackBoundedLetters(
      double targetLat,
      double targetLng,
      int limit,
      double maxRadius,
      ) async {
    print('[AddressRadiusLetters] Running fallback bounded letters query over pre-indexed geo data...');
    const col = 'artifacts/bqopd/public/data/comments';
    final commentsRes = await fsQueryMulti(
      col,
      const [
        {'field': 'sourceType', 'op': '==', 'value': 'letter_column'},
        {'field': 'printStatus', 'op': '==', 'value': 'printed'},
      ],
      limit: 480,
    );
    List decodedComments = jsonDecode(commentsRes) as List;
    if (decodedComments.isEmpty) {
      final fallbackRes = await fsQueryMulti(
        col,
        const [
          {'field': 'printStatus', 'op': '==', 'value': 'printed'},
        ],
        limit: 200,
      );
      decodedComments = jsonDecode(fallbackRes) as List;
    }
    final List<Map<String, dynamic>> matchingLetters = [];

    for (final item in decodedComments) {
      final data = Map<String, dynamic>.from(item['data'] as Map);
      data['_id'] = item['id'];
      final isLetter = data['sourceType'] == 'letter_column' ||
          (data['location'] != null && data['location'].toString().trim().isNotEmpty);
      if (!isLetter) continue;

      double? letterLat;
      double? letterLng;
      if (data['geo'] is Map) {
        final geo = data['geo'] as Map;
        if (geo['lat'] != null && geo['lng'] != null) {
          letterLat = (geo['lat'] as num).toDouble();
          letterLng = (geo['lng'] as num).toDouble();
        }
      }

      if (letterLat != null && letterLng != null) {
        final dist = calculateDistanceMiles(targetLat, targetLng, letterLat, letterLng);
        if (dist <= maxRadius) {
          data['_calculatedDistanceMiles'] = double.parse(dist.toStringAsFixed(2));
          matchingLetters.add(data);
        }
      }
    }

    matchingLetters.sort((a, b) {
      final double distA = (a['_calculatedDistanceMiles'] as double?) ?? 0.0;
      final double distB = (b['_calculatedDistanceMiles'] as double?) ?? 0.0;
      return distA.compareTo(distB);
    });
    return matchingLetters.take(limit).toList();
  }

  /// Deduplicates candidate letters so each linked Firestore writer (`author.uid`)
  /// appears at most once, keeping only their shortest letter (`entry.letterText.trim().length`).
  /// Ties in character count break by closer `distance`, then earlier `publishedDate`.
  /// Unlinked writers (`author.uid == null`) are passed through untouched.
  static List<_SelectedRadiusLetter> _deduplicateByWriterShortestLetter(
      List<_SelectedRadiusLetter> candidates,
      ) {
    final Map<String, _SelectedRadiusLetter> shortestByUid = {};
    final List<_SelectedRadiusLetter> unlinked = [];

    for (final candidate in candidates) {
      final uid = candidate.author.uid?.trim();
      if (uid == null || uid.isEmpty) {
        unlinked.add(candidate);
        continue;
      }

      final existing = shortestByUid[uid];
      if (existing == null) {
        shortestByUid[uid] = candidate;
      } else {
        final int candidateLen = candidate.entry.letterText.trim().length;
        final int existingLen = existing.entry.letterText.trim().length;

        if (candidateLen < existingLen) {
          shortestByUid[uid] = candidate;
        } else if (candidateLen == existingLen) {
          if (candidate.distance < existing.distance ||
              (candidate.distance == existing.distance &&
                  candidate.publishedDate.isBefore(existing.publishedDate))) {
            shortestByUid[uid] = candidate;
          }
        }
      }
    }

    return [
      ...shortestByUid.values,
      ...unlinked,
    ];
  }

  /// Calculates estimated height structured around the strict 63-row (49px) baseline grid
  /// using natural aspect ratios for images, 40px body / 30px italic H4 / 40-60px Anton typography,
  /// and 1-row horizontal dividers.
  static double estimateMarkdownHeight(String markdown) {
    const double rowHeight = PublisherLayoutEngine.kRowHeight; // 49.0px
    const double colWidth = PublisherLayoutEngine.kColumnWidth; // 608.0px
    final hrRegex = RegExp(r'^(?:-{3,}|\*{3,}|_{3,})$');
    double totalHeight = 0.0;
    final lines = markdown.split('\n');

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        totalHeight += rowHeight;
        continue;
      }
      if (line.startsWith('{{TEMPLATE')) {
        totalHeight += 25.0 * rowHeight; // ~1225px
      } else if (line.startsWith('{{IMAGE')) {
        double drawHeight = colWidth / 0.625; // Default ~972.8px
        final dimMatch = RegExp(r'(\d+)\s*[xX]\s*(\d+)').firstMatch(line);
        final ratioMatch = RegExp(r'(?:ratio|aspectRatio)=(\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(line);
        if (dimMatch != null) {
          final w = double.tryParse(dimMatch.group(1) ?? '') ?? 0.0;
          final h = double.tryParse(dimMatch.group(2) ?? '') ?? 0.0;
          if (w > 0 && h > 0) {
            drawHeight = colWidth * (h / w);
          }
        } else if (ratioMatch != null) {
          final r = double.tryParse(ratioMatch.group(1) ?? '') ?? 0.0;
          if (r > 0) {
            drawHeight = colWidth / r;
          }
        }
        final int rowsNeeded = math.max(1, (drawHeight / rowHeight).ceil());
        totalHeight += rowsNeeded * rowHeight;
      } else if (line == '{{NO_GAP}}' || line == '[[NO_GAP]]') {
        // Cancels the trailing blank grid row of the preceding text/heading line
        totalHeight -= rowHeight;
      } else if (line == '{{/COMMENT}}' || line == '{{/REPLY}}') {
        // Closing tag takes 0 height
        continue;
      } else if (RegExp(r'^\{\{\s*COMMENT\s*:', caseSensitive: false).hasMatch(line)) {
        // Synthesized 5-row author header + divider
        totalHeight += 5.0 * rowHeight;
      } else if (RegExp(r'^\{\{\s*REPLY\s*:', caseSensitive: false).hasMatch(line)) {
        // Synthesized reply attribution header + divider
        totalHeight += 3.0 * rowHeight;
      } else if (hrRegex.hasMatch(line)) {
        // Horizontal rule occupies 1 exact baseline row
        totalHeight += rowHeight;
      } else if (line.startsWith('#### ')) {
        // 30px Arimo italic: 1 row per line + 1 blank row
        totalHeight += 2.0 * rowHeight;
      } else if (line.startsWith('### ')) {
        // 40px Anton: 1 row per line + 1 blank row
        totalHeight += 2.0 * rowHeight;
      } else if (line.startsWith('## ')) {
        // 46px Anton: 1 row per line + 1 blank row
        totalHeight += 2.0 * rowHeight;
      } else if (line.startsWith('# ')) {
        // 60px Anton: 2 rows per line + 1 blank row
        totalHeight += 3.0 * rowHeight;
      } else {
        // 40px Arimo in 608px column averages ~5.0 words per line
        final words = line.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
        if (words.isNotEmpty) {
          final lineCount = math.max(1, (words.length / 5.0).ceil());
          totalHeight += (lineCount * rowHeight) + rowHeight;
        }
      }
    }
    totalHeight += rowHeight;
    return totalHeight;
  }

  /// Writes the 5-row letter author header block into [buffer] before the letter body:
  /// - Row 1: `### [[<displayName>|user:<uid>|address:<fullMailingAddress>]]` (Anton 40px)
  /// - Row 2: `#### @<username>` (Arimo 30px Italic)
  /// - Row 3: `<streetLine>` (Arimo 40px)
  /// - Row 4: `<cityStateZipLine>` (Arimo 40px)
  /// - Row 5: `---` (horizontal divider rule)
  ///
  /// Returns `true` if a combined wikilink for the writer was embedded in the header.
  static bool _writeAuthorHeaderMarkdown(
      StringBuffer buffer, {
        required String displayName,
        String? username,
        String? uid,
        String? streetLine,
        String? cityStateZipLine,
        String? fullMailingAddress,
      }) {
    final String cleanDisplay = displayName.trim();
    final String cleanUsername = (username ?? '').trim().replaceAll('@', '');
    final String? cleanUid =
    (uid != null && uid.trim().isNotEmpty) ? uid.trim() : null;
    final String cleanStreet = (streetLine ?? '').trim();
    final String cleanCityStateZip = (cityStateZipLine ?? '').trim();
    final String cleanFullAddr = (fullMailingAddress ?? '').trim();

    bool emittedHeaderRow = false;
    bool embeddedEntityLink = false;

    // Row 1: Display Name in Anton 40px (carries the single combined wikilink)
    if (cleanDisplay.isNotEmpty) {
      final tagParts = <String>[cleanDisplay];
      if (cleanUid != null) {
        tagParts.add('user:$cleanUid');
      }
      if (cleanFullAddr.isNotEmpty) {
        tagParts.add('address:$cleanFullAddr');
      }
      final String combinedWikilink = '[[${tagParts.join('|')}]]';
      buffer.writeln('### $combinedWikilink');
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
      embeddedEntityLink = true;
    }

    // Row 2: Username in Arimo 30px Italic
    if (cleanUsername.isNotEmpty) {
      buffer.writeln('#### @$cleanUsername');
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    }

    // Row 3: Street address in Arimo 40px
    if (cleanStreet.isNotEmpty) {
      buffer.writeln(cleanStreet);
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    }

    // Row 4: City, State ZIP (or location rollup) in Arimo 40px
    if (cleanCityStateZip.isNotEmpty) {
      buffer.writeln(cleanCityStateZip);
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    }

    // Row 5: Horizontal divider rule separating header from letter body
    if (emittedHeaderRow) {
      buffer.writeln('---');
      buffer.writeln();
    }

    return embeddedEntityLink;
  }

  /// Cleans standalone location-only wikilinks inside [letterText] so duplicate
  /// address-only entity cards aren't emitted alongside the writer's combined entity card.
  static String _unwrapStandaloneLocationWikilinks(
      String letterText,
      HistoricalLetterEntry entry,
      ) {
    final String rawLoc = entry.location?.trim() ?? '';
    final String cleanedLoc = rawLoc.isNotEmpty ? cleanLocation(rawLoc) : '';
    final Set<String> locationLabelsToUnwrap = {
      if (rawLoc.isNotEmpty) rawLoc.toLowerCase(),
      if (cleanedLoc.isNotEmpty) cleanedLoc.toLowerCase(),
    };

    return letterText.replaceAllMapped(RegExp(r'\[\[(.*?)\]\]'), (m) {
      final content = m.group(1) ?? '';
      final parts = content.split('|');
      final firstLabel = parts.isNotEmpty ? parts[0].trim() : '';
      final hasUser = parts.any((p) => p.trim().startsWith('user:'));
      final hasAddr = parts.any((p) => p.trim().startsWith('address:'));
      if (!hasUser &&
          (hasAddr || locationLabelsToUnwrap.contains(firstLabel.toLowerCase()))) {
        return firstLabel;
      }
      return m.group(0)!;
    });
  }

  /// Builds a Markdown representation of a historical letter, embedding the
  /// natural dimensions or aspect ratio for both the fanzine cover and the page scan,
  /// rendering the publication header across two distinct baseline rows:
  /// - Row 1: `### <Title> (<WholeNumber>)` (Anton 40px)
  /// - Row 2: `<PublishedDate>` (Arimo 40px)
  /// followed by the 5-row letter author header (`displayName`, `@username`,
  /// `street1`, `city, state zipCode`, and `---`) and the letter body text.
  static String buildLetterMarkdown(
      HistoricalLetterEntry entry, {
        Map<String, dynamic>? coverMetadata,
        Map<String, dynamic>? pageMetadata,
        String? resolvedAuthorUid,
        String? resolvedAuthorUsername,
        String? resolvedAuthorDisplayName,
        String? authorStreetLine,
        String? authorCityStateZipLine,
        String? profileMailingAddress,
      }) {
    final buffer = StringBuffer();

    // 1. Cover Image with natural dimensions or aspect ratio
    if (entry.coverImageUrl != null && entry.coverImageUrl!.isNotEmpty) {
      final int? w = (coverMetadata?['width'] as num?)?.toInt();
      final int? h = (coverMetadata?['height'] as num?)?.toInt();
      final num? ratio = coverMetadata?['aspectRatio'] as num?;

      if (w != null && h != null && w > 0 && h > 0) {
        buffer.writeln('{{IMAGE: ${entry.coverImageUrl!} | ${w}x${h}}}');
      } else if (ratio != null && ratio > 0) {
        buffer.writeln('{{IMAGE: ${entry.coverImageUrl!} | ratio=${ratio.toDouble().toStringAsFixed(4)}}}');
      } else {
        buffer.writeln('{{IMAGE: ${entry.coverImageUrl!} | ratio=0.625}}');
      }
      buffer.writeln();
    }

    // 2. Row 1: Publication Title with only the whole number in parentheses (H3 -> Anton 40px)
    buffer.writeln('### ${entry.formattedTitleWithWholeNumber}');
    buffer.writeln('{{NO_GAP}}');

    // 3. Row 2: Published Date as a separate paragraph row (Arimo 40px)
    if (entry.publishedDate != null && entry.publishedDate!.isNotEmpty) {
      buffer.writeln(entry.publishedDate!);
      buffer.writeln('{{NO_GAP}}');
    }

    // 4. Letter Page Scan Image with natural dimensions or aspect ratio
    if (entry.pageImageUrl != null && entry.pageImageUrl!.isNotEmpty) {
      final int? w = (pageMetadata?['width'] as num?)?.toInt();
      final int? h = (pageMetadata?['height'] as num?)?.toInt();
      final num? ratio = pageMetadata?['aspectRatio'] as num?;

      if (w != null && h != null && w > 0 && h > 0) {
        buffer.writeln('{{IMAGE: ${entry.pageImageUrl!} | ${w}x${h}}}');
      } else if (ratio != null && ratio > 0) {
        buffer.writeln('{{IMAGE: ${entry.pageImageUrl!} | ratio=${ratio.toDouble().toStringAsFixed(4)}}}');
      } else {
        buffer.writeln('{{IMAGE: ${entry.pageImageUrl!} | ratio=0.625}}');
      }
      buffer.writeln();
    }

    final String bodyText = _unwrapStandaloneLocationWikilinks(
      entry.letterText,
      entry,
    );

    if (entry.commentId.trim().isNotEmpty) {
      buffer.writeln(
        CommentMarkupParser.formatBlock(
          commentId: entry.commentId.trim(),
          body: bodyText,
        ),
      );
      return buffer.toString();
    }

    // Fallback for synthetic entries without a commentId
    final String rawAuthorName = entry.authorName?.trim() ?? '';
    final String effectiveAuthorName = (resolvedAuthorDisplayName != null &&
        resolvedAuthorDisplayName.trim().isNotEmpty)
        ? resolvedAuthorDisplayName.trim()
        : rawAuthorName;
    final String effectiveUsername = (resolvedAuthorUsername != null &&
        resolvedAuthorUsername.trim().isNotEmpty)
        ? resolvedAuthorUsername.trim()
        : (entry.authorHandle?.trim() ?? '');
    final String mailingAddress = (profileMailingAddress ?? '').trim();

    String effectiveStreet = (authorStreetLine ?? '').trim();
    String effectiveCityStateZip = (authorCityStateZipLine ?? '').trim();
    if (effectiveStreet.isEmpty &&
        effectiveCityStateZip.isEmpty &&
        mailingAddress.isNotEmpty) {
      final split = _splitFormattedAddress(mailingAddress);
      effectiveStreet = split.streetLine;
      effectiveCityStateZip = split.cityStateZipLine;
    }

    final bool embeddedInHeader = _writeAuthorHeaderMarkdown(
      buffer,
      displayName: effectiveAuthorName,
      username: effectiveUsername,
      uid: resolvedAuthorUid,
      streetLine: effectiveStreet,
      cityStateZipLine: effectiveCityStateZip,
      fullMailingAddress: mailingAddress,
    );

    buffer.writeln(bodyText);
    buffer.writeln();

    // If the letter had no displayName but did have a mailing address, emit a single
    // address entity tag so it still appears on the Entities map.
    if (!embeddedInHeader && mailingAddress.isNotEmpty) {
      buffer.writeln('**[[$mailingAddress|address:$mailingAddress]]**');
      buffer.writeln();
    }

    buffer.writeln('---');
    return buffer.toString();
  }

  /// Builds a paired `{{COMMENT: id}} ... {{/COMMENT}}` or `{{REPLY: id | to=parentId}} ... {{/REPLY}}`
  /// block for a letter inside grouped Fanzine -> Page Scan containers (falling back to
  /// inline header markdown only if `entry.commentId` is empty).
  static String _buildLetterBodyOnlyMarkdown(
      HistoricalLetterEntry entry, {
        String? replyToCommentId,
        String? resolvedAuthorUid,
        String? resolvedAuthorUsername,
        String? resolvedAuthorDisplayName,
        String? authorStreetLine,
        String? authorCityStateZipLine,
        String? profileMailingAddress,
      }) {
    final String bodyText = _unwrapStandaloneLocationWikilinks(
      entry.letterText,
      entry,
    );

    final String cleanCommentId = entry.commentId.trim();
    final String cleanReplyTo = (replyToCommentId ?? '').trim();
    if (cleanCommentId.isNotEmpty) {
      return CommentMarkupParser.formatBlock(
        commentId: cleanCommentId,
        body: bodyText,
        isReply: cleanReplyTo.isNotEmpty,
        replyToCommentId: cleanReplyTo.isNotEmpty ? cleanReplyTo : null,
      );
    }

    final buffer = StringBuffer();
    final String rawAuthorName = entry.authorName?.trim() ?? '';
    final String effectiveAuthorName = (resolvedAuthorDisplayName != null &&
        resolvedAuthorDisplayName.trim().isNotEmpty)
        ? resolvedAuthorDisplayName.trim()
        : rawAuthorName;
    final String effectiveUsername = (resolvedAuthorUsername != null &&
        resolvedAuthorUsername.trim().isNotEmpty)
        ? resolvedAuthorUsername.trim()
        : (entry.authorHandle?.trim() ?? '');
    final String mailingAddress = (profileMailingAddress ?? '').trim();

    String effectiveStreet = (authorStreetLine ?? '').trim();
    String effectiveCityStateZip = (authorCityStateZipLine ?? '').trim();
    if (effectiveStreet.isEmpty &&
        effectiveCityStateZip.isEmpty &&
        mailingAddress.isNotEmpty) {
      final split = _splitFormattedAddress(mailingAddress);
      effectiveStreet = split.streetLine;
      effectiveCityStateZip = split.cityStateZipLine;
    }

    final bool embeddedInHeader = _writeAuthorHeaderMarkdown(
      buffer,
      displayName: effectiveAuthorName,
      username: effectiveUsername,
      uid: resolvedAuthorUid,
      streetLine: effectiveStreet,
      cityStateZipLine: effectiveCityStateZip,
      fullMailingAddress: mailingAddress,
    );

    buffer.writeln(bodyText);
    buffer.writeln();

    if (!embeddedInHeader && mailingAddress.isNotEmpty) {
      buffer.writeln('**[[$mailingAddress|address:$mailingAddress]]**');
      buffer.writeln();
    }

    buffer.writeln('---');
    return buffer.toString().trim();
  }

  static String _formatImageTag(
      String url,
      Map<String, dynamic>? meta, {
        String fallbackRatio = '0.625',
      }) {
    final int? w = (meta?['width'] as num?)?.toInt();
    final int? h = (meta?['height'] as num?)?.toInt();
    final num? ratio = meta?['aspectRatio'] as num?;

    if (w != null && h != null && w > 0 && h > 0) {
      return '{{IMAGE: $url | ${w}x${h}}}';
    }
    if (ratio != null && ratio > 0) {
      return '{{IMAGE: $url | ratio=${ratio.toDouble().toStringAsFixed(4)}}}';
    }
    return '{{IMAGE: $url | ratio=$fallbackRatio}}';
  }

  /// Groups selected letters into Fanzine -> Page Scan -> Letter containers,
  /// emitting each fanzine cover once, each page scan image once, each letter's
  /// 5-row author header, and `---` at the end of every letter.
  static String _buildGroupedFolioMarkdown(
      List<_SelectedRadiusLetter> letters, {
        Map<String, Map<String, dynamic>>? coverMetadataCache,
        Map<String, Map<String, dynamic>>? imageMetadataCache,
      }) {
    if (letters.isEmpty) return '';

    final Map<String, List<_SelectedRadiusLetter>> byFanzine = {};
    for (final item in letters) {
      final fzKey = item.entry.fanzineId.trim().isNotEmpty
          ? item.entry.fanzineId.trim()
          : '${item.entry.fanzineTitle.trim()}|${item.entry.publishedDate ?? ''}';
      byFanzine.putIfAbsent(fzKey, () => []).add(item);
    }

    final List<_FanzineLetterGroup> fanzineGroups = [];
    byFanzine.forEach((fzKey, fzLetters) {
      final Map<String, List<_SelectedRadiusLetter>> byScan = {};
      for (final item in fzLetters) {
        final e = item.entry;
        final scanKey = (e.imageId != null && e.imageId!.trim().isNotEmpty)
            ? e.imageId!.trim()
            : ((e.pageImageUrl != null && e.pageImageUrl!.trim().isNotEmpty)
            ? e.pageImageUrl!.trim()
            : 'scan_${e.commentId}');
        byScan.putIfAbsent(scanKey, () => []).add(item);
      }

      final List<_PageScanLetterGroup> scanGroups = [];
      byScan.forEach((scanKey, scanLetters) {
        scanLetters.sort((a, b) {
          final pA = a.entry.pageNumber ?? 0;
          final pB = b.entry.pageNumber ?? 0;
          if (pA != pB) return pA.compareTo(pB);
          return a.distance.compareTo(b.distance);
        });
        final first = scanLetters.first;
        final pageMeta = (first.entry.imageId != null && imageMetadataCache != null)
            ? imageMetadataCache[first.entry.imageId]
            : null;
        scanGroups.add(_PageScanLetterGroup(
          scanKey: scanKey,
          pageImageUrl: first.entry.pageImageUrl,
          pageMetadata: pageMeta,
          pageNumber: first.entry.pageNumber ?? 0,
          letters: scanLetters,
        ));
      });

      scanGroups.sort((a, b) {
        if (a.pageNumber != b.pageNumber) {
          return a.pageNumber.compareTo(b.pageNumber);
        }
        return a.minDistance.compareTo(b.minDistance);
      });

      final rep = fzLetters.first.entry;
      DateTime earliestDate = fzLetters.first.publishedDate;
      for (final l in fzLetters) {
        if (l.publishedDate.isBefore(earliestDate)) {
          earliestDate = l.publishedDate;
        }
      }

      final coverMeta =
      (rep.fanzineId.isNotEmpty && coverMetadataCache != null)
          ? coverMetadataCache[rep.fanzineId]
          : null;

      fanzineGroups.add(_FanzineLetterGroup(
        fanzineKey: fzKey,
        representativeEntry: rep,
        coverMetadata: coverMeta,
        publishedDate: earliestDate,
        scanGroups: scanGroups,
      ));
    });

    fanzineGroups.sort((a, b) {
      final dComp = a.publishedDate.compareTo(b.publishedDate);
      if (dComp != 0) return dComp;

      final titleA = a.representativeEntry.fanzineTitle.trim().toLowerCase();
      final titleB = b.representativeEntry.fanzineTitle.trim().toLowerCase();
      final tComp = titleA.compareTo(titleB);
      if (tComp != 0) return tComp;

      final numA = int.tryParse(a.representativeEntry.wholeNumber?.trim() ?? '');
      final numB = int.tryParse(b.representativeEntry.wholeNumber?.trim() ?? '');
      if (numA != null && numB != null && numA != numB) {
        return numA.compareTo(numB);
      }

      return a.minDistance.compareTo(b.minDistance);
    });

    final buffer = StringBuffer();
    for (final fzGroup in fanzineGroups) {
      final rep = fzGroup.representativeEntry;

      if (rep.coverImageUrl != null && rep.coverImageUrl!.isNotEmpty) {
        buffer.writeln(_formatImageTag(rep.coverImageUrl!, fzGroup.coverMetadata));
        buffer.writeln();
      }

      buffer.writeln('### ${rep.formattedTitleWithWholeNumber}');
      buffer.writeln('{{NO_GAP}}');

      if (rep.publishedDate != null && rep.publishedDate!.isNotEmpty) {
        buffer.writeln(rep.publishedDate!);
        buffer.writeln('{{NO_GAP}}');
      }

      for (final scanGroup in fzGroup.scanGroups) {
        if (scanGroup.pageImageUrl != null && scanGroup.pageImageUrl!.isNotEmpty) {
          buffer.writeln(_formatImageTag(scanGroup.pageImageUrl!, scanGroup.pageMetadata));
          buffer.writeln();
        }

        final orderedScanLetters = orderScanLettersWithReplies(scanGroup.letters);
        for (final item in orderedScanLetters) {
          final replyToId = (item.raw['replyToCommentId'] ?? '').toString().trim();
          final letterBody = _buildLetterBodyOnlyMarkdown(
            item.entry,
            replyToCommentId: replyToId.isNotEmpty ? replyToId : null,
            resolvedAuthorUid: item.author.uid,
            resolvedAuthorUsername: item.author.username,
            resolvedAuthorDisplayName: item.author.displayName,
            authorStreetLine: item.author.streetLine,
            authorCityStateZipLine: item.author.cityStateZipLine,
            profileMailingAddress: item.author.fullMailingAddress,
          );
          buffer.writeln(letterBody);
          buffer.writeln();
        }
      }
    }

    return buffer.toString().trim();
  }

  /// Orders letters within a single page scan so any 2-level reply (`replyToCommentId`)
  /// appears immediately after its parent root comment.
  static List<_SelectedRadiusLetter> orderScanLettersWithReplies(
    List<_SelectedRadiusLetter> scanLetters,
  ) {
    final byId = <String, _SelectedRadiusLetter>{};
    final repliesByParent = <String, List<_SelectedRadiusLetter>>{};
    final roots = <_SelectedRadiusLetter>[];
    final orphanReplies = <_SelectedRadiusLetter>[];

    for (final item in scanLetters) {
      final id = item.entry.commentId.trim();
      if (id.isNotEmpty) {
        byId[id] = item;
      }
    }

    for (final item in scanLetters) {
      final parentId = (item.raw['replyToCommentId'] ?? '').toString().trim();
      if (parentId.isNotEmpty && byId.containsKey(parentId)) {
        repliesByParent.putIfAbsent(parentId, () => []).add(item);
      } else if (parentId.isNotEmpty) {
        orphanReplies.add(item);
      } else {
        roots.add(item);
      }
    }

    final ordered = <_SelectedRadiusLetter>[];
    for (final root in roots) {
      ordered.add(root);
      final children = repliesByParent[root.entry.commentId.trim()];
      if (children != null) {
        ordered.addAll(children);
      }
    }
    ordered.addAll(orphanReplies);
    return ordered;
  }

  /// Builds a [CommentMarkupMetadata] map for [letters] so [PublisherLayoutEngine]
  /// and [TextHtmlRenderer] synthesize 5-row headers and italicized replies.
  static Map<String, CommentMarkupMetadata> _buildCommentMetadataForLetters(
    List<_SelectedRadiusLetter> letters,
  ) {
    final map = <String, CommentMarkupMetadata>{};
    for (final item in letters) {
      final cid = item.entry.commentId.trim();
      if (cid.isEmpty) continue;
      final replyTo = (item.raw['replyToCommentId'] ?? '').toString().trim();
      final displayName = item.author.displayName.isNotEmpty
          ? item.author.displayName
          : (item.entry.authorName?.trim() ?? '');
      final username = (item.author.username ?? '').trim().isNotEmpty
          ? item.author.username!.trim()
          : (item.entry.authorHandle?.trim() ?? '');
      final mailingAddress = item.author.fullMailingAddress.trim();
      String street = item.author.streetLine.trim();
      String cityStateZip = item.author.cityStateZipLine.trim();
      if (street.isEmpty && cityStateZip.isEmpty && mailingAddress.isNotEmpty) {
        final split = _splitFormattedAddress(mailingAddress);
        street = split.streetLine;
        cityStateZip = split.cityStateZipLine;
      }

      map[cid] = CommentMarkupMetadata(
        commentId: cid,
        displayName: displayName,
        username: username,
        authorUid: item.author.uid,
        location: mailingAddress.isNotEmpty
            ? mailingAddress
            : item.entry.location,
        streetLine: street,
        cityStateZipLine: cityStateZip,
        historicalDate: item.entry.publishedDate,
        replyToCommentId: replyTo.isNotEmpty ? replyTo : null,
        genesisImageId: item.raw['genesisImageId']?.toString(),
        printStatus: item.raw['printStatus']?.toString() ?? 'printed',
        canonicalText: item.entry.letterText,
      );
    }
    return map;
  }

  /// Ensures any selected letter that is a 2-level reply (`replyToCommentId != null`)
  /// has its parent root comment included directly above it in the assembled folio.
  static Future<List<_SelectedRadiusLetter>> _ensureReplyParentsIncluded(
    List<_SelectedRadiusLetter> letters, {
    Map<String, Map<String, dynamic>>? imageMetadataCache,
    Map<String, Map<String, dynamic>>? coverMetadataCache,
  }) async {
    final existingIds = letters
        .map((l) => l.entry.commentId.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final missingParentIds = <String>[];
    final childByParent = <String, _SelectedRadiusLetter>{};

    for (final item in letters) {
      final parentId = (item.raw['replyToCommentId'] ?? '').toString().trim();
      if (parentId.isNotEmpty && !existingIds.contains(parentId)) {
        if (!missingParentIds.contains(parentId)) {
          missingParentIds.add(parentId);
          childByParent[parentId] = item;
        }
      }
    }
    if (missingParentIds.isEmpty) return letters;

    final fetchedRaw = <Map<String, dynamic>>[];
    final fetchedDistances = <double>[];
    for (final pid in missingParentIds) {
      try {
        final res = await fsGetDoc('artifacts/bqopd/public/data/comments/$pid');
        final decoded = jsonDecode(res);
        if (decoded is Map &&
            decoded['exists'] == true &&
            decoded['data'] is Map) {
          final data = Map<String, dynamic>.from(
            restoreTimestamps(decoded['data']) as Map,
          );
          data['_id'] = pid;
          final childDist = childByParent[pid]?.distance ?? 0.0;
          data['_calculatedDistanceMiles'] = childDist;
          fetchedRaw.add(data);
          fetchedDistances.add(childDist);
        }
      } catch (_) {}
    }

    if (fetchedRaw.isEmpty) return letters;

    final parentEntries = await _resolveLetterEntriesBatch(
      fetchedRaw,
      imageMetadataCache: imageMetadataCache,
      coverMetadataCache: coverMetadataCache,
    );
    final parentAuthors =
        await _resolveAuthorIdentitiesBatch(parentEntries, fetchedRaw);

    final parentsById = <String, _SelectedRadiusLetter>{};
    for (int i = 0; i < parentEntries.length; i++) {
      final entry = parentEntries[i];
      final raw = fetchedRaw[i];
      final author = parentAuthors[i];
      final coverMeta = (entry.fanzineId.isNotEmpty && coverMetadataCache != null)
          ? coverMetadataCache[entry.fanzineId]
          : null;
      final pageMeta = (entry.imageId != null && imageMetadataCache != null)
          ? imageMetadataCache[entry.imageId]
          : null;
      final letterMd = buildLetterMarkdown(
        entry,
        coverMetadata: coverMeta,
        pageMetadata: pageMeta,
        resolvedAuthorUid: author.uid,
        resolvedAuthorUsername: author.username,
        resolvedAuthorDisplayName: author.displayName,
        authorStreetLine: author.streetLine,
        authorCityStateZipLine: author.cityStateZipLine,
        profileMailingAddress: author.fullMailingAddress,
      );
      final pubDate = parseHistoricalDate(
        (entry.publishedDate != null && entry.publishedDate!.trim().isNotEmpty)
            ? entry.publishedDate!.trim()
            : raw['historicalDate'],
      );
      parentsById[entry.commentId.trim()] = _SelectedRadiusLetter(
        entry: entry,
        raw: raw,
        author: author,
        markdown: letterMd,
        distance: fetchedDistances[i],
        publishedDate: pubDate,
        estimatedHeight: estimateMarkdownHeight(letterMd),
      );
    }

    final result = <_SelectedRadiusLetter>[];
    final insertedParents = <String>{};
    for (final item in letters) {
      final parentId = (item.raw['replyToCommentId'] ?? '').toString().trim();
      if (parentId.isNotEmpty &&
          !existingIds.contains(parentId) &&
          parentsById.containsKey(parentId) &&
          !insertedParents.contains(parentId)) {
        result.add(parentsById[parentId]!);
        insertedParents.add(parentId);
      }
      result.add(item);
    }
    return result;
  }

  /// Assembles a unified [FolioManuscript] (`rawMarkdown` using `{{img01}}`, `{{img02}}`
  /// shorthand asset tags + `assets` map of [FolioManuscriptAsset] with natural dimensions
  /// and captions) from the selected letters grouped by Fanzine -> Page Scan -> Letter.
  static FolioManuscript _buildGroupedFolioManuscript(
    List<_SelectedRadiusLetter> letters, {
    Map<String, Map<String, dynamic>>? coverMetadataCache,
    Map<String, Map<String, dynamic>>? imageMetadataCache,
    int? targetMaxPages,
    List<String> recycledManuscriptImageIds = const [],
  }) {
    final String expandedMarkdown = _buildGroupedFolioMarkdown(
      letters,
      coverMetadataCache: coverMetadataCache,
      imageMetadataCache: imageMetadataCache,
    );
    return extractManuscriptAssetsFromMarkdown(
      expandedMarkdown,
      targetMaxPages: targetMaxPages,
      recycledManuscriptImageIds: recycledManuscriptImageIds,
    );
  }

  /// Extracts inline `{{IMAGE: <url> | <dims>}}` declarations from assembled Markdown
  /// into a shared `assets` map (`img01`, `img02`, ...) and rewrites the Markdown
  /// to use clean `{{img01}}`, `{{img02}}` tags so curators can read and edit the
  /// Folio manuscript comfortably in `ManuscriptEditorPanel`.
  ///
  /// Calling [FolioManuscript.expandAssetTags] on the returned manuscript reproduces
  /// the exact `{{IMAGE: <url> | <dims>}}` directives expected by [PublisherLayoutEngine].
  static FolioManuscript extractManuscriptAssetsFromMarkdown(
    String markdownWithInlineImages, {
    String templateId = 'basic_text',
    int? targetMaxPages = 24,
    List<String> recycledManuscriptImageIds = const [],
  }) {
    if (markdownWithInlineImages.isEmpty) {
      return FolioManuscript(
        rawMarkdown: '',
        assets: const {},
        templateId: templateId,
        targetMaxPages: targetMaxPages,
        updatedAt: DateTime.now(),
        recycledManuscriptImageIds: recycledManuscriptImageIds,
      );
    }

    final Map<String, FolioManuscriptAsset> assets = {};
    final Map<String, String> keyByUrlAndDims = {};
    int nextAssetIndex = 1;

    final imageTagRegex = RegExp(
      r'\{\{IMAGE:\s*([^|}]+?)(?:\s*\|\s*([^}]*?))?\s*\}\}',
      caseSensitive: false,
    );

    final String rewrittenMarkdown =
        markdownWithInlineImages.replaceAllMapped(imageTagRegex, (match) {
      final String url = (match.group(1) ?? '').trim();
      if (url.isEmpty) return match.group(0)!;
      final String rawParams = (match.group(2) ?? '').trim();

      int? width;
      int? height;
      double? aspectRatio;

      final dimMatch = RegExp(r'(\d+)\s*[xX]\s*(\d+)').firstMatch(rawParams);
      if (dimMatch != null) {
        width = int.tryParse(dimMatch.group(1) ?? '');
        height = int.tryParse(dimMatch.group(2) ?? '');
      }
      final rMatch = RegExp(
        r'(?:ratio|aspectRatio)=(\d+(?:\.\d+)?)',
        caseSensitive: false,
      ).firstMatch(rawParams);
      if (rMatch != null) {
        aspectRatio = double.tryParse(rMatch.group(1) ?? '');
      }
      if (aspectRatio == null &&
          width != null &&
          height != null &&
          width > 0 &&
          height > 0) {
        aspectRatio = width / height;
      }

      final String dedupeSignature =
          '$url|${width ?? ''}|${height ?? ''}|${aspectRatio?.toStringAsFixed(4) ?? ''}';
      String? assetKey = keyByUrlAndDims[dedupeSignature];
      if (assetKey == null) {
        assetKey = 'img${nextAssetIndex.toString().padLeft(2, '0')}';
        nextAssetIndex++;
        keyByUrlAndDims[dedupeSignature] = assetKey;
        assets[assetKey] = FolioManuscriptAsset(
          key: assetKey,
          url: url,
          width: width,
          height: height,
          aspectRatio: aspectRatio,
        );
      }

      return '{{$assetKey}}';
    });

    return FolioManuscript(
      rawMarkdown: rewrittenMarkdown,
      assets: assets,
      templateId: templateId,
      targetMaxPages: targetMaxPages,
      updatedAt: DateTime.now(),
      recycledManuscriptImageIds: recycledManuscriptImageIds,
    );
  }

  /// Evaluates exact canvas page count for a set of letters by testing the grouped
  /// layout in its final chronological publication sequence using pure-Dart PublisherLayoutEngine.
  static Future<int> _testRenderPageCount(
      List<_SelectedRadiusLetter> letters, {
        Map<String, Map<String, dynamic>>? coverMetadataCache,
        Map<String, Map<String, dynamic>>? imageMetadataCache,
      }) async {
    if (letters.isEmpty) return 0;
    final testManuscript = _buildGroupedFolioManuscript(
      letters,
      coverMetadataCache: coverMetadataCache,
      imageMetadataCache: imageMetadataCache,
    );
    final testMarkdown = testManuscript.expandAssetTags();
    if (testMarkdown.isEmpty) return 0;
    try {
      final commentMetadata = _buildCommentMetadataForLetters(letters);
      return PublisherLayoutEngine.compileToDisplayList(
        fanzineId: '',
        rawMarkdown: testMarkdown,
        includeHtml: false,
        commentMetadata: commentMetadata,
      ).pageCount;
    } catch (e) {
      print('[_testRenderPageCount PublisherLayoutEngine Error] $e');
      try {
        return await measurePublisherPages(testMarkdown);
      } catch (_) {
        return 0;
      }
    }
  }

  /// Resolves real Firestore profiles and their structured mailing addresses in batch
  /// for candidate letters by checking embedded wikilink UIDs, explicit `profileId`,
  /// verified `userId` (managed profiles), explicit handles (`usernames/{handle}` /
  /// `shortcodes/{HANDLE}`), name lookups, and finally `authorUid` (guarded on
  /// curated `letter_column` entries so the data-entry curator is never substituted
  /// for a managed or unlinked historical letter writer).
  static Future<List<_ResolvedAuthorIdentity>> _resolveAuthorIdentitiesBatch(
      List<HistoricalLetterEntry> entries,
      List<Map<String, dynamic>> rawComments,
      ) async {
    final Set<String> uidsToFetch = {};
    final Set<String> handlesToFetch = {};
    final List<String?> embeddedUids = List<String?>.filled(entries.length, null);

    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final raw = rawComments[i];

      // Check if comment text already contains an embedded `[[...|user:<uid>]]` link
      final embeddedMatch =
      RegExp(r'\[\[[^|\]]+\|user:([^|\]]+)').firstMatch(entry.letterText);
      if (embeddedMatch != null) {
        final embUid = embeddedMatch.group(1)?.trim() ?? '';
        if (embUid.isNotEmpty) {
          embeddedUids[i] = embUid;
          uidsToFetch.add(embUid);
        }
      }

      for (final uidKey in ['profileId', 'userId', 'authorUid']) {
        final candidateUid = raw[uidKey]?.toString().trim() ?? '';
        if (candidateUid.isNotEmpty &&
            candidateUid != 'system' &&
            !candidateUid.startsWith('archival_')) {
          uidsToFetch.add(candidateUid);
        }
      }

      final rawHandle = (entry.authorHandle ??
          raw['authorHandle'] ??
          raw['handle'] ??
          '')
          .toString()
          .trim()
          .replaceAll('@', '');
      if (rawHandle.isNotEmpty) {
        handlesToFetch.addAll(_handleCandidatesForName(rawHandle));
      }

      final authorName = (entry.authorName ??
          raw['authorName'] ??
          raw['author'] ??
          '')
          .toString()
          .trim();
      if (authorName.isNotEmpty) {
        handlesToFetch.addAll(_handleCandidatesForName(authorName));
      }
    }

    final Map<String, Map<String, dynamic>> profilesByUid = {};
    final Map<String, Map<String, dynamic>> usernameDocs = {};
    final Map<String, String> uidByShortcode = {};

    final List<Future<void>> initialFetches = [];
    for (final uid in uidsToFetch) {
      initialFetches.add(
        fsGetDoc('profiles/$uid').then((res) {
          try {
            final doc = jsonDecode(res);
            if (doc['exists'] == true && doc['data'] is Map) {
              profilesByUid[uid] = Map<String, dynamic>.from(doc['data'] as Map);
            }
          } catch (_) {}
        }).catchError((_) {}),
      );
    }
    for (final handle in handlesToFetch) {
      initialFetches.add(
        fsGetDoc('usernames/$handle').then((res) {
          try {
            final doc = jsonDecode(res);
            if (doc['exists'] == true && doc['data'] is Map) {
              usernameDocs[handle] = Map<String, dynamic>.from(doc['data'] as Map);
            }
          } catch (_) {}
        }).catchError((_) {}),
      );
      initialFetches.add(
        fsGetDoc('shortcodes/${handle.toUpperCase()}').then((res) {
          try {
            final doc = jsonDecode(res);
            if (doc['exists'] == true && doc['data'] is Map) {
              final data = doc['data'] as Map;
              if (data['type'] == 'user' && data['contentId'] != null) {
                final cid = data['contentId'].toString().trim();
                if (cid.isNotEmpty) {
                  uidByShortcode[handle] = cid;
                }
              }
            }
          } catch (_) {}
        }).catchError((_) {}),
      );
    }
    if (initialFetches.isNotEmpty) {
      await Future.wait(initialFetches);
    }

    // Follow any alias redirects in `usernames`
    final Set<String> redirectHandles = {};
    for (final uDoc in usernameDocs.values) {
      if (uDoc['isAlias'] == true && uDoc['redirect'] != null) {
        final target = uDoc['redirect'].toString().trim().toLowerCase();
        if (target.isNotEmpty && !usernameDocs.containsKey(target)) {
          redirectHandles.add(target);
        }
      }
    }
    if (redirectHandles.isNotEmpty) {
      await Future.wait(
        redirectHandles.map((handle) => fsGetDoc('usernames/$handle').then((res) {
          try {
            final doc = jsonDecode(res);
            if (doc['exists'] == true && doc['data'] is Map) {
              usernameDocs[handle] =
              Map<String, dynamic>.from(doc['data'] as Map);
            }
          } catch (_) {}
        }).catchError((_) {})),
      );
    }

    // Fetch missing profiles discovered via `usernames` or `shortcodes` lookups
    final Set<String> additionalUids = {};
    for (final uDoc in usernameDocs.values) {
      final uid = uDoc['uid']?.toString().trim() ?? '';
      if (uid.isNotEmpty && !profilesByUid.containsKey(uid)) {
        additionalUids.add(uid);
      }
    }
    for (final uid in uidByShortcode.values) {
      if (uid.isNotEmpty && !profilesByUid.containsKey(uid)) {
        additionalUids.add(uid);
      }
    }
    if (additionalUids.isNotEmpty) {
      await Future.wait(
        additionalUids.map((uid) => fsGetDoc('profiles/$uid').then((res) {
          try {
            final doc = jsonDecode(res);
            if (doc['exists'] == true && doc['data'] is Map) {
              profilesByUid[uid] =
              Map<String, dynamic>.from(doc['data'] as Map);
            }
          } catch (_) {}
        }).catchError((_) {})),
      );
    }

    String? lookupUidByHandle(String rawHandle) {
      for (final h in _handleCandidatesForName(rawHandle)) {
        Map<String, dynamic>? doc = usernameDocs[h];
        if (doc != null && doc['isAlias'] == true && doc['redirect'] != null) {
          final redir = doc['redirect'].toString().trim().toLowerCase();
          doc = usernameDocs[redir] ?? doc;
        }
        final uid = doc?['uid']?.toString().trim() ?? '';
        if (uid.isNotEmpty) return uid;

        final scUid = uidByShortcode[h];
        if (scUid != null && scUid.isNotEmpty) return scUid;
      }
      return null;
    }

    // Check if any candidate authors remain unresolved; if so, load managed profiles
    // once so we can match case-insensitively by displayName, username, or first+last name.
    bool hasUnresolvedAuthors = false;
    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final raw = rawComments[i];
      final authorName = (entry.authorName ?? raw['authorName'] ?? '').toString().trim();
      final rawHandle = (entry.authorHandle ?? raw['authorHandle'] ?? '').toString().trim();
      final embUid = embeddedUids[i];
      final rawUid = raw['userId']?.toString().trim() ?? '';
      final hasResolvedUserId = rawUid.isNotEmpty &&
          rawUid != 'system' &&
          !rawUid.startsWith('archival_') &&
          profilesByUid.containsKey(rawUid);
      if (embUid == null &&
          !hasResolvedUserId &&
          (rawHandle.isEmpty || lookupUidByHandle(rawHandle) == null) &&
          (authorName.isEmpty || lookupUidByHandle(authorName) == null)) {
        hasUnresolvedAuthors = true;
        break;
      }
    }

    final Map<String, String> uidByNormalizedDisplayName = {};
    if (hasUnresolvedAuthors) {
      try {
        final managedRes = await fsQuery(
          'profiles',
          'isManaged',
          '==',
          'true',
          '',
        );
        final List decodedManaged = jsonDecode(managedRes);
        for (final item in decodedManaged) {
          final id = item['id']?.toString().trim() ?? '';
          if (id.isEmpty || item['data'] is! Map) continue;
          final data = Map<String, dynamic>.from(item['data'] as Map);
          profilesByUid[id] ??= data;

          final dName = (data['displayName'] ?? '').toString().trim().toLowerCase();
          if (dName.isNotEmpty) {
            uidByNormalizedDisplayName[dName] = id;
          }
          final first = (data['firstName'] ?? '').toString().trim().toLowerCase();
          final last = (data['lastName'] ?? '').toString().trim().toLowerCase();
          if (first.isNotEmpty && last.isNotEmpty) {
            uidByNormalizedDisplayName['$first $last'] = id;
          }
          final uName = (data['username'] ?? '').toString().trim();
          if (uName.isNotEmpty) {
            for (final c in _handleCandidatesForName(uName)) {
              uidByShortcode.putIfAbsent(c, () => id);
            }
          }
        }
      } catch (_) {}
    }

    final List<_ResolvedAuthorIdentity> results = [];
    for (int i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final raw = rawComments[i];
      final String authorName = (entry.authorName ??
          raw['authorName'] ??
          raw['author'] ??
          '')
          .toString()
          .trim();
      final String rawHandle = (entry.authorHandle ??
          raw['authorHandle'] ??
          raw['handle'] ??
          '')
          .toString()
          .trim()
          .replaceAll('@', '');
      final String explicitProfileId =
      (raw['profileId'] ?? '').toString().trim();
      final String submitterAuthorUid =
      (raw['authorUid'] ?? '').toString().trim();
      final String rawUid = raw['userId']?.toString().trim() ?? '';
      final String? embUid = embeddedUids[i];

      String? matchedUid;

      // 1. Embedded `[[...|user:<uid>]]` inside comment text
      if (embUid != null && embUid.isNotEmpty) {
        matchedUid = embUid;
      }

      // 2. Explicit `profileId` field on comment
      if (matchedUid == null &&
          explicitProfileId.isNotEmpty &&
          profilesByUid.containsKey(explicitProfileId)) {
        matchedUid = explicitProfileId;
      }

      // 3. Verified `userId` on the comment (holds the managed profile UID
      //    saved by the curator letter transcriber)
      if (matchedUid == null &&
          rawUid.isNotEmpty &&
          rawUid != 'system' &&
          !rawUid.startsWith('archival_') &&
          profilesByUid.containsKey(rawUid)) {
        final p = profilesByUid[rawUid]!;
        final pDisplay =
        (p['displayName'] ?? '').toString().trim().toLowerCase();
        final pUser = (p['username'] ?? '').toString().trim().toLowerCase();
        final bool isManaged = p['isManaged'] == true;
        final String authorLower = authorName.toLowerCase();
        final authorCands = _handleCandidatesForName(authorName);
        final handleCands = _handleCandidatesForName(rawHandle);

        if (authorName.isEmpty ||
            isManaged ||
            pDisplay == authorLower ||
            authorCands.contains(pUser) ||
            (rawHandle.isNotEmpty && handleCands.contains(pUser))) {
          matchedUid = rawUid;
        }
      }

      // 4. Explicit handle on the letter entry
      if (matchedUid == null && rawHandle.isNotEmpty) {
        matchedUid = lookupUidByHandle(rawHandle);
      }

      // 5. Name-based handle, shortcode, or displayName lookup against `usernames` / `profiles`
      if (matchedUid == null && authorName.isNotEmpty) {
        matchedUid = lookupUidByHandle(authorName) ??
            uidByNormalizedDisplayName[authorName.toLowerCase()];
      }

      // 6. Fallback to `authorUid` ONLY if not a curated `letter_column` entry,
      //    or if the `authorUid` profile actually matches the letter writer
      //    (on curated letters, `authorUid` is the curator who did data entry).
      if (matchedUid == null &&
          submitterAuthorUid.isNotEmpty &&
          profilesByUid.containsKey(submitterAuthorUid)) {
        final p = profilesByUid[submitterAuthorUid]!;
        final pDisplay =
        (p['displayName'] ?? '').toString().trim().toLowerCase();
        final pUser = (p['username'] ?? '').toString().trim().toLowerCase();
        final bool isLetterColumn = raw['sourceType'] == 'letter_column';
        final String authorLower = authorName.toLowerCase();
        final authorCands = _handleCandidatesForName(authorName);
        final handleCands = _handleCandidatesForName(rawHandle);

        final bool matchesWriter =
            (authorName.isNotEmpty &&
                (pDisplay == authorLower || authorCands.contains(pUser))) ||
                (rawHandle.isNotEmpty && handleCands.contains(pUser));

        if (!isLetterColumn || authorName.isEmpty || matchesWriter) {
          matchedUid = submitterAuthorUid;
        }
      }

      final Map<String, dynamic>? profileData =
      matchedUid != null ? profilesByUid[matchedUid] : null;
      final addressParts =
      _extractMailingAddressPartsFromProfile(profileData, entry, raw);

      if (matchedUid != null) {
        final String resolvedUsername =
        (profileData?['username'] ?? rawHandle).toString().trim();
        final String resolvedDisplay =
        (profileData?['displayName']?.toString().trim().isNotEmpty == true)
            ? profileData!['displayName'].toString().trim()
            : (authorName.isNotEmpty ? authorName : resolvedUsername);
        results.add(_ResolvedAuthorIdentity(
          uid: matchedUid,
          username: resolvedUsername,
          displayName: resolvedDisplay,
          streetLine: addressParts.streetLine,
          cityStateZipLine: addressParts.cityStateZipLine,
          fullMailingAddress: addressParts.fullAddress,
        ));
      } else {
        results.add(_ResolvedAuthorIdentity(
          uid: null,
          username: rawHandle.isNotEmpty ? rawHandle : null,
          displayName: authorName,
          streetLine: addressParts.streetLine,
          cityStateZipLine: addressParts.cityStateZipLine,
          fullMailingAddress: addressParts.fullAddress,
        ));
      }
    }

    return results;
  }

  /// Resolves all candidate letter metadata and natural image dimensions (for both
  /// fanzine covers and letter page scans) with internal caching.
  static Future<List<HistoricalLetterEntry>> _resolveLetterEntriesBatch(
      List<Map<String, dynamic>> rawComments, {
        Map<String, Map<String, dynamic>>? imageMetadataCache,
        Map<String, Map<String, dynamic>>? coverMetadataCache,
      }) async {
    final Map<String, Map<String, dynamic>> fanzineCache = {};
    final Map<String, String> fanzineIdByShortCode = {};
    final Map<String, List<MapEntry<String, Map<String, dynamic>>>> fanzinesByLowerTitle = {};
    final Map<String, String> imageCache = {};
    final Map<String, String> coverUrlByFanzine = {};
    final Map<String, String> coverImageIdByFanzine = {};
    final Set<String> fzIdsToFetch = {};
    final Set<String> shortCodesToFetch = {};
    final Set<String> titlesToFetch = {};
    final Set<String> imgIdsToFetch = {};

    void registerFanzineRecord(String docId, Map<String, dynamic> data) {
      if (docId.isEmpty) return;
      fanzineCache[docId] = data;
      final sc = (data['shortCode'] ?? '').toString().trim();
      final scKey = (data['shortCodeKey'] ?? '').toString().trim().toUpperCase();
      if (sc.isNotEmpty) {
        fanzineIdByShortCode[sc.toUpperCase()] = docId;
      }
      if (scKey.isNotEmpty) {
        fanzineIdByShortCode[scKey] = docId;
      }
      final title = (data['title'] ?? '').toString().trim().toLowerCase();
      if (title.isNotEmpty) {
        final list = fanzinesByLowerTitle.putIfAbsent(title, () => []);
        if (!list.any((e) => e.key == docId)) {
          list.add(MapEntry(docId, data));
        }
      }
    }

    for (var raw in rawComments) {
      final contextMap =
      raw['context'] is Map ? (raw['context'] as Map<String, dynamic>) : {};
      final fzId = (contextMap['fanzineId'] ?? raw['fanzineId'] ?? '').toString().trim();
      final fzCode = (contextMap['fanzineShortCode'] ??
          contextMap['shortCode'] ??
          raw['fanzineShortCode'] ??
          '')
          .toString()
          .trim();
      final fzTitle = (contextMap['fanzineTitle'] ?? raw['fanzineTitle'] ?? '')
          .toString()
          .trim();
      final imgId = (raw['contentId'] ?? '').toString().trim();

      if (fzId.isNotEmpty && !UnsavedFanzineRegistry.fanzines.containsKey(fzId)) {
        fzIdsToFetch.add(fzId);
      }
      if (fzCode.isNotEmpty) {
        shortCodesToFetch.add(fzCode.toUpperCase());
      }
      if (fzTitle.isNotEmpty) {
        titlesToFetch.add(fzTitle);
      }
      if (imgId.isNotEmpty) {
        imgIdsToFetch.add(imgId);
      }
    }

    final List<Future<void>> parallelFetches = [];
    for (var fzId in fzIdsToFetch) {
      parallelFetches.add(
        fsGetDoc('fanzines/$fzId').then((fzRes) {
          try {
            final doc = jsonDecode(fzRes);
            if (doc['exists'] == true) {
              registerFanzineRecord(
                fzId,
                doc['data'] as Map<String, dynamic>? ?? {},
              );
            }
          } catch (_) {}
        }),
      );
    }
    for (var codeUpper in shortCodesToFetch) {
      parallelFetches.add(
        fsQuery('fanzines', 'shortCodeKey', '==', jsonEncode(codeUpper), '').then((res) {
          try {
            final List list = jsonDecode(res) as List;
            for (final item in list) {
              final id = (item['id'] ?? '').toString().trim();
              final data = item['data'] as Map<String, dynamic>? ?? {};
              if (id.isNotEmpty) {
                registerFanzineRecord(id, data);
              }
            }
          } catch (_) {}
        }).catchError((_) {}),
      );
      parallelFetches.add(
        fsGetDoc('shortcodes/$codeUpper').then((scRes) {
          try {
            final doc = jsonDecode(scRes);
            if (doc['exists'] == true && doc['data'] is Map) {
              final scData = doc['data'] as Map;
              final cid = (scData['contentId'] ?? scData['fanzineId'] ?? '')
                  .toString()
                  .trim();
              if (cid.isNotEmpty) {
                fanzineIdByShortCode[codeUpper] = cid;
              }
            }
          } catch (_) {}
        }).catchError((_) {}),
      );
    }
    for (var title in titlesToFetch) {
      parallelFetches.add(
        fsQuery('fanzines', 'title', '==', jsonEncode(title), '').then((res) {
          try {
            final List list = jsonDecode(res) as List;
            for (final item in list) {
              final id = (item['id'] ?? '').toString().trim();
              final data = item['data'] as Map<String, dynamic>? ?? {};
              if (id.isNotEmpty) {
                registerFanzineRecord(id, data);
              }
            }
          } catch (_) {}
        }).catchError((_) {}),
      );
    }
    for (var imgId in imgIdsToFetch) {
      parallelFetches.add(
        fsGetDoc('images/$imgId').then((imgRes) {
          try {
            final doc = jsonDecode(imgRes);
            if (doc['exists'] == true) {
              final d = doc['data'] as Map<String, dynamic>? ?? {};
              if (imageMetadataCache != null) {
                imageMetadataCache[imgId] = d;
              }
              final url = d['fileUrl'] ?? d['listUrl'] ?? d['gridUrl'] ?? d['imageUrl'];
              if (url != null && url.toString().isNotEmpty) {
                imageCache[imgId] = url.toString();
              }
            }
          } catch (_) {}
        }),
      );
    }
    if (parallelFetches.isNotEmpty) {
      await Future.wait(parallelFetches);
    }

    // Fetch any missing fanzine docs discovered via `shortcodes/{CODE}` -> `contentId`
    final Set<String> discoveredFanzineIds = {
      ...fanzineCache.keys,
      ...fanzineIdByShortCode.values,
    };
    final Set<String> missingFzDocs = discoveredFanzineIds
        .where((id) =>
    id.isNotEmpty &&
        !fanzineCache.containsKey(id) &&
        !UnsavedFanzineRegistry.fanzines.containsKey(id))
        .toSet();
    if (missingFzDocs.isNotEmpty) {
      await Future.wait(
        missingFzDocs.map((fzId) => fsGetDoc('fanzines/$fzId').then((fzRes) {
          try {
            final doc = jsonDecode(fzRes);
            if (doc['exists'] == true) {
              registerFanzineRecord(
                fzId,
                doc['data'] as Map<String, dynamic>? ?? {},
              );
            }
          } catch (_) {}
        }).catchError((_) {})),
      );
    }

    // Inspect Page 1 of all resolved fanzines so we capture the cover's true natural dimensions
    final Set<String> allResolvedFzIds = {
      ...fzIdsToFetch,
      ...fanzineCache.keys,
    };
    if (allResolvedFzIds.isNotEmpty) {
      await Future.wait(
        allResolvedFzIds.map((fzId) =>
            fsQuery('fanzines/$fzId/pages', '', '', '', 'pageNumber').then((pagesRes) {
              try {
                final List pList = jsonDecode(pagesRes) as List;
                if (pList.isNotEmpty) {
                  final p0 = pList.first['data'] as Map<String, dynamic>? ?? {};
                  final p0Url = (p0['gridUrl'] ?? p0['imageUrl'])?.toString();
                  if (p0Url != null && p0Url.isNotEmpty) {
                    coverUrlByFanzine[fzId] = p0Url;
                  }
                  final p0ImageId = p0['imageId']?.toString();
                  if (p0ImageId != null && p0ImageId.isNotEmpty) {
                    coverImageIdByFanzine[fzId] = p0ImageId;
                  }
                  final num? w = p0['width'] as num?;
                  final num? h = p0['height'] as num?;
                  if (coverMetadataCache != null &&
                      w != null &&
                      h != null &&
                      w > 0 &&
                      h > 0) {
                    coverMetadataCache[fzId] = {
                      'width': w.toInt(),
                      'height': h.toInt(),
                      'aspectRatio': w.toDouble() / h.toDouble(),
                    };
                  }
                }
              } catch (_) {}
            }).catchError((_) {})),
      );
    }

    // For any cover whose Page 1 doc didn't store width/height directly, fetch its `images/$coverImageId` doc
    if (coverMetadataCache != null && coverImageIdByFanzine.isNotEmpty) {
      final List<Future<void>> coverImgFetches = [];
      coverImageIdByFanzine.forEach((fzId, coverImgId) {
        if (coverMetadataCache.containsKey(fzId)) return;
        if (imageMetadataCache != null && imageMetadataCache.containsKey(coverImgId)) {
          coverMetadataCache[fzId] = imageMetadataCache[coverImgId]!;
          return;
        }
        coverImgFetches.add(
          fsGetDoc('images/$coverImgId').then((imgRes) {
            try {
              final doc = jsonDecode(imgRes);
              if (doc['exists'] == true) {
                final d = doc['data'] as Map<String, dynamic>? ?? {};
                coverMetadataCache[fzId] = d;
              }
            } catch (_) {}
          }),
        );
      });
      if (coverImgFetches.isNotEmpty) {
        await Future.wait(coverImgFetches);
      }
    }

    String resolveEffectiveFanzineId(HistoricalLetterEntry entry) {
      final directId = entry.fanzineId.trim();
      if (directId.isNotEmpty &&
          (fanzineCache.containsKey(directId) ||
              UnsavedFanzineRegistry.fanzines.containsKey(directId))) {
        return directId;
      }
      // Sometimes `fanzineId` or `fanzineShortCode` holds the 7-char shortCode
      for (final codeCandidate in [
        directId,
        (entry.fanzineShortCode ?? '').trim(),
      ]) {
        if (codeCandidate.isEmpty) continue;
        final mappedId = fanzineIdByShortCode[codeCandidate.toUpperCase()];
        if (mappedId != null && mappedId.isNotEmpty) {
          return mappedId;
        }
      }
      // Fallback: match by exact title + wholeNumber / issue
      final titleLower = entry.fanzineTitle.trim().toLowerCase();
      final titleMatches = fanzinesByLowerTitle[titleLower];
      if (titleMatches != null && titleMatches.isNotEmpty) {
        final targetWhole = (entry.wholeNumber ?? '').trim();
        final targetIssue = (entry.issue ?? '').trim();
        final targetVol = (entry.volume ?? '').trim();

        for (final candidate in titleMatches) {
          final d = candidate.value;
          final cWhole = (d['wholeNumber'] ?? d['wholeNum'] ?? '').toString().trim();
          final cIssue = (d['issue'] ?? '').toString().trim();
          final cVol = (d['volume'] ?? '').toString().trim();

          if (targetWhole.isNotEmpty && cWhole == targetWhole) {
            return candidate.key;
          }
          if (targetIssue.isNotEmpty &&
              cIssue == targetIssue &&
              (targetVol.isEmpty || cVol == targetVol)) {
            return candidate.key;
          }
          if (targetWhole.isNotEmpty && cIssue == targetWhole) {
            return candidate.key;
          }
        }
        if (titleMatches.length == 1) {
          return titleMatches.first.key;
        }
      }
      return directId;
    }

    final List<HistoricalLetterEntry> entries = [];
    for (var raw in rawComments) {
      final dist = (raw['_calculatedDistanceMiles'] as num?)?.toDouble();
      final entry = HistoricalLetterEntry.fromCommentMap(raw, distanceMiles: dist);
      final String effectiveFzId = resolveEffectiveFanzineId(entry);
      String resolvedTitle = entry.fanzineTitle;
      String? resolvedVolume = entry.volume;
      String? resolvedIssue = entry.issue;
      String? resolvedWholeNumber = entry.wholeNumber;
      String? resolvedCover = entry.coverImageUrl;
      String? resolvedPubDate = entry.publishedDate;
      String? resolvedShortCode = entry.fanzineShortCode;
      String? resolvedPageUrl = entry.pageImageUrl;

      if ((resolvedPageUrl == null || resolvedPageUrl.isEmpty) &&
          entry.imageId != null &&
          imageCache.containsKey(entry.imageId)) {
        resolvedPageUrl = imageCache[entry.imageId];
      }

      if (effectiveFzId.isNotEmpty) {
        if (UnsavedFanzineRegistry.fanzines.containsKey(effectiveFzId)) {
          final fz = UnsavedFanzineRegistry.fanzines[effectiveFzId]!;
          resolvedTitle = fz.title;
          resolvedVolume ??= fz.volume;
          resolvedIssue ??= fz.issue;
          resolvedWholeNumber ??= fz.wholeNumber;
          resolvedShortCode ??= fz.shortCode;
          if (resolvedPubDate == null || resolvedPubDate.trim().isEmpty) {
            resolvedPubDate = _formatFanzinePublishedDate(
              fz.publishedDate,
              fz.publishedDateMode,
            );
          }
          final pgs = UnsavedFanzineRegistry.pages[effectiveFzId] ?? [];
          if (pgs.isNotEmpty) {
            final p0 = pgs.first;
            resolvedCover ??= p0.gridUrl ?? p0.imageUrl;
            if (coverMetadataCache != null &&
                !coverMetadataCache.containsKey(effectiveFzId) &&
                p0.width != null &&
                p0.height != null &&
                p0.width! > 0 &&
                p0.height! > 0) {
              coverMetadataCache[effectiveFzId] = {
                'width': p0.width,
                'height': p0.height,
                'aspectRatio': p0.width! / p0.height!,
              };
            }
          }
        } else if (fanzineCache.containsKey(effectiveFzId)) {
          final fzData = fanzineCache[effectiveFzId]!;
          resolvedTitle = fzData['title'] ?? resolvedTitle;
          resolvedVolume ??= fzData['volume']?.toString();
          resolvedIssue ??= fzData['issue']?.toString();
          resolvedWholeNumber ??= (fzData['wholeNumber'] ?? fzData['wholeNum'])?.toString();
          resolvedShortCode ??= fzData['shortCode'];
          if (resolvedPubDate == null || resolvedPubDate.trim().isEmpty) {
            final formattedDate = _formatFanzinePublishedDate(
              fzData['publishedDate'],
              fzData['publishedDateMode'],
            );
            if (formattedDate.isNotEmpty) {
              resolvedPubDate = formattedDate;
            }
          }
          resolvedCover ??= fzData['gridCoverImage'] ?? coverUrlByFanzine[effectiveFzId];
        }
      }

      entries.add(HistoricalLetterEntry(
        commentId: entry.commentId,
        fanzineId: effectiveFzId,
        fanzineTitle: resolvedTitle,
        volume: resolvedVolume,
        issue: resolvedIssue,
        wholeNumber: resolvedWholeNumber,
        fanzineShortCode: resolvedShortCode,
        coverImageUrl: resolvedCover,
        publishedDate: resolvedPubDate,
        imageId: entry.imageId,
        pageImageUrl: resolvedPageUrl,
        pageNumber: entry.pageNumber,
        letterText: entry.letterText,
        authorName: entry.authorName,
        authorHandle: entry.authorHandle,
        location: entry.location,
        distanceMiles: dist,
      ));
    }
    return entries;
  }

  /// Orchestrates geocoding, candidate spatial querying, parallel metadata resolution,
  /// per-writer shortest-letter deduplication, two-way convergence layout fitting,
  /// chronological sorting, map cover generation, and compiles publisher pages
  /// with frozen, pre-baked static HTML ready for zero-latency reading.
  static Future<RadiusFolioResult> buildFolio({
    required String targetAddress,
    int targetPages = 4,
    bool hasMapCover = false,
    int? radiusMiles,
    required String ownerUserId,
    String? shortCode,
    String? existingFanzineId,
    List<FanzinePage>? existingPages,
    void Function(String statusMessage)? onProgress,
  }) async {
    final cleanTargetAddr = targetAddress.trim();
    if (cleanTargetAddr.isEmpty) {
      throw Exception('Please enter an address or city.');
    }

    final bool isRerunOnExisting =
        existingFanzineId != null && existingFanzineId.trim().isNotEmpty;
    final String fanzineId = isRerunOnExisting
        ? existingFanzineId.trim()
        : 'folio_${DateTime.now().millisecondsSinceEpoch}';

    final String resolvedShortCode =
    (shortCode != null && shortCode.trim().isNotEmpty)
        ? shortCode.trim()
        : ShortcodeGenerator.generateStandardCode();

    final int contentPagesCount = hasMapCover ? math.max(1, targetPages - 1) : targetPages;

    // 1. Geocode Target Center Address
    print('[AddressRadiusLetters] Step 1: Geocoding center address "$cleanTargetAddr"...');
    onProgress?.call('Geocoding center address...');
    final targetCoords = await _geocodeTarget(cleanTargetAddr);
    if (targetCoords == null) {
      throw Exception('Unable to geocode "$cleanTargetAddr". Please check the address or city name.');
    }
    final double targetLat = targetCoords['lat'] as double;
    final double targetLng = targetCoords['lng'] as double;
    final String formattedCenter = targetCoords['formatted'] as String? ?? cleanTargetAddr;
    print('[AddressRadiusLetters] Target coordinates: $targetLat, $targetLng ($formattedCenter)');

    // 2. Fetch nearest candidate letters (expanded pool to account for per-writer deduplication)
    final int candidateLimit = (contentPagesCount * 16).clamp(64, 480);
    onProgress?.call('Querying closest candidate letters...');
    final candidateLetters = await _fetchNearestLetters(
      lat: targetLat,
      lng: targetLng,
      limit: candidateLimit,
      maxRadiusMiles: radiusMiles?.toDouble() ?? 5000.0,
    );
    if (candidateLetters.isEmpty) {
      throw Exception('No historical letters found near $cleanTargetAddr.');
    }
    print('[AddressRadiusLetters] Found ${candidateLetters.length} candidate letters. Resolving metadata & profiles in parallel...');
    onProgress?.call('Resolving letter metadata & profiles...');
    final Map<String, Map<String, dynamic>> imageMetadataCache = {};
    final Map<String, Map<String, dynamic>> coverMetadataCache = {};
    final resolvedEntries = await _resolveLetterEntriesBatch(
      candidateLetters,
      imageMetadataCache: imageMetadataCache,
      coverMetadataCache: coverMetadataCache,
    );
    final resolvedAuthors =
    await _resolveAuthorIdentitiesBatch(resolvedEntries, candidateLetters);

    // Pre-resolve global identity mappings: userHandles, userNames, and profile mailing addresses
    final Map<String, String> userHandlesMap = {};
    final Map<String, String> userNamesMap = {};
    final Map<String, String> addressMap = {};

    for (int i = 0; i < resolvedEntries.length; i++) {
      final entry = resolvedEntries[i];
      final author = resolvedAuthors[i];

      if (author.isLinked && author.uid != null) {
        final uid = author.uid!;
        final handle = (author.username != null && author.username!.isNotEmpty)
            ? author.username!
            : uid;
        userHandlesMap[uid] = handle;
        userNamesMap[uid] = author.displayName.isNotEmpty ? author.displayName : handle;
        if (author.username != null && author.username!.isNotEmpty) {
          userHandlesMap[author.username!] = author.username!;
          userNamesMap[author.username!] =
          author.displayName.isNotEmpty ? author.displayName : author.username!;
        }
        if (author.displayName.isNotEmpty) {
          userHandlesMap[author.displayName] = handle;
        }
      }

      if (author.fullMailingAddress.isNotEmpty) {
        addressMap[author.fullMailingAddress] = author.fullMailingAddress;
        final rawLoc = entry.location?.trim() ?? '';
        if (rawLoc.isNotEmpty) {
          addressMap[rawLoc] = author.fullMailingAddress;
        }
      }
    }

    // Build complete pool of candidate radius letters
    final List<_SelectedRadiusLetter> rawCandidates = [];
    for (int i = 0; i < resolvedEntries.length; i++) {
      final entry = resolvedEntries[i];
      final raw = candidateLetters[i];
      final author = resolvedAuthors[i];
      final coverMeta =
      entry.fanzineId.isNotEmpty ? coverMetadataCache[entry.fanzineId] : null;
      final pageMeta = entry.imageId != null ? imageMetadataCache[entry.imageId] : null;

      final letterMd = buildLetterMarkdown(
        entry,
        coverMetadata: coverMeta,
        pageMetadata: pageMeta,
        resolvedAuthorUid: author.uid,
        resolvedAuthorUsername: author.username,
        resolvedAuthorDisplayName: author.displayName,
        authorStreetLine: author.streetLine,
        authorCityStateZipLine: author.cityStateZipLine,
        profileMailingAddress: author.fullMailingAddress,
      );
      final dist = (raw['_calculatedDistanceMiles'] as num?)?.toDouble() ?? 0.0;
      final dynamic rawPubDate = (entry.publishedDate != null &&
          entry.publishedDate!.trim().isNotEmpty)
          ? entry.publishedDate!.trim()
          : (raw['historicalDate'] ??
          (raw['context'] is Map ? raw['context']['publishedDate'] : null));
      final pubDate = parseHistoricalDate(rawPubDate);
      final estHeight = estimateMarkdownHeight(letterMd);
      rawCandidates.add(_SelectedRadiusLetter(
        entry: entry,
        raw: raw,
        author: author,
        markdown: letterMd,
        distance: dist,
        publishedDate: pubDate,
        estimatedHeight: estHeight,
      ));
    }

    // Limit to at most one letter per linked writer (keeping their shortest letter)
    final List<_SelectedRadiusLetter> allCandidates =
    _deduplicateByWriterShortestLetter(rawCandidates);

    // Guarantee strict proximity ordering (closest first) before layout fitting
    allCandidates.sort((a, b) => a.distance.compareTo(b.distance));

    print('[AddressRadiusLetters] Resolved ${rawCandidates.length} entries (${allCandidates.length} after per-writer deduplication). Performing two-way convergence fitting for $contentPagesCount letter ${contentPagesCount == 1 ? "page" : "pages"}...');
    onProgress?.call('Fitting letters to $contentPagesCount letter ${contentPagesCount == 1 ? "page" : "pages"}...');

    // Phase 1: Generous initial estimate to reach full page capacity
    final double targetCapacityPixels = contentPagesCount * kTotalPageHeight;
    double accumulatedEstPixels = 0.0;
    final List<_SelectedRadiusLetter> selectedLetters = [];
    int candidateIndex = 0;

    for (int i = 0; i < allCandidates.length; i++) {
      final letter = allCandidates[i];
      selectedLetters.add(letter);
      accumulatedEstPixels += letter.estimatedHeight;
      candidateIndex = i + 1;
      if (accumulatedEstPixels >= targetCapacityPixels) {
        break;
      }
    }
    if (selectedLetters.isEmpty && allCandidates.isNotEmpty) {
      selectedLetters.add(allCandidates.first);
      candidateIndex = 1;
    }

    // Phase 2: Exact Two-Way Canvas Convergence
    int renderedPages = await _testRenderPageCount(
      selectedLetters,
      coverMetadataCache: coverMetadataCache,
      imageMetadataCache: imageMetadataCache,
    );
    print('[AddressRadiusLetters] Initial measurement test: $renderedPages pages (Target: $contentPagesCount)');

    while (renderedPages < contentPagesCount && candidateIndex < allCandidates.length) {
      selectedLetters.add(allCandidates[candidateIndex]);
      candidateIndex++;
      renderedPages = await _testRenderPageCount(
        selectedLetters,
        coverMetadataCache: coverMetadataCache,
        imageMetadataCache: imageMetadataCache,
      );
      print('[AddressRadiusLetters] Grew pool to ${selectedLetters.length} letters -> $renderedPages pages');
    }

    while (renderedPages > contentPagesCount && selectedLetters.length > 1) {
      selectedLetters.removeLast();
      renderedPages = await _testRenderPageCount(
        selectedLetters,
        coverMetadataCache: coverMetadataCache,
        imageMetadataCache: imageMetadataCache,
      );
      print('[AddressRadiusLetters] Trimmed pool to ${selectedLetters.length} letters -> $renderedPages pages');
    }

    // Rewind candidateIndex to match the trimmed pool so fine-tuning always tests
    // the closest remaining letters first instead of skipping over trimmed ones.
    candidateIndex = selectedLetters.length;

    if (renderedPages < contentPagesCount && candidateIndex < allCandidates.length) {
      for (int i = candidateIndex; i < allCandidates.length; i++) {
        selectedLetters.add(allCandidates[i]);
        final testCount = await _testRenderPageCount(
          selectedLetters,
          coverMetadataCache: coverMetadataCache,
          imageMetadataCache: imageMetadataCache,
        );
        if (testCount == contentPagesCount) {
          renderedPages = testCount;
          print('[AddressRadiusLetters] Fine-tuned exact match: ${selectedLetters.length} letters -> $renderedPages pages');
          break;
        } else if (testCount > contentPagesCount) {
          selectedLetters.removeLast();
        } else {
          renderedPages = testCount;
        }
      }
    }

    print('[AddressRadiusLetters] Final letter pool selected: ${selectedLetters.length} letters rendering to $renderedPages pages.');

    final String folioTitle = targetPages == 24
        ? 'Letters near $cleanTargetAddr (Full Fanzine)'
        : 'Letters near $cleanTargetAddr';

    // Load any pre-existing pages & manuscript when re-running on an existing Folio
    List<FanzinePage> baselinePages = [];
    List<String> priorRecycledImageIds = [];
    if (existingPages != null) {
      baselinePages = List<FanzinePage>.from(existingPages);
    } else if (isRerunOnExisting) {
      if (UnsavedFanzineRegistry.pages.containsKey(fanzineId)) {
        baselinePages = List<FanzinePage>.from(
          UnsavedFanzineRegistry.pages[fanzineId] ?? const [],
        );
      } else {
        try {
          final pagesRes = await fsQuery(
            'fanzines/$fanzineId/pages',
            '',
            '',
            '',
            'pageNumber',
          );
          final List decoded = jsonDecode(pagesRes) as List;
          baselinePages = decoded
              .map(
                (d) => FanzinePage.fromMap(
                  d['id'].toString(),
                  restoreTimestamps(d['data']),
                ),
              )
              .toList();
        } catch (_) {}
      }
    }

    if (isRerunOnExisting) {
      try {
        final existingMs = await PublisherCompiler.loadManuscript(fanzineId);
        if (existingMs != null) {
          priorRecycledImageIds = List<String>.from(
            existingMs.recycledManuscriptImageIds,
          );
        }
      } catch (_) {}
    }

    // Ensure any queued 2-level reply includes its parent root comment block directly above it
    final List<_SelectedRadiusLetter> finalSelectedLetters =
        await _ensureReplyParentsIncluded(
      selectedLetters,
      imageMetadataCache: imageMetadataCache,
      coverMetadataCache: coverMetadataCache,
    );
    final Map<String, CommentMarkupMetadata> folioCommentMetadata =
        _buildCommentMetadataForLetters(finalSelectedLetters);

    // Phase 3: Build grouped Fanzine -> Page Scan -> Letter cohesive FolioManuscript
    // (preserving {{img01}}, {{img02}} tags and shared asset metadata map)
    final FolioManuscript draftManuscript = _buildGroupedFolioManuscript(
      finalSelectedLetters,
      coverMetadataCache: coverMetadataCache,
      imageMetadataCache: imageMetadataCache,
      targetMaxPages: contentPagesCount,
      recycledManuscriptImageIds: priorRecycledImageIds,
    );

    FanzinePage? generatedMapCoverPage;
    String? coverImageUrl;

    // Check if the existing Folio already has a custom standalone Front Cover at Page 1
    // (i.e. flowSource != 'manuscript' and templateId != 'map_cover'). If so, preserve it!
    final existingSorted = List<FanzinePage>.from(baselinePages)
      ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
    final FanzinePage? existingFirstPage =
        existingSorted.isNotEmpty ? existingSorted.first : null;
    final bool hasCustomStandaloneFrontCover = existingFirstPage != null &&
        !existingFirstPage.isManuscriptPage &&
        existingFirstPage.templateId != 'map_cover';

    if (hasMapCover && !hasCustomStandaloneFrontCover) {
      print('[AddressRadiusLetters] Step 5: Rendering 2000x3200 Google Maps Cover page...');
      onProgress?.call('Drawing high-resolution map cover...');
      final List<Map<String, dynamic>> mapLettersPayload = [];
      for (int i = 0; i < selectedLetters.length; i++) {
        final item = selectedLetters[i];
        final raw = item.raw;
        final geo = raw['geo'] is Map ? (raw['geo'] as Map) : {};
        final context = raw['context'] is Map ? (raw['context'] as Map) : {};
        mapLettersPayload.add({
          'index': i + 1,
          'displayName': item.author.displayName.isNotEmpty
              ? item.author.displayName
              : (raw['displayName'] ?? 'Reader'),
          'location': item.author.fullMailingAddress.isNotEmpty
              ? item.author.fullMailingAddress
              : (raw['location'] ?? ''),
          'distanceMiles': item.distance,
          'publicationTitle': context['fanzineTitle'] ?? 'Archival Fanzine',
          'issueDate': raw['historicalDate'] ?? '',
          'lat': geo['lat'],
          'lng': geo['lng'],
        });
      }

      final mapCoverConfig = {
        'fanzineId': fanzineId,
        'ownerUserId': ownerUserId,
        'title': 'Letters near $cleanTargetAddr',
        'center': {
          'address': formattedCenter,
          'lat': targetLat,
          'lng': targetLng,
        },
        'letters': mapLettersPayload,
        'shortCode': resolvedShortCode,
      };

      final String coverText = 'Map Cover: $folioTitle\nCenter: $formattedCenter\nLetters: ${mapLettersPayload.length}';
      final String escapedCoverTitle = htmlEscape.convert(folioTitle);
      final String escapedCenter = htmlEscape.convert(formattedCenter);
      final String coverHtml = '<div class="map-cover-text"><h1 style="font-family: \'Anton\', sans-serif; font-size: 26px; text-transform: uppercase; margin-bottom: 8px;">$escapedCoverTitle</h1><p style="font-family: \'Arimo\', sans-serif; font-size: 14px; color: #475569; margin: 0 0 16px 0;"><strong>Center:</strong> $escapedCenter</p><p style="font-family: \'Arimo\', sans-serif; font-size: 13px; color: #64748b; margin: 0;"><strong>Archival Radius:</strong> ${mapLettersPayload.length} historical letters found radiating from this location.</p></div>';

      // 5.A: Primary Server-Side Cloud Function Map Cover Compilation
      try {
        final resStr = await fnCall('compile_map_cover', jsonEncode(mapCoverConfig));
        final decoded = jsonDecode(resStr);
        if (decoded is Map && decoded['status'] == 'success' && decoded['coverPage'] is Map) {
          final cpMap = Map<String, dynamic>.from(decoded['coverPage'] as Map);
          final coverPage = FanzinePage.fromMap(
            cpMap['id']?.toString() ?? '${fanzineId}_page_1',
            cpMap,
          ).copyWith(
            text: coverText,
            textHtml: coverHtml,
            flowSource: 'standalone',
          );
          if ((coverPage.imageUrl ?? '').isNotEmpty) {
            coverImageUrl = coverPage.imageUrl;
            generatedMapCoverPage = coverPage;
            if (coverPage.imageId != null && coverPage.imageId!.isNotEmpty) {
              fsUpdateDoc('images/${coverPage.imageId}', jsonEncode({
                'text': coverText,
                'text_html': coverHtml,
              })).catchError((_) => null);
            }
            print('[AddressRadiusLetters] Map cover published server-side as Page 1.');
          }
        } else {
          print('[AddressRadiusLetters] Server compile_map_cover returned non-success status, falling back to client: $resStr');
        }
      } catch (e) {
        print('[AddressRadiusLetters] Server compile_map_cover error, falling back to client: $e');
      }

      // 5.B: Client Fallback if Server Function is offline
      if (generatedMapCoverPage == null) {
        try {
          final coverJson = await renderMapCoverPage(jsonEncode(mapCoverConfig));
          final coverData = jsonDecode(coverJson) as Map<String, dynamic>;
          onProgress?.call('Publishing map cover image...');
          final origBytes = base64Decode(coverData['original'] as String);
          final listBytes = base64Decode(coverData['list'] as String);
          final gridBytes = base64Decode(coverData['grid'] as String);

          final coverImageId = 'map_cover_${fanzineId}_1';
          final String coverStoragePrefix =
              'uploads/$ownerUserId/folio_assets/$fanzineId/$coverImageId';
          final coverUrls = await Future.wait([
            stUpload('$coverStoragePrefix/original.webp', origBytes, 'image/webp'),
            stUpload('$coverStoragePrefix/list.webp', listBytes, 'image/webp'),
            stUpload('$coverStoragePrefix/grid.webp', gridBytes, 'image/webp'),
          ]);
          coverImageUrl = coverUrls[0];

          final coverMetadata = {
            'uid': ownerUserId,
            'uploaderId': ownerUserId,
            'type': 'template',
            'templateId': 'map_cover',
            'status': 'draft',
            'title': 'Map Cover',
            'isGenerated': true,
            'width': 2000,
            'height': 3200,
            'aspectRatio': 0.625,
            'is5x8': true,
            'shortCode': resolvedShortCode,
            'folioContext': fanzineId,
            'usedInFanzines': [fanzineId],
            'fileUrl': coverUrls[0],
            'listUrl': coverUrls[1],
            'gridUrl': coverUrls[2],
            'text': coverText,
            'text_html': coverHtml,
          };
          await fsSetDoc('images/$coverImageId', jsonEncode(coverMetadata), true);

          generatedMapCoverPage = FanzinePage(
            id: '${fanzineId}_page_1',
            pageNumber: 1,
            imageId: coverImageId,
            imageUrl: coverUrls[0],
            gridUrl: coverUrls[2],
            listUrl: coverUrls[1],
            templateId: 'map_cover',
            width: 2000,
            height: 3200,
            is5x8: true,
            status: 'ready',
            text: coverText,
            textHtml: coverHtml,
            flowSource: 'standalone',
          );
          print('[AddressRadiusLetters] Map cover published via client fallback as Page 1.');
        } catch (e, stack) {
          print('[AddressRadiusLetters] Failed client map cover fallback: $e\n$stack');
        }
      }
    }

    // Prepare the seed pages list for reconciliation:
    // - If we generated/refreshed a map cover, place it at the leading cover slot (replacing any old map_cover slot).
    // - Preserve all other existing pages (custom covers, mid-folio inserts, back covers, and existing 'manuscript' slots for smart-diff reuse).
    final List<FanzinePage> seedPages = [];
    if (generatedMapCoverPage != null) {
      seedPages.add(generatedMapCoverPage);
      for (final p in baselinePages) {
        if (p.templateId == 'map_cover' || p.id == generatedMapCoverPage.id) {
          continue;
        }
        seedPages.add(p);
      }
    } else {
      seedPages.addAll(baselinePages);
    }

    // For a brand-new Folio, register it in UnsavedFanzineRegistry prior to reconciliation
    // so reconcileAndPublishManuscript updates the in-memory draft cleanly until the user commits.
    if (!isRerunOnExisting) {
      final initialFanzine = Fanzine(
        id: fanzineId,
        title: folioTitle,
        ownerId: ownerUserId,
        curators: [ownerUserId],
        collections: [ownerUserId],
        type: FanzineType.folio,
        isLive: false,
        processingStatus: 'complete',
        shortCode: resolvedShortCode,
        twoPage: true,
        hasCover: (hasMapCover && coverImageUrl != null) ||
            hasCustomStandaloneFrontCover,
        hasManuscript: true,
      );
      UnsavedFanzineRegistry.add(
        initialFanzine,
        seedPages,
        manuscript: draftManuscript,
      );
    }

    print('[AddressRadiusLetters] Reconciling and publishing cohesive Folio manuscript...');
    onProgress?.call('Compiling publisher text pages...');

    final ManuscriptReconcileResult reconcileResult =
        await PublisherCompiler.reconcileAndPublishManuscript(
      fanzineId: fanzineId,
      manuscript: draftManuscript,
      currentPages: seedPages,
      userHandles: userHandlesMap,
      userNames: userNamesMap,
      addressMap: addressMap,
      commentMetadata: folioCommentMetadata,
      onProgress: (progress) {
        if (progress.currentPageNumber != null &&
            progress.dirtySheetsTotal > 0) {
          onProgress?.call(
            'Compiling publisher text page ${progress.dirtySheetsCompleted + 1} of ${progress.dirtySheetsTotal}...',
          );
        } else {
          onProgress?.call(progress.statusMessage);
        }
      },
    );

    final List<FanzinePage> finalPages = reconcileResult.pages;
    final FolioManuscript finalManuscript = reconcileResult.manuscript;

    final newFanzine = Fanzine(
      id: fanzineId,
      title: folioTitle,
      ownerId: ownerUserId,
      curators: [ownerUserId],
      collections: [ownerUserId],
      type: FanzineType.folio,
      isLive: false,
      processingStatus: 'complete',
      shortCode: resolvedShortCode,
      twoPage: true,
      hasCover: (hasMapCover && coverImageUrl != null && finalPages.isNotEmpty) ||
          hasCustomStandaloneFrontCover,
      hasManuscript: true,
      manuscriptSheetCount: reconcileResult.totalSheets,
    );

    if (!isRerunOnExisting ||
        UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      UnsavedFanzineRegistry.add(
        newFanzine,
        finalPages,
        manuscript: finalManuscript,
      );
    }

    print(
      '[AddressRadiusLetters] Build completed successfully. Generated ${finalPages.length} total pages (${reconcileResult.totalSheets} manuscript sheets, ${reconcileResult.dirtySheetsRendered} rendered, ${reconcileResult.cleanSheetsSkipped} unchanged skipped).',
    );
    return RadiusFolioResult(
      fanzine: newFanzine,
      pages: finalPages,
      manuscript: finalManuscript,
    );
  }
}