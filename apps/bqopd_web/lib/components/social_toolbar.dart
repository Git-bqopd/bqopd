import 'dart:async';
import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../repositories/repositories.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/web_utils.dart';

/// SocialToolbar manages the interactive social action buttons for each page item.
/// It dynamically evaluates button visibility via [ReaderToolsConfig.isToolVisibleInContext],
/// supporting public readers, makers (editors), and curator workspaces.
///
/// Consumes hoisted [socialButtonVisibility] and live [initialImageStats] from parent
/// layout components so individual page items do not open duplicate Firestore listeners.
class SocialToolbar extends StatefulComponent {
  final String imageId;
  final String? fanzineId;
  final String? shortCode;
  final String? fanzineType;
  final int? pageNumber;
  final bool isGame;
  final String? youtubeId;
  final bool isEditingMode;
  final ToolScope? activeScope;
  final bool isIndiciaPage;
  final void Function()? onOpenGrid;
  final BonusRowType? activeBonusRow;
  final void Function(BonusRowType) onToggleBonusRow;
  final Set<String> likedImageIds;
  final Map<String, dynamic>? initialImageStats;
  final Map<String, bool>? socialButtonVisibility;
  final void Function(String toolId)? onToggleButtonVisibility;
  final AuthState? authState;
  final AuthBloc? authBloc;
  final List<Map<String, dynamic>> allPages;
  final void Function(String newImageId)? onNewPageInserted;

  const SocialToolbar({
    required this.imageId,
    this.fanzineId,
    this.shortCode,
    this.fanzineType,
    this.pageNumber,
    this.isGame = false,
    this.youtubeId,
    required this.isEditingMode,
    this.activeScope,
    this.isIndiciaPage = false,
    this.onOpenGrid,
    required this.activeBonusRow,
    required this.onToggleBonusRow,
    required this.likedImageIds,
    this.initialImageStats,
    this.socialButtonVisibility,
    this.onToggleButtonVisibility,
    this.authState,
    this.authBloc,
    this.allPages = const [],
    this.onNewPageInserted,
    super.key,
  });

  /// Returns whether logged-out guests may open [type] in read-only mode
  /// without being intercepted by the sign-in modal.
  static bool isGuestReadableBonusRow(BonusRowType type) {
    return type == BonusRowType.youtube ||
        type == BonusRowType.entities ||
        type == BonusRowType.indicia ||
        type == BonusRowType.tags ||
        type == BonusRowType.terminal;
  }

  @override
  State<SocialToolbar> createState() => _SocialToolbarState();
}

class _SocialToolbarState extends State<SocialToolbar> {
  int _likeCount = 0;
  int _commentCount = 0;
  int _viewCount = 0;
  bool _isLiked = false;
  bool _justCopiedShare = false;
  bool _isInsertingPage = false;
  Timer? _copyToastTimer;

  // Local fallback map used only when `component.socialButtonVisibility` is omitted (e.g., standalone preview)
  Map<String, bool> _localSocialButtonVisibility = {};

  bool get _isPreview => component.imageId.startsWith('preview_');

  Map<String, bool> get _effectiveVisibility =>
      component.socialButtonVisibility ?? _localSocialButtonVisibility;

  Map<String, dynamic> get _effectiveImageData =>
      component.initialImageStats ?? const {};

  /// Resolves the effective tool scope based on explicit override or reader context.
  ToolScope get effectiveScope {
    if (component.activeScope != null) return component.activeScope!;
    if (!component.isEditingMode) return ToolScope.reader;
    if (component.fanzineType == 'folio' || component.fanzineType == 'calendar') {
      return ToolScope.editor;
    }
    return ToolScope.curator;
  }

  bool get _hasTextContent {
    if (_isPreview) return true;
    final t = _effectiveImageData['text_corrected'] ??
        _effectiveImageData['text'] ??
        '';
    return t.toString().trim().isNotEmpty;
  }

  bool get _hasEntitiesContent {
    if (_isPreview) return true;
    final de = _effectiveImageData['detected_entities'];
    final tl = _effectiveImageData['text_corrected'] ?? '';
    final hasList = de is List && de.isNotEmpty;
    final hasBrackets =
        tl.toString().contains('[[') && tl.toString().contains(']]');
    return hasList || hasBrackets;
  }

  bool get _hasYoutubeContent {
    final yt = _effectiveImageData['youtubeId'] ?? component.youtubeId ?? '';
    return yt.toString().trim().isNotEmpty;
  }

  bool get _hasTerminalContent {
    return _effectiveImageData['isGame'] == true || component.isGame == true;
  }

