import 'dart:math' as math;

import '../models/comment_markup.dart';
import '../models/page_display_list.dart';
import '../utils/text_html_renderer.dart';
import 'font_metrics.dart';

/// Enumerates the supported block elements in the publisher markdown syntax.
enum LayoutBlockType {
  text,
  h1,
  h2,
  h3,
  h4,
  bullet,
  image,
  templateBlock,
  columnBreak,
  pageBreak,
  noGap,
  horizontalRule,
}

/// Internal intermediate representation of a tokenized markdown layout block.
class LayoutBlock {
  final LayoutBlockType type;
  final String content;
  final String raw;
  final String url;
  final int? templateNum;
  final int? targetRow;
  final double? width;
  final double? height;
  final double? aspectRatio;
  final int? sourceStartOffset;
  final int? sourceEndOffset;
  final String? commentId;
  final bool isCommentReply;
  final String? replyToCommentId;
  final bool isItalic;
  final bool isSyntheticCommentHeader;

  const LayoutBlock({
    required this.type,
    this.content = '',
    this.raw = '',
    this.url = '',
    this.templateNum,
    this.targetRow,
    this.width,
    this.height,
    this.aspectRatio,
    this.sourceStartOffset,
    this.sourceEndOffset,
    this.commentId,
    this.isCommentReply = false,
    this.replyToCommentId,
    this.isItalic = false,
    this.isSyntheticCommentHeader = false,
  });
}

/// Pure Dart layout and typesetting engine for 2000x3200 multi-column publisher pages.
/// Operates on the strict 63-row (49px) baseline grid, balances columns across pages,
/// and produces a deterministic [PageDisplayList] with baked HTML for visual rasterization and instant reading.
class PublisherLayoutEngine {
  /// Physical canvas width in pixels (standard 5:8 publishing plate).
  static const double kPageWidth = 2000.0;

  /// Physical canvas height in pixels.
  static const double kPageHeight = 3200.0;

  /// Top coordinate of the 49px baseline grid.
  static const double kGridTop = 33.0;

  /// Baseline row height in pixels (3087 / 49 = 63 exact rows per column).
  static const double kRowHeight = 49.0;

  /// Maximum vertical Y coordinate before triggering a column or page break.
  static const double kMaxY = 3120.0;

  /// Horizontal X offset for each of the three standard columns.
  static const List<double> kColumnsX = [33.0, 696.0, 1359.0];

  /// Standard column width in pixels.
  static const double kColumnWidth = 608.0;

  /// Total usable vertical pixels available per column (3120 - 33 = 3087).
  static const double kUsableColumnHeight = 3087.0;

  /// Standard publishing page aspect ratio (5:8 = 0.625).
  static const double kStandardPageAspectRatio = 0.625;

  /// Snaps a vertical [y] coordinate to the nearest subsequent baseline grid row.
  static double snapToGrid(double y) {
    if (y <= kGridTop) return kGridTop;
    final int rows = ((y - kGridTop) / kRowHeight).ceil();
    return kGridTop + (rows * kRowHeight);
  }

  /// Returns the strict grid-multiple vertical advance for a line of [fontSize].
  /// Any font taller than [kRowHeight] occupies the exact integer number of rows needed.
  static double gridStepForFontSize(double fontSize) {
    final int rows = (fontSize / kRowHeight).ceil();
    return math.max(1, rows) * kRowHeight;
  }

  /// Calculates the proportional height of an image scaled to fill [kColumnWidth],
  /// preserving its natural aspect ratio.
  static double calculateImageDrawHeight({
    double? width,
    double? height,
    double? aspectRatio,
    double fallbackAspectRatio = kStandardPageAspectRatio,
  }) {
    if (aspectRatio != null && aspectRatio > 0) {
      return kColumnWidth / aspectRatio;
    }
    if (width != null && height != null && width > 0 && height > 0) {
      return kColumnWidth * (height / width);
    }
    return kColumnWidth / fallbackAspectRatio;
  }

  /// Generates the standard physical page chrome (outer 11px border frame
  /// and two internal vertical column dividers at x=663 and x=1326).
  /// Returns a fresh growable List containing const DrawCommand objects.
  static List<DrawCommand> createDefaultPageChrome() {
    return [
      // Outer border frame (11px stroke width outline)
      const DrawRectCommand(
        x: 5.0,
        y: 5.0,
        width: 1989.0, // (2000 - 6) - 5
        height: 3189.0, // (3200 - 6) - 5
        borderColor: '#000000',
        borderWidth: 11.0,
      ),
      // Column divider line between Column 1 and Column 2
      const DrawRectCommand(
        x: 663.0,
        y: 99.0,
        width: 11.0,
        height: 3002.0, // 3101 - 99
        fillColor: '#000000',
      ),
      // Column divider line between Column 2 and Column 3
      const DrawRectCommand(
        x: 1326.0,
        y: 99.0,
        width: 11.0,
        height: 3002.0, // 3101 - 99
        fillColor: '#000000',
      ),
    ];
  }

