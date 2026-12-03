import 'dart:async';
import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'fanzine_header.dart';
import 'fanzine_reader.dart';
import 'fanzine_editor.dart';
import 'fanzine_curator.dart';
import 'readers/fanzine_grid_renderer.dart';
import 'readers/fanzine_list_renderer.dart';
import 'readers/panel_column_renderer.dart';
import 'panels/manuscript_preview_state.dart';
import '../repositories/repositories.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/web_utils.dart';
import '../utils/unsaved_fanzine_registry.dart';
import 'package:bqopd_core/bqopd_core.dart';

enum FanzineViewMode { grid, single }

/// Multi-column responsive layout coordinator managing grid spreads,
/// vertical list views, and collapsible desktop bonus panels.
/// Enforces directional scroll relationships:
/// 1. Scrolling in Column 1 never changes Column 2 or Column 3.
/// 2. Scrolling in Column 2 keeps Column 1 centered vertically, without hijacking Column 3.
/// 3. Scrolling in Column 3 is a native independent feed; clicking a page card (or page image) syncs Columns 1, 2, and 3.
///
/// Also hoists a single `Users/$uid` listener for toolbar button visibility preferences,
/// a batched live `images` query, and session-deduplicated view analytics via [IViewService].
class FanzineLayout extends StatefulComponent {
  final String frefFanzineId;
  final String? shortCode;
  final String? fanzineType;
  final String? fanzineTitle;
  final List<Map<String, dynamic>> pages;
  final Component gridHeader;
  final Component? gridStickyHeader;
  final Component listHeader;
  final Component? listStickyHeader;
  final bool hasCover;
  final bool twoPage;
  final int? initialPageNumber;
  final BonusRowType? initialPanel;
  final Map<String, Map<String, dynamic>> preloadedImageStats;
  final Set<String> likedImageIds;
  final AuthState? authState;
  final AuthBloc? authBloc;
  final bool isEditingMode;
  final ToolScope? activeScope;

  const FanzineLayout({
    required String fanzineId,
    this.shortCode,
    this.fanzineType,
    this.fanzineTitle,
    required this.pages,
    required this.gridHeader,
    this.gridStickyHeader,
    required this.listHeader,
    this.listStickyHeader,
    this.hasCover = true,
    this.twoPage = true,
    this.initialPageNumber,
    this.initialPanel,
    this.preloadedImageStats = const {},
    required this.likedImageIds,
    this.authState,
    this.authBloc,
    this.isEditingMode = false,
    this.activeScope,
    super.key,
  }) : frefFanzineId = fanzineId;

  @override
  State<FanzineLayout> createState() => _FanzineLayoutState();
}

class _FanzineLayoutState extends State<FanzineLayout> {
  FanzineViewMode _viewMode = FanzineViewMode.grid;

  int _listTargetIndex = 0;
  int _panelTargetIndex = 0;

  BonusRowType? _activeGlobalPanel;
  ActiveManuscriptPreview? _activeManuscriptPreview;
  bool _preferManuscriptEditText = false;
  bool _autoFocusManuscript = false;
  int? _lastFullyInFrameIndex;
  String? _pendingNewPageImageId;
  bool _isProgrammaticScrolling = false;
  Timer? _programmaticScrollTimer;
  int _activeScrollSource = 0; // 1: Col 1, 2: Col 2, 3: Col 3

  // View analytics service (debounced + session-deduplicated)
  late final IViewService _viewService;

  // Hoisted user social-button visibility preferences (single Users/$uid listener)
  Map<String, bool> _socialButtonVisibility = {};
  FirebaseSubscription? _userPrefsSub;
  String? _listeningPrefsUid;

  // Hoisted live image stats & content metadata across all pages in this fanzine
  Map<String, Map<String, dynamic>> _liveImageStats = {};
  FirebaseSubscription? _fanzineImagesSub;
  final Map<String, FirebaseSubscription> _fallbackImageSubs = {};

  bool get _isUnsavedDraft =>
      UnsavedFanzineRegistry.fanzines.containsKey(component.frefFanzineId);

  @override
  void initState() {
    super.initState();
    _viewService = createViewService();

    if (component.isEditingMode) {
      _viewMode = FanzineViewMode.single;
    }
    if (component.initialPageNumber != null && component.initialPageNumber! > 0) {
      _listTargetIndex = component.initialPageNumber!;
      _panelTargetIndex = component.initialPageNumber!;
      _viewMode = FanzineViewMode.single;
    }
    if (component.initialPanel != null) {
      _activeGlobalPanel = component.initialPanel;
    }

    _seedInitialImageStats();

    if (kIsWeb) {
      _startUserPrefsListener();
      _startLiveImageStatsListener();
      _recordInitialViewState();
    }
  }