  void _syncCountsFromStats(Map<String, dynamic>? stats) {
    if (stats != null) {
      _likeCount = (stats['likeCount'] as num?)?.toInt() ?? 0;
      _commentCount = (stats['commentCount'] as num?)?.toInt() ?? 0;
      _viewCount = ((stats['regListCount'] as num?)?.toInt() ?? 0) +
          ((stats['anonListCount'] as num?)?.toInt() ?? 0) +
          ((stats['regGridCount'] as num?)?.toInt() ?? 0) +
          ((stats['anonGridCount'] as num?)?.toInt() ?? 0);
    } else {
      _likeCount = 0;
      _commentCount = 0;
      _viewCount = 0;
    }
  }

  @override
  void initState() {
    super.initState();
    _syncCountsFromStats(component.initialImageStats);
    _isLiked = component.likedImageIds.contains(component.imageId);
  }

  @override
  void didUpdateComponent(SocialToolbar oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.imageId != component.imageId) {
      _syncCountsFromStats(component.initialImageStats);
      _isLiked = component.likedImageIds.contains(component.imageId);
    } else {
      if (oldComponent.initialImageStats != component.initialImageStats) {
        _syncCountsFromStats(component.initialImageStats);
      }
      if (oldComponent.likedImageIds != component.likedImageIds) {
        final wasLiked = _isLiked;
        _isLiked = component.likedImageIds.contains(component.imageId);
        if (wasLiked != _isLiked &&
            oldComponent.initialImageStats == component.initialImageStats) {
          _likeCount += _isLiked ? 1 : -1;
        }
      }
    }
  }

  @override
  void dispose() {
    _copyToastTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleLike() async {
    if (_isPreview) {
      setState(() {
        _isLiked = !_isLiked;
        _likeCount += _isLiked ? 1 : -1;
      });
      return;
    }
    final uid = getCurrentUserId();
    if (uid == null) {
      GlobalModalBus.show();
      return;
    }
    final newStatus = !_isLiked;
    setState(() {
      _isLiked = newStatus;
      _likeCount += newStatus ? 1 : -1;
    });

    if (newStatus) {
      await fsUpdateDoc(
        'images/${component.imageId}',
        jsonEncode({'likeCount': WebFieldValue.increment(1)}),
      );
      await fsSetDoc(
        'Users/$uid/activity/likes/images/${component.imageId}',
        jsonEncode({
          'imageId': component.imageId,
          'likedAt': WebFieldValue.serverTimestamp(),
        }),
        true,
      );
    } else {
      await fsUpdateDoc(
        'images/${component.imageId}',
        jsonEncode({'likeCount': WebFieldValue.increment(-1)}),
      );
      await fsDeleteDoc('Users/$uid/activity/likes/images/${component.imageId}');
    }
  }

  /// Copies the clean, canonical public reader link to clipboard (stripping internal editing suffixes).
  void _handleCopyShareLink() {
    final String sc = component.shortCode ?? component.fanzineId ?? '';
    final int pNum = component.pageNumber ?? 1;

    // Canonical link assembly:
    // If on specific page (page > 1): https://bqopd.com/$shortCode/$page
    // If on cover/top (page <= 1):    https://bqopd.com/$shortCode
    String canonicalPath;
    if (pNum > 1 && sc.isNotEmpty) {
      canonicalPath = '/$sc/$pNum';
    } else if (sc.isNotEmpty) {
      canonicalPath = '/$sc';
    } else {
      canonicalPath = '';
    }

    const String origin = 'https://bqopd.com';
    final String fullUrl = '$origin$canonicalPath';

    copyToClipboard(fullUrl);
    setState(() {
      _justCopiedShare = true;
    });

    _copyToastTimer?.cancel();
    _copyToastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _justCopiedShare = false;
        });
      }
    });
  }

  /// Inserts a brand-new blank 2000x3200 publisher text page immediately after
  /// [component.pageNumber] and focuses the unified EditTextPanel on it.
  Future<void> _handleInsertNewPage() async {
    if (_isPreview) {
      component.onToggleBonusRow(BonusRowType.editText);
      return;
    }
    if (getCurrentUserId() == null) {
      GlobalModalBus.show();
      return;
    }
    final String? fanzineId = component.fanzineId;
    if (_isInsertingPage || fanzineId == null || fanzineId.isEmpty) return;

    setState(() {
      _isInsertingPage = true;
    });

    try {
      final List<FanzinePage> fanzinePages = component.allPages
          .map((p) => FanzinePage.fromMap(
                (p['__id'] ?? p['id'] ?? '').toString(),
                p,
              ))
          .toList();
      final int afterPageNum =
          component.pageNumber ?? fanzinePages.length;

      final String newImageId = await createFanzineRepository().insertPublisherPage(
        fanzineId,
        afterPageNum,
        '',
        fanzinePages,
      );

      if (!mounted) return;
      if (newImageId.isNotEmpty && component.onNewPageInserted != null) {
        component.onNewPageInserted!(newImageId);
      } else {
        component.onToggleBonusRow(BonusRowType.editText);
      }
    } catch (e) {
      print('[SocialToolbar._handleInsertNewPage Error] $e');
    } finally {
      if (mounted) {
        setState(() {
          _isInsertingPage = false;
        });
      }
    }
  }

  @override
  Component build(BuildContext context) {
    final bool hasYoutube = _hasYoutubeContent;
    final bool isGame = _hasTerminalContent;
    final bool isIndiciaPage = component.isIndiciaPage;
    final bool canOpenGrid = component.onOpenGrid != null;

    final List<ReaderTool> visibleMainTools = [];
    for (final tool in ReaderToolsConfig.tools) {
      final bool isContextuallyVisible = ReaderToolsConfig.isToolVisibleInContext(
        tool: tool,
        activeScope: effectiveScope,
        fanzineType: component.fanzineType,
        hasYoutube: hasYoutube,
        isGame: isGame,
        isIndiciaPage: isIndiciaPage,
        canOpenGrid: canOpenGrid,
      );
      if (!isContextuallyVisible) continue;

      // Only hide empty content tools in public reader mode;
      // in curator/maker scopes, editors must be able to add content to blank pages.
      if (!_isPreview && effectiveScope == ToolScope.reader) {
        if (tool.id == 'Text' && !_hasTextContent) continue;
        if (tool.id == 'Entities' && !_hasEntitiesContent) continue;
      }

      if (tool.id != 'Grid' && tool.id != 'Like' && tool.id != 'Settings') {
        final bool isUserVisible = _effectiveVisibility[tool.id] ?? true;
        if (!isUserVisible) continue;
      }

      visibleMainTools.add(tool);
    }

    return div(classes: 'w-full flex-col', [
      div(classes: 'toolbar-container', [
        for (var tool in visibleMainTools) _buildToolbarButton(tool)
      ]),
      if (component.activeBonusRow == BonusRowType.settings)
        div(
          classes: 'hidden-on-desktop w-full',
          [
            _buildSettingsToggleRow(),
          ],
        ),
    ]);
  }

  Component _buildToolbarButton(ReaderTool tool) {
    bool isActive = false;
    int? count;
    void Function() action = () {};

    if (tool.id == 'Like') {
      isActive = _isLiked;
      count = _likeCount;
      action = _handleLike;
    } else if (tool.id == 'Comment') {
      isActive = component.activeBonusRow == BonusRowType.comments;
      count = _commentCount;
      action = () => component.onToggleBonusRow(BonusRowType.comments);
    } else if (tool.id == 'Text') {
      isActive = component.activeBonusRow == BonusRowType.textReader;
      action = () => component.onToggleBonusRow(BonusRowType.textReader);
    } else if (tool.id == 'Grid') {
      action = component.onOpenGrid ?? () {};
    } else if (tool.id == 'Views') {
      isActive = component.activeBonusRow == BonusRowType.analyticsDashboard;
      count = _viewCount;
      action = () => component.onToggleBonusRow(BonusRowType.analyticsDashboard);
    } else if (tool.id == 'Share' || tool.action == ToolAction.copyShareLink) {
      isActive = _justCopiedShare ||
          component.activeBonusRow == BonusRowType.shareOptions;
      action = () {
        _handleCopyShareLink();
        component.onToggleBonusRow(BonusRowType.shareOptions);
      };
    } else if (tool.id == 'Settings') {
      isActive = component.activeBonusRow == BonusRowType.settings;
      action = () {
        if (getCurrentUserId() == null && !_isPreview) {
          GlobalModalBus.show();
        } else {
          component.onToggleBonusRow(BonusRowType.settings);
        }
      };
    } else if (tool.id == 'NewPage' || tool.bonusRow == BonusRowType.newPage) {
      isActive = _isInsertingPage;
      action = _handleInsertNewPage;
    } else if (tool.bonusRow != null) {
      isActive = component.activeBonusRow == tool.bonusRow;
      final bool allowGuestReadOnly =
          SocialToolbar.isGuestReadableBonusRow(tool.bonusRow!);
      action = () {
        if (!allowGuestReadOnly && getCurrentUserId() == null && !_isPreview) {
          GlobalModalBus.show();
        } else {
          component.onToggleBonusRow(tool.bonusRow!);
        }
      };
    }

    final btnClasses =
        'toolbar-btn ${isActive ? 'active' : ''} ${tool.id == 'Like' ? 'like-btn' : ''}';
    final iconPath =
    isActive ? (tool.activeIcon ?? tool.defaultIcon) : tool.defaultIcon;
    final String displayLabel = (tool.id == 'Share' && _justCopiedShare)
        ? 'copied!'
        : (tool.id == 'NewPage' && _isInsertingPage)
            ? 'adding...'
            : tool.label;

    return button(
      classes: btnClasses,
      attributes: {
        if (tool.id == 'NewPage' && _isInsertingPage) 'disabled': 'true',
      },
      events: {'click': (e) => action()},
      [
        div(classes: 'toolbar-icon-wrapper', [
          img(
            src: iconPath,
            attributes: const {
              'style':
              'width: 18px; height: 18px; object-fit: contain; display: block;'
            },
          ),
          if (count != null && count > 0)
            span(classes: 'badge', [Component.text('$count')])
        ]),
        span(classes: 'toolbar-label', [Component.text(displayLabel)])
      ],
    );
  }

  Component _buildSettingsToggleRow() {
    final scopeTools = ReaderToolsConfig.tools.where((tool) {
      if (tool.id == 'Settings') return false;
      if (!tool.scopes.contains(effectiveScope)) return false;
      if (tool.condition == ToolCondition.requiresOcrPipeline &&
          (component.fanzineType == 'folio' ||
              component.fanzineType == 'calendar')) {
        return false;
      }
      return true;
    }).toList();

    return div(
      classes: 'toolbar-container panel-container-animate mt-2',
      attributes: const {
        'style':
        'background-color: #f9f9f9; border-top: 1px solid #eee; border-bottom: 1px solid #eee; width: 100%; box-sizing: border-box;'
      },
      [
        for (var tool in scopeTools) _buildSettingsToggleButton(tool)
      ],
    );
  }

  Component _buildSettingsToggleButton(ReaderTool tool) {
    final bool isLocked = tool.id == 'Grid' || tool.id == 'Like';
    final bool isVisible =
    isLocked ? true : (_effectiveVisibility[tool.id] ?? true);
    final bool isToolActive =
        tool.bonusRow != null && component.activeBonusRow == tool.bonusRow;
    final btnClasses = 'toolbar-btn ${isToolActive ? 'active' : ''}';
    final iconPath =
    isToolActive ? (tool.activeIcon ?? tool.defaultIcon) : tool.defaultIcon;
    String extraStyle = '';
    if (isLocked) {
      extraStyle = 'opacity: 0.65; cursor: not-allowed;';
    } else if (!isVisible) {
      extraStyle = 'opacity: 0.35; filter: grayscale(100%);';
    }

    return button(
      classes: btnClasses,
      attributes: {
        if (isLocked) 'title': '${tool.label} (cannot be hidden)',
        'style':
        'display: flex; flex-direction: column; align-items: center; transition: all 0.2s; $extraStyle'
      },
      events: {
        'click': (e) {
          if (!isLocked) {
            _toggleButtonVisibility(tool.id);
          }
        }
      },
      [
        div(classes: 'toolbar-icon-wrapper', [
          img(
            src: iconPath,
            attributes: const {
              'style':
              'width: 18px; height: 18px; object-fit: contain; display: block;'
            },
          ),
        ]),
        span(classes: 'toolbar-label', [
          Component.text(tool.label),
          if (isLocked)
            span(
              [Component.text(' (locked)')],
              attributes: const {
                'style': 'font-size: 8px; display: block; color: #757575;'
              },
            ),
        ])
      ],
    );
  }

  Future<void> _toggleButtonVisibility(String toolId) async {
    if (component.onToggleButtonVisibility != null) {
      component.onToggleButtonVisibility!(toolId);
      return;
    }

    final uid = getCurrentUserId();
    final current = _localSocialButtonVisibility[toolId] ?? true;
    final next = !current;
    setState(() {
      _localSocialButtonVisibility[toolId] = next;
    });
    if (_isPreview || uid == null) return;
    await fsUpdateDoc(
      'Users/$uid',
      jsonEncode({'preferences.socialButtons.$toolId': next}),
    );
  }
}