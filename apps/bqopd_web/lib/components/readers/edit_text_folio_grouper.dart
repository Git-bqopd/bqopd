/// Represents a single edit box unit in Column 3 Edit Text:
/// - For standalone pages (`flowSource != 'manuscript'`), 1 page = 1 edit box.
/// - For manuscript folios (`flowSource == 'manuscript'`), all pages sharing
///   the same source folio (`originFolioId` or current `fanzineId`) collapse
///   into 1 unified flat-text edit box.
class EditTextGroup {
  final bool isManuscript;
  final String sourceFolioId;
  final String? folioTitle;

  /// 0-based indices into the parent fanzine's `pages` list.
  final List<int> pageIndices;

  /// 1-based display page numbers belonging to this edit unit.
  final List<int> pageNumbers;

  /// The raw page maps belonging to this edit unit, in sequential sheet order.
  final List<Map<String, dynamic>> pages;

  const EditTextGroup({
    required this.isManuscript,
    required this.sourceFolioId,
    this.folioTitle,
    required this.pageIndices,
    required this.pageNumbers,
    required this.pages,
  });

  bool containsPageIndex(int index) => pageIndices.contains(index);

  /// Returns the 0-based sheet index within this manuscript group for [pageIndex],
  /// preferring explicit `manuscriptSheetIndex` if present, otherwise sequential order.
  int? sheetIndexForPageIndex(int pageIndex) {
    final pos = pageIndices.indexOf(pageIndex);
    if (pos == -1) return null;
    final rawSheetIdx = (pages[pos]['manuscriptSheetIndex'] as num?)?.toInt();
    if (rawSheetIdx != null && rawSheetIdx >= 0) return rawSheetIdx;
    return pos;
  }

  /// Human-readable card banner title (e.g. `PAGES 1–24 · FOLIO MANUSCRIPT` or `PAGE 1`).
  String get headerLabel {
    if (!isManuscript) {
      return pageNumbers.isNotEmpty ? 'PAGE ${pageNumbers.first}' : 'PAGE';
    }
    final String range;
    if (pageNumbers.isEmpty) {
      range = 'NEW MANUSCRIPT';
    } else if (pageNumbers.length == 1) {
      range = 'PAGE ${pageNumbers.first}';
    } else {
      range = 'PAGES ${pageNumbers.first}–${pageNumbers.last}';
    }
    final trimmedTitle = folioTitle?.trim() ?? '';
    if (trimmedTitle.isNotEmpty) {
      return '$range · $trimmedTitle';
    }
    return '$range · FOLIO MANUSCRIPT';
  }
}

/// Groups [pages] into Column 3 Edit Text units:
/// - 1 continuous 24-page manuscript folio -> 1 edit box (`PAGES 1–24`).
/// - 4 assembled 6-page manuscript folios (distinct `originFolioId`s) -> 4 edit boxes.
/// - Standalone pages (covers, scans, single-page text plates) -> 1 edit box per page.
/// - When [forceIncludeCurrentFolioManuscript] is true and no manuscript group exists
///   for [fanzineId], prepends 1 empty manuscript edit box for [fanzineId] so users
///   clicking `manuscript (multi-page)` can immediately start typing.
List<EditTextGroup> groupPagesForEditText({
  required String fanzineId,
  String? fanzineTitle,
  required List<Map<String, dynamic>> pages,
  Map<String, Map<String, dynamic>> preloadedImageStats = const {},
  bool forceIncludeCurrentFolioManuscript = false,
}) {
  final List<_MutableEditGroup> groups = [];
  final Map<String, _MutableEditGroup> manuscriptByFolioId = {};

  for (int i = 0; i < pages.length; i++) {
    final page = pages[i];
    final bool isManuscript = page['flowSource'] == 'manuscript';
    final int pageNum = (page['pageNumber'] as num?)?.toInt() ?? (i + 1);
    final String imageId = (page['imageId'] ?? '').toString();
    final Map<String, dynamic>? imgStats =
        imageId.isNotEmpty ? preloadedImageStats[imageId] : null;

    if (isManuscript) {
      final String rawOriginId =
          (page['originFolioId'] ?? imgStats?['originFolioId'] ?? '')
              .toString()
              .trim();
      final String resolvedFolioId =
          rawOriginId.isNotEmpty ? rawOriginId : fanzineId;

      final String rawOriginTitle =
          (page['originFolioTitle'] ?? imgStats?['originFolioTitle'] ?? '')
              .toString()
              .trim();
      final String? resolvedTitle = rawOriginTitle.isNotEmpty
          ? rawOriginTitle
          : (resolvedFolioId == fanzineId ? fanzineTitle : null);

      final existing = manuscriptByFolioId[resolvedFolioId];
      if (existing != null) {
        existing.pageIndices.add(i);
        existing.pageNumbers.add(pageNum);
        existing.pages.add(page);
        if ((existing.folioTitle == null || existing.folioTitle!.isEmpty) &&
            resolvedTitle != null &&
            resolvedTitle.isNotEmpty) {
          existing.folioTitle = resolvedTitle;
        }
      } else {
        final created = _MutableEditGroup(
          isManuscript: true,
          sourceFolioId: resolvedFolioId,
          folioTitle: resolvedTitle,
          pageIndices: [i],
          pageNumbers: [pageNum],
          pages: [page],
        );
        manuscriptByFolioId[resolvedFolioId] = created;
        groups.add(created);
      }
    } else {
      groups.add(
        _MutableEditGroup(
          isManuscript: false,
          sourceFolioId: fanzineId,
          folioTitle: null,
          pageIndices: [i],
          pageNumbers: [pageNum],
          pages: [page],
        ),
      );
    }
  }

  if (forceIncludeCurrentFolioManuscript &&
      fanzineId.isNotEmpty &&
      !manuscriptByFolioId.containsKey(fanzineId)) {
    groups.insert(
      0,
      _MutableEditGroup(
        isManuscript: true,
        sourceFolioId: fanzineId,
        folioTitle: fanzineTitle,
        pageIndices: const [],
        pageNumbers: const [],
        pages: const [],
      ),
    );
  }

  return groups
      .map(
        (g) => EditTextGroup(
          isManuscript: g.isManuscript,
          sourceFolioId: g.sourceFolioId,
          folioTitle: g.folioTitle,
          pageIndices: List<int>.unmodifiable(g.pageIndices),
          pageNumbers: List<int>.unmodifiable(g.pageNumbers),
          pages: List<Map<String, dynamic>>.unmodifiable(g.pages),
        ),
      )
      .toList();
}

class _MutableEditGroup {
  final bool isManuscript;
  final String sourceFolioId;
  String? folioTitle;
  final List<int> pageIndices;
  final List<int> pageNumbers;
  final List<Map<String, dynamic>> pages;

  _MutableEditGroup({
    required this.isManuscript,
    required this.sourceFolioId,
    this.folioTitle,
    required List<int> pageIndices,
    required List<int> pageNumbers,
    required List<Map<String, dynamic>> pages,
  })  : pageIndices = List<int>.from(pageIndices),
        pageNumbers = List<int>.from(pageNumbers),
        pages = List<Map<String, dynamic>>.from(pages);
}
