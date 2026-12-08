import 'dart:convert';
import 'dart:math' as math;
import 'package:bqopd_core/bqopd_core.dart';
import 'web_firebase_interop.dart';
import 'firebase_mocks.dart';
import 'unsaved_fanzine_registry.dart';

/// Progress callback invoked during [PublisherCompiler.reconcileAndPublishManuscript].
typedef ManuscriptRenderProgressCallback =
    void Function(ManuscriptRenderProgress progress);

/// Live progress snapshot emitted during manuscript smart-diff compilation and rendering.
class ManuscriptRenderProgress {
  /// Total manuscript pages compiled by [PublisherLayoutEngine] (e.g., 24).
  final int totalSheets;

  /// Number of manuscript pages whose [PageLayoutSheet.sheetHash] differs from
  /// the existing slot or are newly added slots (e.g., 2 out of 24).
  final int dirtySheetsTotal;

  /// Number of dirty sheets that have finished rendering and uploading so far.
  final int dirtySheetsCompleted;

  /// 1-based Folio page number currently being rendered (null when idle or complete).
  final int? currentPageNumber;

  /// Human-readable status description suitable for UI banners and progress bars.
  final String statusMessage;

  const ManuscriptRenderProgress({
    required this.totalSheets,
    required this.dirtySheetsTotal,
    required this.dirtySheetsCompleted,
    this.currentPageNumber,
    required this.statusMessage,
  });

  /// Completion ratio in `[0.0, 1.0]`.
  double get fraction => dirtySheetsTotal <= 0
      ? 1.0
      : (dirtySheetsCompleted / dirtySheetsTotal).clamp(0.0, 1.0);
}

/// Summary result returned by [PublisherCompiler.reconcileAndPublishManuscript]
/// and [PublisherCompiler.previewManuscriptDiff].
class ManuscriptReconcileResult {
  /// Complete ordered list of Folio pages (including pinned standalone pages and
  /// reconciled `'manuscript'` flow pages).
  final List<FanzinePage> pages;

  /// Updated [FolioManuscript] (with updated timestamp and any reclaimed/recycled image IDs).
  final FolioManuscript manuscript;

  /// The pure-Dart compiled [PageDisplayList] for the manuscript sheets.
  final PageDisplayList displayList;

  /// Total compiled manuscript sheets ($N$).
  final int totalSheets;

  /// Number of sheets that required rasterization (dirty or newly added).
  final int dirtySheetsRendered;

  /// Number of existing manuscript sheets whose `sheetHash` matched and were skipped.
  final int cleanSheetsSkipped;

  /// 0-based manuscript sheet indices ($0 \dots N-1$) that were dirty/new.
  final List<int> dirtySheetIndices;

  const ManuscriptReconcileResult({
    required this.pages,
    required this.manuscript,
    required this.displayList,
    required this.totalSheets,
    required this.dirtySheetsRendered,
    required this.cleanSheetsSkipped,
    this.dirtySheetIndices = const [],
  });
}

class _DirtySheetRenderTask {
  final int slotIndex;
  final int sheetIndex;
  final PageLayoutSheet sheet;
  final FanzinePage targetPage;
  final String imageId;
  final String? shortCode;
  final bool isUpdate;

  const _DirtySheetRenderTask({
    required this.slotIndex,
    required this.sheetIndex,
    required this.sheet,
    required this.targetPage,
    required this.imageId,
    this.shortCode,
    required this.isUpdate,
  });
}

class _PartitionedFolioPages {
  final List<FanzinePage> unorderedPages;
  final List<FanzinePage> leadingStandalone;
  final Map<int, FanzinePage> midStandaloneByIndex;
  final List<FanzinePage> trailingStandalone;
  final List<FanzinePage> manuscriptSlots;

  const _PartitionedFolioPages({
    required this.unorderedPages,
    required this.leadingStandalone,
    required this.midStandaloneByIndex,
    required this.trailingStandalone,
    required this.manuscriptSlots,
  });
}

/// Centralized service to handle high-performance WebP layout compilation,
/// zero-pixel page measurement, smart-diff multi-page manuscript reconciliation,
/// and asset synchronization for template pages.
///
/// Pre-computes page display command trees with [PublisherLayoutEngine] in pure Dart,
/// bakes deterministic static HTML for instant reading, and offloads heavy rasterization
/// and Cloud Storage uploads to Cloud Functions.
class PublisherCompiler {
  /// Builds an optional dimension suffix (` | WxH` or ` | ratio=R`) from an image metadata map
  /// so [PublisherLayoutEngine] preserves the image's natural aspect ratio without stretching.
  static String _buildDimensionSuffix(Map<String, dynamic> img) {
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

  /// Appends or refreshes a cache-busting query parameter (`cb=<epochMs>`) on a Storage URL
  /// so browsers immediately display newly overwritten WebP plates at the same Storage path.
  static String withCacheBuster(String url, [int? timestampMs]) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return trimmed;
    final cb = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    final stripped = trimmed.replaceAll(RegExp(r'([?&])cb=\d+'), '');
    final separator = stripped.contains('?') ? '&' : '?';
    return '$stripped${separator}cb=$cb';
  }

  /// Prepares raw markdown text by expanding shorthand asset tags (e.g. {{img01}}, {{1|img01|Caption}})
  /// from an explicit [manuscriptAssets] pool and/or the user's folio-linked images in Firestore,
  /// and resolving wiki shortcodes to absolute URLs.
  static Future<String> prepareTextForCompilation({
    required String fanzineId,
    required String text,
    Map<String, FolioManuscriptAsset>? manuscriptAssets,
  }) async {
    String processedText = text;

    // 0. Expand explicit FolioManuscript asset pool tags first if provided
    if (manuscriptAssets != null && manuscriptAssets.isNotEmpty) {
      final tempMs = FolioManuscript(
        rawMarkdown: processedText,
        assets: manuscriptAssets,
      );
      processedText = tempMs.expandAssetTags();
    }

    final uid = getCurrentUserId() ?? 'system_web';

    // 1. Fetch user images to map any remaining template shortcodes to absolute URLs and natural dimensions
    List<Map<String, dynamic>> userImages = [];
    try {
      final imagesRes =
          await fsQuery('images', 'uploaderId', '==', jsonEncode(uid), '');
      final List decodedImages = jsonDecode(imagesRes) as List;
      userImages = decodedImages.map((d) {
        final data = d['data'] as Map<String, dynamic>;
        data['id'] = d['id'];
        return data;
      }).toList();
    } catch (_) {}

    final folioImages = userImages.where((img) {
      final List usedIn = img['usedInFanzines'] ?? [];
      final String? contextId = img['folioContext'];
      return contextId == fanzineId || usedIn.contains(fanzineId);
    }).toList();

    folioImages.sort((a, b) {
      final aT = a['timestamp'] ?? a['createdAt'] ?? '';
      final bT = b['timestamp'] ?? b['createdAt'] ?? '';
      return aT.toString().compareTo(bT.toString());
    });

    final Map<String, String> shortNameUrlMap = {};
    final Map<String, String> shortNameDimSuffixMap = {};
    for (int i = 0; i < folioImages.length; i++) {
      final img = folioImages[i];
      final String fileUrl = img['fileUrl'] ?? img['gridUrl'] ?? '';
      if (fileUrl.isNotEmpty) {
        final String shortName = "img${(i + 1).toString().padLeft(2, '0')}";
        shortNameUrlMap[shortName] = fileUrl;
        shortNameDimSuffixMap[shortName] = _buildDimensionSuffix(img);
      }
    }

    // Also include manuscriptAssets in fallback map in case any tag wasn't matched earlier
    if (manuscriptAssets != null) {
      manuscriptAssets.forEach((key, asset) {
        final lowerKey = key.trim().toLowerCase();
        if (asset.url.isNotEmpty && !shortNameUrlMap.containsKey(lowerKey)) {
          shortNameUrlMap[lowerKey] = asset.url;
          shortNameDimSuffixMap[lowerKey] = asset.dimensionSuffix;
        }
      });
    }

    // 2. Expand composite template shorthands (e.g. {{1|img01|Caption}} or {{1|img01|5|Caption}})
    final templateRegex =
        RegExp(r'(?:\{\{|\[\[)(\d+)\|([^|]+)\|(.*?)(?:\}\}|\]\])');
    processedText = processedText.replaceAllMapped(templateRegex, (match) {
      final templateNum = match.group(1);
      final imgShortCode = match.group(2)?.trim().toLowerCase() ?? '';
      final rest = match.group(3)?.trim() ?? '';
      var captionText = rest;
      String? rowOffset;

      final rowRegex = RegExp(r'^(\d+)\|(.*)$');
      final rowMatch = rowRegex.firstMatch(rest);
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

      if (shortNameUrlMap.containsKey(imgShortCode)) {
        final absoluteUrl = shortNameUrlMap[imgShortCode];
        final dimSuffix = shortNameDimSuffixMap[imgShortCode] ?? '';
        if (rowOffset != null) {
          return '{{TEMPLATE_$templateNum:$absoluteUrl | row=$rowOffset$dimSuffix | $captionText}}';
        } else {
          return '{{TEMPLATE_$templateNum: $absoluteUrl$dimSuffix | $captionText}}';
        }
      }
      return match.group(0)!;
    });

    // 3. Expand standalone shorthand image tokens (e.g. {{img01}} / [[img01]]) with natural dimensions
    shortNameUrlMap.forEach((shortName, absoluteUrl) {
      final dimSuffix = shortNameDimSuffixMap[shortName] ?? '';
      final regexShort = RegExp(
        r'(?:\{\{|\[\[)\s*' + RegExp.escape(shortName) + r'\s*(?:\}\}|\]\])',
        caseSensitive: false,
      );
      processedText = processedText.replaceAll(
        regexShort,
        '{{IMAGE: $absoluteUrl$dimSuffix}}',
      );
    });

    return await resolveAndReplaceShortcodes(
      fanzineId,
      processedText,
    );
  }

