import 'dart:math' as math;
import 'package:bqopd_core/bqopd_core.dart';

/// Snapshot of pure-Dart baseline-grid capacity for a single 2000x3200 publisher page.
class PublisherPageCapacity {
  static const int kRowsPerColumn = 63;
  static const int kColumnsPerPage = 3;
  static const int kLinesPerPage = kRowsPerColumn * kColumnsPerPage; // 189

  final int pageCount;
  final int currentColumn; // 1..3
  final int totalColumns; // 3
  final int linesUsedOnPage; // 0..189
  final int maxLinesPerPage; // 189
  final int overflowLines; // > 0 when pageCount > 1

  const PublisherPageCapacity({
    required this.pageCount,
    required this.currentColumn,
    this.totalColumns = kColumnsPerPage,
    required this.linesUsedOnPage,
    this.maxLinesPerPage = kLinesPerPage,
    required this.overflowLines,
  });

  bool get isOverflowing => pageCount > 1 && overflowLines > 0;
}

/// Expands `{{img01}}` and `{{1|img01|Caption}}` shorthands synchronously using
/// already-loaded gallery image metadata so [PublisherLayoutEngine] measures exact
/// image aspect-ratio row heights with zero network latency.
String expandImageShortcodesForLayout(
  String rawText,
  Map<String, Map<String, dynamic>> shortNameImages,
) {
  if (rawText.isEmpty || shortNameImages.isEmpty) return rawText;

  String buildDimSuffix(Map<String, dynamic> img) {
    final num? w = img['width'] as num?;
    final num? h = img['height'] as num?;
    if (w != null && h != null && w > 0 && h > 0) {
      return ' | ${w.toInt()}x${h.toInt()}';
    }
    final num? ratio = img['aspectRatio'] as num?;
    if (ratio != null && ratio > 0) {
      return ' | ratio=${ratio.toDouble().toStringAsFixed(4)}';
    }
    return '';
  }

  String processed = rawText;

  // 1. Composite template shorthands: {{1|img01|Caption}} or {{1|img01|5|Caption}}
  final templateRegex = RegExp(r'(?:\{\{|\[\[)(\d+)\|([^|]+)\|(.*?)(?:\}\}|\]\])');
  processed = processed.replaceAllMapped(templateRegex, (match) {
    final templateNum = match.group(1);
    final imgShortCode = match.group(2)?.trim().toLowerCase() ?? '';
    final rest = match.group(3)?.trim() ?? '';
    var captionText = rest;
    String? rowOffset;

    final rowMatch = RegExp(r'^(\d+)\|(.*)$').firstMatch(rest);
    if (rowMatch != null) {
      rowOffset = rowMatch.group(1);
      captionText = rowMatch.group(2)!.trim();
    }

    if ((captionText.startsWith("'") && captionText.endsWith("'")) ||
        (captionText.startsWith('"') && captionText.endsWith('"'))) {
      if (captionText.length >= 2) {
        captionText = captionText.substring(1, captionText.length - 1).trim();
      }
    }

    final img = shortNameImages[imgShortCode];
    if (img != null) {
      final url = (img['fileUrl'] ?? img['gridUrl'] ?? 'https://placeholder.local/img.jpg').toString();
      final dimSuffix = buildDimSuffix(img);
      if (rowOffset != null) {
        return '{{TEMPLATE_$templateNum: $url | row=$rowOffset$dimSuffix | $captionText}}';
      }
      return '{{TEMPLATE_$templateNum: $url$dimSuffix | $captionText}}';
    }
    return match.group(0)!;
  });

  // 2. Standalone shorthand image tokens: {{img01}} / [[img01]]
  shortNameImages.forEach((shortName, img) {
    final url = (img['fileUrl'] ?? img['gridUrl'] ?? 'https://placeholder.local/img.jpg').toString();
    final dimSuffix = buildDimSuffix(img);
    final regexShort = RegExp(
      r'(?:\{\{|\[\[)\s*' + RegExp.escape(shortName) + r'\s*(?:\}\}|\]\])',
      caseSensitive: false,
    );
    processed = processed.replaceAll(
      regexShort,
      '{{IMAGE: $url$dimSuffix}}',
    );
  });

  return processed;
}

