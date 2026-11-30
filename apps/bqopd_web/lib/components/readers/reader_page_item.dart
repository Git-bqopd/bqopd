import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../social_toolbar.dart';
import '../panels/panel_container.dart';
import '../panels/text_reader_panel.dart';
import '../panels/comments_panel.dart';
import '../panels/hashtag_panel.dart';
import '../panels/edit_text_panel.dart';
import '../panels/entities_panel.dart';
import '../panels/raw_text_panel.dart';
import '../panels/indicia_panel.dart';
import '../panels/credits_panel.dart';
import '../panels/youtube_panel.dart';
import '../panels/analytics_panel.dart';
import '../panels/terminal_panel.dart';
import '../panels/share_panel.dart';
import '../panels/manuscript_editor_panel.dart';
import '../panels/manuscript_preview_state.dart';

/// Renders an individual fanzine page container inside the list reading view,
/// hosting the high-resolution image, social toolbar, and expandable detail panels.
/// Directly maps bonusRow accordion drawers to specialized RowPanel implementations
/// and forwards pre-baked static HTML directly to the text reader panel for instant display.
class ReaderPageItem extends StatelessComponent {
  final String fanzineId;
  final String? shortCode;
  final String? fanzineType;
  final String? fanzineTitle;
  final String? masterIndicia;
  final int? startMonth;
  final int? startYear;
  final bool hasCover;
  final List<Map<String, dynamic>> allPages;
  final Map<String, Map<String, dynamic>> preloadedImageStats;
  final Map<String, dynamic> pageData;
  final int pageIndex;
  final bool isPanelTarget;
  final VoidCallback? onOpenGrid;
  final Map<String, dynamic>? initialImageStats;
  final Set<String> likedImageIds;
  final Map<String, bool>? socialButtonVisibility;
  final void Function(String toolId)? onToggleSocialButtonVisibility;
  final AuthState? authState;
  final AuthBloc? authBloc;
  final bool isEditingMode;
  final ToolScope? activeScope;
  final BonusRowType? activeGlobalPanel;
  final void Function(BonusRowType type, int pageIndex)? onTogglePanel;
  final void Function(int pageIndex)? onPageImageTap;
  final void Function(int pageIndex)? onPageViewed;
  final void Function(String newImageId, int afterPageIndex)? onNewPageInserted;
  final ActiveManuscriptPreview? activeManuscriptPreview;
  final VoidCallback? onCloseManuscriptPreview;

  const ReaderPageItem({
    required this.fanzineId,
    this.shortCode,
    this.fanzineType,
    this.fanzineTitle,
    this.masterIndicia,
    this.startMonth,
    this.startYear,
    this.hasCover = true,
    this.allPages = const [],
    this.preloadedImageStats = const {},
    required this.pageData,
    required this.pageIndex,
    this.isPanelTarget = false,
    this.onOpenGrid,
    this.initialImageStats,
    required this.likedImageIds,
    this.socialButtonVisibility,
    this.onToggleSocialButtonVisibility,
    this.authState,
    this.authBloc,
    this.isEditingMode = false,
    this.activeScope,
    this.activeGlobalPanel,
    this.onTogglePanel,
    this.onPageImageTap,
    this.onPageViewed,
    this.onNewPageInserted,
    this.activeManuscriptPreview,
    this.onCloseManuscriptPreview,
    super.key,
  });

  void _handleTogglePanel(BonusRowType type) {
    onPageViewed?.call(pageIndex);
    if (onTogglePanel != null) {
      onTogglePanel!(type, pageIndex);
    }
  }