  /// Resolves whether the parent fanzine [fanzineId] is already live (`isLive == true`).
  static Future<bool> _isParentFanzineLive(String fanzineId) async {
    if (fanzineId.isEmpty) return false;
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      return UnsavedFanzineRegistry.fanzines[fanzineId]!.isLive;
    }
    try {
      final fzRes = await fsGetDoc('fanzines/$fanzineId');
      final fzDoc = jsonDecode(fzRes);
      if (fzDoc['exists'] == true && fzDoc['data'] is Map) {
        return (fzDoc['data'] as Map)['isLive'] == true;
      }
    } catch (_) {}
    return false;
  }

  /// Loads the Folio's [FolioManuscript] from `UnsavedFanzineRegistry` or
  /// `fanzines/{fanzineId}/manuscript/main` in Firestore.
  static Future<FolioManuscript?> loadManuscript(String fanzineId) async {
    if (fanzineId.isEmpty) return null;
    if (UnsavedFanzineRegistry.manuscripts.containsKey(fanzineId)) {
      return UnsavedFanzineRegistry.manuscripts[fanzineId];
    }
    try {
      final resStr = await fsGetDoc('fanzines/$fanzineId/manuscript/main');
      final decoded = jsonDecode(resStr);
      if (decoded is Map &&
          decoded['exists'] == true &&
          decoded['data'] is Map) {
        return FolioManuscript.fromMap(
          Map<String, dynamic>.from(restoreTimestamps(decoded['data']) as Map),
        );
      }
    } catch (e) {
      print('[PublisherCompiler.loadManuscript] Error loading manuscript: $e');
    }
    return null;
  }

  /// Saves a [FolioManuscript] draft directly to `fanzines/{fanzineId}/manuscript/main`
  /// (or `UnsavedFanzineRegistry` if the Folio hasn't been committed yet) without
  /// rasterizing WebP plates.
  static Future<FolioManuscript> saveManuscriptDraft({
    required String fanzineId,
    required FolioManuscript manuscript,
  }) async {
    final now = DateTime.now();
    final updatedManuscript = manuscript.copyWith(updatedAt: now);

    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      UnsavedFanzineRegistry.setManuscript(fanzineId, updatedManuscript);
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      final pages = UnsavedFanzineRegistry.pages[fanzineId] ?? [];
      UnsavedFanzineRegistry.add(
        fz.copyWith(hasManuscript: true),
        pages,
        manuscript: updatedManuscript,
      );
      return updatedManuscript;
    }

    await fsSetDoc(
      'fanzines/$fanzineId/manuscript/main',
      jsonEncode({
        ...updatedManuscript.toMap(),
        'updatedAt': WebFieldValue.serverTimestamp(),
      }),
      true,
    );

    await fsUpdateDoc(
      'fanzines/$fanzineId',
      jsonEncode({
        'hasManuscript': true,
        'updatedAt': WebFieldValue.serverTimestamp(),
      }),
    ).catchError((_) {});

    return updatedManuscript;
  }

  /// Fetches [CommentMarkupMetadata] for every ID in [commentIds] from
  /// `artifacts/bqopd/public/data/comments/{id}` (skipping any already in [preloaded]).
  static Future<Map<String, CommentMarkupMetadata>> fetchCommentMetadataMap(
    Iterable<String> commentIds, {
    Map<String, CommentMarkupMetadata>? preloaded,
    Future<Map<String, dynamic>?> Function(String commentId)? docFetcher,
  }) async {
    final result = <String, CommentMarkupMetadata>{
      if (preloaded != null) ...preloaded,
    };
    final missing = commentIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty && !result.containsKey(id))
        .toSet()
        .toList();
    if (missing.isEmpty) return result;

    Future<Map<String, dynamic>?> defaultFetch(String cid) async {
      try {
        final res = await fsGetDoc('artifacts/bqopd/public/data/comments/$cid');
        final decoded = jsonDecode(res);
        if (decoded is Map &&
            decoded['exists'] == true &&
            decoded['data'] is Map) {
          return Map<String, dynamic>.from(
            restoreTimestamps(decoded['data']) as Map,
          );
        }
      } catch (_) {}
      return null;
    }

    final fetcher = docFetcher ?? defaultFetch;
    await Future.wait(
      missing.map((cid) async {
        final data = await fetcher(cid);
        if (data != null) {
          result[cid] = CommentMarkupMetadata.fromMap(cid, data);
        }
      }),
    );
    return result;
  }

  /// Synchronizes `{{COMMENT: id}} ... {{/COMMENT}}` and `{{REPLY: id ...}} ... {{/REPLY}}`
  /// edits on save/publish according to the Genesis vs. Reprint policy:
  /// - If [targetImageId] matches `comments/{id}.genesisImageId` (or `genesisImageId` is unset),
  ///   writes edited body text back to `comments/{id}.text`.
  /// - If `genesisImageId` points to a different image (this page is a reprint), keeps the
  ///   edited body as a local print excerpt/override without mutating `comments/{id}.text`.
  static Future<({List<String> writtenBackIds, List<String> localOverrideIds})>
      syncCommentMarkupOnSave({
    required String targetImageId,
    required String markdown,
    Map<String, CommentMarkupMetadata>? knownMetadata,
    Future<Map<String, dynamic>?> Function(String commentId)? docFetcher,
    Future<void> Function(String commentId, String updatedText)?
        commentTextUpdater,
  }) async {
    final blocks = CommentMarkupParser.parseBlocks(markdown);
    if (blocks.isEmpty) {
      return (
        writtenBackIds: const <String>[],
        localOverrideIds: const <String>[],
      );
    }

    final resolvedMeta = await fetchCommentMetadataMap(
      blocks.map((b) => b.commentId),
      preloaded: knownMetadata,
      docFetcher: docFetcher,
    );

    final updater = commentTextUpdater ??
        (String cid, String updatedText) async {
          await fsUpdateDoc(
            'artifacts/bqopd/public/data/comments/$cid',
            jsonEncode({
              'text': updatedText,
              'updatedAt': WebFieldValue.serverTimestamp(),
            }),
          ).catchError((_) {});
        };

    final writtenBackIds = <String>[];
    final localOverrideIds = <String>[];
    final cleanTargetId = targetImageId.trim();

    for (final block in blocks) {
      final meta = resolvedMeta[block.commentId];
      final genesisId = (meta?.genesisImageId ?? '').trim();
      final isGenesis =
          genesisId.isEmpty || (cleanTargetId.isNotEmpty && genesisId == cleanTargetId);

      if (!isGenesis) {
        if (!localOverrideIds.contains(block.commentId)) {
          localOverrideIds.add(block.commentId);
        }
        continue;
      }

      final nextBody = block.body.trim();
      final prevBody = (meta?.canonicalText ?? '').trim();
      if (nextBody.isNotEmpty && meta != null && nextBody != prevBody) {
        await updater(block.commentId, nextBody);
        if (!writtenBackIds.contains(block.commentId)) {
          writtenBackIds.add(block.commentId);
        }
      }
    }

    return (
      writtenBackIds: writtenBackIds,
      localOverrideIds: localOverrideIds,
    );
  }

  /// Inserts or updates a paired `{{COMMENT: id}} ... {{/COMMENT}}` or
  /// `{{REPLY: id | to=parentId}} ... {{/REPLY}}` block inside [existingText].
  ///
  /// - If [commentId] is already present, updates its body in place.
  /// - If [isReply] is true and [replyToCommentId] is present in [existingText],
  ///   inserts the reply block directly after its parent block (or after the last
  ///   existing reply to that parent).
  /// - Otherwise appends the new block at the end of [existingText].
  static String upsertCommentBlockInPageText({
    required String existingText,
    required String commentId,
    required String body,
    bool isReply = false,
    String? replyToCommentId,
  }) {
    final cleanId = commentId.trim();
    if (cleanId.isEmpty) return existingText;

    final existingBlocks = CommentMarkupParser.parseBlocks(existingText);
    if (existingBlocks.any((b) => b.commentId == cleanId)) {
      return CommentMarkupParser.replaceBlockBody(existingText, cleanId, body);
    }

    final formattedBlock = CommentMarkupParser.formatBlock(
      commentId: cleanId,
      body: body,
      isReply: isReply,
      replyToCommentId: replyToCommentId,
    );

    final cleanParent = (replyToCommentId ?? '').trim();
    if (isReply && cleanParent.isNotEmpty) {
      int? insertAfterOffset;
      for (final b in existingBlocks) {
        if (b.commentId == cleanParent || b.replyToCommentId == cleanParent) {
          insertAfterOffset = b.endOffset;
        }
      }
      if (insertAfterOffset != null) {
        final before = existingText.substring(0, insertAfterOffset).trimRight();
        final after = existingText.substring(insertAfterOffset).trimLeft();
        if (after.isEmpty) {
          return '$before\n\n$formattedBlock';
        }
        return '$before\n\n$formattedBlock\n\n$after';
      }
    }

    final trimmed = existingText.trimRight();
    if (trimmed.isEmpty) return formattedBlock;
    return '$trimmed\n\n$formattedBlock';
  }

  /// Removes a paired `{{COMMENT: id}}` or `{{REPLY: id}}` block from [existingText].
  static String removeCommentBlockFromPageText({
    required String existingText,
    required String commentId,
  }) {
    final cleanId = commentId.trim();
    if (cleanId.isEmpty || existingText.isEmpty) return existingText;

    final blocks = CommentMarkupParser.parseBlocks(existingText);
    for (final b in blocks) {
      if (b.commentId == cleanId) {
        final before = existingText.substring(0, b.startOffset).trimRight();
        final after = existingText.substring(b.endOffset).trimLeft();
        if (before.isEmpty) return after;
        if (after.isEmpty) return before;
        return '$before\n\n$after';
      }
    }
    return existingText;
  }

  /// Appends or updates a curated comment/reply block inside `images/{imageId}.text`,
  /// rebuilds `text_html`, and updates `referencedCommentIds` so the Text panel
  /// stays automatically synchronized with Curator transcriptions.
  static Future<void> syncCuratedCommentToImageDoc({
    required String imageId,
    required String commentId,
    required String body,
    required CommentMarkupMetadata metadata,
    bool isReply = false,
    String? replyToCommentId,
    String fanzineId = '',
  }) async {
    final cleanImageId = imageId.trim();
    final cleanCommentId = commentId.trim();
    if (cleanImageId.isEmpty || cleanCommentId.isEmpty) return;

    final res = await fsGetDoc('images/$cleanImageId');
    final decoded = jsonDecode(res);
    if (decoded is! Map || decoded['exists'] != true) return;
    final data = Map<String, dynamic>.from(decoded['data'] as Map? ?? {});

    final existingText = (data['text_linked'] ??
            data['text_corrected'] ??
            data['text_raw'] ??
            data['text'] ??
            '')
        .toString();

    final nextText = upsertCommentBlockInPageText(
      existingText: existingText,
      commentId: cleanCommentId,
      body: body,
      isReply: isReply,
      replyToCommentId: replyToCommentId,
    );

    final referencedIds =
        CommentMarkupParser.extractReferencedCommentIds(nextText);
    final commentMetaMap = await fetchCommentMetadataMap(
      referencedIds,
      preloaded: {cleanCommentId: metadata},
    );

    final resolvedText = fanzineId.isNotEmpty
        ? await prepareTextForCompilation(fanzineId: fanzineId, text: nextText)
        : nextText;

    final rebuiltHtml = TextHtmlRenderer.renderToHtml(
      resolvedText,
      commentMetadata: commentMetaMap,
    );

    await fsUpdateDoc(
      'images/$cleanImageId',
      jsonEncode({
        'text': nextText,
        'text_corrected': nextText,
        'text_linked': nextText,
        'text_html': rebuiltHtml,
        'referencedCommentIds': referencedIds,
        'updatedAt': WebFieldValue.serverTimestamp(),
      }),
    );
  }

  /// Removes a deleted curated comment/reply block from `images/{imageId}.text`,
  /// rebuilds `text_html`, and updates `referencedCommentIds`.
  static Future<void> removeCuratedCommentFromImageDoc({
    required String imageId,
    required String commentId,
    String fanzineId = '',
  }) async {
    final cleanImageId = imageId.trim();
    final cleanCommentId = commentId.trim();
    if (cleanImageId.isEmpty || cleanCommentId.isEmpty) return;

    final res = await fsGetDoc('images/$cleanImageId');
    final decoded = jsonDecode(res);
    if (decoded is! Map || decoded['exists'] != true) return;
    final data = Map<String, dynamic>.from(decoded['data'] as Map? ?? {});

    final existingText = (data['text_linked'] ??
            data['text_corrected'] ??
            data['text_raw'] ??
            data['text'] ??
            '')
        .toString();

    final nextText = removeCommentBlockFromPageText(
      existingText: existingText,
      commentId: cleanCommentId,
    );
    if (nextText == existingText) return;

    final referencedIds =
        CommentMarkupParser.extractReferencedCommentIds(nextText);
    final commentMetaMap = referencedIds.isEmpty
        ? const <String, CommentMarkupMetadata>{}
        : await fetchCommentMetadataMap(referencedIds);

    final resolvedText = (fanzineId.isNotEmpty && nextText.trim().isNotEmpty)
        ? await prepareTextForCompilation(fanzineId: fanzineId, text: nextText)
        : nextText;

    final rebuiltHtml = nextText.trim().isEmpty
        ? ''
        : TextHtmlRenderer.renderToHtml(
            resolvedText,
            commentMetadata: commentMetaMap,
          );

    await fsUpdateDoc(
      'images/$cleanImageId',
      jsonEncode({
        'text': nextText,
        'text_corrected': nextText,
        'text_linked': nextText,
        'text_html': rebuiltHtml,
        'referencedCommentIds': referencedIds,
        'updatedAt': WebFieldValue.serverTimestamp(),
      }),
    );
  }

  /// Compiles a single 2000x3200 page from markdown.
  /// Generates a pre-calculated [PageDisplayList] in pure Dart, bakes static HTML,
  /// and calls the server-side Cloud Function `compile_publisher_page` (falling back to client if offline).
  static Future<Map<String, dynamic>> compileAndPublish({
    required String fanzineId,
    required String imageId,
    required String text,
    String templateId = 'basic_text',
    bool isUpdate = true,
    String? shortCode,
    int? pageNumber,
    Map<String, String>? userHandles,
    Map<String, String>? userNames,
    Map<String, String>? addressMap,
    Map<String, CommentMarkupMetadata>? commentMetadata,
  }) async {
    final uid = getCurrentUserId() ?? 'system_web';
    final updates = <String, dynamic>{};
    final templateDef = PageTemplateRegistry.getTemplate(templateId);
    final int templateWidth = templateDef?.width ?? 2000;
    final int templateHeight = templateDef?.height ?? 3200;

    final String compiledText = await prepareTextForCompilation(
      fanzineId: fanzineId,
      text: text,
    );

    final referencedInText =
        CommentMarkupParser.extractReferencedCommentIds(compiledText);
    final resolvedCommentMeta = referencedInText.isEmpty
        ? (commentMetadata ?? const <String, CommentMarkupMetadata>{})
        : await fetchCommentMetadataMap(
            referencedInText,
            preloaded: commentMetadata,
          );

    // Pre-calculate the deterministic draw commands tree and baked HTML in pure Dart
    final displayList = PublisherLayoutEngine.compileToDisplayList(
      fanzineId: fanzineId,
      rawMarkdown: compiledText,
      templateId: templateId,
      userHandles: userHandles,
      userNames: userNames,
      addressMap: addressMap,
      commentMetadata: resolvedCommentMeta,
    );
    final pageSheet =
        displayList.pages.isNotEmpty ? displayList.pages.first : null;
    final String computedHash = pageSheet?.computeSheetHash() ?? '';
    final List<String> referencedCommentIds =
        pageSheet?.referencedCommentIds ?? referencedInText;
    final String pageHtml =
        (pageSheet != null && pageSheet.extractedTextHtml.isNotEmpty)
            ? pageSheet.extractedTextHtml
            : TextHtmlRenderer.renderToHtml(
                compiledText,
                userHandles: userHandles,
                userNames: userNames,
                addressMap: addressMap,
                commentMetadata: resolvedCommentMeta,
              );

    String? fileUrl;
    String? listUrl;
    String? gridUrl;

    // 1. Primary: Server-side Cloud Function rasterization & storage upload
    try {
      final payload = {
        'fanzineId': fanzineId,
        'imageId': imageId,
        'text': compiledText,
        if (pageSheet != null) 'sheet': pageSheet.toMap(),
        if (computedHash.isNotEmpty) 'sheetHash': computedHash,
        'referencedCommentIds': referencedCommentIds,
        'isUpdate': isUpdate,
        if (shortCode != null && shortCode.isNotEmpty) 'shortCode': shortCode,
        if (pageNumber != null) 'pageNumber': pageNumber,
        'displayList': displayList.toMap(),
        'ownerUserId': uid,
        'templateId': templateId,
      };
      final resStr = await fnCall('compile_publisher_page', jsonEncode(payload));
      final decoded = jsonDecode(resStr);
      if (decoded is Map && decoded['status'] == 'success') {
        final cb = DateTime.now().millisecondsSinceEpoch;
        final rawFileUrl = decoded['fileUrl']?.toString();
        final rawListUrl = decoded['listUrl']?.toString();
        final rawGridUrl = decoded['gridUrl']?.toString();
        if (rawFileUrl != null && rawFileUrl.isNotEmpty) {
          fileUrl = withCacheBuster(rawFileUrl, cb);
        }
        if (rawListUrl != null && rawListUrl.isNotEmpty) {
          listUrl = withCacheBuster(rawListUrl, cb);
        }
        if (rawGridUrl != null && rawGridUrl.isNotEmpty) {
          gridUrl = withCacheBuster(rawGridUrl, cb);
        }
      }
    } catch (e) {
      print(
        '[PublisherCompiler compileAndPublish] Server callable error, falling back to client: $e',
      );
    }

    // 2. Client-side fallback if server callable failed or offline
    if (fileUrl == null || listUrl == null || gridUrl == null) {
      final resultJson = await renderPublisherPage(compiledText);
      final decoded = jsonDecode(resultJson);
      final String origBase64 = (decoded['original'] ?? '').toString();
      final String listBase64 = (decoded['list'] ?? '').toString();
      final String gridBase64 = (decoded['grid'] ?? '').toString();
      if (origBase64.isNotEmpty &&
          listBase64.isNotEmpty &&
          gridBase64.isNotEmpty) {
        final origBytes = base64Decode(origBase64);
        final listBytes = base64Decode(listBase64);
        final gridBytes = base64Decode(gridBase64);
        final String baseDir = 'uploads/$uid/folio_assets/$fanzineId/$imageId';

        final urls = await Future.wait([
          stUpload('$baseDir/original.webp', origBytes, 'image/webp'),
          stUpload('$baseDir/list.webp', listBytes, 'image/webp'),
          stUpload('$baseDir/grid.webp', gridBytes, 'image/webp'),
        ]);

        final cb = DateTime.now().millisecondsSinceEpoch;
        fileUrl = withCacheBuster(urls[0], cb);
        listUrl = withCacheBuster(urls[1], cb);
        gridUrl = withCacheBuster(urls[2], cb);
      }
    }

    if (fileUrl != null) updates['fileUrl'] = fileUrl;
    if (listUrl != null) updates['listUrl'] = listUrl;
    if (gridUrl != null) updates['gridUrl'] = gridUrl;
    updates['text'] = compiledText;
    updates['text_corrected'] = compiledText;
    updates['text_linked'] = compiledText;
    updates['text_html'] = pageHtml;
    updates['referencedCommentIds'] = referencedCommentIds;
    if (computedHash.isNotEmpty) updates['sheetHash'] = computedHash;

    // Persist pre-rendered HTML and sheetHash into Firestore images collection document
    // using non-destructive update so social fields (likesCount, commentsCount, viewsCount, shortCode, createdAt) are never clobbered.
    await fsUpdateDoc(
      'images/$imageId',
      jsonEncode({
        if (fileUrl != null) 'fileUrl': fileUrl,
        if (listUrl != null) 'listUrl': listUrl,
        if (gridUrl != null) 'gridUrl': gridUrl,
        'text': compiledText,
        'text_corrected': compiledText,
        'text_linked': compiledText,
        'text_html': pageHtml,
        'referencedCommentIds': referencedCommentIds,
        if (computedHash.isNotEmpty) 'sheetHash': computedHash,
        'updatedAt': WebFieldValue.serverTimestamp(),
      }),
    ).catchError((_) => null);

    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final pages = UnsavedFanzineRegistry.pages[fanzineId] ?? [];
      final idx = pages.indexWhere((p) => p.imageId == imageId);
      if (idx != -1) {
        final p = pages[idx];
        pages[idx] = p.copyWith(
          imageUrl: fileUrl ?? p.imageUrl,
          gridUrl: gridUrl ?? p.gridUrl,
          listUrl: listUrl ?? p.listUrl,
          status: 'ready',
          templateId: p.templateId ?? templateId,
          width: p.width ?? templateWidth,
          height: p.height ?? templateHeight,
          text: compiledText,
          textHtml: pageHtml,
          sheetHash: computedHash.isNotEmpty ? computedHash : p.sheetHash,
        );
        UnsavedFanzineRegistry.getOrCreatePagesController(fanzineId).add(pages);
      }
    } else {
      final pagesRes = await fsQuery(
        'fanzines/$fanzineId/pages',
        'imageId',
        '==',
        jsonEncode(imageId),
        '',
      );
      final List pageDocs = jsonDecode(pagesRes) as List;
      final List<Future<void>> pageUpdates = [];
      for (var pageDoc in pageDocs) {
        final pageId = pageDoc['id'] ?? '';
        if (pageId.isNotEmpty) {
          pageUpdates.add(
            fsUpdateDoc(
              'fanzines/$fanzineId/pages/$pageId',
              jsonEncode({
                if (fileUrl != null) 'imageUrl': fileUrl,
                if (listUrl != null) 'listUrl': listUrl,
                if (gridUrl != null) 'gridUrl': gridUrl,
                'status': 'ready',
                'text': compiledText,
                'text_html': pageHtml,
                if (computedHash.isNotEmpty) 'sheetHash': computedHash,
              }),
            ),
          );
        }
      }
      if (pageUpdates.isNotEmpty) {
        await Future.wait(pageUpdates);
      }
    }
    return updates;
  }

  /// Partition helper that separates a Folio's existing [FanzinePage] list into:
  /// - leading standalone pages (e.g., Page 1 Front Cover art before any manuscript page),
  /// - mid-folio standalone inserts anchored at their 0-based index,
  /// - trailing standalone pages (e.g., Back Cover after all manuscript pages),
  /// - ordered `manuscriptSlots` (`flowSource == 'manuscript'`).
  static _PartitionedFolioPages _partitionExistingPages(
    List<FanzinePage> existingPages,
  ) {
    final unordered = existingPages.where((p) => p.pageNumber <= 0).toList();
    final ordered = existingPages.where((p) => p.pageNumber > 0).toList()
      ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));

    final manuscriptIndices = <int>[];
    final manuscriptSlots = <FanzinePage>[];
    for (int i = 0; i < ordered.length; i++) {
      if (ordered[i].isManuscriptPage) {
        manuscriptIndices.add(i);
        manuscriptSlots.add(ordered[i]);
      }
    }

    // Sort manuscript slots by their previous manuscriptSheetIndex if present, else pageNumber order
    manuscriptSlots.sort((a, b) {
      final aIdx = a.manuscriptSheetIndex;
      final bIdx = b.manuscriptSheetIndex;
      if (aIdx != null && bIdx != null) return aIdx.compareTo(bIdx);
      return a.pageNumber.compareTo(b.pageNumber);
    });

    final leadingStandalone = <FanzinePage>[];
    final midStandaloneByIndex = <int, FanzinePage>{};
    final trailingStandalone = <FanzinePage>[];

    if (manuscriptIndices.isEmpty) {
      // No existing manuscript pages yet: check if last page is explicitly marked as a back cover,
      // otherwise keep existing standalone pages as leading (e.g. Page 1 Map Cover / Front Cover).
      for (int i = 0; i < ordered.length; i++) {
        final p = ordered[i];
        final bool isBackCover = i > 0 &&
            (p.spreadPosition == 'back_cover' ||
                p.templateId == 'back_cover');
        if (isBackCover) {
          trailingStandalone.add(p);
        } else {
          leadingStandalone.add(p);
        }
      }
    } else {
      final int firstMsIdx = manuscriptIndices.first;
      final int lastMsIdx = manuscriptIndices.last;
      for (int i = 0; i < ordered.length; i++) {
        final p = ordered[i];
        if (p.isManuscriptPage) continue;
        if (i < firstMsIdx) {
          leadingStandalone.add(p);
        } else if (i > lastMsIdx) {
          trailingStandalone.add(p);
        } else {
          midStandaloneByIndex[i] = p;
        }
      }
    }

    return _PartitionedFolioPages(
      unorderedPages: unordered,
      leadingStandalone: leadingStandalone,
      midStandaloneByIndex: midStandaloneByIndex,
      trailingStandalone: trailingStandalone,
      manuscriptSlots: manuscriptSlots,
    );
  }

  /// Pure-Dart zero-latency diff preview for the Manuscript Editor UI.
  ///
  /// Compiles [rawMarkdown] + [assets] into a [PageDisplayList] and compares each
  /// sheet's deterministic `sheetHash` against [existingPages] (`flowSource == 'manuscript'`)
  /// without making any network or Cloud Function calls.
  static PageDisplayList compileManuscriptDisplayList({
    required String fanzineId,
    required FolioManuscript manuscript,
    String? preExpandedMarkdown,
    bool includeHtml = true,
    Map<String, String>? userHandles,
    Map<String, String>? userNames,
    Map<String, String>? addressMap,
    Map<String, CommentMarkupMetadata>? commentMetadata,
  }) {
    final String expanded =
        preExpandedMarkdown ?? manuscript.expandAssetTags();
    return PublisherLayoutEngine.compileToDisplayList(
      fanzineId: fanzineId,
      rawMarkdown: expanded,
      templateId: manuscript.templateId,
      includeHtml: includeHtml,
      userHandles: userHandles,
      userNames: userNames,
      addressMap: addressMap,
      commentMetadata: commentMetadata,
    );
  }

  /// Computes which manuscript sheets are dirty (changed or newly added) compared
  /// to [existingPages] in pure Dart (< 5ms), returning a [ManuscriptReconcileResult]
  /// preview for the on-demand pagination gauge and single-sheet preview.
  static ManuscriptReconcileResult previewManuscriptDiff({
    required String fanzineId,
    required FolioManuscript manuscript,
    required List<FanzinePage> existingPages,
    String? preExpandedMarkdown,
    Map<String, String>? userHandles,
    Map<String, String>? userNames,
    Map<String, String>? addressMap,
    Map<String, CommentMarkupMetadata>? commentMetadata,
  }) {
    final displayList = compileManuscriptDisplayList(
      fanzineId: fanzineId,
      manuscript: manuscript,
      preExpandedMarkdown: preExpandedMarkdown,
      includeHtml: false,
      userHandles: userHandles,
      userNames: userNames,
      addressMap: addressMap,
      commentMetadata: commentMetadata,
    );
    final sheets = displayList.pages;
    final partition = _partitionExistingPages(existingPages);
    final manuscriptSlots = partition.manuscriptSlots;

    final List<int> dirtyIndices = [];
    int cleanCount = 0;

    for (int k = 0; k < sheets.length; k++) {
      final hash = sheets[k].computeSheetHash();
      if (k < manuscriptSlots.length) {
        final slot = manuscriptSlots[k];
        final bool hasRenderedImage =
            slot.imageUrl != null && slot.imageUrl!.trim().isNotEmpty;
        if (slot.sheetHash == hash && hasRenderedImage) {
          cleanCount++;
        } else {
          dirtyIndices.add(k);
        }
      } else {
        dirtyIndices.add(k);
      }
    }

    return ManuscriptReconcileResult(
      pages: existingPages,
      manuscript: manuscript,
      displayList: displayList,
      totalSheets: sheets.length,
      dirtySheetsRendered: dirtyIndices.length,
      cleanSheetsSkipped: cleanCount,
      dirtySheetIndices: dirtyIndices,
    );
  }

  /// Renders a single [PageLayoutSheet] onto [imageId] (either in-place for an existing
  /// slot or initializing a brand-new `images/{imageId}` document), with automatic fallback
  /// to `window.renderPublisherPage` if the Cloud Function is unreachable.
  static Future<Map<String, String>> _renderSingleManuscriptSheet({
    required String fanzineId,
    required String ownerUserId,
    required String imageId,
    required PageLayoutSheet sheet,
    required String templateId,
    required String imageStatus,
    required bool isUpdate,
    required int pageNumber,
    String? shortCode,
    String? parentShortCode,
    String? parentTitle,
  }) async {
    final templateDef = PageTemplateRegistry.getTemplate(templateId);
    final int templateWidth = templateDef?.width ?? sheet.width;
    final int templateHeight = templateDef?.height ?? sheet.height;
    final double templateAspectRatio = templateDef?.aspectRatio ?? 0.625;

    final String sheetText = sheet.sheetText;
    final String sheetHtml = sheet.sheetHtml;
    final String sheetHash = sheet.computeSheetHash();

    String? fileUrl;
    String? listUrl;
    String? gridUrl;
    bool serverSucceeded = false;

    // 1. Primary: Server-side Cloud Function `compile_publisher_page`
    try {
      final singleSheetDisplayList = PageDisplayList(
        fanzineId: fanzineId,
        templateId: templateId,
        pages: [sheet],
      );
      final payload = {
        'fanzineId': fanzineId,
        'imageId': imageId,
        'text': sheetText,
        'sheet': sheet.toMap(),
        'sheetHash': sheetHash,
        'referencedCommentIds': sheet.referencedCommentIds,
        'isUpdate': isUpdate,
        if (shortCode != null && shortCode.isNotEmpty) 'shortCode': shortCode,
        'pageNumber': pageNumber,
        'title': 'Page $pageNumber',
        'displayList': singleSheetDisplayList.toMap(),
        'ownerUserId': ownerUserId,
        'templateId': templateId,
      };
      final resStr = await fnCall('compile_publisher_page', jsonEncode(payload));
      final decoded = jsonDecode(resStr);
      if (decoded is Map && decoded['status'] == 'success') {
        final cb = DateTime.now().millisecondsSinceEpoch;
        final rawFile = decoded['fileUrl']?.toString() ?? '';
        final rawList = decoded['listUrl']?.toString() ?? '';
        final rawGrid = decoded['gridUrl']?.toString() ?? '';
        if (rawFile.isNotEmpty && rawList.isNotEmpty && rawGrid.isNotEmpty) {
          fileUrl = withCacheBuster(rawFile, cb);
          listUrl = withCacheBuster(rawList, cb);
          gridUrl = withCacheBuster(rawGrid, cb);
          serverSucceeded = true;
        }
      }
    } catch (e) {
      print(
        '[PublisherCompiler._renderSingleManuscriptSheet] Server callable error on $imageId, falling back to client: $e',
      );
    }

    // 2. Client-side fallback if Cloud Function failed or offline
    if (fileUrl == null || listUrl == null || gridUrl == null) {
      final resultJson = await renderPublisherPage(sheetText);
      final decoded = jsonDecode(resultJson);
      final String origBase64 = (decoded['original'] ?? '').toString();
      final String listBase64 = (decoded['list'] ?? '').toString();
      final String gridBase64 = (decoded['grid'] ?? '').toString();
      if (origBase64.isNotEmpty &&
          listBase64.isNotEmpty &&
          gridBase64.isNotEmpty) {
        final origBytes = base64Decode(origBase64);
        final listBytes = base64Decode(listBase64);
        final gridBytes = base64Decode(gridBase64);
        final String baseDir =
            'uploads/$ownerUserId/folio_assets/$fanzineId/$imageId';

        final urls = await Future.wait([
          stUpload('$baseDir/original.webp', origBytes, 'image/webp'),
          stUpload('$baseDir/list.webp', listBytes, 'image/webp'),
          stUpload('$baseDir/grid.webp', gridBytes, 'image/webp'),
        ]);

        final cb = DateTime.now().millisecondsSinceEpoch;
        fileUrl = withCacheBuster(urls[0], cb);
        listUrl = withCacheBuster(urls[1], cb);
        gridUrl = withCacheBuster(urls[2], cb);
      }
    }

    // 3. Synchronize `images/{imageId}` in Firestore without overwriting social/identity fields on existing docs
    if (isUpdate) {
      final updatePayload = <String, dynamic>{
        if (fileUrl != null && fileUrl.isNotEmpty) 'fileUrl': fileUrl,
        if (listUrl != null && listUrl.isNotEmpty) 'listUrl': listUrl,
        if (gridUrl != null && gridUrl.isNotEmpty) 'gridUrl': gridUrl,
        'status': imageStatus,
        'text': sheetText,
        'text_corrected': sheetText,
        'text_linked': sheetText,
        'text_html': sheetHtml,
        'referencedCommentIds': sheet.referencedCommentIds,
        'sheetHash': sheetHash,
        'updatedAt': WebFieldValue.serverTimestamp(),
      };
      await fsSetDoc('images/$imageId', jsonEncode(updatePayload), true)
          .catchError((_) => null);
    } else {
      final resolvedShortCode =
          (shortCode != null && shortCode.isNotEmpty)
              ? shortCode
              : ShortcodeGenerator.generateStandardCode();
      final createPayload = <String, dynamic>{
        if (!serverSucceeded) ...{
          'uid': ownerUserId,
          'uploaderId': ownerUserId,
          'type': 'template',
          'templateId': templateId,
          'title': 'Page $pageNumber',
          'isGenerated': true,
          'width': templateWidth,
          'height': templateHeight,
          'aspectRatio': templateAspectRatio,
          'is5x8': true,
          'shortCode': resolvedShortCode,
          'folioContext': fanzineId,
          'usedInFanzines': [fanzineId],
          'timestamp': WebFieldValue.serverTimestamp(),
          'createdAt': WebFieldValue.serverTimestamp(),
        },
        if (fileUrl != null && fileUrl.isNotEmpty) 'fileUrl': fileUrl,
        if (listUrl != null && listUrl.isNotEmpty) 'listUrl': listUrl,
        if (gridUrl != null && gridUrl.isNotEmpty) 'gridUrl': gridUrl,
        'status': imageStatus,
        'text': sheetText,
        'text_corrected': sheetText,
        'text_linked': sheetText,
        'text_html': sheetHtml,
        'referencedCommentIds': sheet.referencedCommentIds,
        'sheetHash': sheetHash,
        'updatedAt': WebFieldValue.serverTimestamp(),
        if (parentTitle != null && parentTitle.isNotEmpty)
          'originFolioTitle': parentTitle,
        'originFolioId': fanzineId,
        if (parentShortCode != null && parentShortCode.isNotEmpty)
          'originShortCode': parentShortCode,
      };
      await fsSetDoc('images/$imageId', jsonEncode(createPayload), true)
          .catchError((_) => null);
    }

    return {
      'fileUrl': fileUrl ?? '',
      'listUrl': listUrl ?? '',
      'gridUrl': gridUrl ?? '',
      'sheetText': sheetText,
      'sheetHtml': sheetHtml,
      'sheetHash': sheetHash,
    };
  }

  /// Smart-diff multi-page manuscript compiler and reconciler.
  ///
  /// 1. Expands `manuscript.assets` (`{{img01}}`, `{{1|img01|Caption}}`) and resolves wiki shortcodes.
  /// 2. Compiles `manuscript.rawMarkdown` via [PublisherLayoutEngine.compileToDisplayList] into sheets $0 \dots N-1$ and computes deterministic `sheetHash` values.
  /// 3. Partitions the Folio's existing `pages` list, preserving standalone pages (Front Cover, centerfold inserts, Back Cover) at their relative positions while matching manuscript sheets $0 \dots N-1$ to `flowSource == 'manuscript'` slots in sequential order.
  /// 4. Skips unchanged sheets (`existingSlot.sheetHash == sheet.sheetHash`), re-renders dirty sheets **in place** onto their existing `imageId` (`isUpdate: true`), reclaims `recycledManuscriptImageIds` before minting brand-new `imageId`s for grown manuscripts, and recycles excess trailing `'manuscript'` slots without deleting their `images/{imageId}` social documents.
  /// 5. Executes queued dirty sheet renders in bounded batches of [maxConcurrency] ($2\text{--}3$), invoking [onProgress] and incrementally updating the Folio's pages in memory/Firestore.
  static Future<ManuscriptReconcileResult> reconcileAndPublishManuscript({
    required String fanzineId,
    required FolioManuscript manuscript,
    List<FanzinePage>? currentPages,
    Map<String, String>? userHandles,
    Map<String, String>? userNames,
    Map<String, String>? addressMap,
    Map<String, CommentMarkupMetadata>? commentMetadata,
    int maxConcurrency = 2,
    ManuscriptRenderProgressCallback? onProgress,
  }) async {
    final uid = getCurrentUserId() ?? 'system_web';
    final bool isUnsaved = UnsavedFanzineRegistry.fanzines.containsKey(fanzineId);
    final templateId =
        manuscript.templateId.isNotEmpty ? manuscript.templateId : 'basic_text';
    final templateDef = PageTemplateRegistry.getTemplate(templateId);
    final int templateWidth = templateDef?.width ?? 2000;
    final int templateHeight = templateDef?.height ?? 3200;

    // 0. Load current Folio metadata & existing pages if not passed in
    bool isParentLive = false;
    String? parentShortCode;
    String parentTitle = '';

    if (isUnsaved) {
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      isParentLive = fz.isLive;
      parentShortCode = fz.shortCode;
      parentTitle = fz.title;
    } else {
      try {
        final fzRes = await fsGetDoc('fanzines/$fanzineId');
        final fzDoc = jsonDecode(fzRes);
        if (fzDoc['exists'] == true && fzDoc['data'] is Map) {
          final fzData = fzDoc['data'] as Map<String, dynamic>;
          isParentLive = fzData['isLive'] == true;
          parentShortCode = fzData['shortCode']?.toString();
          parentTitle = (fzData['title'] ?? '').toString();
        }
      } catch (_) {}
    }

    final String imageStatus = isParentLive ? 'published' : 'draft';

    List<FanzinePage> existingPages;
    if (currentPages != null) {
      existingPages = List<FanzinePage>.from(currentPages);
    } else if (isUnsaved) {
      existingPages = List<FanzinePage>.from(
        UnsavedFanzineRegistry.pages[fanzineId] ?? const [],
      );
    } else {
      try {
        final pagesRes =
            await fsQuery('fanzines/$fanzineId/pages', '', '', '', 'pageNumber');
        final List decoded = jsonDecode(pagesRes) as List;
        existingPages = decoded
            .map(
              (d) => FanzinePage.fromMap(
                d['id'].toString(),
                restoreTimestamps(d['data']),
              ),
            )
            .toList();
      } catch (_) {
        existingPages = [];
      }
    }

    // 1. Expand manuscript asset tags & shortcodes, hydrate any referenced comment metadata,
    //    and compile in browser via PublisherLayoutEngine
    final String compiledText = await prepareTextForCompilation(
      fanzineId: fanzineId,
      text: manuscript.rawMarkdown,
      manuscriptAssets: manuscript.assets,
    );

    final referencedIds =
        CommentMarkupParser.extractReferencedCommentIds(compiledText);
    final resolvedCommentMeta = referencedIds.isEmpty
        ? (commentMetadata ?? const <String, CommentMarkupMetadata>{})
        : await fetchCommentMetadataMap(
            referencedIds,
            preloaded: commentMetadata,
          );

    final displayList = PublisherLayoutEngine.compileToDisplayList(
      fanzineId: fanzineId,
      rawMarkdown: compiledText,
      templateId: templateId,
      userHandles: userHandles,
      userNames: userNames,
      addressMap: addressMap,
      commentMetadata: resolvedCommentMeta,
    );

    final List<PageLayoutSheet> sheets = displayList.pages;
    final int totalSheets = sheets.length;

    // 2. Partition existing Folio pages (preserving leading/mid/trailing standalone pages)
    final partition = _partitionExistingPages(existingPages);
    final List<FanzinePage> manuscriptSlots = partition.manuscriptSlots;
    final List<String> recycledImageIds = List<String>.from(
      manuscript.recycledManuscriptImageIds,
    );

    // 3. Match sheets 0..N-1 to manuscriptSlots (reusing existing slots or reclaiming recycled imageIds)
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final List<FanzinePage> reconciledManuscriptPages = [];
    final List<_DirtySheetRenderTask> dirtyTasks = [];
    final List<int> dirtySheetIndices = [];
    int cleanSheetsSkipped = 0;

    for (int k = 0; k < totalSheets; k++) {
      final sheet = sheets[k];
      final String hash = sheet.computeSheetHash();
      final String sheetText = sheet.sheetText;
      final String sheetHtml = sheet.sheetHtml;

      if (k < manuscriptSlots.length) {
        // Case A: Reuse existing manuscript slot
        final existingSlot = manuscriptSlots[k];
        final String resolvedImageId =
            (existingSlot.imageId != null && existingSlot.imageId!.trim().isNotEmpty)
                ? existingSlot.imageId!.trim()
                : 'folio_ms_page_${nowMs}_$k';
        final bool hasRenderedUrls =
            existingSlot.imageUrl != null &&
            existingSlot.imageUrl!.trim().isNotEmpty;
        final bool isClean =
            existingSlot.sheetHash == hash && hasRenderedUrls;

        if (isClean) {
          cleanSheetsSkipped++;
          reconciledManuscriptPages.add(
            existingSlot.copyWith(
              flowSource: 'manuscript',
              manuscriptSheetIndex: k,
              sheetHash: hash,
              text: sheetText,
              textHtml: sheetHtml,
              status: 'ready',
            ),
          );
        } else {
          final placeholderPage = existingSlot.copyWith(
            imageId: resolvedImageId,
            flowSource: 'manuscript',
            manuscriptSheetIndex: k,
            sheetHash: hash,
            text: sheetText,
            textHtml: sheetHtml,
            status: 'ready',
            templateId: existingSlot.templateId ?? templateId,
            width: existingSlot.width ?? templateWidth,
            height: existingSlot.height ?? templateHeight,
            is5x8: existingSlot.is5x8 ?? true,
          );
          reconciledManuscriptPages.add(placeholderPage);
          dirtySheetIndices.add(k);
          dirtyTasks.add(
            _DirtySheetRenderTask(
              slotIndex: k,
              sheetIndex: k,
              sheet: sheet,
              targetPage: placeholderPage,
              imageId: resolvedImageId,
              isUpdate: existingSlot.imageId != null &&
                  existingSlot.imageId!.trim().isNotEmpty,
            ),
          );
        }
      } else {
        // Case B: New manuscript slot (reclaim from recycledManuscriptImageIds if available, else mint new)
        final bool reclaimed = recycledImageIds.isNotEmpty;
        final String imageId = reclaimed
            ? recycledImageIds.removeAt(0)
            : 'folio_text_page_${nowMs}_${k + 1}';
        final String pageId = 'page_${nowMs}_ms_$k';
        final String? newShortCode =
            reclaimed ? null : ShortcodeGenerator.generateStandardCode();

        final newPage = FanzinePage(
          id: pageId,
          pageNumber: k + 1, // Re-indexed below when merged with standalone pages
          imageId: imageId,
          status: 'ready',
          templateId: templateId,
          width: templateWidth,
          height: templateHeight,
          is5x8: true,
          text: sheetText,
          textHtml: sheetHtml,
          flowSource: 'manuscript',
          sheetHash: hash,
          manuscriptSheetIndex: k,
        );
        reconciledManuscriptPages.add(newPage);
        dirtySheetIndices.add(k);
        dirtyTasks.add(
          _DirtySheetRenderTask(
            slotIndex: k,
            sheetIndex: k,
            sheet: sheet,
            targetPage: newPage,
            imageId: imageId,
            shortCode: newShortCode,
            isUpdate: reclaimed,
          ),
        );
      }
    }

    // 4. Handle shrunk manuscripts (manuscriptSlots.length > N)
    final List<FanzinePage> removedExcessSlots = [];
    if (manuscriptSlots.length > totalSheets) {
      for (int k = totalSheets; k < manuscriptSlots.length; k++) {
        final excessSlot = manuscriptSlots[k];
        removedExcessSlots.add(excessSlot);
        final excessImgId = excessSlot.imageId?.trim() ?? '';
        if (excessImgId.isNotEmpty && !recycledImageIds.contains(excessImgId)) {
          recycledImageIds.add(excessImgId);
        }
      }
    }

    // Helper to assemble the full ordered Folio page sequence with leading, mid-folio, and trailing standalone pages
    List<FanzinePage> assembleOrderedFolioPages(
      List<FanzinePage> currentMsPages,
    ) {
      final List<FanzinePage> sequence = [];
      sequence.addAll(partition.leadingStandalone);

      final sortedMidEntries = partition.midStandaloneByIndex.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));

      int msCursor = 0;
      for (final entry in sortedMidEntries) {
        final int targetIdx = entry.key;
        while (sequence.length < targetIdx && msCursor < currentMsPages.length) {
          sequence.add(currentMsPages[msCursor++]);
        }
        sequence.add(entry.value);
      }
      while (msCursor < currentMsPages.length) {
        sequence.add(currentMsPages[msCursor++]);
      }
      sequence.addAll(partition.trailingStandalone);

      final List<FanzinePage> numbered = [];
      for (int i = 0; i < sequence.length; i++) {
        numbered.add(sequence[i].copyWith(pageNumber: i + 1));
      }
      numbered.addAll(partition.unorderedPages);
      return numbered;
    }

    List<FanzinePage> assembledPages =
        assembleOrderedFolioPages(reconciledManuscriptPages);

    final int dirtyTotal = dirtyTasks.length;
    int dirtyCompleted = 0;

    onProgress?.call(
      ManuscriptRenderProgress(
        totalSheets: totalSheets,
        dirtySheetsTotal: dirtyTotal,
        dirtySheetsCompleted: 0,
        currentPageNumber: dirtyTasks.isNotEmpty
            ? assembledPages
                .firstWhere(
                  (p) => p.id == dirtyTasks.first.targetPage.id,
                  orElse: () => dirtyTasks.first.targetPage,
                )
                .pageNumber
            : null,
        statusMessage: dirtyTotal == 0
            ? 'All $totalSheets manuscript pages are up to date.'
            : 'Rendering $dirtyTotal updated ${dirtyTotal == 1 ? "page" : "pages"} (of $totalSheets total)...',
      ),
    );

    // 5. Execute dirty sheet renders sequentially or in bounded batches of 2-3
    final int batchSize = math.max(1, math.min(3, maxConcurrency));
    for (int start = 0; start < dirtyTasks.length; start += batchSize) {
      final batch = dirtyTasks.sublist(
        start,
        math.min(start + batchSize, dirtyTasks.length),
      );

      final firstInBatchPage = assembledPages.firstWhere(
        (p) => p.id == batch.first.targetPage.id,
        orElse: () => batch.first.targetPage,
      );

      onProgress?.call(
        ManuscriptRenderProgress(
          totalSheets: totalSheets,
          dirtySheetsTotal: dirtyTotal,
          dirtySheetsCompleted: dirtyCompleted,
          currentPageNumber: firstInBatchPage.pageNumber,
          statusMessage:
              'Rendering page ${firstInBatchPage.pageNumber} of ${assembledPages.where((p) => p.pageNumber > 0).length} (${dirtyCompleted + 1} of $dirtyTotal changed)...',
        ),
      );

      await Future.wait(
        batch.map((task) async {
          final currentAssembledPage = assembledPages.firstWhere(
            (p) => p.id == task.targetPage.id,
            orElse: () => task.targetPage,
          );
          final rendered = await _renderSingleManuscriptSheet(
            fanzineId: fanzineId,
            ownerUserId: uid,
            imageId: task.imageId,
            sheet: task.sheet,
            templateId: templateId,
            imageStatus: imageStatus,
            isUpdate: task.isUpdate,
            pageNumber: currentAssembledPage.pageNumber,
            shortCode: task.shortCode,
            parentShortCode: parentShortCode,
            parentTitle: parentTitle,
          );

          final updatedMsPage = reconciledManuscriptPages[task.slotIndex]
              .copyWith(
            imageUrl: rendered['fileUrl']!.isNotEmpty
                ? rendered['fileUrl']
                : reconciledManuscriptPages[task.slotIndex].imageUrl,
            listUrl: rendered['listUrl']!.isNotEmpty
                ? rendered['listUrl']
                : reconciledManuscriptPages[task.slotIndex].listUrl,
            gridUrl: rendered['gridUrl']!.isNotEmpty
                ? rendered['gridUrl']
                : reconciledManuscriptPages[task.slotIndex].gridUrl,
            text: rendered['sheetText'],
            textHtml: rendered['sheetHtml'],
            sheetHash: rendered['sheetHash'],
            status: 'ready',
            flowSource: 'manuscript',
            manuscriptSheetIndex: task.sheetIndex,
          );
          reconciledManuscriptPages[task.slotIndex] = updatedMsPage;
          dirtyCompleted++;
        }),
      );

      assembledPages = assembleOrderedFolioPages(reconciledManuscriptPages);

      // Incrementally notify live workspace streams so Columns 1 & 2 update as each batch finishes
      if (isUnsaved) {
        final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
        UnsavedFanzineRegistry.add(
          fz.copyWith(
            hasManuscript: true,
            manuscriptSheetCount: totalSheets,
          ),
          assembledPages,
        );
      } else {
        // Persist completed batch pages to Firestore subcollection incrementally
        await Future.wait(
          batch.map((task) {
            final savedPage = assembledPages.firstWhere(
              (p) => p.id == task.targetPage.id,
              orElse: () => reconciledManuscriptPages[task.slotIndex],
            );
            return fsSetDoc(
              'fanzines/$fanzineId/pages/${savedPage.id}',
              jsonEncode(savedPage.toMap()),
              true,
            ).catchError((_) {});
          }),
        );
      }

      onProgress?.call(
        ManuscriptRenderProgress(
          totalSheets: totalSheets,
          dirtySheetsTotal: dirtyTotal,
          dirtySheetsCompleted: dirtyCompleted,
          currentPageNumber: firstInBatchPage.pageNumber,
          statusMessage: dirtyCompleted >= dirtyTotal
              ? 'Finished rendering $dirtyTotal updated ${dirtyTotal == 1 ? "page" : "pages"}.'
              : 'Rendered $dirtyCompleted of $dirtyTotal changed pages...',
        ),
      );
    }

    // 6. Persist final FolioManuscript and reconciled FanzinePage list
    final finalManuscript = manuscript.copyWith(
      templateId: templateId,
      updatedAt: DateTime.now(),
      recycledManuscriptImageIds: recycledImageIds,
    );

    if (isUnsaved) {
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      UnsavedFanzineRegistry.add(
        fz.copyWith(
          hasManuscript: true,
          manuscriptSheetCount: totalSheets,
        ),
        assembledPages,
        manuscript: finalManuscript,
      );
    } else {
      // Delete removed excess trailing manuscript page docs from `fanzines/{fanzineId}/pages`
      // (while preserving their `images/{imageId}` documents in `recycledManuscriptImageIds`)
      if (removedExcessSlots.isNotEmpty) {
        await Future.wait(
          removedExcessSlots.map(
            (p) =>
                fsDeleteDoc('fanzines/$fanzineId/pages/${p.id}').catchError((_) {}),
          ),
        );
      }

      // Sync all assembled pages (page numbers, flowSource, sheetHash, manuscriptSheetIndex, urls)
      await Future.wait(
        assembledPages.map(
          (p) => fsSetDoc(
            'fanzines/$fanzineId/pages/${p.id}',
            jsonEncode(p.toMap()),
            true,
          ).catchError((_) {}),
        ),
      );

      // Save manuscript subdocument `fanzines/{fanzineId}/manuscript/main`
      await fsSetDoc(
        'fanzines/$fanzineId/manuscript/main',
        jsonEncode({
          ...finalManuscript.toMap(),
          'updatedAt': WebFieldValue.serverTimestamp(),
        }),
        true,
      );

      // Update parent fanzine summary flags and cover thumbnail if Page 1 was updated
      FanzinePage? pageOne;
      for (final p in assembledPages) {
        if (p.pageNumber == 1) {
          pageOne = p;
          break;
        }
      }
      final String? coverGrid = pageOne?.gridUrl ?? pageOne?.imageUrl;
      final String? coverFull = pageOne?.imageUrl ?? pageOne?.gridUrl;

      await fsUpdateDoc(
        'fanzines/$fanzineId',
        jsonEncode({
          'hasManuscript': true,
          'manuscriptSheetCount': totalSheets,
          if (coverGrid != null && coverGrid.isNotEmpty)
            'gridCoverImage': coverGrid,
          if (coverFull != null && coverFull.isNotEmpty)
            'coverImage': coverFull,
          'updatedAt': WebFieldValue.serverTimestamp(),
        }),
      ).catchError((_) {});

      // Sync Genesis write-back for any {{COMMENT}} / {{REPLY}} blocks edited on their genesis page
      if (resolvedCommentMeta.isNotEmpty) {
        await Future.wait([
          for (int k = 0; k < sheets.length; k++)
            if (sheets[k].referencedCommentIds.isNotEmpty &&
                k < reconciledManuscriptPages.length &&
                (reconciledManuscriptPages[k].imageId ?? '').isNotEmpty)
              syncCommentMarkupOnSave(
                targetImageId: reconciledManuscriptPages[k].imageId!,
                markdown: sheets[k].sheetText,
                knownMetadata: resolvedCommentMeta,
              ).catchError(
                (_) => (
                  writtenBackIds: const <String>[],
                  localOverrideIds: const <String>[],
                ),
              ),
        ]);
      }
    }

    return ManuscriptReconcileResult(
      pages: assembledPages,
      manuscript: finalManuscript,
      displayList: displayList,
      totalSheets: totalSheets,
      dirtySheetsRendered: dirtyTotal,
      cleanSheetsSkipped: cleanSheetsSkipped,
      dirtySheetIndices: dirtySheetIndices,
    );
  }

  /// Evaluates the exact baseline-grid page count for markdown text in memory
  /// using the pure Dart typographical engine without allocating HTML5 canvas plates.
  static Future<int> measurePageCount({
    required String fanzineId,
    required String fullText,
    Map<String, FolioManuscriptAsset>? manuscriptAssets,
  }) async {
    final String compiledText = await prepareTextForCompilation(
      fanzineId: fanzineId,
      text: fullText,
      manuscriptAssets: manuscriptAssets,
    );
    try {
      return PublisherLayoutEngine.measurePageCount(compiledText);
    } catch (e) {
      print('[PublisherCompiler.measurePageCount Error] $e');
      return await measurePublisherPages(compiledText);
    }
  }

  /// Compiles a continuous markdown document into multiple 2000x3200 pages.
  /// Typesets content into a structured [PageDisplayList] in pure Dart, bakes static HTML per page,
  /// and calls `compile_publisher_folio` on Cloud Functions (streaming WebPs to Storage).
  static Future<List<FanzinePage>> compileAndPublishMultiPage({
    required String fanzineId,
    required String fullText,
    String templateId = 'basic_text',
    int startPageNumber = 1,
    Map<String, String>? userHandles,
    Map<String, String>? userNames,
    Map<String, String>? addressMap,
    void Function(int pageIndex, int totalPages)? onProgress,
  }) async {
    final uid = getCurrentUserId() ?? 'system_web';
    final templateDef = PageTemplateRegistry.getTemplate(templateId);
    final int templateWidth = templateDef?.width ?? 2000;
    final int templateHeight = templateDef?.height ?? 3200;
    final double templateAspectRatio = templateDef?.aspectRatio ?? 0.625;

    final String compiledText = await prepareTextForCompilation(
      fanzineId: fanzineId,
      text: fullText,
    );

    // Pre-calculate the multi-page command tree and baked HTML using the pure Dart layout engine
    final displayList = PublisherLayoutEngine.compileToDisplayList(
      fanzineId: fanzineId,
      rawMarkdown: compiledText,
      templateId: templateId,
      startPageNumber: startPageNumber,
      userHandles: userHandles,
      userNames: userNames,
      addressMap: addressMap,
    );

    final bool isParentLive = await _isParentFanzineLive(fanzineId);
    final String initialImageStatus = isParentLive ? 'published' : 'draft';

    // 1. Primary: Server-side Cloud Function bulk compilation & storage upload
    try {
      final payload = {
        'fanzineId': fanzineId,
        'fullText': compiledText,
        'displayList': displayList.toMap(),
        'ownerUserId': uid,
        'templateId': templateId,
        'startPageNumber': startPageNumber,
      };
      final resStr =
          await fnCall('compile_publisher_folio', jsonEncode(payload));
      final decoded = jsonDecode(resStr);
      if (decoded is Map &&
          decoded['status'] == 'success' &&
          decoded['pages'] is List) {
        final List pagesList = decoded['pages'];
        if (onProgress != null && pagesList.isNotEmpty) {
          onProgress(pagesList.length, pagesList.length);
        }
        return pagesList.asMap().entries.map((entry) {
          final int idx = entry.key;
          final Map<String, dynamic> pMap =
              Map<String, dynamic>.from(entry.value as Map);
          final sheet =
              (idx < displayList.pages.length) ? displayList.pages[idx] : null;
          final sheetText =
              sheet?.extractedText ?? (pMap['text']?.toString() ?? '');
          final sheetHash = sheet?.computeSheetHash();
          final sheetHtml =
              (sheet != null && sheet.extractedTextHtml.isNotEmpty)
                  ? sheet.extractedTextHtml
                  : (pMap['text_html'] ??
                      pMap['textHtml'] ??
                      (sheetText.isNotEmpty
                          ? TextHtmlRenderer.renderToHtml(
                              sheetText,
                              userHandles: userHandles,
                              userNames: userNames,
                              addressMap: addressMap,
                            )
                          : ''));

          // Backfill baked text_html, sheetHash, and synchronized lifecycle status in Firestore images collection
          final imgId = pMap['imageId']?.toString();
          if (imgId != null && imgId.isNotEmpty) {
            fsUpdateDoc(
              'images/$imgId',
              jsonEncode({
                'status': initialImageStatus,
                if (sheetHtml.isNotEmpty) 'text_html': sheetHtml,
                if (sheetHash != null) 'sheetHash': sheetHash,
              }),
            ).catchError((_) => null);
          }

          return FanzinePage.fromMap(pMap['id']?.toString() ?? '', pMap)
              .copyWith(
            text: sheetText.isNotEmpty ? sheetText : pMap['text']?.toString(),
            textHtml: sheetHtml.isNotEmpty ? sheetHtml : null,
            sheetHash: sheetHash,
          );
        }).toList();
      }
    } catch (e) {
      print(
        '[PublisherCompiler compileAndPublishMultiPage] Server callable error, falling back to client: $e',
      );
    }

    // 2. Client-side fallback if server callable failed or offline
    final resultJson = await renderPublisherPages(compiledText);
    final List decodedPages = jsonDecode(resultJson) as List;

    if (decodedPages.isEmpty) {
      return [];
    }

    final List<FanzinePage> generatedPages = [];
    int pageNum = startPageNumber;

    for (int i = 0; i < decodedPages.length; i++) {
      if (onProgress != null) {
        onProgress(i + 1, decodedPages.length);
      }

      final pageData = decodedPages[i] as Map<String, dynamic>;
      final String origBase64 = pageData['original'];
      final String listBase64 = pageData['list'];
      final String gridBase64 = pageData['grid'];
      final String pageText = pageData['text'] ?? '';

      final sheet =
          (i < displayList.pages.length) ? displayList.pages[i] : null;
      final sheetText = sheet?.extractedText ?? pageText;
      final sheetHash = sheet?.computeSheetHash();
      final sheetHtml = (sheet != null && sheet.extractedTextHtml.isNotEmpty)
          ? sheet.extractedTextHtml
          : TextHtmlRenderer.renderToHtml(
              sheetText,
              userHandles: userHandles,
              userNames: userNames,
              addressMap: addressMap,
            );

      final origBytes = base64Decode(origBase64);
      final listBytes = base64Decode(listBase64);
      final gridBytes = base64Decode(gridBase64);

      final pageImageId =
          'folio_text_page_${DateTime.now().millisecondsSinceEpoch}_$pageNum';
      final pageShortCode = ShortcodeGenerator.generateStandardCode();
      final String baseDir =
          'uploads/$uid/folio_assets/$fanzineId/$pageImageId';

      final urls = await Future.wait([
        stUpload('$baseDir/original.webp', origBytes, 'image/webp'),
        stUpload('$baseDir/list.webp', listBytes, 'image/webp'),
        stUpload('$baseDir/grid.webp', gridBytes, 'image/webp'),
      ]);

      final cb = DateTime.now().millisecondsSinceEpoch;
      final fileUrl = withCacheBuster(urls[0], cb);
      final listUrl = withCacheBuster(urls[1], cb);
      final gridUrl = withCacheBuster(urls[2], cb);

      final imageMetadata = {
        'uid': uid,
        'uploaderId': uid,
        'type': 'template',
        'templateId': templateId,
        'status': initialImageStatus,
        'text': sheetText,
        'text_corrected': sheetText,
        'text_linked': sheetText,
        'text_html': sheetHtml,
        if (sheetHash != null) 'sheetHash': sheetHash,
        'title': 'Letters Page $pageNum',
        'isGenerated': true,
        'width': templateWidth,
        'height': templateHeight,
        'aspectRatio': templateAspectRatio,
        'is5x8': true,
        'shortCode': pageShortCode,
        'folioContext': fanzineId,
        'usedInFanzines': [fanzineId],
        'fileUrl': fileUrl,
        'listUrl': listUrl,
        'gridUrl': gridUrl,
      };
      await fsSetDoc('images/$pageImageId', jsonEncode(imageMetadata), true);

      generatedPages.add(
        FanzinePage(
          id: 'page_${DateTime.now().millisecondsSinceEpoch}_$pageNum',
          pageNumber: pageNum,
          imageId: pageImageId,
          imageUrl: fileUrl,
          gridUrl: gridUrl,
          listUrl: listUrl,
          status: 'ready',
          templateId: templateId,
          width: templateWidth,
          height: templateHeight,
          is5x8: true,
          text: sheetText,
          textHtml: sheetHtml,
          sheetHash: sheetHash,
        ),
      );
      pageNum++;
    }

    return generatedPages;
  }
}