int _resolveColumnIndex(double x) {
  int bestIdx = 0;
  double bestDist = double.infinity;
  for (int i = 0; i < PublisherLayoutEngine.kColumnsX.length; i++) {
    final dist = (x - PublisherLayoutEngine.kColumnsX[i]).abs();
    if (dist < bestDist) {
      bestDist = dist;
      bestIdx = i;
    }
  }
  return bestIdx;
}

/// Computes the `(lastColumnIndex 0..2, linesUsedOnSheet 0..189)` for a single [PageLayoutSheet].
({int lastColIndex, int linesUsed}) _measureSheetUsage(PageLayoutSheet sheet) {
  final maxRowPerCol = <int>[0, 0, 0];

  for (final cmd in sheet.commands) {
    if (cmd is DrawTextCommand) {
      final colIdx = _resolveColumnIndex(cmd.x);
      final step = PublisherLayoutEngine.gridStepForFontSize(cmd.fontSize);
      final endRow = ((cmd.y + step - PublisherLayoutEngine.kGridTop) /
              PublisherLayoutEngine.kRowHeight)
          .round()
          .clamp(1, PublisherPageCapacity.kRowsPerColumn);
      maxRowPerCol[colIdx] = math.max(maxRowPerCol[colIdx], endRow);
    } else if (cmd is DrawImageCommand) {
      final colIdx = _resolveColumnIndex(cmd.x);
      final endRow = ((cmd.y + cmd.height - PublisherLayoutEngine.kGridTop) /
              PublisherLayoutEngine.kRowHeight)
          .ceil()
          .clamp(1, PublisherPageCapacity.kRowsPerColumn);
      maxRowPerCol[colIdx] = math.max(maxRowPerCol[colIdx], endRow);
    } else if (cmd is DrawRuleCommand) {
      final colIdx = _resolveColumnIndex(cmd.x1);
      final endRow =
          ((cmd.y1 + (PublisherLayoutEngine.kRowHeight / 2.0) - PublisherLayoutEngine.kGridTop) /
                  PublisherLayoutEngine.kRowHeight)
              .round()
              .clamp(1, PublisherPageCapacity.kRowsPerColumn);
      maxRowPerCol[colIdx] = math.max(maxRowPerCol[colIdx], endRow);
    }
  }

  int lastColUsed = 0;
  for (int c = 2; c >= 0; c--) {
    if (maxRowPerCol[c] > 0) {
      lastColUsed = c;
      break;
    }
  }

  final int linesUsed =
      (lastColUsed * PublisherPageCapacity.kRowsPerColumn) + maxRowPerCol[lastColUsed];
  return (lastColIndex: lastColUsed, linesUsed: linesUsed);
}

/// Computes the total baseline-grid lines used across all sheets in a compiled [PageDisplayList]
/// (each sheet has up to 189 grid lines: 3 columns × 63 rows).
int measureDisplayListGridLines(PageDisplayList displayList) {
  if (displayList.pages.isEmpty) return 0;
  int totalLines = 0;
  for (final sheet in displayList.pages) {
    final usage = _measureSheetUsage(sheet);
    totalLines += usage.linesUsed;
  }
  return totalLines;
}