  @override
  Component build(BuildContext context) {
    final String imageId = pageData['imageId'] ?? '';
    final String? templateId = pageData['templateId'] as String?;
    final bool isTemplatePage =
        PageTemplateRegistry.getTemplate(templateId) != null;

    // For compiled template pages, prefer live-updated URLs from `initialImageStats`
    // so recompilations reflect immediately without opening a per-page Firestore listener.
    final String? liveTemplateUrl = isTemplatePage
        ? (initialImageStats?['listUrl'] ?? initialImageStats?['fileUrl'])
        ?.toString()
        : null;
    final String? url = (liveTemplateUrl != null && liveTemplateUrl.isNotEmpty)
        ? liveTemplateUrl
        : (pageData['listUrl'] ?? pageData['imageUrl'])?.toString();

    final int resolvedPageNumber =
        pageData['pageNumber'] ?? (pageIndex + 1);
    final String? youtubeId =
    (pageData['youtubeId'] ?? initialImageStats?['youtubeId'])?.toString();
    final bool isIndiciaPage = (pageData['isIndiciaPage'] == true) ||
        (initialImageStats?['isIndiciaPage'] == true) ||
        (pageData['templateId']?.toString() == 'indicia');

    return div(
      classes:
      'reader-list-item-card bg-white rounded-lg border border-gray-300 shadow-md mb-6 w-full flex-col overflow-hidden',
      attributes: const {
        'style':
        'background-color: #ffffff; border: 1px solid #cbd5e1; border-radius: 8px; box-shadow: 0 4px 12px rgba(0, 0, 0, 0.08); overflow: hidden; margin-bottom: 24px; width: 100%; box-sizing: border-box;'
      },
      [
        div(
          classes:
          'aspect-5-8 bg-gray-100 flex-col items-center justify-center border-b border-gray-200 w-full',
          attributes: const {
            'style':
            'aspect-ratio: 5 / 8; background-color: #f1f5f9; display: flex; flex-direction: column; align-items: center; justify-content: center; border-bottom: 1px solid #e2e8f0; width: 100%; cursor: pointer;'
          },
          events: {
            'click': (e) {
              onPageViewed?.call(pageIndex);
              if (onPageImageTap != null) {
                onPageImageTap!(pageIndex);
              }
            }
          },
          [
            if (activeManuscriptPreview != null &&
                activeManuscriptPreview!.targetPageIndex == pageIndex)
              ManuscriptCanvasPreview(
                preview: activeManuscriptPreview!,
                canvasId: 'col2-manuscript-preview-canvas-$pageIndex',
                onClose: onCloseManuscriptPreview,
              )
            else if (url != null && url.isNotEmpty)
              img(
                src: url,
                classes: 'w-full h-full',
                attributes: const {
                  'style':
                  'width: 100%; height: 100%; object-fit: contain; -webkit-user-select: none; -moz-user-select: none; -ms-user-select: none; user-select: none;',
                  'draggable': 'false',
                  'loading': 'lazy',
                },
              )
            else
              div(
                classes:
                'flex-col gap-2 py-4 w-full h-full justify-center items-center p-8',
                [
                  div(
                    [],
                    classes: 'skeleton-line shimmer-bg',
                    attributes: const {
                      'style': 'width: 80%; height: 16px; margin-bottom: 12px;'
                    },
                  ),
                  div(
                    [],
                    classes: 'skeleton-line medium shimmer-bg',
                    attributes: const {
                      'style': 'width: 90%; height: 16px; margin-bottom: 12px;'
                    },
                  ),
                  div(
                    [],
                    classes: 'skeleton-line shimmer-bg',
                    attributes: const {
                      'style': 'width: 70%; height: 16px; margin-bottom: 12px;'
                    },
                  ),
                  div(
                    [],
                    classes: 'skeleton-line short shimmer-bg',
                    attributes: const {
                      'style': 'width: 50%; height: 16px; margin-bottom: 12px;'
                    },
                  ),
                ],
              )
          ],
        ),
        div(
          classes: 'bg-white p-3 flex-col w-full',
          attributes: const {
            'style':
            'background-color: #ffffff; padding: 12px; display: flex; flex-direction: column; width: 100%; box-sizing: border-box;'
          },
          [
            SocialToolbar(
              imageId: imageId,
              fanzineId: fanzineId,
              shortCode: shortCode,
              fanzineType: fanzineType,
              pageNumber: resolvedPageNumber,
              activeScope: activeScope,
              onOpenGrid: onOpenGrid,
              activeBonusRow: activeGlobalPanel,
              onToggleBonusRow: _handleTogglePanel,
              likedImageIds: likedImageIds,
              initialImageStats: initialImageStats,
              socialButtonVisibility: socialButtonVisibility,
              onToggleButtonVisibility: onToggleSocialButtonVisibility,
              youtubeId: youtubeId,
              isIndiciaPage: isIndiciaPage,
              isGame: (pageData['isGame'] == true) ||
                  (initialImageStats?['isGame'] == true) ||
                  (pageData['templateId']
                      ?.toString()
                      .startsWith('terminal_') ??
                      false),
              authState: authState,
              authBloc: authBloc,
              isEditingMode: isEditingMode,
              allPages: allPages,
              onNewPageInserted: onNewPageInserted != null
                  ? (newImageId) => onNewPageInserted!(newImageId, pageIndex)
                  : null,
            ),
            if (activeGlobalPanel != null &&
                activeGlobalPanel != BonusRowType.settings &&
                isPanelTarget)
              div(
                classes: 'hidden-on-desktop w-full',
                [
                  _buildPanelContent(imageId, activeGlobalPanel!),
                ],
              ),
          ],
        )
      ],
    );
  }

