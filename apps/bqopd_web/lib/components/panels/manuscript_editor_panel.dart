import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../repositories/repositories.dart';
import '../../utils/publisher_capacity_helper.dart';
import '../../utils/publisher_compiler.dart';
import '../../utils/unsaved_fanzine_registry.dart';
import '../../utils/web_shortcode_service.dart';
import '../../utils/web_utils.dart';
import '../auth/email_verification_notice.dart';
import './manuscript_preview_state.dart';

/// Formats an integer with thousands commas (e.g., `4536` -> `'4,536'`).
String _formatIntWithCommas(int value) {
  final str = value.toString();
  final buffer = StringBuffer();
  final len = str.length;
  for (int i = 0; i < len; i++) {
    if (i > 0 && (len - i) % 3 == 0 && str[i - 1] != '-') {
      buffer.write(',');
    }
    buffer.write(str[i]);
  }
  return buffer.toString();
}

/// Dedicated inline drawer (bonusRow) unified multi-page Manuscript Editor
/// for Folio-owned manuscripts (`fanzines/{fanzineId}/manuscript/main`).
class ManuscriptEditorRowPanel extends StatelessComponent {
  final String fanzineId;
  final String? editorKey;
  final String? folioTitle;
  final List<Map<String, dynamic>> allPages;
  final List<FanzinePage>? fanzinePages;
  final List<int> pageIndices;
  final int? focusedSheetIndex;
  final int? focusedPageNumber;
  final String? focusedPageId;
  final String? focusedImageId;
  final ActiveManuscriptPreview? activePreview;
  final void Function(ActiveManuscriptPreview preview)? onPreviewSheet;
  final VoidCallback? onClearPreview;
  final bool autoFocus;
  final VoidCallback? onDetachFocusedPage;
  final VoidCallback? onClose;
  final VoidCallback? onManuscriptPublished;

  const ManuscriptEditorRowPanel({
    required this.fanzineId,
    this.editorKey,
    this.folioTitle,
    this.allPages = const [],
    this.fanzinePages,
    this.pageIndices = const [],
    this.focusedSheetIndex,
    this.focusedPageNumber,
    this.focusedPageId,
    this.focusedImageId,
    this.activePreview,
    this.onPreviewSheet,
    this.onClearPreview,
    this.autoFocus = false,
    this.onDetachFocusedPage,
    this.onClose,
    this.onManuscriptPublished,
    super.key,
  });

  @override
  Component build(BuildContext context) {
    return _UnifiedManuscriptEditor(
      fanzineId: fanzineId,
      editorKey: editorKey,
      folioTitle: folioTitle,
      allPages: allPages,
      fanzinePages: fanzinePages,
      pageIndices: pageIndices,
      focusedSheetIndex: focusedSheetIndex,
      focusedPageNumber: focusedPageNumber,
      focusedPageId: focusedPageId,
      focusedImageId: focusedImageId,
      activePreview: activePreview,
      onPreviewSheet: onPreviewSheet,
      onClearPreview: onClearPreview,
      autoFocus: autoFocus,
      onDetachFocusedPage: onDetachFocusedPage,
      onClose: onClose,
      onManuscriptPublished: onManuscriptPublished,
      isColumnLayout: false,
    );
  }
}

/// Dedicated desktop 3rd column (bonusColumn) unified multi-page Manuscript Editor
/// for Folio-owned manuscripts (`fanzines/{fanzineId}/manuscript/main`).
class ManuscriptEditorColumnPanel extends StatelessComponent {
  final String fanzineId;
  final String? editorKey;
  final String? folioTitle;
  final List<Map<String, dynamic>> allPages;
  final List<FanzinePage>? fanzinePages;
  final List<int> pageIndices;
  final int? focusedSheetIndex;
  final int? focusedPageNumber;
  final String? focusedPageId;
  final String? focusedImageId;
  final ActiveManuscriptPreview? activePreview;
  final void Function(ActiveManuscriptPreview preview)? onPreviewSheet;
  final VoidCallback? onClearPreview;
  final bool autoFocus;
  final VoidCallback? onDetachFocusedPage;
  final VoidCallback? onClose;
  final VoidCallback? onManuscriptPublished;

  const ManuscriptEditorColumnPanel({
    required this.fanzineId,
    this.editorKey,
    this.folioTitle,
    this.allPages = const [],
    this.fanzinePages,
    this.pageIndices = const [],
    this.focusedSheetIndex,
    this.focusedPageNumber,
    this.focusedPageId,
    this.focusedImageId,
    this.activePreview,
    this.onPreviewSheet,
    this.onClearPreview,
    this.autoFocus = false,
    this.onDetachFocusedPage,
    this.onClose,
    this.onManuscriptPublished,
    super.key,
  });

  @override
  Component build(BuildContext context) {
    return _UnifiedManuscriptEditor(
      fanzineId: fanzineId,
      editorKey: editorKey,
      folioTitle: folioTitle,
      allPages: allPages,
      fanzinePages: fanzinePages,
      pageIndices: pageIndices,
      focusedSheetIndex: focusedSheetIndex,
      focusedPageNumber: focusedPageNumber,
      focusedPageId: focusedPageId,
      focusedImageId: focusedImageId,
      activePreview: activePreview,
      onPreviewSheet: onPreviewSheet,
      onClearPreview: onClearPreview,
      autoFocus: autoFocus,
      onDetachFocusedPage: onDetachFocusedPage,
      onClose: onClose,
      onManuscriptPublished: onManuscriptPublished,
      isColumnLayout: true,
    );
  }
}

class _UnifiedManuscriptEditor extends StatefulComponent {
  final String fanzineId;
  final String? editorKey;
  final String? folioTitle;
  final List<Map<String, dynamic>> allPages;
  final List<FanzinePage>? fanzinePages;
  final List<int> pageIndices;
  final int? focusedSheetIndex;
  final int? focusedPageNumber;
  final String? focusedPageId;
  final String? focusedImageId;
  final ActiveManuscriptPreview? activePreview;
  final void Function(ActiveManuscriptPreview preview)? onPreviewSheet;
  final VoidCallback? onClearPreview;
  final bool autoFocus;
  final VoidCallback? onDetachFocusedPage;
  final VoidCallback? onClose;
  final VoidCallback? onManuscriptPublished;
  final bool isColumnLayout;

  const _UnifiedManuscriptEditor({
    required this.fanzineId,
    this.editorKey,
    this.folioTitle,
    this.allPages = const [],
    this.fanzinePages,
    this.pageIndices = const [],
    this.focusedSheetIndex,
    this.focusedPageNumber,
    this.focusedPageId,
    this.focusedImageId,
    this.activePreview,
    this.onPreviewSheet,
    this.onClearPreview,
    this.autoFocus = false,
    this.onDetachFocusedPage,
    this.onClose,
    this.onManuscriptPublished,
    required this.isColumnLayout,
  });

  @override
  State<_UnifiedManuscriptEditor> createState() =>
      _UnifiedManuscriptEditorState();
}

class _UnifiedManuscriptEditorState extends State<_UnifiedManuscriptEditor> {
  String _rawMarkdown = '';
  Map<String, FolioManuscriptAsset> _assets = {};
  Map<String, CommentMarkupMetadata> _commentMetadata = {};
  String _templateId = 'basic_text';
  int _targetMaxPages = 24;
  bool _showRunningHeaders = false;
  List<String> _recycledImageIds = [];

  bool _loading = true;
  bool _hasUnsavedChanges = false;
  bool _isSavingDraft = false;
  bool _isRenderingPages = false;
  bool _isUploadingAsset = false;
  bool _isDetachingPage = false;
  bool _needsEmailVerification = false;

  ManuscriptRenderProgress? _renderProgress;
  String _statusMessage = '';
  bool _isError = false;
  Timer? _statusTimer;

  // On-demand pure-Dart compilation & diff preview metrics (computed only on Preview / Render)
  ManuscriptReconcileResult? _diffPreview;
  int _totalGridLines = 0;
  int _previewRevision = 0;

  // Fallback inline single-page preview when rendered outside FanzineLayout
  ActiveManuscriptPreview? _localInlinePreview;

  // Lazy-loaded asset pool drawer (no Firestore images listener until opened)
  bool _showAssetPool = false;
  bool _showGalleryLibraryPicker = false;
  List<Map<String, dynamic>> _userImages = [];
  bool _loadingImages = false;
  bool _imagesListenerStarted = false;
  dynamic _imagesUnsub;

  String get _domKey {
    final custom = component.editorKey;
    if (custom != null && custom.isNotEmpty) return custom;
    return component.fanzineId;
  }

  String get _textareaId => component.isColumnLayout
      ? 'manuscript-editor-col-textarea-$_domKey'
      : 'manuscript-editor-row-textarea-$_domKey';

  String get _backdropId => component.isColumnLayout
      ? 'manuscript-editor-col-backdrop-$_domKey'
      : 'manuscript-editor-row-backdrop-$_domKey';

  String get _uploadPickerId => component.isColumnLayout
      ? 'manuscript-asset-upload-col-$_domKey'
      : 'manuscript-asset-upload-row-$_domKey';

  String get _localCanvasId => 'manuscript-inline-preview-canvas-$_domKey';

  bool get _isPreviewActiveForThisFolio {
    if (component.onPreviewSheet != null) {
      return component.activePreview?.sourceFolioId == component.fanzineId;
    }
    return _localInlinePreview != null;
  }