/// Evaluates live baseline-grid capacity and overflow in pure Dart (< 2 ms).
PublisherPageCapacity analyzePublisherCapacity(
  String rawText, {
  Map<String, Map<String, dynamic>>? shortNameImages,
}) {
  if (rawText.trim().isEmpty) {
    return const PublisherPageCapacity(
      pageCount: 0,
      currentColumn: 1,
      linesUsedOnPage: 0,
      overflowLines: 0,
    );
  }

  final expanded = shortNameImages != null && shortNameImages.isNotEmpty
      ? expandImageShortcodesForLayout(rawText, shortNameImages)
      : rawText;

  final displayList = PublisherLayoutEngine.compileToDisplayList(
    fanzineId: 'capacity_preview',
    rawMarkdown: expanded,
    includeChrome: false,
  );

  if (displayList.pages.isEmpty) {
    return const PublisherPageCapacity(
      pageCount: 0,
      currentColumn: 1,
      linesUsedOnPage: 0,
      overflowLines: 0,
    );
  }

  if (displayList.pages.length == 1) {
    final usage = _measureSheetUsage(displayList.pages.first);
    return PublisherPageCapacity(
      pageCount: 1,
      currentColumn: usage.lastColIndex + 1,
      linesUsedOnPage: usage.linesUsed,
      overflowLines: 0,
    );
  }

  // Overflowing across multiple pages
  int overflowLines = 0;
  for (int p = 1; p < displayList.pages.length; p++) {
    if (p < displayList.pages.length - 1) {
      overflowLines += PublisherPageCapacity.kLinesPerPage;
    } else {
      final lastUsage = _measureSheetUsage(displayList.pages[p]);
      overflowLines += math.max(1, lastUsage.linesUsed);
    }
  }

  return PublisherPageCapacity(
    pageCount: displayList.pages.length,
    currentColumn: PublisherPageCapacity.kColumnsPerPage,
    linesUsedOnPage: PublisherPageCapacity.kLinesPerPage,
    overflowLines: overflowLines,
  );
}

/// Splits [rawText] into `page1Text` (the maximum prefix that fits on a single 2000x3200 page)
/// and `overflowText` (the remaining markdown preserving raw tags like `{{img01}}` and `[[Person]]`).
({String page1Text, String overflowText}) splitOverflowText(
  String rawText, {
  Map<String, Map<String, dynamic>>? shortNameImages,
}) {
  bool fitsSinglePage(String candidate) {
    if (candidate.trim().isEmpty) return true;
    final expanded = shortNameImages != null && shortNameImages.isNotEmpty
        ? expandImageShortcodesForLayout(candidate, shortNameImages)
        : candidate;
    final dl = PublisherLayoutEngine.compileToDisplayList(
      fanzineId: 'split_check',
      rawMarkdown: expanded,
      includeChrome: false,
    );
    return dl.pageCount <= 1;
  }

  if (fitsSinglePage(rawText)) {
    return (page1Text: rawText, overflowText: '');
  }

  final rawLines = rawText.split('\n');
  int low = 0;
  int high = rawLines.length;

  // Binary search maximum number of lines fitting on page 1
  while (low < high) {
    final int mid = (low + high + 1) >> 1;
    final candidate = rawLines.sublist(0, mid).join('\n');
    if (fitsSinglePage(candidate)) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }

  String page1 = rawLines.sublist(0, low).join('\n').trimRight();
  String overflow = rawLines.sublist(low).join('\n').trimLeft();

  // If the first overflow line is a very long single paragraph that pushes onto page 2,
  // split inside that paragraph at the exact word boundary so page 1 stays full.
  if (low < rawLines.length) {
    final nextLine = rawLines[low];
    final words = nextLine.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length > 1 &&
        !nextLine.trimLeft().startsWith('{{') &&
        !nextLine.trimLeft().startsWith('[[')) {
      final prefixBase = rawLines.sublist(0, low).join('\n');
      int wLow = 0;
      int wHigh = words.length;
      while (wLow < wHigh) {
        final int wMid = (wLow + wHigh + 1) >> 1;
        final linePart = words.sublist(0, wMid).join(' ');
        final candidate = prefixBase.isEmpty ? linePart : '$prefixBase\n$linePart';
        if (fitsSinglePage(candidate)) {
          wLow = wMid;
        } else {
          wHigh = wMid - 1;
        }
      }

      if (wLow > 0 && wLow < words.length) {
        final fitPart = words.sublist(0, wLow).join(' ');
        final remPart = words.sublist(wLow).join(' ');
        page1 = (prefixBase.isEmpty ? fitPart : '$prefixBase\n$fitPart').trimRight();
        final restLines = rawLines.sublist(low + 1).join('\n').trimLeft();
        overflow = restLines.isEmpty ? remPart : '$remPart\n$restLines';
      }
    }
  }

  return (page1Text: page1, overflowText: overflow.trim());
}