  Component _buildPanelContent(String imageId, BonusRowType activePanel) {
    Component inner;
    String title = "";
    switch (activePanel) {
      case BonusRowType.textReader:
        final preloadedHtml =
        (pageData['textHtml'] ?? pageData['text_html'])?.toString();
        final preloadedText = pageData['text']?.toString();
        title = "";
        inner = TextReaderRowPanel(
          imageId: imageId,
          fanzineId: fanzineId,
          preloadedHtml: preloadedHtml,
          preloadedText: preloadedText,
        );
        break;
      case BonusRowType.comments:
        title = "Comments";
        inner = CommentsRowPanel(
          imageId: imageId,
          fanzineId: fanzineId,
          shortCode: shortCode,
          fanzineTitle: fanzineTitle,
        );
        break;
      case BonusRowType.tags:
        title = "Hashtags & Voting";
        inner = HashtagRowPanel(imageId: imageId);
        break;
      case BonusRowType.rawText:
        title = "Raw OCR Text";
        inner = RawTextRowPanel(imageId: imageId);
        break;
      case BonusRowType.editText:
      case BonusRowType.linkedText:
      case BonusRowType.newPage:
        title = "";
        inner = EditTextRowPanel(
          imageId: imageId,
          fanzineId: fanzineId,
          pageNumber: (pageData['pageNumber'] as num?)?.toInt() ?? (pageIndex + 1),
          allPages: allPages,
          onNewPageInserted: onNewPageInserted != null
              ? (newId) => onNewPageInserted!(newId, pageIndex)
              : null,
        );
        break;
      case BonusRowType.entities:
        title = "";
        inner = EntitiesRowPanel(
          imageId: imageId,
          fanzineId: fanzineId,
          isEditingMode: isEditingMode,
          activeScope: activeScope,
        );
        break;
      case BonusRowType.indicia:
        title = "Issue Indicia";
        inner = IndiciaRowPanel(fanzineId: fanzineId);
        break;
      case BonusRowType.credits:
        title = "Creators";
        inner = CreditsRowPanel(imageId: imageId);
        break;
      case BonusRowType.youtube:
        title = "Video Resource";
        inner = YoutubeRowPanel(imageId: imageId);
        break;
      case BonusRowType.analyticsDashboard:
        title = "Analytics Dashboard";
        inner = AnalyticsRowPanel(imageId: imageId);
        break;
      case BonusRowType.terminal:
        title = "Combat Terminal";
        inner = TerminalRowPanel(imageId: imageId);
        break;
      case BonusRowType.manuscriptEditor:
        title = "";
        inner = ManuscriptEditorRowPanel(
          fanzineId: fanzineId,
          allPages: allPages,
        );
        break;
      case BonusRowType.shareOptions:
        title = "Share & Print Spread";
        inner = ShareRowPanel(
          fanzineId: fanzineId,
          shortCode: shortCode,
          fanzineTitle: fanzineTitle,
          masterIndicia: masterIndicia,
          startMonth: startMonth,
          startYear: startYear,
          hasCover: hasCover,
          pages: allPages.isNotEmpty ? allPages : [pageData],
          pageData: pageData,
          pageIndex: pageIndex,
          preloadedImageStats: preloadedImageStats,
          isTarget: isPanelTarget,
        );
        break;
      default:
        return div([]);
    }

    return PanelContainer(
      title: title,
      type: activePanel,
      child: inner,
    );
  }
}