  int? get _activePreviewSheetIndex {
    if (component.onPreviewSheet != null) {
      if (component.activePreview?.sourceFolioId == component.fanzineId) {
        return component.activePreview!.sheetIndex;
      }
      return null;
    }
    return _localInlinePreview?.sheetIndex;
  }

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _loadManuscript();
    } else {
      _loading = false;
    }
  }

  @override
  void didUpdateComponent(_UnifiedManuscriptEditor oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.fanzineId != component.fanzineId && kIsWeb) {
      _stopUserImagesListener();
      _diffPreview = null;
      _totalGridLines = 0;
      _localInlinePreview = null;
      _loadManuscript();
      return;
    }

    // If preview is currently open for this folio and the user switches active pages
    // in Columns 1/2 (e.g., Page 2 -> Page 3), immediately swap the live preview to
    // ONLY the newly active page.
    if (kIsWeb &&
        !_loading &&
        _isPreviewActiveForThisFolio &&
        component.focusedSheetIndex != null &&
        component.focusedSheetIndex != oldComponent.focusedSheetIndex &&
        component.focusedSheetIndex != _activePreviewSheetIndex) {
      Future.microtask(() {
        if (mounted) {
          _previewSheet(
            overrideSheetIndex: component.focusedSheetIndex!,
            reuseCachedDisplayList: true,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _stopUserImagesListener();
    if (kIsWeb) {
      clearManuscriptPageBreakBackdrop(_backdropId);
    }
    super.dispose();
  }

  List<FanzinePage> _resolveExistingPages() {
    if (component.fanzinePages != null && component.fanzinePages!.isNotEmpty) {
      return component.fanzinePages!;
    }
    if (component.allPages.isNotEmpty) {
      return component.allPages
          .map(
            (p) => FanzinePage.fromMap(
              (p['__id'] ?? p['id'] ?? '').toString(),
              p,
            ),
          )
          .toList();
    }
    if (UnsavedFanzineRegistry.pages.containsKey(component.fanzineId)) {
      return UnsavedFanzineRegistry.pages[component.fanzineId] ?? const [];
    }
    return const [];
  }

  Future<void> _loadManuscript() async {
    if (component.fanzineId.isEmpty) {
      setState(() => _loading = false);
      return;
    }

    setState(() => _loading = true);

    try {
      final loaded = await PublisherCompiler.loadManuscript(component.fanzineId);
      final existingPages = _resolveExistingPages();

      if (loaded != null) {
        _rawMarkdown = loaded.rawMarkdown;
        _assets = Map<String, FolioManuscriptAsset>.from(loaded.assets);
        _templateId = loaded.templateId;
        _targetMaxPages = loaded.targetMaxPages ?? 24;
        _showRunningHeaders = loaded.showRunningHeaders;
        _recycledImageIds =
            List<String>.from(loaded.recycledManuscriptImageIds);
      } else {
        // Seed initial manuscript from any existing manuscript pages if present
        final msPages = existingPages
            .where((p) => p.isManuscriptPage && (p.text ?? '').trim().isNotEmpty)
            .toList()
          ..sort((a, b) => (a.manuscriptSheetIndex ?? a.pageNumber)
              .compareTo(b.manuscriptSheetIndex ?? b.pageNumber));

        if (msPages.isNotEmpty) {
          _rawMarkdown =
              msPages.map((p) => p.text!.trim()).join('\n\n{{PAGE_BREAK}}\n\n');
        } else {
          _rawMarkdown = '';
        }
        _assets = {};
      }

      _hasUnsavedChanges = false;
      _diffPreview = null;
      _totalGridLines = 0;

      final referencedIds =
          CommentMarkupParser.extractReferencedCommentIds(_rawMarkdown);
      if (referencedIds.isNotEmpty) {
        _commentMetadata = await PublisherCompiler.fetchCommentMetadataMap(
          referencedIds,
          preloaded: _commentMetadata,
        );
      }

      if (mounted) {
        setState(() {
          _loading = false;
        });
        Future.microtask(() {
          if (!mounted) return;
          setTextareaValueById(_textareaId, _rawMarkdown);
          if (component.autoFocus) {
            focusElementById(_textareaId);
          }
        });
      }
    } catch (e) {
      print('[MANUSCRIPT EDITOR ERROR] Failed to load manuscript: $e');
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  void _ensureUserImagesListenerStarted() {
    if (_imagesListenerStarted || !kIsWeb) return;
    _imagesListenerStarted = true;
    final uid = getCurrentUserId();
    if (uid == null) {
      setState(() {
        _userImages = [];
        _loadingImages = false;
      });
      return;
    }

    setState(() => _loadingImages = true);

    _imagesUnsub = fsListenQuery(
      'images',
      'uploaderId',
      '==',
      jsonEncode(uid),
      '',
      false,
      (String jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr) as List;
          final images = decoded.map((d) {
            final data = d['data'] as Map<String, dynamic>;
            data['id'] = d['id'];
            return data;
          }).toList();
          if (mounted) {
            setState(() {
              _userImages = images;
              _loadingImages = false;
              _syncFolioImagesIntoAssets();
            });
          }
        } catch (_) {}
      },
    );
  }

  void _stopUserImagesListener() {
    if (_imagesUnsub != null) {
      try {
        _imagesUnsub.callAsFunction();
      } catch (_) {
        try {
          _imagesUnsub.cancel();
        } catch (_) {}
      }
      _imagesUnsub = null;
    }
    _imagesListenerStarted = false;
    _loadingImages = false;
  }

  void _toggleAssetPoolDrawer() {
    final nextOpen = !_showAssetPool;
    setState(() {
      _showAssetPool = nextOpen;
      if (!nextOpen) {
        _showGalleryLibraryPicker = false;
      }
    });
    if (nextOpen) {
      _ensureUserImagesListenerStarted();
    } else {
      _stopUserImagesListener();
    }
  }

  /// Populates the Folio's shared asset pool (`img01`, `img02`, ...) with any
  /// inline/folio-linked images attached to this Folio when the asset drawer is open.
  void _syncFolioImagesIntoAssets() {
    if (component.fanzineId.isEmpty) return;

    final folioImages = _userImages.where((img) {
      final List usedIn = img['usedInFanzines'] ?? [];
      final String? contextId = img['folioContext'];
      return contextId == component.fanzineId ||
          usedIn.contains(component.fanzineId);
    }).toList();

    folioImages.sort((a, b) {
      final aT = a['timestamp'] ?? a['createdAt'] ?? '';
      final bT = b['timestamp'] ?? b['createdAt'] ?? '';
      return aT.toString().compareTo(bT.toString());
    });

    final updatedAssets = Map<String, FolioManuscriptAsset>.from(_assets);
    final existingImageIds = updatedAssets.values
        .map((a) => a.imageId)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();

    for (final img in folioImages) {
      final String imgId = (img['id'] ?? '').toString();
      final bool isGeneratedTemplate =
          img['isGenerated'] == true || img['type'] == 'template';
      if (isGeneratedTemplate) continue;
      if (imgId.isNotEmpty && existingImageIds.contains(imgId)) continue;

      final String url =
          (img['fileUrl'] ?? img['gridUrl'] ?? img['imageUrl'] ?? '').toString();
      if (url.isEmpty) continue;

      final String nextKey = _allocateNextAssetKey(updatedAssets);
      updatedAssets[nextKey] = FolioManuscriptAsset(
        key: nextKey,
        url: url,
        gridUrl: img['gridUrl']?.toString(),
        listUrl: img['listUrl']?.toString(),
        imageId: imgId.isNotEmpty ? imgId : null,
        shortCode: img['shortCode']?.toString(),
        width: (img['width'] as num?)?.toInt(),
        height: (img['height'] as num?)?.toInt(),
        aspectRatio: (img['aspectRatio'] as num?)?.toDouble(),
        caption: (img['title'] ?? img['fileName'])?.toString(),
      );
      if (imgId.isNotEmpty) existingImageIds.add(imgId);
    }

    _assets = updatedAssets;
  }

  String _allocateNextAssetKey(Map<String, FolioManuscriptAsset> pool) {
    int index = 1;
    while (true) {
      final candidate = 'img${index.toString().padLeft(2, '0')}';
      if (!pool.containsKey(candidate)) return candidate;
      index++;
    }
  }

  String _readLiveMarkdown() {
    final domValue = getTextareaValueById(_textareaId);
    if (domValue != null) {
      _rawMarkdown = domValue;
    }
    return _rawMarkdown;
  }

  FolioManuscript _buildCurrentManuscriptModel() {
    final text = _readLiveMarkdown();
    return FolioManuscript(
      rawMarkdown: text,
      assets: _assets,
      templateId: _templateId,
      targetMaxPages: _targetMaxPages,
      showRunningHeaders: _showRunningHeaders,
      recycledManuscriptImageIds: _recycledImageIds,
    );
  }

  /// Flat-text input handler: updates in-memory string with ZERO compilation,
  /// ZERO layout reflow, and ZERO Jaspr virtual-DOM re-renders during typing.
  void _onMarkdownInput(String value) {
    _rawMarkdown = value;
    _diffPreview = null;
    if (kIsWeb) {
      dimManuscriptPageBreakBackdrop(_backdropId);
    }
    if (!_hasUnsavedChanges) {
      _hasUnsavedChanges = true;
      if (mounted) {
        setState(() {});
      }
    }
  }

  /// Runs pure-Dart compilation (`includeHtml: false`) on demand (Preview / Render only).
  ManuscriptReconcileResult _computeOnDemandDiff() {
    final manuscript = _buildCurrentManuscriptModel();
    final existingPages = _resolveExistingPages();

    if (manuscript.rawMarkdown.trim().isEmpty) {
      const emptyDl = PageDisplayList(
        fanzineId: '',
        pages: [],
      );
      final emptyResult = ManuscriptReconcileResult(
        pages: existingPages,
        manuscript: manuscript,
        displayList: emptyDl,
        totalSheets: 0,
        dirtySheetsRendered: 0,
        cleanSheetsSkipped: 0,
        dirtySheetIndices: const [],
      );
      _diffPreview = emptyResult;
      _totalGridLines = 0;
      return emptyResult;
    }

    final preview = PublisherCompiler.previewManuscriptDiff(
      fanzineId: component.fanzineId,
      manuscript: manuscript,
      existingPages: existingPages,
      commentMetadata: _commentMetadata,
    );
    _diffPreview = preview;
    _totalGridLines = measureDisplayListGridLines(preview.displayList);
    return preview;
  }

  Future<void> _ensureCommentMetadataHydrated(String markdown) async {
    final ids = CommentMarkupParser.extractReferencedCommentIds(markdown);
    final missing = ids.where((id) => !_commentMetadata.containsKey(id)).toList();
    if (missing.isEmpty) return;
    _commentMetadata = await PublisherCompiler.fetchCommentMetadataMap(
      missing,
      preloaded: _commentMetadata,
    );
  }

  /// Compiles on demand (or reuses cached sheets when stepping pages) and pushes
  /// ONLY the single active sheet to Column 2 for live in-memory canvas preview.
  Future<void> _previewSheet({
    int? overrideSheetIndex,
    bool reuseCachedDisplayList = false,
  }) async {
    final text = _readLiveMarkdown();
    if (text.trim().isEmpty) {
      setState(() {
        _statusMessage = 'Type or paste manuscript text first to preview a page.';
        _isError = true;
      });
      _resetStatusTimer();
      return;
    }

    if (!reuseCachedDisplayList) {
      await _ensureCommentMetadataHydrated(text);
      if (!mounted) return;
    }

    final ManuscriptReconcileResult diff =
        (reuseCachedDisplayList && _diffPreview != null)
            ? _diffPreview!
            : _computeOnDemandDiff();

    final sheets = diff.displayList.pages;
    if (sheets.isEmpty) {
      setState(() {
        _statusMessage = 'No printable pages found in manuscript.';
        _isError = true;
      });
      _resetStatusTimer();
      return;
    }

    final mapped = diff.manuscript.expandAssetTagsWithOffsetMap(
      diff.manuscript.rawMarkdown,
    );
    final List<int> rawBreakOffsets = [];
    for (int s = 1; s < sheets.length; s++) {
      final expStart =
          (sheets[s].metadata['sourceStartOffset'] as num?)?.toInt();
      if (expStart != null) {
        rawBreakOffsets.add(mapped.toRawOffset(expStart));
      }
    }

    int targetSheetIdx;
    if (overrideSheetIndex != null) {
      targetSheetIdx = overrideSheetIndex.clamp(0, sheets.length - 1);
    } else {
      final int cursorOffset = getTextareaSelectionStart(_textareaId);
      if (cursorOffset > 0 && rawBreakOffsets.isNotEmpty) {
        int resolved = 0;
        for (int s = 0; s < rawBreakOffsets.length; s++) {
          if (cursorOffset >= rawBreakOffsets[s]) {
            resolved = s + 1;
          } else {
            break;
          }
        }
        targetSheetIdx = resolved.clamp(0, sheets.length - 1);
      } else if (_activePreviewSheetIndex != null) {
        targetSheetIdx = _activePreviewSheetIndex!.clamp(0, sheets.length - 1);
      } else if (component.focusedSheetIndex != null) {
        targetSheetIdx =
            component.focusedSheetIndex!.clamp(0, sheets.length - 1);
      } else {
        targetSheetIdx = 0;
      }
    }

    final int? targetPageIdx =
        (targetSheetIdx >= 0 && targetSheetIdx < component.pageIndices.length)
            ? component.pageIndices[targetSheetIdx]
            : null;

    _previewRevision++;

    final previewObj = ActiveManuscriptPreview(
      sourceFolioId: component.fanzineId,
      folioTitle: component.folioTitle,
      sheet: sheets[targetSheetIdx],
      sheetIndex: targetSheetIdx,
      totalSheets: sheets.length,
      targetPageIndex: targetPageIdx,
      renderRevision: _previewRevision,
      onPrevSheet: targetSheetIdx > 0
          ? () => _previewSheet(
                overrideSheetIndex: targetSheetIdx - 1,
                reuseCachedDisplayList: true,
              )
          : null,
      onNextSheet: targetSheetIdx < sheets.length - 1
          ? () => _previewSheet(
                overrideSheetIndex: targetSheetIdx + 1,
                reuseCachedDisplayList: true,
              )
          : null,
    );

    // Sync alternating page background bands & stepped dashed break lines behind the textarea
    if (kIsWeb) {
      Future.delayed(const Duration(milliseconds: 16), () {
        if (mounted) {
          renderManuscriptPageBreakBackdrop(
            _textareaId,
            _backdropId,
            rawBreakOffsets,
          );
        }
      });
    }

    if (component.onPreviewSheet != null) {
      component.onPreviewSheet!(previewObj);
      setState(() {
        _localInlinePreview = null;
        _statusMessage =
            'Previewing page ${targetSheetIdx + 1} of ${sheets.length} in Column 2 (in-memory, no WebPs created).';
        _isError = false;
      });
    } else {
      setState(() {
        _localInlinePreview = previewObj;
        _statusMessage =
            'Previewing page ${targetSheetIdx + 1} of ${sheets.length} (in-memory).';
        _isError = false;
      });
    }
    _resetStatusTimer();
  }

  void _stopPreview() {
    if (kIsWeb) {
      clearManuscriptPageBreakBackdrop(_backdropId);
    }
    if (component.onClearPreview != null) {
      component.onClearPreview!();
    }
    if (_localInlinePreview != null) {
      setState(() => _localInlinePreview = null);
    }
  }

  void _resetStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _statusMessage = '';
        });
      }
    });
  }

  void _insertSnippet(
    String snippet, {
    String? wrapPrefix,
    String? wrapSuffix,
    bool ensureNewlineBefore = false,
  }) {
    final next = insertTextAtCursor(
      _textareaId,
      _readLiveMarkdown(),
      snippet,
      wrapPrefix: wrapPrefix,
      wrapSuffix: wrapSuffix,
      ensureNewlineBefore: ensureNewlineBefore,
    );
    _rawMarkdown = next;
    _diffPreview = null;
    if (!_hasUnsavedChanges) {
      setState(() => _hasUnsavedChanges = true);
    }
  }

  void _insertAssetTag(String key) {
    _insertSnippet('\n{{$key}}\n');
  }

  void _insertTemplateAssetTag(String key, int templateNum) {
    final asset = _assets[key];
    final defaultCaption = (asset?.caption != null &&
            asset!.caption!.trim().isNotEmpty)
        ? asset.caption!.trim()
        : 'Caption text';
    _insertSnippet('\n{{$templateNum|$key|$defaultCaption}}\n');
  }

  /// Adds an existing gallery image from `_userImages` into the Folio's shared
  /// manuscript asset pool (`manuscript.assets`) and links it to the Folio.
  Future<void> _addGalleryImageToAssetPool(Map<String, dynamic> img) async {
    final String imgId = (img['id'] ?? '').toString();
    final String url =
        (img['fileUrl'] ?? img['gridUrl'] ?? img['imageUrl'] ?? '').toString();
    if (url.isEmpty) return;

    for (final entry in _assets.entries) {
      if ((imgId.isNotEmpty && entry.value.imageId == imgId) ||
          entry.value.url == url) {
        _insertAssetTag(entry.key);
        setState(() => _showGalleryLibraryPicker = false);
        return;
      }
    }

    final String nextKey = _allocateNextAssetKey(_assets);
    final newAsset = FolioManuscriptAsset(
      key: nextKey,
      url: url,
      gridUrl: img['gridUrl']?.toString(),
      listUrl: img['listUrl']?.toString(),
      imageId: imgId.isNotEmpty ? imgId : null,
      shortCode: img['shortCode']?.toString(),
      width: (img['width'] as num?)?.toInt(),
      height: (img['height'] as num?)?.toInt(),
      aspectRatio: (img['aspectRatio'] as num?)?.toDouble(),
      caption: (img['title'] ?? img['fileName'])?.toString(),
    );

    setState(() {
      _assets = {..._assets, nextKey: newAsset};
      _showGalleryLibraryPicker = false;
      _diffPreview = null;
      _hasUnsavedChanges = true;
      _statusMessage = 'Added {{$nextKey}} to Folio asset pool.';
      _isError = false;
    });
    _resetStatusTimer();

    if (kIsWeb &&
        imgId.isNotEmpty &&
        !UnsavedFanzineRegistry.fanzines.containsKey(component.fanzineId)) {
      await fsUpdateDoc(
        'images/$imgId',
        jsonEncode({
          'usedInFanzines': WebFieldValue.arrayUnion([component.fanzineId]),
        }),
      ).catchError((_) {});
    }
  }

  /// Uploads a brand-new photo directly into the Folio's shared manuscript asset pool (`imgXX`).
  void _triggerUploadAssetToPool() {
    if (_isUploadingAsset || _isRenderingPages) return;

    triggerFilePicker(
      _uploadPickerId,
      (base64, fileName, objectUrl) async {
      if (!mounted) return;
      setState(() {
        _isUploadingAsset = true;
        _statusMessage = 'Uploading image to Folio asset pool...';
        _isError = false;
      });

      try {
        final dims = await getImageDimensions(objectUrl);
        final int width = dims['width'] ?? 0;
        final int height = dims['height'] ?? 0;
        final double ratio =
            (width > 0 && height > 0) ? width / height : 0.625;
        final uid = getCurrentUserId();
        if (uid == null) throw Exception('Session authentication required.');

        final int nowMs = DateTime.now().millisecondsSinceEpoch;
        final String resolvedMime = ImageUploadValidator.resolveMimeType(fileName: fileName);
        final String uploadMime = resolvedMime.isNotEmpty ? resolvedMime : 'image/jpeg';
        final String path =
            'uploads/$uid/folio_assets/${component.fanzineId}/${nowMs}_$fileName';
        final bytes = base64Decode(base64);
        final downloadUrl = await stUpload(path, bytes, uploadMime);
        final String imageId = 'img_$nowMs';

        final String? email = createAuthRepository().currentUser?.email;
        final bool useVanity =
            email != null && email.trim().toLowerCase() == 'kevin@712liberty.com';
        final String shortCode = await WebShortcodeService.reserveUniqueCode(
              isVanity: useVanity,
            ) ??
            imageId.substring(imageId.length - 7).toUpperCase();

        final imgData = {
          'uid': uid,
          'uploaderId': uid,
          'fileUrl': downloadUrl,
          'fileName': fileName,
          'title': fileName,
          'status': 'draft',
          'tags': {},
          'indicia': '',
          'creators': [],
          'timestamp': WebFieldValue.serverTimestamp(),
          'shortCode': shortCode,
          'originShortCode': shortCode,
          'originFolioId': component.fanzineId,
          'storagePath': path,
          'folioContext': component.fanzineId,
          'usedInFanzines': [component.fanzineId],
          'width': width,
          'height': height,
          'aspectRatio': ratio,
          'is5x8': false,
        };

        await fsSetDoc('images/$imageId', jsonEncode(imgData), true);
        await WebShortcodeService.registerShortcode(
          displayCode: shortCode,
          contentType: 'image',
          contentId: imageId,
        );

        final String nextKey = _allocateNextAssetKey(_assets);
        final newAsset = FolioManuscriptAsset(
          key: nextKey,
          url: downloadUrl,
          imageId: imageId,
          shortCode: shortCode,
          width: width > 0 ? width : null,
          height: height > 0 ? height : null,
          aspectRatio: ratio,
          caption: fileName,
        );

        if (mounted) {
          setState(() {
            _assets = {..._assets, nextKey: newAsset};
            _isUploadingAsset = false;
            _diffPreview = null;
            _hasUnsavedChanges = true;
            _statusMessage = 'Uploaded and mapped as {{$nextKey}}!';
            _isError = false;
          });
          _resetStatusTimer();
        }
      } catch (e) {
        print('[MANUSCRIPT ASSET UPLOAD ERROR] $e');
        if (mounted) {
          setState(() {
            _isUploadingAsset = false;
            _statusMessage = 'Upload failed: $e';
            _isError = true;
          });
        }
      }
      },
      onError: (err) {
        if (mounted) {
          setState(() {
            _statusMessage = err;
            _isError = true;
          });
          _resetStatusTimer();
        }
      },
    );
  }

  List<String> _extractManualEntities(String text) {
    final regex = RegExp(r'\[\[(.*?)\]\]');
    final matches = regex.allMatches(text);
    final Set<String> manualEntities = {};
    for (final m in matches) {
      final content = m.group(1) ?? '';
      final parts = content.split('|');
      if (parts.isNotEmpty) {
        final name = parts[0].trim();
        if (name.isNotEmpty && !name.toLowerCase().startsWith('img')) {
          manualEntities.add(name);
        }
      }
    }
    return manualEntities.toList();
  }

  /// Action 1: `Save Draft`
  /// Saves `rawMarkdown` and `assets` immediately to Firestore (`fanzines/{fanzineId}/manuscript/main`)
  /// in < 200 ms without compiling or rasterizing WebP plates.
  Future<void> _saveDraft() async {
    if (component.fanzineId.isEmpty || _isSavingDraft || _isRenderingPages) {
      return;
    }

    // Read live textarea text BEFORE calling setState so DOM changes are captured verbatim
    final manuscript = _buildCurrentManuscriptModel();

    setState(() {
      _isSavingDraft = true;
      _statusMessage = 'Saving manuscript draft...';
      _isError = false;
    });

    try {
      await PublisherCompiler.saveManuscriptDraft(
        fanzineId: component.fanzineId,
        manuscript: manuscript,
      );

      final entities = _extractManualEntities(manuscript.rawMarkdown);
      if (entities.isNotEmpty &&
          !UnsavedFanzineRegistry.fanzines.containsKey(component.fanzineId)) {
        await fsUpdateDoc(
          'fanzines/${component.fanzineId}',
          jsonEncode({
            'draftEntities': WebFieldValue.arrayUnion(entities),
          }),
        ).catchError((_) {});
      }

      if (mounted) {
        final bool shouldRefreshPreview = _isPreviewActiveForThisFolio;
        final int? currentPreviewIdx = _activePreviewSheetIndex;
        setState(() {
          _isSavingDraft = false;
          _hasUnsavedChanges = false;
          _statusMessage = 'Draft saved (text only, no WebPs rendered).';
          _isError = false;
        });
        _resetStatusTimer();
        if (shouldRefreshPreview) {
          _previewSheet(overrideSheetIndex: currentPreviewIdx);
        }
      }
    } catch (e) {
      print('[MANUSCRIPT EDITOR ERROR] Save Draft failed: $e');
      if (mounted) {
        setState(() {
          _isSavingDraft = false;
          _statusMessage = 'Draft save failed: $e';
          _isError = true;
        });
      }
    }
  }

  /// Action 3: `Render Pages`
  /// Runs `PublisherCompiler.reconcileAndPublishManuscript(...)` with a live progress bar
  /// to bake updated WebP plates into Storage & Firestore.
  Future<void> _renderAndPublishManuscript() async {
    if (component.fanzineId.isEmpty || _isSavingDraft || _isRenderingPages) {
      return;
    }
    if (getCurrentUserId() != null && !isCurrentUserEmailVerified()) {
      setState(() => _needsEmailVerification = true);
      return;
    }
    setState(() => _needsEmailVerification = false);
    final text = _readLiveMarkdown();
    if (text.trim().isEmpty) {
      setState(() {
        _statusMessage = 'Enter manuscript markdown text before rendering pages.';
        _isError = true;
      });
      _resetStatusTimer();
      return;
    }

    await _ensureCommentMetadataHydrated(text);
    if (!mounted) return;

    final diff = _computeOnDemandDiff();
    final manuscript = _buildCurrentManuscriptModel();
    final existingPages = _resolveExistingPages();

    setState(() {
      _isRenderingPages = true;
      _isError = false;
      _renderProgress = ManuscriptRenderProgress(
        totalSheets: diff.totalSheets,
        dirtySheetsTotal: diff.dirtySheetsRendered,
        dirtySheetsCompleted: 0,
        statusMessage: 'Preparing smart-diff compilation...',
      );
      _statusMessage = 'Preparing smart-diff compilation...';
    });

    try {
      final result = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: component.fanzineId,
        manuscript: manuscript,
        currentPages: existingPages.isNotEmpty ? existingPages : null,
        commentMetadata: _commentMetadata,
        onProgress: (progress) {
          if (mounted) {
            setState(() {
              _renderProgress = progress;
              _statusMessage = progress.statusMessage;
            });
          }
        },
      );

      final entities = _extractManualEntities(manuscript.rawMarkdown);
      if (entities.isNotEmpty &&
          !UnsavedFanzineRegistry.fanzines.containsKey(component.fanzineId)) {
        await fsUpdateDoc(
          'fanzines/${component.fanzineId}',
          jsonEncode({
            'draftEntities': WebFieldValue.arrayUnion(entities),
          }),
        ).catchError((_) {});
      }

      if (!mounted) return;
      _commentMetadata = await PublisherCompiler.fetchCommentMetadataMap(
        CommentMarkupParser.extractReferencedCommentIds(manuscript.rawMarkdown),
      );
      _recycledImageIds =
          List<String>.from(result.manuscript.recycledManuscriptImageIds);
      _diffPreview = PublisherCompiler.previewManuscriptDiff(
        fanzineId: component.fanzineId,
        manuscript: result.manuscript,
        existingPages: result.pages,
        commentMetadata: _commentMetadata,
      );
      _totalGridLines = measureDisplayListGridLines(result.displayList);
      _stopPreview();

      setState(() {
        _isRenderingPages = false;
        _hasUnsavedChanges = false;
        _renderProgress = null;
        _isError = false;
        _statusMessage = result.dirtySheetsRendered == 0
            ? 'All ${result.totalSheets} pages already up to date (0 re-rendered).'
            : 'Rendered ${result.totalSheets} manuscript ${result.totalSheets == 1 ? "page" : "pages"} (${result.dirtySheetsRendered} updated, ${result.cleanSheetsSkipped} unchanged skipped)!';
      });
      _resetStatusTimer();
      component.onManuscriptPublished?.call();
    } catch (e) {
      print('[MANUSCRIPT EDITOR ERROR] Reconcile & Publish failed: $e');
      if (mounted) {
        setState(() {
          _isRenderingPages = false;
          _renderProgress = null;
          _statusMessage = 'Render failed: $e';
          _isError = true;
        });
      }
    }
  }

  /// Secondary action: detaches the focused page (`flowSource: 'standalone'`)
  /// so a curator can break a single page out of the continuous manuscript flow.
  Future<void> _detachFocusedPageAsStandalone() async {
    if (_isDetachingPage || _isRenderingPages || _isSavingDraft) return;
    final existingPages = _resolveExistingPages();
    FanzinePage? targetPage;

    if (component.focusedPageId != null &&
        component.focusedPageId!.isNotEmpty) {
      for (final p in existingPages) {
        if (p.id == component.focusedPageId) {
          targetPage = p;
          break;
        }
      }
    }
    if (targetPage == null &&
        component.focusedImageId != null &&
        component.focusedImageId!.isNotEmpty) {
      for (final p in existingPages) {
        if (p.imageId == component.focusedImageId) {
          targetPage = p;
          break;
        }
      }
    }

    if (targetPage == null) {
      component.onDetachFocusedPage?.call();
      return;
    }

    setState(() {
      _isDetachingPage = true;
      _statusMessage =
          'Detaching Page ${targetPage!.pageNumber} as standalone page...';
      _isError = false;
    });

    try {
      if (UnsavedFanzineRegistry.fanzines.containsKey(component.fanzineId)) {
        final pages = List<FanzinePage>.from(
          UnsavedFanzineRegistry.pages[component.fanzineId] ?? const [],
        );
        final idx = pages.indexWhere((p) => p.id == targetPage!.id);
        if (idx != -1) {
          pages[idx] = pages[idx].copyWith(
            flowSource: 'standalone',
            clearSheetHash: true,
            clearManuscriptSheetIndex: true,
          );
          UnsavedFanzineRegistry.pages[component.fanzineId] = pages;
          UnsavedFanzineRegistry.getOrCreatePagesController(
            component.fanzineId,
          ).add(pages);
        }
      } else {
        await fsUpdateDoc(
          'fanzines/${component.fanzineId}/pages/${targetPage.id}',
          jsonEncode({
            'flowSource': 'standalone',
            'sheetHash': null,
            'manuscriptSheetIndex': null,
          }),
        );
      }

      if (!mounted) return;
      _diffPreview = null;
      setState(() {
        _isDetachingPage = false;
        _statusMessage =
            'Page ${targetPage!.pageNumber} detached as a standalone page.';
        _isError = false;
      });
      component.onDetachFocusedPage?.call();
    } catch (e) {
      print('[MANUSCRIPT EDITOR ERROR] Detach standalone failed: $e');
      if (mounted) {
        setState(() {
          _isDetachingPage = false;
          _statusMessage = 'Failed to detach page: $e';
          _isError = true;
        });
      }
    }
  }

  @override
  Component build(BuildContext context) {
    if (_loading) {
      return div(
        [
          div([],
              classes: 'skeleton-line shimmer-bg',
              attributes: const {
                'style': 'height: 14px; border-radius: 4px; width: 100%;'
              }),
          div([],
              classes: 'skeleton-line medium shimmer-bg',
              attributes: const {
                'style': 'height: 14px; border-radius: 4px; width: 85%;'
              }),
          div([],
              classes: 'skeleton-line shimmer-bg',
              attributes: const {
                'style': 'height: 14px; border-radius: 4px; width: 70%;'
              }),
        ],
        classes: 'flex-col gap-2 py-4',
        attributes: const {
          'style':
              'display: flex; flex-direction: column; gap: 8px; width: 100%;'
        },
      );
    }

    final existingPages = _resolveExistingPages();
    final int existingMsSlotCount =
        existingPages.where((p) => p.isManuscriptPage).length;

    final int? computedTotalSheets = _diffPreview?.totalSheets;
    final int? computedDirtyCount = _diffPreview?.dirtySheetsRendered;
    final int excessRemovedCount = computedTotalSheets != null
        ? math.max(0, existingMsSlotCount - computedTotalSheets)
        : 0;

    final bool isBusy = _isSavingDraft ||
        _isRenderingPages ||
        _isUploadingAsset ||
        _isDetachingPage;

    final String renderBtnLabel;
    if (_isRenderingPages) {
      renderBtnLabel = 'Rendering...';
    } else if (computedTotalSheets != null && computedDirtyCount != null) {
      if (existingMsSlotCount == 0 && computedTotalSheets > 0) {
        renderBtnLabel =
            'Render All $computedTotalSheets ${computedTotalSheets == 1 ? "Page" : "Pages"}';
      } else if (computedDirtyCount == 0 && excessRemovedCount > 0) {
        renderBtnLabel =
            'Sync Pages (-$excessRemovedCount ${excessRemovedCount == 1 ? "Page" : "Pages"})';
      } else {
        renderBtnLabel = 'Render Pages ($computedDirtyCount)';
      }
    } else {
      renderBtnLabel = 'Render Pages';
    }

    final bool previewActive = _isPreviewActiveForThisFolio;
    final String headerTitle = (component.folioTitle != null &&
            component.folioTitle!.trim().isNotEmpty)
        ? 'FOLIO MANUSCRIPT · ${component.folioTitle!.trim().toUpperCase()}'
        : 'FOLIO MANUSCRIPT (FLAT TEXT)';

    return div(
      [
        // Header Bar
        div(
          [
            div(
              [
                span(
                  [Component.text('auto_stories')],
                  classes: 'material-symbols-outlined',
                  attributes: const {
                    'style':
                        'font-size: 16px; color: #6750A4; margin-right: 6px; vertical-align: middle;'
                  },
                ),
                span(
                  [Component.text(headerTitle)],
                  attributes: const {
                    'style':
                        'font-size: 11px; font-weight: 800; color: #312e81; letter-spacing: 0.5px; text-transform: uppercase;'
                  },
                ),
                if (_hasUnsavedChanges)
                  span(
                    [Component.text('unsaved')],
                    attributes: const {
                      'style':
                          'margin-left: 8px; font-size: 9px; font-weight: 700; color: #b45309; background: #fef3c7; border: 1px solid #fde68a; border-radius: 10px; padding: 1px 6px; text-transform: uppercase;'
                    },
                  ),
              ],
              attributes: const {
                'style': 'display: inline-flex; align-items: center; flex-wrap: wrap;'
              },
            ),
            div(
              [
                if (component.onClose != null)
                  button(
                    [
                      span(
                        [Component.text('close')],
                        classes: 'material-symbols-outlined',
                        attributes: const {'style': 'font-size: 15px;'},
                      ),
                    ],
                    attributes: const {
                      'type': 'button',
                      'title': 'Close Manuscript Editor',
                      'style':
                          'border: none; background: transparent; color: #64748b; cursor: pointer; padding: 2px 4px; margin-left: 6px; display: inline-flex; align-items: center;'
                    },
                    events: {'click': (e) => component.onClose?.call()},
                  ),
              ],
              attributes: const {
                'style': 'display: inline-flex; align-items: center;'
              },
            ),
          ],
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; margin-bottom: 8px; width: 100%; flex-wrap: wrap; gap: 4px;'
          },
        ),

        // Optional Sheet Banner when a specific page is focused in Columns 1/2
        if (component.focusedSheetIndex != null ||
            component.focusedPageNumber != null)
          _buildManuscriptPageBanner(
            totalSheets: computedTotalSheets ?? existingMsSlotCount,
            existingMsSlotCount: existingMsSlotCount,
            isBusy: isBusy,
          ),

        // 1. Formatting & Tag Toolbar
        _buildFormattingToolbar(isBusy: isBusy),

        // 2. Native Flat-Text Scrollable Textarea layered over GPU-scrolled Page-Break Backdrop
        div(
          classes: 'border border-gray-300 rounded-md',
          attributes: {
            'style': component.isColumnLayout
                ? 'position: relative; width: 100%; height: 52vh; min-height: 280px; max-height: 75vh; resize: vertical; overflow: hidden; background: #ffffff; box-sizing: border-box;'
                : 'position: relative; width: 100%; height: 320px; min-height: 220px; max-height: 65vh; resize: vertical; overflow: hidden; background: #ffffff; box-sizing: border-box;',
          },
          [
            // Layer 1: Alternating white / light-grey page bands + stepped dashed split lines (updated only on Preview)
            div(
              id: _backdropId,
              attributes: const {
                'aria-hidden': 'true',
                'style':
                    'position: absolute; top: 0; left: 0; right: 0; bottom: 0; overflow: hidden; pointer-events: none; z-index: 1; transition: opacity 0.12s ease;'
              },
              [],
            ),
            // Layer 2: Native transparent flat-text textarea (0ms keystroke latency)
            textarea(
              id: _textareaId,
              onInput: (value) => _onMarkdownInput(value),
              attributes: {
                'placeholder':
                    'Write or paste your flat-text Folio manuscript here.\n\nUse # H1, ## H2, ---, {{COLUMN_BREAK}}, {{PAGE_BREAK}}, [[Wiki-Links]], and {{img01}}.\n\nClick "Preview This Page" to check pagination and see a live 1-page preview, or "Render Pages" when ready to generate WebP plates.',
                'spellcheck': 'true',
                'style': component.isColumnLayout
                    ? 'position: relative; z-index: 2; width: 100%; height: 100%; resize: none; overflow-y: auto; border: none; padding: 12px; margin: 0; box-sizing: border-box; font-family: Courier, monospace; font-size: 13px; line-height: 1.5; background: transparent; color: #111827; outline: none; display: block;'
                    : 'position: relative; z-index: 2; width: 100%; height: 100%; resize: none; overflow-y: auto; border: none; padding: 10px; margin: 0; box-sizing: border-box; font-family: Courier, monospace; font-size: 13px; line-height: 1.5; background: transparent; color: #111827; outline: none; display: block;',
              },
              [Component.text(_rawMarkdown)],
            ),
          ],
        ),

        // 3. On-Demand Pagination Summary (only shown after clicking Preview or Render)
        if (_diffPreview != null)
          _buildOnDemandPaginationSummary(
            totalSheets: _diffPreview!.totalSheets,
            dirtyCount: _diffPreview!.dirtySheetsRendered,
            excessRemovedCount: excessRemovedCount,
          ),

        // Fallback inline 1-page preview if rendered standalone without FanzineLayout
        if (_localInlinePreview != null)
          div(
            attributes: const {
              'style':
                  'width: 100%; max-width: 420px; aspect-ratio: 5 / 8; margin: 12px auto 0 auto; border: 1px solid #c4b5fd; border-radius: 6px; overflow: hidden; box-shadow: 0 4px 12px rgba(0,0,0,0.08);'
            },
            [
              ManuscriptCanvasPreview(
                preview: _localInlinePreview!,
                canvasId: _localCanvasId,
                onClose: _stopPreview,
              ),
            ],
          ),

        // Live Render Progress Bar (when reconcileAndPublishManuscript is running)
        if (_isRenderingPages && _renderProgress != null)
          _buildRenderProgressBar(_renderProgress!),
        if (_needsEmailVerification)
          EmailVerificationNotice(
            actionLabel: 'compile and render pages',
            onVerified: () =>
                setState(() => _needsEmailVerification = false),
            onDismiss: () =>
                setState(() => _needsEmailVerification = false),
          ),

        // 4. Action Row: Save Draft | Preview This Page | Render Pages
        div(
          [
            div(
              [
                if (_statusMessage.isNotEmpty)
                  span(
                    [Component.text(_statusMessage)],
                    classes: _isError
                        ? 'text-xs text-red-500 font-bold'
                        : 'text-xs text-green-600 font-bold',
                    attributes: const {
                      'style': 'display: inline-block; max-width: 100%;'
                    },
                  ),
              ],
              attributes: const {'style': 'flex: 1; min-width: 120px;'},
            ),
            div(
              [
                button(
                  [
                    span(
                      [
                        Component.text(
                          _isSavingDraft ? 'progress_activity' : 'save',
                        )
                      ],
                      classes: 'material-symbols-outlined',
                      attributes: {
                        'style': _isSavingDraft
                            ? 'font-size: 14px; margin-right: 5px; animation: spin 1s linear infinite;'
                            : 'font-size: 14px; margin-right: 5px;'
                      },
                    ),
                    Component.text(_isSavingDraft ? 'Saving...' : 'Save Draft'),
                  ],
                  attributes: {
                    'type': 'button',
                    'title':
                        'Save flat text and assets to Firestore immediately without rendering WebPs',
                    'style':
                        'padding: 7px 14px; font-size: 11px; font-weight: 700; height: 32px; display: inline-flex; align-items: center; background-color: #ffffff; color: #334155; border: 1px solid #cbd5e1; border-radius: 50px; cursor: pointer;',
                    if (isBusy) 'disabled': 'true',
                  },
                  events: {
                    'click': (e) => _saveDraft(),
                  },
                ),
                button(
                  [
                    span(
                      [Component.text('preview')],
                      classes: 'material-symbols-outlined',
                      attributes: const {
                        'style': 'font-size: 14px; margin-right: 5px;'
                      },
                    ),
                    Component.text(
                      previewActive ? 'Update Preview' : 'Preview This Page',
                    ),
                  ],
                  attributes: {
                    'type': 'button',
                    'title':
                        'Check pagination and show a temporary in-memory live preview of only the active page in Column 2',
                    'style':
                        'padding: 7px 14px; font-size: 11px; font-weight: 700; height: 32px; display: inline-flex; align-items: center; background-color: ${previewActive ? "#312e81" : "#ede9fe"}; color: ${previewActive ? "#ffffff" : "#4c1d95"}; border: 1px solid #c4b5fd; border-radius: 50px; cursor: pointer;',
                    if (isBusy) 'disabled': 'true',
                  },
                  events: {
                    'click': (e) => _previewSheet(),
                  },
                ),
                if (previewActive) ...[
                  if (_diffPreview != null && _diffPreview!.totalSheets > 1) ...[
                    button(
                      [Component.text('‹')],
                      attributes: {
                        'type': 'button',
                        'title': 'Preview Previous Page',
                        'style':
                            'padding: 0 9px; font-size: 14px; font-weight: 700; height: 32px; display: inline-flex; align-items: center; background-color: #f8fafc; color: #334155; border: 1px solid #cbd5e1; border-radius: 50px; cursor: pointer;',
                        if ((_activePreviewSheetIndex ?? 0) <= 0)
                          'disabled': 'true',
                      },
                      events: {
                        'click': (e) {
                          final idx = _activePreviewSheetIndex ?? 0;
                          if (idx > 0) {
                            _previewSheet(
                              overrideSheetIndex: idx - 1,
                              reuseCachedDisplayList: true,
                            );
                          }
                        },
                      },
                    ),
                    span(
                      [
                        Component.text(
                          'Page ${(_activePreviewSheetIndex ?? 0) + 1} / ${_diffPreview!.totalSheets}',
                        )
                      ],
                      attributes: const {
                        'style':
                            'font-size: 10px; font-weight: 700; color: #475569; padding: 0 2px;'
                      },
                    ),
                    button(
                      [Component.text('›')],
                      attributes: {
                        'type': 'button',
                        'title': 'Preview Next Page',
                        'style':
                            'padding: 0 9px; font-size: 14px; font-weight: 700; height: 32px; display: inline-flex; align-items: center; background-color: #f8fafc; color: #334155; border: 1px solid #cbd5e1; border-radius: 50px; cursor: pointer;',
                        if ((_activePreviewSheetIndex ?? 0) >=
                            _diffPreview!.totalSheets - 1)
                          'disabled': 'true',
                      },
                      events: {
                        'click': (e) {
                          final idx = _activePreviewSheetIndex ?? 0;
                          if (idx < _diffPreview!.totalSheets - 1) {
                            _previewSheet(
                              overrideSheetIndex: idx + 1,
                              reuseCachedDisplayList: true,
                            );
                          }
                        },
                      },
                    ),
                  ],
                  button(
                    [Component.text('Stop Preview')],
                    attributes: const {
                      'type': 'button',
                      'title': 'Hide the live single-page preview in Column 2',
                      'style':
                          'padding: 6px 10px; font-size: 10px; font-weight: 700; height: 32px; display: inline-flex; align-items: center; background-color: #f8fafc; color: #475569; border: 1px solid #cbd5e1; border-radius: 50px; cursor: pointer;'
                    },
                    events: {
                      'click': (e) => _stopPreview(),
                    },
                  ),
                ],
                button(
                  [
                    span(
                      [
                        Component.text(
                          _isRenderingPages
                              ? 'progress_activity'
                              : 'auto_awesome_motion',
                        )
                      ],
                      classes: 'material-symbols-outlined',
                      attributes: {
                        'style': _isRenderingPages
                            ? 'font-size: 14px; margin-right: 5px; animation: spin 1s linear infinite;'
                            : 'font-size: 14px; margin-right: 5px;'
                      },
                    ),
                    Component.text(renderBtnLabel),
                  ],
                  attributes: {
                    'type': 'button',
                    'title':
                        'Compile manuscript and smart-diff render WebP plates for changed pages',
                    'style':
                        'padding: 7px 16px; font-size: 11px; font-weight: 700; height: 32px; display: inline-flex; align-items: center; background-color: #6750A4; color: #ffffff; border: none; border-radius: 50px; cursor: pointer;',
                    if (isBusy) 'disabled': 'true',
                  },
                  events: {
                    'click': (e) => _renderAndPublishManuscript(),
                  },
                ),
              ],
              attributes: const {
                'style':
                    'display: flex; flex-wrap: wrap; gap: 8px; align-items: center;'
              },
            ),
          ],
          attributes: const {
            'style':
                'display: flex; flex-direction: row; justify-content: space-between; align-items: center; margin-top: 12px; gap: 8px; flex-wrap: wrap;'
          },
        ),

        // 5. Lazy-Loaded Shared Folio Image Pool Drawer (collapsed by default)
        if (_showAssetPool) ...[
          div(
            [],
            attributes: const {
              'style':
                  'height: 1px; background-color: #e2e8f0; margin: 14px 0 10px 0;'
            },
          ),
          _buildSharedAssetPoolSection(isBusy),
        ],
      ],
      classes: 'flex-col text-left',
      attributes: const {
        'style': 'display: flex; flex-direction: column; width: 100%;'
      },
    );
  }

  Component _buildManuscriptPageBanner({
    required int totalSheets,
    required int existingMsSlotCount,
    required bool isBusy,
  }) {
    final int sheetNum = (component.focusedSheetIndex ?? 0) + 1;
    final int displayTotal =
        totalSheets > 0 ? totalSheets : math.max(1, existingMsSlotCount);
    final int? pageNum = component.focusedPageNumber;

    return div(
      [
        div(
          [
            span(
              [Component.text('menu_book')],
              classes: 'material-symbols-outlined',
              attributes: const {
                'style': 'font-size: 15px; color: #5b21b6; margin-right: 6px;'
              },
            ),
            span(
              [
                Component.text(
                  pageNum != null
                      ? 'Active Page: Page $pageNum (Sheet $sheetNum of $displayTotal)'
                      : 'Active Sheet: Sheet $sheetNum of $displayTotal',
                ),
              ],
              attributes: const {
                'style': 'font-size: 11px; font-weight: 700; color: #4c1d95;'
              },
            ),
          ],
          attributes: const {
            'style': 'display: inline-flex; align-items: center;'
          },
        ),
        if (component.focusedPageId != null ||
            component.focusedImageId != null ||
            component.onDetachFocusedPage != null)
          button(
            [
              span(
                [Component.text('call_split')],
                classes: 'material-symbols-outlined',
                attributes: const {
                  'style': 'font-size: 13px; margin-right: 4px;'
                },
              ),
              Component.text(
                _isDetachingPage
                    ? 'Detaching...'
                    : 'Detach as Standalone Page',
              ),
            ],
            attributes: {
              'type': 'button',
              'title':
                  'Break this single page out of the continuous manuscript flow into an isolated standalone page',
              'style':
                  'background-color: #ffffff; color: #6d28d9; border: 1px solid #c4b5fd; border-radius: 14px; padding: 3px 10px; font-size: 10px; font-weight: 700; cursor: pointer; display: inline-flex; align-items: center;',
              if (isBusy) 'disabled': 'true',
            },
            events: {
              'click': (e) => _detachFocusedPageAsStandalone(),
            },
          ),
      ],
      attributes: const {
        'style':
            'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px; padding: 7px 10px; margin-bottom: 8px; background-color: #f5f3ff; border: 1px solid #ddd6fe; border-radius: 6px; width: 100%; box-sizing: border-box;'
      },
    );
  }

  Component _buildFormattingToolbar({required bool isBusy}) {
    const chipStyle =
        'background-color: #f1f5f9; color: #334155; border: 1px solid #cbd5e1; border-radius: 14px; padding: 3px 9px; font-size: 10px; font-weight: 600; font-family: monospace; cursor: pointer; line-height: 1.4;';
    const accentChipStyle =
        'background-color: #ede9fe; color: #5b21b6; border: 1px solid #c4b5fd; border-radius: 14px; padding: 3px 9px; font-size: 10px; font-weight: 700; font-family: monospace; cursor: pointer; line-height: 1.4;';

    final sortedAssetKeys = _assets.keys.toList()..sort();
    final String firstAssetKey =
        sortedAssetKeys.isNotEmpty ? sortedAssetKeys.first : 'img01';

    return div(
      [
        button(
          [Component.text('# H1')],
          attributes: const {
            'type': 'button',
            'style': chipStyle,
            'title': 'Insert Heading 1'
          },
          events: {
            'click': (e) => _insertSnippet('# ', ensureNewlineBefore: true)
          },
        ),
        button(
          [Component.text('## H2')],
          attributes: const {
            'type': 'button',
            'style': chipStyle,
            'title': 'Insert Heading 2'
          },
          events: {
            'click': (e) => _insertSnippet('## ', ensureNewlineBefore: true)
          },
        ),
        button(
          [Component.text('---')],
          attributes: const {
            'type': 'button',
            'style': chipStyle,
            'title': 'Insert Horizontal Rule'
          },
          events: {'click': (e) => _insertSnippet('\n---\n')},
        ),
        button(
          [Component.text('{{COLUMN_BREAK}}')],
          attributes: const {
            'type': 'button',
            'style': chipStyle,
            'title': 'Advance layout cursor to next column'
          },
          events: {'click': (e) => _insertSnippet('\n{{COLUMN_BREAK}}\n')},
        ),
        button(
          [Component.text('{{PAGE_BREAK}}')],
          attributes: const {
            'type': 'button',
            'style': accentChipStyle,
            'title': 'Advance layout cursor to Column 0, Row 0 of the next page'
          },
          events: {'click': (e) => _insertSnippet('\n{{PAGE_BREAK}}\n')},
        ),
        button(
          [Component.text('[[Wiki-Link]]')],
          attributes: const {
            'type': 'button',
            'style': chipStyle,
            'title': 'Tag a Person or Place Wiki-Link'
          },
          events: {
            'click': (e) =>
                _insertSnippet('Name', wrapPrefix: '[[', wrapSuffix: ']]'),
          },
        ),
        button(
          [Component.text('{{$firstAssetKey}}')],
          attributes: {
            'type': 'button',
            'style': accentChipStyle,
            'title': 'Insert {{$firstAssetKey}} from Folio Image Pool'
          },
          events: {'click': (e) => _insertAssetTag(firstAssetKey)},
        ),
        button(
          [
            span(
              [Component.text('photo_library')],
              classes: 'material-symbols-outlined',
              attributes: const {
                'style': 'font-size: 12px; margin-right: 4px;'
              },
            ),
            Component.text(
              _showAssetPool
                  ? 'Hide Images (${_assets.length})'
                  : 'Images (${_assets.length})',
            ),
          ],
          attributes: {
            'type': 'button',
            'title': 'Toggle Folio Image Pool drawer',
            'style':
                'margin-left: auto; background-color: ${_showAssetPool ? "#e0e7ff" : "#ffffff"}; color: #334155; border: 1px solid #cbd5e1; border-radius: 14px; padding: 3px 10px; font-size: 10px; font-weight: 700; cursor: pointer; display: inline-flex; align-items: center;',
            if (isBusy) 'disabled': 'true',
          },
          events: {
            'click': (e) => _toggleAssetPoolDrawer(),
          },
        ),
      ],
      attributes: const {
        'style':
            'display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 8px; width: 100%; align-items: center;'
      },
    );
  }

  Component _buildOnDemandPaginationSummary({
    required int totalSheets,
    required int dirtyCount,
    required int excessRemovedCount,
  }) {
    final int targetMax = _targetMaxPages > 0 ? _targetMaxPages : 24;
    final int maxGridLines = targetMax * PublisherPageCapacity.kLinesPerPage;
    final bool exceedsTarget = totalSheets > targetMax;
    final double pct = maxGridLines > 0
        ? (_totalGridLines / maxGridLines * 100.0).clamp(0.0, 100.0)
        : 0.0;

    final String barColor = exceedsTarget
        ? '#d97706'
        : dirtyCount > 0
            ? '#6750A4'
            : '#16a34a';

    final List<int> dirtyPages1Based = (_diffPreview?.dirtySheetIndices ?? const [])
        .map((idx) => idx + 1)
        .toList();

    return div(
      [
        div(
          [
            span(
              [
                Component.text(
                  'Pages: ${_formatIntWithCommas(totalSheets)} / ${_formatIntWithCommas(targetMax)} · '
                  'Grid Lines: ${_formatIntWithCommas(_totalGridLines)} / ${_formatIntWithCommas(maxGridLines)} · '
                  'Dirty Pages: ${_formatIntWithCommas(dirtyCount)}',
                ),
              ],
              attributes: {
                'style':
                    'font-size: 11px; font-weight: 700; color: ${exceedsTarget ? "#b45309" : "#334155"};'
              },
            ),
            if (exceedsTarget)
              span(
                [
                  Component.text(
                    'Exceeds $targetMax-page target (+${totalSheets - targetMax})',
                  ),
                ],
                attributes: const {
                  'style':
                      'font-size: 10px; font-weight: 700; color: #92400e; background-color: #fef3c7; border: 1px solid #fde68a; border-radius: 10px; padding: 1px 8px;'
                },
              )
            else if (dirtyPages1Based.isNotEmpty)
              span(
                [
                  Component.text(
                    dirtyPages1Based.length <= 6
                        ? 'Changed sheets: #${dirtyPages1Based.join(", #")}'
                        : '${dirtyPages1Based.length} sheets changed since last render',
                  ),
                ],
                attributes: const {
                  'style': 'font-size: 10px; font-weight: 600; color: #6750A4;'
                },
              )
            else if (totalSheets > 0 && excessRemovedCount == 0)
              span(
                [Component.text('All sheets up to date (0 renders needed)')],
                attributes: const {
                  'style': 'font-size: 10px; font-weight: 600; color: #16a34a;'
                },
              ),
          ],
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 6px; margin-bottom: 5px;'
          },
        ),
        div(
          [
            div(
              [],
              attributes: {
                'style':
                    'height: 100%; width: ${pct.toStringAsFixed(1)}%; background-color: $barColor; border-radius: 3px;'
              },
            ),
          ],
          attributes: const {
            'style':
                'width: 100%; height: 5px; background-color: #e2e8f0; border-radius: 3px; overflow: hidden;'
          },
        ),
      ],
      attributes: const {
        'style':
            'display: flex; flex-direction: column; width: 100%; margin-top: 10px; padding: 8px 10px; background-color: #f8fafc; border: 1px solid #e2e8f0; border-radius: 6px; box-sizing: border-box;'
      },
    );
  }

  Component _buildRenderProgressBar(ManuscriptRenderProgress progress) {
    final double pct = (progress.fraction * 100.0).clamp(5.0, 100.0);
    return div(
      [
        div(
          [
            span(
              [Component.text(progress.statusMessage)],
              attributes: const {
                'style': 'font-size: 11px; font-weight: 700; color: #4c1d95;'
              },
            ),
            span(
              [
                Component.text(
                  '${progress.dirtySheetsCompleted} / ${progress.dirtySheetsTotal}',
                ),
              ],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 700; color: #6d28d9; font-family: monospace;'
              },
            ),
          ],
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; margin-bottom: 4px;'
          },
        ),
        div(
          [
            div(
              [],
              attributes: {
                'style':
                    'height: 100%; width: ${pct.toStringAsFixed(1)}%; background-color: #6750A4; border-radius: 3px; transition: width 0.15s ease;'
              },
            ),
          ],
          attributes: const {
            'style':
                'width: 100%; height: 6px; background-color: #ddd6fe; border-radius: 3px; overflow: hidden;'
          },
        ),
      ],
      attributes: const {
        'style':
            'display: flex; flex-direction: column; width: 100%; margin-top: 8px; padding: 8px 10px; background-color: #f5f3ff; border: 1px solid #c4b5fd; border-radius: 6px; box-sizing: border-box;'
      },
    );
  }

  Component _buildSharedAssetPoolSection(bool isBusy) {
    final sortedEntries = _assets.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final String minTileWidth = component.isColumnLayout ? '78px' : '68px';

    final pooledImageIds = _assets.values
        .map((a) => a.imageId)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    final pooledUrls = _assets.values.map((a) => a.url).toSet();

    final availableLibraryImages = _userImages.where((img) {
      final bool isGeneratedTemplate =
          img['isGenerated'] == true || img['type'] == 'template';
      if (isGeneratedTemplate) return false;
      final String id = (img['id'] ?? '').toString();
      final String url =
          (img['fileUrl'] ?? img['gridUrl'] ?? img['imageUrl'] ?? '').toString();
      if (url.isEmpty) return false;
      if (id.isNotEmpty && pooledImageIds.contains(id)) return false;
      if (pooledUrls.contains(url)) return false;
      return true;
    }).toList();

    return div(
      [
        div(
          [
            span(
              [
                Component.text(
                  'FOLIO IMAGE POOL (${sortedEntries.length})',
                ),
              ],
              attributes: const {
                'style':
                    'font-size: 10px; font-weight: 800; color: #64748b; letter-spacing: 0.5px;'
              },
            ),
            div(
              [
                button(
                  [
                    span(
                      [
                        Component.text(
                          _isUploadingAsset ? 'progress_activity' : 'upload',
                        )
                      ],
                      classes: 'material-symbols-outlined',
                      attributes: {
                        'style': _isUploadingAsset
                            ? 'font-size: 13px; margin-right: 4px; animation: spin 1s linear infinite;'
                            : 'font-size: 13px; margin-right: 4px;'
                      },
                    ),
                    Component.text(
                      _isUploadingAsset ? 'uploading...' : 'upload photo',
                    ),
                  ],
                  attributes: {
                    'type': 'button',
                    'style':
                        'background-color: #f1f5f9; color: #334155; border: 1px solid #cbd5e1; border-radius: 14px; padding: 3px 9px; font-size: 10px; font-weight: 700; cursor: pointer; display: inline-flex; align-items: center;',
                    if (isBusy) 'disabled': 'true',
                  },
                  events: {
                    'click': (e) => _triggerUploadAssetToPool(),
                  },
                ),
                button(
                  [
                    span(
                      [Component.text('photo_library')],
                      classes: 'material-symbols-outlined',
                      attributes: const {
                        'style': 'font-size: 13px; margin-right: 4px;'
                      },
                    ),
                    Component.text(
                      _showGalleryLibraryPicker
                          ? 'hide gallery'
                          : 'pick from gallery (${availableLibraryImages.length})',
                    ),
                  ],
                  attributes: {
                    'type': 'button',
                    'style':
                        'background-color: #f1f5f9; color: #334155; border: 1px solid #cbd5e1; border-radius: 14px; padding: 3px 9px; font-size: 10px; font-weight: 700; cursor: pointer; display: inline-flex; align-items: center;',
                    if (isBusy) 'disabled': 'true',
                  },
                  events: {
                    'click': (e) => setState(
                          () => _showGalleryLibraryPicker =
                              !_showGalleryLibraryPicker,
                        ),
                  },
                ),
              ],
              attributes: const {
                'style': 'display: inline-flex; gap: 6px; flex-wrap: wrap;'
              },
            ),
          ],
          attributes: const {
            'style':
                'display: flex; justify-content: space-between; align-items: center; margin-bottom: 8px; flex-wrap: wrap; gap: 6px;'
          },
        ),
        if (_loadingImages && sortedEntries.isEmpty)
          div(
            [],
            classes: 'skeleton-line shimmer-bg',
            attributes: const {
              'style': 'height: 18px; width: 100%; border-radius: 4px;'
            },
          )
        else if (sortedEntries.isEmpty)
          p(
            [
              Component.text(
                'No images in Folio pool yet. Upload a photo or pick from your gallery to insert {{img01}} tags.',
              )
            ],
            classes: 'text-xs text-gray italic',
            attributes: const {'style': 'margin: 4px 0;'},
          )
        else
          div(
            [
              for (final entry in sortedEntries)
                div(
                  [
                    div(
                      [],
                      attributes: {
                        'title':
                            'Click to insert {{${entry.key}}} at cursor${entry.value.caption != null ? " (${entry.value.caption})" : ""}',
                        'style':
                            'width: 100%; aspect-ratio: 5/8; background-color: #f1f5f9; background-image: url("${entry.value.gridUrl ?? entry.value.url}"); background-size: cover; background-position: center; border-radius: 4px; border: 1px solid #cbd5e1; cursor: pointer;'
                      },
                      events: {
                        'click': (e) => _insertAssetTag(entry.key),
                      },
                    ),
                    span(
                      [Component.text('{{${entry.key}}}')],
                      attributes: const {
                        'style':
                            'font-size: 9px; color: #6750A4; font-weight: 700; font-family: monospace;'
                      },
                    ),
                    div(
                      [
                        button(
                          [Component.text('+ Img')],
                          attributes: const {
                            'type': 'button',
                            'title': 'Insert inline {{imgXX}} tag',
                            'style':
                                'font-size: 8px; padding: 1px 5px; border: 1px solid #cbd5e1; border-radius: 4px; background: #fff; cursor: pointer;'
                          },
                          events: {
                            'click': (e) => _insertAssetTag(entry.key),
                          },
                        ),
                        button(
                          [Component.text('+ T1')],
                          attributes: const {
                            'type': 'button',
                            'title': 'Insert {{1|imgXX|Caption}} composite block',
                            'style':
                                'font-size: 8px; padding: 1px 5px; border: 1px solid #cbd5e1; border-radius: 4px; background: #fff; cursor: pointer;'
                          },
                          events: {
                            'click': (e) =>
                                _insertTemplateAssetTag(entry.key, 1),
                          },
                        ),
                      ],
                      attributes: const {
                        'style': 'display: flex; gap: 3px; justify-content: center;'
                      },
                    ),
                  ],
                  attributes: const {
                    'style':
                        'display: flex; flex-direction: column; align-items: center; gap: 3px;'
                  },
                ),
            ],
            attributes: {
              'style':
                  'display: grid; grid-template-columns: repeat(auto-fill, minmax($minTileWidth, 1fr)); gap: 10px; width: 100%;'
            },
          ),
        if (_showGalleryLibraryPicker) ...[
          div(
            [
              span(
                [Component.text('CLICK ANY GALLERY IMAGE TO ADD & INSERT INTO MANUSCRIPT')],
                attributes: const {
                  'style':
                      'font-size: 9px; font-weight: 800; color: #475569; letter-spacing: 0.4px;'
                },
              ),
            ],
            attributes: const {'style': 'margin-top: 10px; margin-bottom: 6px;'},
          ),
          if (availableLibraryImages.isEmpty)
            p(
              [Component.text('All your uploaded images are already in this Folio pool.')],
              classes: 'text-xs text-gray italic',
            )
          else
            div(
              [
                for (final img in availableLibraryImages)
                  div(
                    [
                      div(
                        [],
                        attributes: {
                          'title':
                              'Add "${img['title'] ?? img['fileName'] ?? 'image'}" to Folio Image Pool',
                          'style':
                              'width: 100%; aspect-ratio: 5/8; background-color: #f8fafc; background-image: url("${img['gridUrl'] ?? img['fileUrl'] ?? ''}"); background-size: cover; background-position: center; border-radius: 4px; border: 1px dashed #94a3b8; cursor: pointer;'
                        },
                        events: {
                          'click': (e) => _addGalleryImageToAssetPool(img),
                        },
                      ),
                      span(
                        [
                          Component.text(
                            (img['shortCode'] ?? img['title'] ?? 'add')
                                .toString(),
                          )
                        ],
                        attributes: const {
                          'style':
                              'font-size: 9px; color: #475569; max-width: 100%; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;'
                        },
                      ),
                    ],
                    attributes: const {
                      'style':
                          'display: flex; flex-direction: column; align-items: center; gap: 2px;'
                    },
                  ),
              ],
              attributes: {
                'style':
                    'display: grid; grid-template-columns: repeat(auto-fill, minmax($minTileWidth, 1fr)); gap: 8px; width: 100%; padding: 8px; background-color: #f8fafc; border: 1px solid #e2e8f0; border-radius: 6px; box-sizing: border-box;'
              },
            ),
        ],
      ],
      classes: 'flex-col gap-2',
    );
  }
}

/// Alias for convenient import of the default Manuscript Editor panel.
typedef ManuscriptEditorPanel = ManuscriptEditorRowPanel;