  /// Helper to extract optional width, height, and aspect ratio from image parameter tokens.
  static Map<String, double?> _extractImageDimensions(String rawParams) {
    double? width;
    double? height;
    double? ratio;

    final dimMatch = RegExp(r'(\d+)\s*[xX]\s*(\d+)').firstMatch(rawParams);
    if (dimMatch != null) {
      width = double.tryParse(dimMatch.group(1) ?? '');
      height = double.tryParse(dimMatch.group(2) ?? '');
    }

    final wMatch = RegExp(r'width=(\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(rawParams);
    if (wMatch != null) {
      width = double.tryParse(wMatch.group(1) ?? '');
    }

    final hMatch = RegExp(r'height=(\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(rawParams);
    if (hMatch != null) {
      height = double.tryParse(hMatch.group(1) ?? '');
    }

    final rMatch = RegExp(r'(?:ratio|aspectRatio)=(\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(rawParams);
    if (rMatch != null) {
      ratio = double.tryParse(rMatch.group(1) ?? '');
    }

    if (ratio == null && width != null && height != null && height > 0) {
      ratio = width / height;
    }

    return {'width': width, 'height': height, 'aspectRatio': ratio};
  }

  /// Strips raw wikilink brackets and `|user:...` / `|address:...` metadata
  /// (e.g. `[[Maureen Hanley|user:uid_123|address:Camp Douglas, WI]]` -> `Maureen Hanley`)
  /// and bold markdown markers (`**...**`) for visual typesetting on the print plate,
  /// while keeping the raw wikilink intact in [PageLayoutSheet.extractedText].
  static String _toVisualDisplayText(String raw) {
    if (raw.isEmpty) return raw;
    var cleaned = raw.replaceAllMapped(RegExp(r'\[\[(.*?)\]\]'), (match) {
      final inner = match.group(1) ?? '';
      final pipeIdx = inner.indexOf('|');
      final label = (pipeIdx >= 0 ? inner.substring(0, pipeIdx) : inner).trim();
      return label;
    });
    cleaned = cleaned.replaceAllMapped(
      RegExp(r'\*\*(.+?)\*\*'),
          (match) => match.group(1) ?? '',
    );
    return cleaned;
  }

  /// Parses continuous raw markdown into structured [LayoutBlock] tokens.
  /// Identifies headings, bullets, horizontal rules, images, composite templates,
  /// paired `{{COMMENT}}` / `{{REPLY}}` blocks, and column/page breaks.
  static List<LayoutBlock> parseMarkdownToBlocks(
    String rawText, {
    Map<String, CommentMarkupMetadata>? commentMetadata,
    CommentMarkupMetadata? Function(String commentId)? commentMetadataResolver,
  }) {
    final List<LayoutBlock> blocks = [];
    String currentParagraph = '';
    int? paragraphStartOffset;
    int? paragraphEndOffset;

    String? activeCommentId;
    bool activeCommentIsReply = false;
    String? activeReplyToCommentId;

    final imageRegex = RegExp(r'^(?:\{\{|\[\[)IMAGE(?::\s*(.*?))?(?:\}\}|\]\])$', caseSensitive: false);
    final templateRegex = RegExp(r'^(?:\{\{|\[\[)TEMPLATE_(\d+):\s*([^|]+)\s*\|\s*(.*?)(?:\}\}|\]\])$', caseSensitive: false);
    final colBreakRegex = RegExp(r'^(?:\{\{|\[\[)COLUMN_BREAK(?:\}\}|\]\])$', caseSensitive: false);
    final pageBreakRegex = RegExp(r'^(?:\{\{|\[\[)PAGE_BREAK(?:\}\}|\]\])$', caseSensitive: false);
    final noGapRegex = RegExp(r'^(?:\{\{|\[\[)NO_GAP(?:\}\}|\]\])$', caseSensitive: false);
    final hrRegex = RegExp(r'^(?:-{3,}|\*{3,}|_{3,})$');
    final rowParamRegex = RegExp(r'^row=(\d+)\s*\|\s*(.*)$', caseSensitive: false);

    void addTaggedBlock(LayoutBlock block) {
      if (activeCommentId == null) {
        blocks.add(block);
        return;
      }
      final bool applyItalic = activeCommentIsReply &&
          (block.type == LayoutBlockType.text ||
              block.type == LayoutBlockType.bullet);
      blocks.add(LayoutBlock(
        type: block.type,
        content: block.content,
        raw: block.raw,
        url: block.url,
        templateNum: block.templateNum,
        targetRow: block.targetRow,
        width: block.width,
        height: block.height,
        aspectRatio: block.aspectRatio,
        sourceStartOffset: block.sourceStartOffset,
        sourceEndOffset: block.sourceEndOffset,
        commentId: activeCommentId,
        isCommentReply: activeCommentIsReply,
        replyToCommentId: activeReplyToCommentId,
        isItalic: applyItalic || block.isItalic,
        isSyntheticCommentHeader: block.isSyntheticCommentHeader,
      ));
    }

    void commitParagraph() {
      final pText = currentParagraph.trim();
      final int? startOff = paragraphStartOffset;
      final int? endOff = paragraphEndOffset;
      currentParagraph = '';
      paragraphStartOffset = null;
      paragraphEndOffset = null;
      if (pText.isEmpty) return;

      final mImg = imageRegex.firstMatch(pText);
      final mTmpl = templateRegex.firstMatch(pText);
      final mCb = colBreakRegex.firstMatch(pText);
      final mPb = pageBreakRegex.firstMatch(pText);
      final mNg = noGapRegex.firstMatch(pText);

      if (mImg != null) {
        final rawArg = mImg.group(1)?.trim() ?? '';
        final parts = rawArg.split('|');
        final url = parts[0].trim();
        final rawParams = parts.length > 1 ? parts.sublist(1).join('|') : '';
        final dims = _extractImageDimensions(rawParams);

        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.image,
          url: url,
          raw: pText,
          width: dims['width'],
          height: dims['height'],
          aspectRatio: dims['aspectRatio'],
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (mTmpl != null) {
        final tNum = int.tryParse(mTmpl.group(1) ?? '1') ?? 1;
        final tUrl = mTmpl.group(2)?.trim() ?? '';
        final rest = mTmpl.group(3)?.trim() ?? '';

        int? targetRow;
        String captionText = rest;
        final rowMatch = rowParamRegex.firstMatch(rest);
        if (rowMatch != null) {
          targetRow = int.tryParse(rowMatch.group(1) ?? '');
          captionText = rowMatch.group(2)?.trim() ?? '';
        }

        final dims = _extractImageDimensions(rest);

        addTaggedBlock(const LayoutBlock(type: LayoutBlockType.columnBreak));
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.templateBlock,
          templateNum: tNum,
          url: tUrl,
          content: captionText,
          targetRow: targetRow,
          raw: pText,
          width: dims['width'],
          height: dims['height'],
          aspectRatio: dims['aspectRatio'],
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
        addTaggedBlock(const LayoutBlock(type: LayoutBlockType.columnBreak));
      } else if (mCb != null ||
          pText.toLowerCase() == 'column-break' ||
          pText.toLowerCase() == 'column_break') {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.columnBreak,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (mPb != null ||
          pText.toLowerCase() == 'page-break' ||
          pText.toLowerCase() == 'page_break') {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.pageBreak,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (mNg != null) {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.noGap,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (hrRegex.hasMatch(pText)) {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.horizontalRule,
          raw: pText,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (pText.startsWith('#### ')) {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.h4,
          content: pText.substring(5).trim(),
          raw: pText,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (pText.startsWith('### ')) {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.h3,
          content: pText.substring(4).trim(),
          raw: pText,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (pText.startsWith('## ')) {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.h2,
          content: pText.substring(3).trim(),
          raw: pText,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (pText.startsWith('# ')) {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.h1,
          content: pText.substring(2).trim(),
          raw: pText,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else if (pText.startsWith('* ') || pText.startsWith('- ')) {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.bullet,
          content: pText.substring(2).trim(),
          raw: pText,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      } else {
        addTaggedBlock(LayoutBlock(
          type: LayoutBlockType.text,
          content: pText,
          raw: pText,
          sourceStartOffset: startOff,
          sourceEndOffset: endOff,
        ));
      }
    }

    final lines = rawText.split('\n');
    int lineCursor = 0;
    for (final line in lines) {
      final int lineStart = lineCursor;
      final int lineEnd = lineCursor + line.length;
      lineCursor = lineEnd + 1;

      final cleanLine = line.trim();

      if (activeCommentId != null &&
          (CommentMarkupParser.isClosingTag(
                cleanLine,
                expectReply: activeCommentIsReply,
              ) ||
              CommentMarkupParser.isClosingTag(cleanLine))) {
        commitParagraph();
        activeCommentId = null;
        activeCommentIsReply = false;
        activeReplyToCommentId = null;
        continue;
      }

      final openComment = CommentMarkupParser.matchOpeningTag(cleanLine);
      if (openComment != null) {
        commitParagraph();
        activeCommentId = openComment.commentId;
        activeCommentIsReply = openComment.isReply;
        final meta = commentMetadataResolver?.call(openComment.commentId) ??
            commentMetadata?[openComment.commentId];
        activeReplyToCommentId =
            openComment.replyToCommentId ?? meta?.replyToCommentId;

        if (meta != null) {
          final headerMd =
              meta.toHeaderMarkdown(isReply: openComment.isReply);
          if (headerMd.isNotEmpty) {
            final headerBlocks = parseMarkdownToBlocks(headerMd);
            for (final hb in headerBlocks) {
              blocks.add(LayoutBlock(
                type: hb.type,
                content: hb.content,
                raw: hb.raw,
                url: hb.url,
                templateNum: hb.templateNum,
                targetRow: hb.targetRow,
                width: hb.width,
                height: hb.height,
                aspectRatio: hb.aspectRatio,
                sourceStartOffset: lineStart,
                sourceEndOffset: lineEnd,
                commentId: activeCommentId,
                isCommentReply: activeCommentIsReply,
                replyToCommentId: activeReplyToCommentId,
                isItalic: hb.isItalic,
                isSyntheticCommentHeader: true,
              ));
            }
          }
        }
        continue;
      }

      if (cleanLine.isEmpty) {
        commitParagraph();
      } else if (cleanLine.startsWith('# ') ||
          cleanLine.startsWith('## ') ||
          cleanLine.startsWith('### ') ||
          cleanLine.startsWith('#### ') ||
          cleanLine.startsWith('* ') ||
          cleanLine.startsWith('- ') ||
          cleanLine.startsWith('{{') ||
          cleanLine.startsWith('[[') ||
          hrRegex.hasMatch(cleanLine)) {
        commitParagraph();
        currentParagraph = cleanLine;
        paragraphStartOffset = lineStart;
        paragraphEndOffset = lineEnd;
        commitParagraph();
      } else {
        if (currentParagraph.isNotEmpty) {
          currentParagraph += ' $cleanLine';
          paragraphEndOffset = lineEnd;
        } else {
          currentParagraph = cleanLine;
          paragraphStartOffset = lineStart;
          paragraphEndOffset = lineEnd;
        }
      }
    }

    commitParagraph();
    return blocks;
  }

  /// Fast measurement evaluating the exact number of pages resulting from [rawMarkdown]
  /// using the pure Dart typographical tables without allocating canvases or images.
  static int measurePageCount(String rawMarkdown) {
    if (rawMarkdown.trim().isEmpty) return 0;
    final displayList = compileToDisplayList(
      fanzineId: 'measure',
      rawMarkdown: rawMarkdown,
      includeChrome: false,
      includeHtml: false,
    );
    return displayList.pageCount;
  }

  /// Resolves the 0-based manuscript sheet index in [displayList] that contains
  /// [cursorOffset] in the raw markdown source string.
  static int resolveSheetIndexForCursor(
    PageDisplayList displayList,
    int cursorOffset,
  ) {
    if (displayList.pages.isEmpty) return 0;
    if (cursorOffset <= 0) return 0;

    for (int i = 0; i < displayList.pages.length; i++) {
      final meta = displayList.pages[i].metadata;
      final int? endOff = (meta['sourceEndOffset'] as num?)?.toInt();
      if (endOff != null && cursorOffset <= endOff) {
        return i;
      }
    }
    return displayList.pages.length - 1;
  }

  /// Typesets continuous [rawMarkdown] across 2000x3200 3-column physical sheets.
  /// Enforces line wrapping, strict 49px baseline grid alignment, and bottom-aligned
  /// natural-aspect-ratio images, producing a [PageDisplayList] with baked HTML.
  static PageDisplayList compileToDisplayList({
    required String fanzineId,
    required String rawMarkdown,
    String templateId = 'basic_text',
    int startPageNumber = 1,
    bool includeChrome = true,
    bool includeHtml = true,
    Map<String, dynamic> metadata = const {},
    Map<String, String>? userHandles,
    Map<String, String>? userNames,
    Map<String, String>? addressMap,
    String? Function(String uid)? userHandleResolver,
    String? Function(String address)? addressResolver,
    Map<String, CommentMarkupMetadata>? commentMetadata,
    CommentMarkupMetadata? Function(String commentId)? commentMetadataResolver,
  }) {
    if (rawMarkdown.trim().isEmpty) {
      return PageDisplayList(
        fanzineId: fanzineId,
        templateId: templateId,
        pages: const [],
        metadata: metadata,
      );
    }

    final List<LayoutBlock> blocks = parseMarkdownToBlocks(
      rawMarkdown,
      commentMetadata: commentMetadata,
      commentMetadataResolver: commentMetadataResolver,
    );
    final List<PageLayoutSheet> resultPages = [];

    List<DrawCommand> activeCommands = includeChrome
        ? createDefaultPageChrome()
        : <DrawCommand>[];
    int colIndex = 0;
    double currentY = kGridTop;
    final List<String> currentPageTextParts = [];
    final List<String> currentPageCommentIds = [];
    final Map<String, String> currentPageCommentFingerprints = {};
    String? openSheetCommentId;
    bool openSheetIsReply = false;
    String? openSheetReplyTo;
    final List<String> openSheetCommentParts = [];

    int pageSequenceIndex = 0;
    int? currentPageStartOffset;
    int? currentPageEndOffset;

    void trackSourceSpan(int? startOff, int? endOff) {
      if (startOff != null) {
        currentPageStartOffset = currentPageStartOffset == null
            ? startOff
            : math.min(currentPageStartOffset!, startOff);
      }
      if (endOff != null) {
        currentPageEndOffset = currentPageEndOffset == null
            ? endOff
            : math.max(currentPageEndOffset!, endOff);
      }
    }

    void recordCommentOnSheet(String? commentId) {
      if (commentId == null || commentId.isEmpty) return;
      if (!currentPageCommentIds.contains(commentId)) {
        currentPageCommentIds.add(commentId);
      }
      final meta = commentMetadataResolver?.call(commentId) ??
          commentMetadata?[commentId];
      if (meta != null) {
        currentPageCommentFingerprints[commentId] = meta.computeFingerprint();
      }
    }

    void flushOpenSheetComment() {
      if (openSheetCommentId == null) return;
      final formatted = CommentMarkupParser.formatBlock(
        commentId: openSheetCommentId!,
        body: openSheetCommentParts.join('\n\n'),
        isReply: openSheetIsReply,
        replyToCommentId: openSheetReplyTo,
      );
      if (formatted.isNotEmpty) {
        currentPageTextParts.add(formatted);
      }
      openSheetCommentId = null;
      openSheetIsReply = false;
      openSheetReplyTo = null;
      openSheetCommentParts.clear();
    }

    void appendSheetTextPart(
      String part, {
      String? commentId,
      bool isReply = false,
      String? replyTo,
      bool isSyntheticHeader = false,
    }) {
      recordCommentOnSheet(commentId);
      if (isSyntheticHeader) return;
      final trimmed = part.trim();
      if (trimmed.isEmpty) return;

      if (commentId == null) {
        flushOpenSheetComment();
        currentPageTextParts.add(trimmed);
        return;
      }

      if (openSheetCommentId != commentId) {
        flushOpenSheetComment();
        openSheetCommentId = commentId;
        openSheetIsReply = isReply;
        openSheetReplyTo = replyTo;
      }
      openSheetCommentParts.add(trimmed);
    }

    void finalizeCurrentPage() {
      flushOpenSheetComment();
      final pageNum = startPageNumber + pageSequenceIndex;
      final pageExtractedText = currentPageTextParts.join('\n\n').trim();

      // Pre-bake static HTML per page using TextHtmlRenderer (skipped during fast preview/diff passes)
      final pageExtractedTextHtml = includeHtml
          ? TextHtmlRenderer.renderToHtml(
              pageExtractedText,
              userHandles: userHandles,
              userNames: userNames,
              addressMap: addressMap,
              userHandleResolver: userHandleResolver,
              addressResolver: addressResolver,
              commentMetadata: commentMetadata,
              commentMetadataResolver: commentMetadataResolver,
            )
          : '';

      resultPages.add(PageLayoutSheet(
        pageNumber: pageNum,
        width: kPageWidth.toInt(),
        height: kPageHeight.toInt(),
        commands: List<DrawCommand>.from(activeCommands),
        extractedText: pageExtractedText,
        extractedTextHtml: pageExtractedTextHtml,
        referencedCommentIds: List<String>.from(currentPageCommentIds),
        metadata: {
          'columnCount': 3,
          'baselineRowHeight': kRowHeight,
          'rowsPerColumn': 63,
          if (currentPageCommentFingerprints.isNotEmpty)
            'commentFingerprints':
                Map<String, String>.from(currentPageCommentFingerprints),
          if (currentPageStartOffset != null)
            'sourceStartOffset': currentPageStartOffset,
          if (currentPageEndOffset != null)
            'sourceEndOffset': currentPageEndOffset,
        },
      ));

      pageSequenceIndex++;
      activeCommands = includeChrome
          ? createDefaultPageChrome()
          : <DrawCommand>[];
      colIndex = 0;
      currentY = kGridTop;
      currentPageTextParts.clear();
      currentPageCommentIds.clear();
      currentPageCommentFingerprints.clear();
      currentPageStartOffset = null;
      currentPageEndOffset = null;
    }

    void advanceToNextColumn() {
      colIndex++;
      currentY = kGridTop;
      if (colIndex >= 3) {
        finalizeCurrentPage();
      }
    }

    for (int bIdx = 0; bIdx < blocks.length; bIdx++) {
      final block = blocks[bIdx];

      // 0. No-Gap Control Token (handled by preceding block's lookahead)
      if (block.type == LayoutBlockType.noGap) {
        continue;
      }

      // 1. Column Break Token
      if (block.type == LayoutBlockType.columnBreak) {
        if (currentY > kGridTop) {
          advanceToNextColumn();
        }
        continue;
      }

      // 1a. Page Break Token
      if (block.type == LayoutBlockType.pageBreak) {
        final bool isExplicitRepeat =
            bIdx > 0 && blocks[bIdx - 1].type == LayoutBlockType.pageBreak;
        if (currentY > kGridTop ||
            colIndex > 0 ||
            currentPageTextParts.isNotEmpty ||
            openSheetCommentParts.isNotEmpty ||
            isExplicitRepeat) {
          finalizeCurrentPage();
        }
        continue;
      }

      // 1b. Horizontal Rule Divider (occupies 1 exact 49px baseline row)
      if (block.type == LayoutBlockType.horizontalRule) {
        if (currentY + kRowHeight > kMaxY) {
          advanceToNextColumn();
        }
        trackSourceSpan(block.sourceStartOffset, block.sourceEndOffset);
        final double x = kColumnsX[colIndex];
        final double ruleY = currentY + (kRowHeight / 2.0);
        activeCommands.add(DrawRuleCommand(
          x1: x,
          y1: ruleY,
          x2: x + kColumnWidth,
          y2: ruleY,
          strokeColor: '#000000',
          strokeWidth: 3.0,
        ));
        currentY += kRowHeight;
        appendSheetTextPart(
          '---',
          commentId: block.commentId,
          isReply: block.isCommentReply,
          replyTo: block.replyToCommentId,
          isSyntheticHeader: block.isSyntheticCommentHeader,
        );
        continue;
      }

      // 2. Standalone Inline Image Block
      if (block.type == LayoutBlockType.image) {
        final targetUrl = block.url;
        final double drawHeight = calculateImageDrawHeight(
          width: block.width,
          height: block.height,
          aspectRatio: block.aspectRatio,
        );
        final int rowsNeeded = math.max(1, (drawHeight / kRowHeight).ceil());
        final double totalImageBlockHeight = rowsNeeded * kRowHeight;

        if (currentY + totalImageBlockHeight > kMaxY) {
          advanceToNextColumn();
        }
        trackSourceSpan(block.sourceStartOffset, block.sourceEndOffset);

        final double x = kColumnsX[colIndex];
        // Bottom-align image flush against the bottom grid line of its displaced rows
        final double y = currentY + (totalImageBlockHeight - drawHeight);

        activeCommands.add(DrawImageCommand(
          url: targetUrl,
          x: x,
          y: y,
          width: kColumnWidth,
          height: drawHeight,
          fit: 'contain',
        ));

        currentY += totalImageBlockHeight;
        appendSheetTextPart(
          '{{IMAGE: $targetUrl}}',
          commentId: block.commentId,
          isReply: block.isCommentReply,
          replyTo: block.replyToCommentId,
          isSyntheticHeader: block.isSyntheticCommentHeader,
        );
        continue;
      }

      // 3. Composite Image & Caption Template Block (Template 1)
      if (block.type == LayoutBlockType.templateBlock && block.templateNum == 1) {
        final targetUrl = block.url;
        final caption = block.content;
        final visualCaption = _toVisualDisplayText(caption);
        final targetRow = block.targetRow;

        final double imgHeight = calculateImageDrawHeight(
          width: block.width,
          height: block.height,
          aspectRatio: block.aspectRatio,
        );
        const double captionFontSize = 40.0;
        final double captionStep = gridStepForFontSize(captionFontSize); // 49.0px

        final linesToDraw = FontMetrics.wrapWords(
          visualCaption,
          kColumnWidth,
          fontFamily: 'Arimo',
          fontSize: captionFontSize,
        );

        final double totalTextHeight = linesToDraw.length * captionStep;
        double x = kColumnsX[colIndex];

        if (targetRow != null) {
          double targetYBottom = kGridTop + (targetRow * kRowHeight);
          double targetYTop = targetYBottom - imgHeight;

          if (currentY > targetYTop || targetYBottom + totalTextHeight > kMaxY) {
            advanceToNextColumn();
            x = kColumnsX[colIndex];
            targetYBottom = kGridTop + (targetRow * kRowHeight);
            targetYTop = targetYBottom - imgHeight;
          }

          activeCommands.add(DrawImageCommand(
            url: targetUrl,
            x: x,
            y: targetYTop,
            width: kColumnWidth,
            height: imgHeight,
            fit: 'contain',
          ));

          // Caption begins strictly on the grid line directly below the image
          double captionY = targetYBottom;
          for (final line in linesToDraw) {
            if (captionY + captionStep > kMaxY) {
              advanceToNextColumn();
              x = kColumnsX[colIndex];
              captionY = currentY;
            }
            activeCommands.add(DrawTextCommand(
              text: line,
              x: x,
              y: captionY,
              fontFamily: 'Arimo',
              fontSize: captionFontSize,
              color: '#1a1a1a',
              textAlign: 'left',
            ));
            captionY += captionStep;
          }

          currentY = linesToDraw.isNotEmpty ? captionY + kRowHeight : captionY;
        } else {
          final int imgRowsNeeded = math.max(1, (imgHeight / kRowHeight).ceil());
          final double imgBlockHeight = imgRowsNeeded * kRowHeight;
          final double totalBlockHeight = imgBlockHeight + totalTextHeight;

          if (currentY + totalBlockHeight > kMaxY) {
            advanceToNextColumn();
            x = kColumnsX[colIndex];
          }

          // Bottom-align image flush against the bottom grid line of its displaced rows
          final double imgY = currentY + (imgBlockHeight - imgHeight);

          activeCommands.add(DrawImageCommand(
            url: targetUrl,
            x: x,
            y: imgY,
            width: kColumnWidth,
            height: imgHeight,
            fit: 'contain',
          ));

          // Caption begins strictly on the grid line directly below the image block
          double captionY = currentY + imgBlockHeight;
          for (final line in linesToDraw) {
            if (captionY + captionStep > kMaxY) {
              advanceToNextColumn();
              x = kColumnsX[colIndex];
              captionY = currentY;
            }
            activeCommands.add(DrawTextCommand(
              text: line,
              x: x,
              y: captionY,
              fontFamily: 'Arimo',
              fontSize: captionFontSize,
              color: '#1a1a1a',
              textAlign: 'left',
            ));
            captionY += captionStep;
          }

          currentY = linesToDraw.isNotEmpty ? captionY + kRowHeight : captionY;
        }

        trackSourceSpan(block.sourceStartOffset, block.sourceEndOffset);
        appendSheetTextPart(
          '{{TEMPLATE_1: $targetUrl | $caption}}',
          commentId: block.commentId,
          isReply: block.isCommentReply,
          replyTo: block.replyToCommentId,
          isSyntheticHeader: block.isSyntheticCommentHeader,
        );
        continue;
      }

      // 4. Text, Heading, and Bullet Blocks
      double fontSize = 40.0;
      String fontFamily = 'Arimo';
      bool isBold = false;
      bool isItalic = block.isItalic;

      if (block.type == LayoutBlockType.h1) {
        fontSize = 60.0;
        fontFamily = 'Anton';
        isBold = false;
      } else if (block.type == LayoutBlockType.h2) {
        fontSize = 46.0;
        fontFamily = 'Anton';
        isBold = false;
      } else if (block.type == LayoutBlockType.h3) {
        fontSize = 40.0;
        fontFamily = 'Anton';
        isBold = false;
      } else if (block.type == LayoutBlockType.h4) {
        fontSize = 30.0;
        fontFamily = 'Arimo';
        isBold = false;
        isItalic = true;
      } else {
        fontSize = 40.0;
        fontFamily = 'Arimo';
        isBold = false;
      }

      // Every line advances by an exact multiple of kRowHeight (H1 = 98px, all others = 49px)
      final double step = gridStepForFontSize(fontSize);

      final isBullet = block.type == LayoutBlockType.bullet;
      final visualContent = _toVisualDisplayText(block.content);
      final textToWrap = isBullet ? '    $visualContent' : visualContent;

      final linesToDraw = FontMetrics.wrapWords(
        textToWrap,
        kColumnWidth,
        fontFamily: fontFamily,
        fontSize: fontSize,
        isBold: isBold,
        isItalic: isItalic,
      );

      final List<String> currentParagraphRenderedLines = [];
      bool didSplitAcrossPage = false;
      int paragraphSearchOffset = block.sourceStartOffset ?? 0;
      int? pendingNextPageStartOffset;

      for (int i = 0; i < linesToDraw.length; i++) {
        final line = linesToDraw[i];

        if (currentY + step > kMaxY) {
          final bool willFinalizePage = (colIndex + 1) >= 3;
          if (willFinalizePage && currentParagraphRenderedLines.isNotEmpty) {
            final partialText = _formatBlockMarkdown(
              block.type,
              currentParagraphRenderedLines.join(' '),
            );
            if (partialText.isNotEmpty) {
              appendSheetTextPart(
                partialText,
                commentId: block.commentId,
                isReply: block.isCommentReply,
                replyTo: block.replyToCommentId,
                isSyntheticHeader: block.isSyntheticCommentHeader,
              );
            }
            if (block.sourceStartOffset != null && block.sourceEndOffset != null) {
              final exact = _findExactParagraphSplitOffset(
                rawMarkdown: rawMarkdown,
                blockStart: block.sourceStartOffset!,
                blockEnd: block.sourceEndOffset!,
                searchFromOffset: paragraphSearchOffset,
                renderedLines: currentParagraphRenderedLines,
              );
              if (exact != null) {
                currentPageStartOffset ??= block.sourceStartOffset;
                currentPageEndOffset = exact.splitEnd;
                paragraphSearchOffset = exact.nextStart;
                pendingNextPageStartOffset = exact.nextStart;
              } else {
                final int spanLen =
                    block.sourceEndOffset! - block.sourceStartOffset!;
                final double ratio = linesToDraw.isNotEmpty
                    ? (i / linesToDraw.length).clamp(0.0, 1.0)
                    : 1.0;
                final int splitOffset =
                    block.sourceStartOffset! + (spanLen * ratio).round();
                currentPageStartOffset ??= block.sourceStartOffset;
                currentPageEndOffset = splitOffset;
                pendingNextPageStartOffset = splitOffset;
              }
            }
            currentParagraphRenderedLines.clear();
            didSplitAcrossPage = true;
          }
          advanceToNextColumn();
        }

        if (i == 0 && !didSplitAcrossPage) {
          if (block.sourceStartOffset != null) {
            currentPageStartOffset ??= block.sourceStartOffset;
          }
        } else if (didSplitAcrossPage && currentPageStartOffset == null) {
          if (pendingNextPageStartOffset != null) {
            currentPageStartOffset = pendingNextPageStartOffset;
            pendingNextPageStartOffset = null;
          } else if (block.sourceStartOffset != null &&
              block.sourceEndOffset != null) {
            final int spanLen =
                block.sourceEndOffset! - block.sourceStartOffset!;
            final double ratio = linesToDraw.isNotEmpty
                ? (i / linesToDraw.length).clamp(0.0, 1.0)
                : 0.0;
            currentPageStartOffset =
                block.sourceStartOffset! + (spanLen * ratio).round();
          }
        }

        final double x = kColumnsX[colIndex];
        final bool isLastLine = i == linesToDraw.length - 1;

        if (!isLastLine && block.type == LayoutBlockType.text && linesToDraw.length > 1) {
          final words = line.split(' ').where((w) => w.isNotEmpty).toList();
          if (words.length > 1) {
            double wordsWidth = 0.0;
            for (final w in words) {
              wordsWidth += FontMetrics.measureString(
                w,
                fontFamily: fontFamily,
                fontSize: fontSize,
                isBold: isBold,
                isItalic: isItalic,
              );
            }
            final double spaceDiff = kColumnWidth - wordsWidth;
            final double wordSpacing = math.max(0.0, spaceDiff / (words.length - 1));

            activeCommands.add(DrawTextCommand(
              text: line,
              x: x,
              y: currentY,
              fontFamily: fontFamily,
              fontSize: fontSize,
              isBold: isBold,
              isItalic: isItalic,
              color: '#1a1a1a',
              textAlign: 'justify',
              wordSpacing: wordSpacing,
            ));
          } else {
            activeCommands.add(DrawTextCommand(
              text: line,
              x: x,
              y: currentY,
              fontFamily: fontFamily,
              fontSize: fontSize,
              isBold: isBold,
              isItalic: isItalic,
              color: '#1a1a1a',
              textAlign: 'left',
            ));
          }
        } else {
          activeCommands.add(DrawTextCommand(
            text: line,
            x: x,
            y: currentY,
            fontFamily: fontFamily,
            fontSize: fontSize,
            isBold: isBold,
            isItalic: isItalic,
            color: '#1a1a1a',
            textAlign: 'left',
          ));
        }

        currentY += step;
        currentParagraphRenderedLines.add(line.trim());
      }

      // Advance by 1 full blank grid row after each text/heading block unless suppressed by {{NO_GAP}}
      final bool suppressTrailingRow =
      (bIdx + 1 < blocks.length && blocks[bIdx + 1].type == LayoutBlockType.noGap);
      if (!suppressTrailingRow) {
        currentY += kRowHeight;
      }

      if (didSplitAcrossPage) {
        if (currentParagraphRenderedLines.isNotEmpty) {
          final remainingText = _formatBlockMarkdown(
            block.type,
            currentParagraphRenderedLines.join(' '),
          );
          if (remainingText.isNotEmpty) {
            appendSheetTextPart(
              remainingText,
              commentId: block.commentId,
              isReply: block.isCommentReply,
              replyTo: block.replyToCommentId,
              isSyntheticHeader: block.isSyntheticCommentHeader,
            );
          }
          trackSourceSpan(null, block.sourceEndOffset);
        }
      } else if (block.content.trim().isNotEmpty) {
        appendSheetTextPart(
          _formatBlockMarkdown(block.type, block.content),
          commentId: block.commentId,
          isReply: block.isCommentReply,
          replyTo: block.replyToCommentId,
          isSyntheticHeader: block.isSyntheticCommentHeader,
        );
        trackSourceSpan(block.sourceStartOffset, block.sourceEndOffset);
      }
    }

    if (currentY > kGridTop ||
        colIndex > 0 ||
        currentPageTextParts.isNotEmpty ||
        openSheetCommentParts.isNotEmpty) {
      finalizeCurrentPage();
    }

    return PageDisplayList(
      fanzineId: fanzineId,
      templateId: templateId,
      pages: resultPages,
      metadata: metadata,
    );
  }

  static ({int splitEnd, int nextStart})? _findExactParagraphSplitOffset({
    required String rawMarkdown,
    required int blockStart,
    required int blockEnd,
    required int searchFromOffset,
    required List<String> renderedLines,
  }) {
    if (blockStart < 0 ||
        blockEnd > rawMarkdown.length ||
        blockStart >= blockEnd) {
      return null;
    }
    final words = renderedLines
        .join(' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return null;

    int pos = searchFromOffset.clamp(blockStart, blockEnd);
    for (final word in words) {
      final idx = rawMarkdown.indexOf(word, pos);
      if (idx == -1 || idx + word.length > blockEnd) {
        return null;
      }
      pos = idx + word.length;
      if (pos < blockEnd && rawMarkdown.startsWith('|', pos)) {
        final closeBracket = rawMarkdown.indexOf(']]', pos);
        if (closeBracket != -1 && closeBracket + 2 <= blockEnd) {
          pos = closeBracket + 2;
        }
      } else if (pos + 2 <= blockEnd && rawMarkdown.startsWith(']]', pos)) {
        pos += 2;
      }
      if (pos + 2 <= blockEnd && rawMarkdown.startsWith('**', pos)) {
        pos += 2;
      }
    }

    int nextStart = pos;
    while (nextStart < blockEnd && rawMarkdown[nextStart].trim().isEmpty) {
      nextStart++;
    }
    return (splitEnd: pos, nextStart: nextStart);
  }

  static String _formatBlockMarkdown(LayoutBlockType type, String rawContent) {
    final trimmed = rawContent.trim();
    if (trimmed.isEmpty) return '';
    return switch (type) {
      LayoutBlockType.h1 => '# $trimmed',
      LayoutBlockType.h2 => '## $trimmed',
      LayoutBlockType.h3 => '### $trimmed',
      LayoutBlockType.h4 => '#### $trimmed',
      LayoutBlockType.bullet => '* $trimmed',
      _ => trimmed,
    };
  }
}