  @override
  void didUpdateComponent(FanzineLayout oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.isEditingMode != component.isEditingMode) {
      setState(() {
        if (component.isEditingMode) {
          _viewMode = FanzineViewMode.single;
        } else {
          _viewMode = FanzineViewMode.grid;
        }
      });
    }
    if (oldComponent.initialPanel != component.initialPanel &&
        component.initialPanel != null) {
      setState(() {
        _activeGlobalPanel = component.initialPanel;
      });
    }

    if (oldComponent.preloadedImageStats != component.preloadedImageStats) {
      _mergePreloadedImageStats(component.preloadedImageStats);
    }

    if (kIsWeb) {
      final currentUid = component.authState?.user?.uid ?? getCurrentUserId();
      if (currentUid != _listeningPrefsUid) {
        _startUserPrefsListener();
      }
      if (oldComponent.frefFanzineId != component.frefFanzineId ||
          oldComponent.pages.length != component.pages.length) {
        _startLiveImageStatsListener();
        if (oldComponent.frefFanzineId != component.frefFanzineId) {
          _recordInitialViewState();
        }
      }
      if (_pendingNewPageImageId != null) {
        final int actualIdx = component.pages.indexWhere(
          (p) => (p['imageId'] ?? '').toString() == _pendingNewPageImageId,
        );
        if (actualIdx != -1) {
          final String targetImgId = _pendingNewPageImageId!;
          _pendingNewPageImageId = null;
          Future.microtask(() {
            if (mounted) {
              _focusEditTextOnPage(
                actualIdx,
                focusTextarea: true,
                targetImageId: targetImgId,
              );
            }
          });
        }
      }
    }
  }

  @override
  void dispose() {
    _programmaticScrollTimer?.cancel();
    _stopUserPrefsListener();
    _stopLiveImageStatsListeners();
    super.dispose();
  }

  String _resolveFanzineTitle() {
    if (component.fanzineTitle != null &&
        component.fanzineTitle!.trim().isNotEmpty) {
      return component.fanzineTitle!.trim();
    }
    Map<String, dynamic>? headerFanzineData;
    if (component.listHeader is FanzineReader) {
      headerFanzineData = (component.listHeader as FanzineReader).fanzineData;
    } else if (component.listHeader is FanzineEditor) {
      headerFanzineData = (component.listHeader as FanzineEditor).fanzineData;
    } else if (component.listHeader is FanzineCurator) {
      headerFanzineData = (component.listHeader as FanzineCurator).fanzineData;
    }
    final rawTitle = headerFanzineData?['title'];
    if (rawTitle is String && rawTitle.trim().isNotEmpty) {
      return rawTitle.trim();
    }
    return '';
  }

  /// Records a view event for a single page map (`pageIndex` is 0-based into `component.pages`).
  void _recordPageView(int pageIndex, ViewType type) {
    if (!kIsWeb || _isUnsavedDraft || component.isEditingMode) return;
    if (pageIndex < 0 || pageIndex >= component.pages.length) return;

    final page = component.pages[pageIndex];
    final String imageId = (page['imageId'] ?? '').toString().trim();
    if (imageId.isEmpty) return;

    final String? pageId = (page['__id'] ?? page['id'])?.toString();
    _viewService.recordView(
      imageId: imageId,
      pageId: pageId,
      fanzineId: component.frefFanzineId,
      fanzineTitle: _resolveFanzineTitle(),
      type: type,
    );
  }

  /// Records initial grid or single-page views upon initial render.
  void _recordInitialViewState() {
    if (!kIsWeb || _isUnsavedDraft || component.isEditingMode) return;
    if (component.pages.isEmpty) return;

    final bool enableTwoPage = component.twoPage;
    final bool isGrid =
    enableTwoPage ? (_viewMode == FanzineViewMode.grid) : false;

    if (isGrid) {
      _recordGridBatchViews();
    } else {
      final int targetPageIdx =
      (_listTargetIndex > 0 && _listTargetIndex <= component.pages.length)
          ? _listTargetIndex - 1
          : 0;
      _recordPageView(targetPageIdx, ViewType.list);
    }
  }

  /// Records `ViewType.grid` for pages visible in the grid spreads.
  void _recordGridBatchViews() {
    if (!kIsWeb || _isUnsavedDraft || component.isEditingMode) return;
    for (int i = 0; i < component.pages.length; i++) {
      _recordPageView(i, ViewType.grid);
    }
  }

  void _seedInitialImageStats() {
    _liveImageStats = component.preloadedImageStats.map(
          (k, v) => MapEntry(k, Map<String, dynamic>.from(v)),
    );
  }

  void _mergePreloadedImageStats(
      Map<String, Map<String, dynamic>> incoming,
      ) {
    if (incoming.isEmpty) return;
    final merged = Map<String, Map<String, dynamic>>.from(_liveImageStats);
    incoming.forEach((imgId, stats) {
      final existing = merged[imgId];
      if (existing == null) {
        merged[imgId] = Map<String, dynamic>.from(stats);
      } else {
        merged[imgId] = {...stats, ...existing};
      }
    });
    setState(() {
      _liveImageStats = merged;
    });
  }

  void _startUserPrefsListener() {
    _stopUserPrefsListener();
    final uid = component.authState?.user?.uid ?? getCurrentUserId();
    _listeningPrefsUid = uid;
    if (uid == null || uid.isEmpty) {
      if (_socialButtonVisibility.isNotEmpty && mounted) {
        setState(() => _socialButtonVisibility = {});
      }
      return;
    }

    _userPrefsSub = fsListenDoc('Users/$uid', (String jsonStr) {
      try {
        final doc = jsonDecode(jsonStr) as Map<String, dynamic>;
        if (doc['exists'] == true && mounted) {
          final data = doc['data'] as Map<String, dynamic>? ?? {};
          final prefs = data['preferences'] as Map<String, dynamic>? ?? {};
          final buttons = prefs['socialButtons'] as Map<String, dynamic>? ?? {};
          setState(() {
            _socialButtonVisibility = Map<String, bool>.from(buttons);
          });
        }
      } catch (e) {
        print('[FanzineLayout] Error parsing user socialButtons prefs: $e');
      }
    });
  }

  void _stopUserPrefsListener() {
    _userPrefsSub?.callAsFunction();
    _userPrefsSub = null;
  }

  Future<void> _toggleSocialButtonVisibility(String toolId) async {
    if (toolId == 'Grid' || toolId == 'Like') return;
    final uid = component.authState?.user?.uid ?? getCurrentUserId();
    final current = _socialButtonVisibility[toolId] ?? true;
    final next = !current;
    setState(() {
      _socialButtonVisibility = {
        ..._socialButtonVisibility,
        toolId: next,
      };
    });
    if (uid == null || uid.isEmpty) return;
    await fsUpdateDoc(
      'Users/$uid',
      jsonEncode({'preferences.socialButtons.$toolId': next}),
    );
  }

  void _startLiveImageStatsListener() {
    _stopLiveImageStatsListeners();
    final fzId = component.frefFanzineId;
    if (fzId.isEmpty || _isUnsavedDraft) return;

    // Collect all real Firestore imageIds present on pages of this fanzine
    final Set<String> pageImageIds = component.pages
        .map((p) => (p['imageId'] ?? '').toString())
        .where((id) => id.isNotEmpty && !id.startsWith('preview_'))
        .toSet();

    if (pageImageIds.isEmpty) return;

    final Set<String> coveredByMainQuery = {};

    void attachFallbackListeners() {
      for (final missingId in pageImageIds.difference(coveredByMainQuery)) {
        if (!_fallbackImageSubs.containsKey(missingId)) {
          _fallbackImageSubs[missingId] =
              fsListenDoc('images/$missingId', (String docStr) {
                try {
                  final doc = jsonDecode(docStr) as Map<String, dynamic>;
                  if (doc['exists'] == true && mounted) {
                    final rawData = doc['data'];
                    if (rawData is Map) {
                      final data = Map<String, dynamic>.from(rawData);
                      setState(() {
                        final next =
                            Map<String, Map<String, dynamic>>.from(_liveImageStats);
                        final existing = next[missingId] ?? const <String, dynamic>{};
                        next[missingId] = {...existing, ...data};
                        _liveImageStats = next;
                      });
                    }
                  }
                } catch (_) {}
              });
        }
      }
    }

    void handleQuerySnapshot(String jsonStr) {
      try {
        final List decoded = jsonDecode(jsonStr) as List;
        final updated = Map<String, Map<String, dynamic>>.from(_liveImageStats);
        bool changed = false;

        for (final item in decoded) {
          if (item is! Map) continue;
          final String imgId = (item['id'] ?? '').toString();
          final rawData = item['data'];
          if (imgId.isEmpty || rawData is! Map) continue;

          coveredByMainQuery.add(imgId);
          final data = Map<String, dynamic>.from(rawData);
          final existing = updated[imgId] ?? const <String, dynamic>{};
          updated[imgId] = {...existing, ...data};
          changed = true;
        }

        if (changed && mounted) {
          setState(() {
            _liveImageStats = updated;
          });
        }

        attachFallbackListeners();
      } catch (e) {
        print('[FanzineLayout] Error parsing live image stats: $e');
      }
    }

    // In public reader mode, scope the `images` query to `status == 'published'`
    // so Firestore Security Rules permit signed-out guests and non-staff readers.
    // Falls back cleanly to per-document listeners if the index isn't built yet.
    if (!component.isEditingMode) {
      _fanzineImagesSub = fsListenPublishedFanzineImages(
        fzId,
        handleQuerySnapshot,
        onError: (_) => attachFallbackListeners(),
      );
    } else {
      _fanzineImagesSub = fsListenQuery(
        'images',
        'usedInFanzines',
        'array-contains',
        jsonEncode(fzId),
        '',
        false,
        handleQuerySnapshot,
      );
    }
  }

  void _stopLiveImageStatsListeners() {
    _fanzineImagesSub?.callAsFunction();
    _fanzineImagesSub = null;
    for (final sub in _fallbackImageSubs.values) {
      sub.callAsFunction();
    }
    _fallbackImageSubs.clear();
  }

  void _switchToSingle(int index) {
    _lastFullyInFrameIndex = index;
    final totalItems = component.pages.length + 1;

    if (index > 0) {
      _recordPageView(index - 1, ViewType.list);
    }

    _isProgrammaticScrolling = true;
    _activeScrollSource = 1;
    _programmaticScrollTimer?.cancel();
    _programmaticScrollTimer = Timer(const Duration(milliseconds: 650), () {
      _isProgrammaticScrolling = false;
      _activeScrollSource = 0;
    });

    Future.microtask(() {
      _syncColumn1(index, totalItems);
    });

    if (_activeGlobalPanel != null && index > 0) {
      Future.microtask(() {
        centerElementInContainer(
          'panel-column-scroll-area',
          _resolveColumn3CardId(index - 1),
          smooth: true,
        );
      });
    }

    final String targetId =
    index == 0 ? 'fanzine-header' : 'reader-page-${index - 1}';
    scrollToElement(targetId, block: 'center', smooth: true);

    if (_viewMode != FanzineViewMode.single ||
        _listTargetIndex != index ||
        _panelTargetIndex != index) {
      setState(() {
        _listTargetIndex = index;
        _panelTargetIndex = index;
        _viewMode = FanzineViewMode.single;
        if (_activeManuscriptPreview != null &&
            index > 0 &&
            index - 1 < component.pages.length &&
            component.pages[index - 1]['flowSource'] != 'manuscript') {
          _activeManuscriptPreview = null;
        }
      });
    }
  }

  void _switchToGrid() {
    _recordGridBatchViews();
    setState(() {
      _viewMode = FanzineViewMode.grid;
    });
  }

  String _resolveColumn3CardId(int pageIndex) {
    if ((_activeGlobalPanel == BonusRowType.editText ||
            _activeGlobalPanel == BonusRowType.linkedText ||
            _activeGlobalPanel == BonusRowType.newPage) &&
        pageIndex >= 0 &&
        pageIndex < component.pages.length) {
      final page = component.pages[pageIndex];
      if (page['flowSource'] == 'manuscript') {
        final imageId = (page['imageId'] ?? '').toString();
        final stats = imageId.isNotEmpty ? _liveImageStats[imageId] : null;
        final rawOrigin =
            (page['originFolioId'] ?? stats?['originFolioId'] ?? '')
                .toString()
                .trim();
        final resolvedFolioId =
            rawOrigin.isNotEmpty ? rawOrigin : component.frefFanzineId;
        return 'panel-folio-$resolvedFolioId';
      }
    }
    return 'panel-page-$pageIndex';
  }

  void _handleOpenManuscriptEditor() {
    int firstManuscriptIdx = component.pages.indexWhere(
      (p) => p['flowSource'] == 'manuscript',
    );
    final int nextTarget =
        firstManuscriptIdx != -1 ? firstManuscriptIdx + 1 : _panelTargetIndex;

    setState(() {
      _viewMode = FanzineViewMode.single;
      _preferManuscriptEditText = true;
      _autoFocusManuscript = true;
      _activeGlobalPanel = BonusRowType.editText;
      if (nextTarget > 0) {
        _listTargetIndex = nextTarget;
        _panelTargetIndex = nextTarget;
      }
    });

    Future.delayed(const Duration(milliseconds: 80), () {
      if (!mounted) return;
      final String folioId = component.frefFanzineId;
      scrollElementToTopOfContainer(
        'panel-column-scroll-area',
        'panel-folio-$folioId',
        smooth: true,
        offset: 16.0,
      );
      focusFirstVisibleElementByIds([
        'manuscript-editor-col-textarea-grp_0_$folioId',
        'manuscript-editor-col-textarea-$folioId',
      ]);
    });
  }

  void _handlePreviewManuscriptSheet(ActiveManuscriptPreview preview) {
    setState(() {
      _activeManuscriptPreview = preview;
      if (preview.targetPageIndex != null) {
        final int listIndex = preview.targetPageIndex! + 1;
        _listTargetIndex = listIndex;
        _panelTargetIndex = listIndex;
        _lastFullyInFrameIndex = listIndex;
      }
    });

    Future.microtask(() {
      if (!mounted) return;
      if (preview.targetPageIndex != null) {
        scrollToElement(
          'reader-page-${preview.targetPageIndex}',
          block: 'center',
          smooth: true,
        );
        _syncColumn1(preview.targetPageIndex! + 1, component.pages.length + 1);
      } else {
        scrollToElement(
          'reader-draft-preview',
          block: 'center',
          smooth: true,
        );
      }
    });
  }

  void _clearManuscriptPreview() {
    if (_activeManuscriptPreview != null) {
      setState(() => _activeManuscriptPreview = null);
    }
  }

  void _handleTogglePanel(BonusRowType type, int pageIndex) {
    final int listIndex = pageIndex + 1;
    final bool isSamePanelAndTarget =
        (_activeGlobalPanel == type && _panelTargetIndex == listIndex);

    _recordPageView(pageIndex, ViewType.list);

    if (isSamePanelAndTarget) {
      setState(() {
        _activeGlobalPanel = null;
        _activeManuscriptPreview = null;
        _preferManuscriptEditText = false;
        _autoFocusManuscript = false;
      });
      return;
    }

    _lastFullyInFrameIndex = listIndex;
    final totalItems = component.pages.length + 1;

    _isProgrammaticScrolling = true;
    _activeScrollSource = 2;
    _programmaticScrollTimer?.cancel();
    _programmaticScrollTimer = Timer(const Duration(milliseconds: 650), () {
      _isProgrammaticScrolling = false;
      _activeScrollSource = 0;
    });

    setState(() {
      _activeGlobalPanel = type;
      _autoFocusManuscript = false;
      if (type != BonusRowType.editText &&
          type != BonusRowType.manuscriptEditor) {
        _activeManuscriptPreview = null;
      }
      _listTargetIndex = listIndex;
      _panelTargetIndex = listIndex;
    });

    Future.microtask(() {
      _syncColumn1(listIndex, totalItems);
    });

    final String targetId = 'reader-page-$pageIndex';
    scrollToElement(targetId, block: 'center', smooth: true);

    Future.microtask(() {
      scrollElementToTopOfContainer(
        'panel-column-scroll-area',
        _resolveColumn3CardId(pageIndex),
        smooth: true,
        offset: 16.0,
      );
    });
  }

  void _handleNewPageInserted(String newImageId, int afterPageIndex) {
    if (newImageId.isEmpty) return;
    final int existingIdx = component.pages.indexWhere(
      (p) => (p['imageId'] ?? '').toString() == newImageId,
    );
    if (existingIdx != -1) {
      _focusEditTextOnPage(
        existingIdx,
        focusTextarea: true,
        targetImageId: newImageId,
      );
    } else {
      final int expectedIdx =
          (afterPageIndex + 1).clamp(0, component.pages.length);
      setState(() {
        _pendingNewPageImageId = newImageId;
        _activeGlobalPanel = BonusRowType.editText;
        _listTargetIndex = expectedIdx + 1;
        _panelTargetIndex = expectedIdx + 1;
      });
    }
  }

  void _focusEditTextOnPage(
    int pageIndex, {
    bool focusTextarea = false,
    String? targetImageId,
  }) {
    final int listIndex = pageIndex + 1;
    _lastFullyInFrameIndex = listIndex;
    final totalItems = component.pages.length + 1;

    _isProgrammaticScrolling = true;
    _activeScrollSource = 2;
    _programmaticScrollTimer?.cancel();
    _programmaticScrollTimer = Timer(const Duration(milliseconds: 650), () {
      _isProgrammaticScrolling = false;
      _activeScrollSource = 0;
    });

    setState(() {
      _activeGlobalPanel = BonusRowType.editText;
      _listTargetIndex = listIndex;
      _panelTargetIndex = listIndex;
    });

    Future.microtask(() {
      _syncColumn1(listIndex, totalItems);
    });

    Future.delayed(const Duration(milliseconds: 60), () {
      if (!mounted) return;
      scrollToElement('reader-page-$pageIndex', block: 'center', smooth: true);
      scrollElementToTopOfContainer(
        'panel-column-scroll-area',
        'panel-page-$pageIndex',
        smooth: true,
        offset: 16.0,
      );
      if (focusTextarea) {
        final String imgId = targetImageId ??
            (pageIndex >= 0 && pageIndex < component.pages.length
                ? (component.pages[pageIndex]['imageId'] ?? '').toString()
                : '');
        if (imgId.isNotEmpty) {
          focusFirstVisibleElementByIds([
            'edit-text-textarea-$imgId',
            'edit-text-row-textarea-$imgId',
          ]);
        }
      }
    });
  }

  void _cancelProgrammaticScroll() {
    if (_isProgrammaticScrolling) {
      _programmaticScrollTimer?.cancel();
      _isProgrammaticScrolling = false;
      _activeScrollSource = 0;
    }
  }

  void _handleListScroll() {
    if (!kIsWeb) return;

    final bool enableTwoPage = component.twoPage;
    final isGrid = enableTwoPage ? (_viewMode == FanzineViewMode.grid) : false;
    if (isGrid) return;

    if (_isProgrammaticScrolling && _activeScrollSource != 2) {
      return;
    }

    final totalItems = component.pages.length + 1;

    final activeIndex = calculateListScrollActiveIndex(
      containerId: 'fanzine-list-area',
      totalItems: totalItems,
      itemIdBuilder: (i) => i == 0 ? 'fanzine-header' : 'reader-page-${i - 1}',
    );

    if (activeIndex != null && activeIndex != _lastFullyInFrameIndex) {
      _lastFullyInFrameIndex = activeIndex;
      _listTargetIndex = activeIndex;
      if (activeIndex > 0) {
        _recordPageView(activeIndex - 1, ViewType.list);
      }
      _syncColumn1(activeIndex, totalItems);
    }
  }

  void _focusPageAcrossColumns(int pageIndex) {
    final listIndex = pageIndex + 1;
    _lastFullyInFrameIndex = listIndex;
    _recordPageView(pageIndex, ViewType.list);

    _isProgrammaticScrolling = true;
    _activeScrollSource = 3;
    _programmaticScrollTimer?.cancel();
    _programmaticScrollTimer = Timer(const Duration(milliseconds: 650), () {
      _isProgrammaticScrolling = false;
      _activeScrollSource = 0;
    });

    setState(() {
      _listTargetIndex = listIndex;
      _panelTargetIndex = listIndex;
      if (_activeManuscriptPreview != null &&
          pageIndex >= 0 &&
          pageIndex < component.pages.length &&
          component.pages[pageIndex]['flowSource'] != 'manuscript') {
        _activeManuscriptPreview = null;
      }
    });

    centerElementInContainer(
      'panel-column-scroll-area',
      _resolveColumn3CardId(pageIndex),
      smooth: true,
    );

    scrollToElement('reader-page-$pageIndex', block: 'center', smooth: true);

    final totalItems = component.pages.length + 1;
    _syncColumn1(listIndex, totalItems);
  }

  void _handlePageImageTap(int pageIndex) {
    if (_activeGlobalPanel == null) return;
    _focusPageAcrossColumns(pageIndex);
  }

  void _syncColumn1(int itemIndex, int totalItems) {
    final bool hasCover = component.hasCover;

    if (itemIndex == 0 || (hasCover && itemIndex == 1)) {
      scrollContainerToTop('fanzine-grid-area', smooth: true);
      return;
    }

    if (itemIndex == totalItems - 1) {
      scrollContainerToBottom('fanzine-grid-area', smooth: true);
      return;
    }

    final spreadIndex = getSpreadIndexForListIndex(
      listIndex: itemIndex,
      pages: component.pages,
      hasCover: hasCover,
    );
    centerElementInContainer(
      'fanzine-grid-area',
      'grid-spread-$spreadIndex',
      smooth: true,
    );
  }

  @override
  Component build(BuildContext context) {
    final bool enableTwoPage = component.twoPage;
    final bool isGrid =
    enableTwoPage ? (_viewMode == FanzineViewMode.grid) : false;
    final bool showThirdColumn = !isGrid && _activeGlobalPanel != null;
    final bool isColumn1Open = enableTwoPage && !isGrid;

    Map<String, dynamic>? headerFanzineData;
    if (component.listHeader is FanzineReader) {
      headerFanzineData = (component.listHeader as FanzineReader).fanzineData;
    } else if (component.listHeader is FanzineEditor) {
      headerFanzineData = (component.listHeader as FanzineEditor).fanzineData;
    } else if (component.listHeader is FanzineCurator) {
      headerFanzineData = (component.listHeader as FanzineCurator).fanzineData;
    }

    String? resolvedTitle = component.fanzineTitle;
    if (resolvedTitle == null && headerFanzineData != null) {
      final rawTitle = headerFanzineData['title'];
      if (rawTitle is String) {
        resolvedTitle = rawTitle;
      }
    }
    final String? resolvedIndicia =
    headerFanzineData?['masterIndicia'] as String?;
    final int? resolvedStartMonth =
    (headerFanzineData?['startMonth'] as num?)?.toInt();
    final int? resolvedStartYear =
    (headerFanzineData?['startYear'] as num?)?.toInt();

    Component activeListHeader = component.listHeader;
    if (activeListHeader is FanzineReader) {
      activeListHeader = FanzineReader(
        fanzineId: activeListHeader.fanzineId,
        shortCode: activeListHeader.shortCode,
        fanzineData: activeListHeader.fanzineData,
        creatorProfiles: activeListHeader.creatorProfiles,
        imageStats: activeListHeader.imageStats,
        pageStructure: activeListHeader.pageStructure,
        authState: activeListHeader.authState,
        authBloc: activeListHeader.authBloc,
        isColumn1Open: isColumn1Open,
        showBottomBar: true,
        key: activeListHeader.key,
      );
    } else if (activeListHeader is FanzineEditor) {
      activeListHeader = FanzineEditor(
        frefFanzineId: activeListHeader.frefFanzineId,
        shortCode: activeListHeader.shortCode,
        fanzineData: activeListHeader.fanzineData,
        creatorProfiles: activeListHeader.creatorProfiles,
        imageStats: activeListHeader.imageStats,
        pageStructure: activeListHeader.pageStructure,
        authState: activeListHeader.authState,
        authBloc: activeListHeader.authBloc,
        twoPage: activeListHeader.twoPage,
        onTwoPageChanged: activeListHeader.onTwoPageChanged,
        onOpenManuscriptEditor:
            activeListHeader.onOpenManuscriptEditor ?? _handleOpenManuscriptEditor,
        key: activeListHeader.key,
      );
    } else if (activeListHeader is FanzineCurator) {
      activeListHeader = FanzineCurator(
        frefFanzineId: activeListHeader.frefFanzineId,
        shortCode: activeListHeader.shortCode,
        fanzineData: activeListHeader.fanzineData,
        creatorProfiles: activeListHeader.creatorProfiles,
        imageStats: activeListHeader.imageStats,
        pageStructure: activeListHeader.pageStructure,
        authState: activeListHeader.authState,
        authBloc: activeListHeader.authBloc,
        twoPage: activeListHeader.twoPage,
        onTwoPageChanged: activeListHeader.onTwoPageChanged,
        onOpenManuscriptEditor:
            activeListHeader.onOpenManuscriptEditor ?? _handleOpenManuscriptEditor,
        key: activeListHeader.key,
      );
    }

    Component activeGridHeader = component.gridHeader;
    if (!component.isEditingMode && isGrid) {
      if (component.listHeader is FanzineReader) {
        final reader = component.listHeader as FanzineReader;
        activeGridHeader = FanzineReader(
          fanzineId: reader.fanzineId,
          shortCode: reader.shortCode,
          fanzineData: reader.fanzineData,
          creatorProfiles: reader.creatorProfiles,
          imageStats: reader.imageStats,
          pageStructure: reader.pageStructure,
          authState: reader.authState,
          authBloc: reader.authBloc,
          isColumn1Open: false,
          showBottomBar: false,
          key: reader.key,
        );
      } else {
        activeGridHeader = component.listHeader;
      }
    }

    final String layoutClasses = isGrid
        ? 'reader-split-layout grid-only'
        : 'reader-split-layout has-list-area';

    final String gridClasses =
    isGrid ? 'grid-area' : 'grid-area hidden-on-mobile';

    final String listMode =
    component.isEditingMode ? 'editor-mode' : 'reader-mode';
    final String listClasses = 'list-area $listMode flex-col items-center';

    return div(
      classes: layoutClasses,
      [
        if (enableTwoPage)
          div(
            id: 'fanzine-grid-area',
            classes: gridClasses,
            attributes: {
              'style': isGrid ? 'flex: 1;' : 'flex: 0 0 450px;'
            },
            events: {
              'wheel': (e) {
                _cancelProgrammaticScroll();
                _activeScrollSource = 1;
              },
              'touchstart': (e) {
                _cancelProgrammaticScroll();
                _activeScrollSource = 1;
              },
              'pointerdown': (e) {
                _cancelProgrammaticScroll();
                _activeScrollSource = 1;
              },
            },
            [
              FanzineGridRenderer(
                pages: component.pages,
                headerWidget: activeGridHeader,
                stickyHeaderWidget: component.gridStickyHeader ??
                    FanzineStickyHeader(
                      authState: component.authState,
                      authBloc: component.authBloc,
                    ),
                hasCover: component.hasCover,
                onPageTap: _switchToSingle,
              )
            ],
          ),
        if (!isGrid)
          div(
            id: 'fanzine-list-area',
            classes: listClasses,
            events: {
              'scroll': (e) => _handleListScroll(),
              'wheel': (e) {
                _cancelProgrammaticScroll();
                _activeScrollSource = 2;
              },
              'touchstart': (e) {
                _cancelProgrammaticScroll();
                _activeScrollSource = 2;
              },
              'pointerdown': (e) {
                _cancelProgrammaticScroll();
                _activeScrollSource = 2;
              },
            },
            [
              FanzineListRenderer(
                fanzineId: component.frefFanzineId,
                shortCode: component.shortCode,
                fanzineType: component.fanzineType,
                fanzineTitle: resolvedTitle,
                masterIndicia: resolvedIndicia,
                startMonth: resolvedStartMonth,
                startYear: resolvedStartYear,
                hasCover: component.hasCover,
                isColumn1Open: isColumn1Open,
                stickyHeaderWidget: component.listStickyHeader,
                pages: component.pages,
                headerWidget: activeListHeader,
                activeGlobalPanel: _activeGlobalPanel,
                panelTargetPageIndex:
                _panelTargetIndex > 0 ? _panelTargetIndex - 1 : 0,
                onTogglePanel: _handleTogglePanel,
                onPageImageTap:
                _activeGlobalPanel != null ? _handlePageImageTap : null,
                onOpenGrid: enableTwoPage ? _switchToGrid : null,
                initialIndex: _listTargetIndex,
                preloadedImageStats: _liveImageStats,
                likedImageIds: component.likedImageIds,
                socialButtonVisibility: _socialButtonVisibility,
                onToggleSocialButtonVisibility: _toggleSocialButtonVisibility,
                authState: component.authState,
                authBloc: component.authBloc,
                isEditingMode: component.isEditingMode,
                activeScope: component.activeScope,
                onNewPageInserted: _handleNewPageInserted,
                activeManuscriptPreview: _activeManuscriptPreview,
                onCloseManuscriptPreview: _clearManuscriptPreview,
              )
            ],
          ),
        if (showThirdColumn)
          div(
            id: 'fanzine-panel-area',
            classes: 'flex-1 h-full overflow-hidden hidden-on-mobile',
            attributes: const {
              'style':
              'border-left: 1px solid #d1d5db; background-color: #e5e5e5;'
            },
            [
              PanelColumnRenderer(
                fanzineId: component.frefFanzineId,
                shortCode: component.shortCode,
                fanzineType: component.fanzineType,
                fanzineTitle: resolvedTitle,
                masterIndicia: resolvedIndicia,
                startMonth: resolvedStartMonth,
                startYear: resolvedStartYear,
                hasCover: component.hasCover,
                pages: component.pages,
                preloadedImageStats: _liveImageStats,
                activePanel: _activeGlobalPanel!,
                isEditingMode: component.isEditingMode,
                activeScope: component.activeScope,
                targetIndex: _panelTargetIndex,
                onPageCardTap: _focusPageAcrossColumns,
                socialButtonVisibility: _socialButtonVisibility,
                onToggleSocialButtonVisibility: _toggleSocialButtonVisibility,
                onNewPageInserted: _handleNewPageInserted,
                activeManuscriptPreview: _activeManuscriptPreview,
                onPreviewManuscriptSheet: _handlePreviewManuscriptSheet,
                onClearManuscriptPreview: _clearManuscriptPreview,
                preferManuscriptEditText: _preferManuscriptEditText,
                autoFocusManuscript: _autoFocusManuscript,
                onClose: () => setState(() {
                  _activeGlobalPanel = null;
                  _activeManuscriptPreview = null;
                  _preferManuscriptEditText = false;
                  _autoFocusManuscript = false;
                }),
              )
            ],
          )
      ],
    );
  }
}