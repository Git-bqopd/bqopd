import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../panels/panel_column_templates.dart';
import '../panels/text_reader_panel.dart';
import '../panels/comments_panel.dart';
import '../panels/edit_text_panel.dart';
import '../panels/entities_panel.dart';
import '../panels/raw_text_panel.dart';
import '../panels/indicia_panel.dart';
import '../panels/credits_panel.dart';
import '../panels/youtube_panel.dart';
import '../panels/analytics_panel.dart';
import '../panels/publisher_panel.dart';
import '../panels/terminal_panel.dart';
import '../panels/terminal_admin_panel.dart';
import '../panels/hashtag_panel.dart';
import '../panels/settings_panel.dart';
import '../panels/share_panel.dart';
import '../panels/manuscript_editor_panel.dart';
import '../panels/manuscript_preview_state.dart';
import './edit_text_folio_grouper.dart';

/// Renders the third column for Desktop view in Jaspr.
/// Directly maps each active tool to its dedicated ColumnPanel implementation,
/// forwarding active target highlights and pre-rendered static text HTML
/// for synchronized instant reading.
///
/// For `BonusRowType.editText`, groups manuscript pages by folio (`originFolioId`)
/// so a continuous 24-page folio renders ONE flat-text edit box and a 4-folio zine
/// renders 4 folio edit boxes instead of mounting 20+ duplicate manuscript editors.
class PanelColumnRenderer extends StatelessComponent {
  final String fanzineId;
  final String? shortCode;
  final String? fanzineType;
  final String? fanzineTitle;
  final String? masterIndicia;
  final int? startMonth;
  final int? startYear;
  final bool hasCover;
  final List<Map<String, dynamic>> pages;
  final Map<String, Map<String, dynamic>> preloadedImageStats;
  final BonusRowType activePanel;
  final bool isEditingMode;
  final ToolScope? activeScope;
  final VoidCallback onClose;
  final int targetIndex;
  final void Function(int pageIndex)? onPageCardTap;
  final Map<String, bool>? socialButtonVisibility;
  final void Function(String toolId)? onToggleSocialButtonVisibility;
  final void Function(String newImageId, int afterPageIndex)? onNewPageInserted;
  final ActiveManuscriptPreview? activeManuscriptPreview;
  final void Function(ActiveManuscriptPreview preview)? onPreviewManuscriptSheet;
  final VoidCallback? onClearManuscriptPreview;
  final bool preferManuscriptEditText;
  final bool autoFocusManuscript;
  final VoidCallback? onManuscriptPublished;

  const PanelColumnRenderer({
    required this.fanzineId,
    this.shortCode,
    this.fanzineType,
    this.fanzineTitle,
    this.masterIndicia,
    this.startMonth,
    this.startYear,
    this.hasCover = true,
    required this.pages,
    this.preloadedImageStats = const {},
    required this.activePanel,
    this.isEditingMode = false,
    this.activeScope,
    required this.onClose,
    this.targetIndex = 0,
    this.onPageCardTap,
    this.socialButtonVisibility,
    this.onToggleSocialButtonVisibility,
    this.onNewPageInserted,
    this.activeManuscriptPreview,
    this.onPreviewManuscriptSheet,
    this.onClearManuscriptPreview,
    this.preferManuscriptEditText = false,
    this.autoFocusManuscript = false,
    this.onManuscriptPublished,
    super.key,
  });

  ToolScope get _effectiveScope {
    if (activeScope != null) return activeScope!;
    if (!isEditingMode) return ToolScope.reader;
    if (fanzineType == 'folio' || fanzineType == 'calendar') {
      return ToolScope.editor;
    }
    return ToolScope.curator;
  }

  @override
  Component build(BuildContext context) {
    String title = activePanel.name.toUpperCase();
    if (activePanel == BonusRowType.textReader) title = "";
    if (activePanel == BonusRowType.comments) title = "Comments";
    if (activePanel == BonusRowType.editText) title = "Edit Text";
    if (activePanel == BonusRowType.entities) title = "";
    if (activePanel == BonusRowType.tags) title = "Hashtags & Community Tags";
    if (activePanel == BonusRowType.settings) title = "Toolbar Settings";
    if (activePanel == BonusRowType.newPage) title = "Edit Text";
    if (activePanel == BonusRowType.terminal) title = "Combat Terminal";
    if (activePanel == BonusRowType.terminalAdmin) title = "Terminal Game Admin";
    if (activePanel == BonusRowType.publisher) title = "Publisher";
    if (activePanel == BonusRowType.manuscriptEditor) title = "Folio Manuscript";
    if (activePanel == BonusRowType.shareOptions) title = "Share & Print Spread";

    final bool isSingleton = activePanel == BonusRowType.settings ||
        activePanel == BonusRowType.youtube ||
        activePanel == BonusRowType.terminal ||
        activePanel == BonusRowType.terminalAdmin ||
        activePanel == BonusRowType.analyticsDashboard ||
        activePanel == BonusRowType.publisher ||
        activePanel == BonusRowType.manuscriptEditor;

    if (isSingleton) {
      final int activePageIdx =
          (targetIndex > 0 && targetIndex <= pages.length) ? targetIndex - 1 : 0;
      final activePageData =
          pages.isNotEmpty ? pages[activePageIdx] : <String, dynamic>{};
      final imageId = activePageData['imageId']?.toString() ?? '';
      return SingleWindowColumnLayout(
        title: title,
        onClose: onClose,
        child: _buildSingletonWidget(imageId),
      );
    }

    final int targetPageIndex =
        (targetIndex > 0 && targetIndex <= pages.length) ? targetIndex - 1 : 0;

    // Folio-grouped Edit Text feed: 1 edit box per manuscript folio, 1 per standalone page
    if (activePanel == BonusRowType.editText ||
        activePanel == BonusRowType.linkedText ||
        activePanel == BonusRowType.newPage) {
      return _buildFolioGroupedEditTextColumn(
        title: title,
        targetPageIndex: targetPageIndex,
      );
    }

    // Top Header Widget: Display the unified Issue Place Map above the per-page cards
    final Component? headerWidget = (activePanel == BonusRowType.entities)
        ? EntitiesColumnPanelHeader(fanzineId: fanzineId, pages: pages)
        : null;

    return MultiPageColumnLayout(
      title: title,
      pages: pages,
      headerWidget: headerWidget,
      onClose: onClose,
      targetPageIndex: targetPageIndex,
      onPageCardTap: onPageCardTap,
      indexedPageBuilder: (pageIndex, pageData) =>
          _buildPagePanel(pageIndex, pageData, targetPageIndex),
    );
  }

  Component _buildFolioGroupedEditTextColumn({
    required String title,
    required int targetPageIndex,
  }) {
    final groups = groupPagesForEditText(
      fanzineId: fanzineId,
      fanzineTitle: fanzineTitle,
      pages: pages,
      preloadedImageStats: preloadedImageStats,
      forceIncludeCurrentFolioManuscript: preferManuscriptEditText,
    );

    return div(
      classes: 'w-full h-full flex-col overflow-hidden',
      attributes: const {
        'style':
            'display: flex; flex-direction: column; width: 100%; height: 100%; overflow: hidden; background-color: #e5e5e5;'
      },
      [
        // Column Header
        div(
          classes: 'p-4 bg-white flex-row justify-between items-center',
          attributes: const {
            'style':
                'display: flex; align-items: center; justify-content: space-between; border-bottom: 1px solid #d1d5db; flex-shrink: 0; padding: 16px; background-color: #ffffff;'
          },
          [
            span(
              [Component.text(title)],
              attributes: const {
                'style':
                    'font-weight: bold; font-size: 13px; letter-spacing: 0.8px; text-transform: uppercase; color: #1e293b;'
              },
            ),
            button(
              classes: 'cursor-pointer border-none bg-transparent',
              events: {'click': (e) => onClose()},
              [
                span(
                  classes: 'material-symbols-outlined',
                  [Component.text('close')],
                )
              ],
            )
          ],
        ),
        // Scrollable Folio-Grouped Feed
        div(
          id: 'panel-column-scroll-area',
          classes: 'flex-1 overflow-y-auto p-4',
          attributes: const {
            'style':
                'flex: 1; overflow-y: auto; padding: 16px; background-color: #e5e5e5; -webkit-overflow-scrolling: touch;'
          },
          [
            for (int gIdx = 0; gIdx < groups.length; gIdx++)
              _buildEditTextGroupCard(
                groupIndex: gIdx,
                group: groups[gIdx],
                targetPageIndex: targetPageIndex,
              ),
          ],
        ),
      ],
    );
  }

  Component _buildEditTextGroupCard({
    required int groupIndex,
    required EditTextGroup group,
    required int targetPageIndex,
  }) {
    final bool isTarget = group.pageIndices.isEmpty
        ? (group.isManuscript && group.sourceFolioId == fanzineId)
        : group.containsPageIndex(targetPageIndex);

    final String cardId = group.isManuscript
        ? 'panel-folio-${group.sourceFolioId}'
        : 'panel-page-${group.pageIndices.first}';

    final Component body;
    if (group.isManuscript) {
      final int? focusedSheetIdx =
          isTarget ? group.sheetIndexForPageIndex(targetPageIndex) : null;
      final Map<String, dynamic>? focusedPageMap =
          (isTarget && targetPageIndex >= 0 && targetPageIndex < pages.length)
              ? pages[targetPageIndex]
              : null;
      final int? focusedPageNum = focusedPageMap != null
          ? (focusedPageMap['pageNumber'] as num?)?.toInt() ??
              (targetPageIndex + 1)
          : null;
      final String? focusedPageId = focusedPageMap != null
          ? (focusedPageMap['__id'] ?? focusedPageMap['id'])?.toString()
          : null;
      final String? focusedImageId = focusedPageMap?['imageId']?.toString();

      body = ManuscriptEditorColumnPanel(
        key: ValueKey('ms-col-$groupIndex-${group.sourceFolioId}'),
        fanzineId: group.sourceFolioId,
        editorKey: 'grp_${groupIndex}_${group.sourceFolioId}',
        folioTitle: group.folioTitle,
        allPages: group.sourceFolioId == fanzineId ? pages : group.pages,
        pageIndices: group.pageIndices,
        focusedSheetIndex: focusedSheetIdx,
        focusedPageNumber: focusedPageNum,
        focusedPageId: focusedPageId,
        focusedImageId: focusedImageId,
        activePreview: activeManuscriptPreview,
        onPreviewSheet: onPreviewManuscriptSheet,
        onClearPreview: onClearManuscriptPreview,
        autoFocus: autoFocusManuscript && group.sourceFolioId == fanzineId,
        onManuscriptPublished: onManuscriptPublished,
      );
    } else {
      final int pageIdx = group.pageIndices.first;
      final Map<String, dynamic> pageData = group.pages.first;
      final String imageId = (pageData['imageId'] ?? '').toString();
      body = imageId.isEmpty
          ? div([])
          : EditTextColumnPanel(
              key: ValueKey('edit-col-$pageIdx-$imageId'),
              imageId: imageId,
              fanzineId: fanzineId,
              pageNumber: (pageData['pageNumber'] as num?)?.toInt(),
              allPages: pages,
              onNewPageInserted: onNewPageInserted != null
                  ? (newId) => onNewPageInserted!(newId, pageIdx)
                  : null,
            );
    }

    return div(
      id: cardId,
      classes:
          'panel-page-card bg-white rounded-lg border shadow-md p-5 mb-5 ${isTarget ? "target" : "non-target"}',
      attributes: {
        'style':
            'background-color: #ffffff; border-radius: 8px; padding: 20px; margin-bottom: 20px; transition: all 0.2s ease; ${isTarget ? "border: 2px solid #6750A4; box-shadow: 0 4px 16px rgba(103, 80, 164, 0.16);" : "border: 1px solid #cbd5e1;"}',
      },
      events: {
        'click': (e) {
          if (!isTarget && group.pageIndices.isNotEmpty) {
            onPageCardTap?.call(group.pageIndices.first);
          }
        },
      },
      [
        div(
          classes:
              'flex-row items-center justify-between border-b border-gray-200 pb-2 mb-4',
          attributes: const {
            'style':
                'display: flex; align-items: center; justify-content: space-between; border-bottom: 1px solid #e2e8f0; padding-bottom: 8px; margin-bottom: 16px;'
          },
          [
            span(
              classes: 'text-xs font-bold uppercase tracking-wider',
              attributes: {
                'style':
                    'font-size: 11px; font-weight: bold; color: ${isTarget ? "#6750A4" : "#475569"}; letter-spacing: 0.8px; text-transform: uppercase;',
              },
              [Component.text(group.headerLabel)],
            ),
            if (isTarget)
              span(
                classes: 'text-xs font-bold',
                attributes: const {
                  'style':
                      'font-size: 10px; color: #6750A4; font-weight: bold; letter-spacing: 0.5px; text-transform: uppercase; background-color: #E8DEF8; padding: 2px 8px; border-radius: 10px;',
                },
                [Component.text('ACTIVE')],
              ),
          ],
        ),
        div(
          attributes: const {'style': 'padding: 4px;'},
          [body],
        ),
      ],
    );
  }

  Component _buildSingletonWidget(String imageId) {
    switch (activePanel) {
      case BonusRowType.youtube:
        return YoutubeColumnPanel(imageId: imageId);
      case BonusRowType.analyticsDashboard:
      case BonusRowType.views:
        return AnalyticsColumnPanel(
          fanzineId: fanzineId,
          imageId: imageId,
          pages: pages,
          preloadedStats: preloadedImageStats,
        );
      case BonusRowType.terminal:
        return TerminalColumnPanel(imageId: imageId);
      case BonusRowType.terminalAdmin:
        return const TerminalAdminColumnPanel();
      case BonusRowType.settings:
        return SettingsColumnPanel(
          activeScope: _effectiveScope,
          fanzineType: fanzineType,
          socialButtonVisibility: socialButtonVisibility,
          onToggleButtonVisibility: onToggleSocialButtonVisibility,
        );
      case BonusRowType.publisher:
        return const PublisherColumnPanel();
      case BonusRowType.manuscriptEditor:
        final msIndices = <int>[];
        for (int i = 0; i < pages.length; i++) {
          if (pages[i]['flowSource'] == 'manuscript') {
            msIndices.add(i);
          }
        }
        return div(
          classes: 'bg-white rounded-lg border border-gray-300 shadow-sm p-5',
          attributes: const {
            'style':
                'background-color: #ffffff; border: 1px solid #cbd5e1; border-radius: 8px; padding: 20px;'
          },
          [
            ManuscriptEditorColumnPanel(
              fanzineId: fanzineId,
              editorKey: 'singleton_$fanzineId',
              folioTitle: fanzineTitle,
              allPages: pages,
              pageIndices: msIndices,
              activePreview: activeManuscriptPreview,
              onPreviewSheet: onPreviewManuscriptSheet,
              onClearPreview: onClearManuscriptPreview,
              autoFocus: autoFocusManuscript,
              onManuscriptPublished: onManuscriptPublished,
            ),
          ],
        );
      default:
        return div([Component.text('Singleton panel type not configured.')]);
    }
  }

  Component _buildPagePanel(
    int pageIndex,
    Map<String, dynamic> pageData,
    int targetPageIndex,
  ) {
    final imageId = pageData['imageId'] ?? '';
    if (activePanel == BonusRowType.shareOptions) {
      return ShareColumnPanel(
        fanzineId: fanzineId,
        shortCode: shortCode,
        fanzineTitle: fanzineTitle,
        masterIndicia: masterIndicia,
        startMonth: startMonth,
        startYear: startYear,
        hasCover: hasCover,
        pages: pages,
        pageData: pageData,
        pageIndex: pageIndex,
        preloadedImageStats: preloadedImageStats,
        isTarget: pageIndex == targetPageIndex,
      );
    }

    if (imageId.isEmpty) return div([]);

    switch (activePanel) {
      case BonusRowType.textReader:
        final preloadedHtml =
            (pageData['textHtml'] ?? pageData['text_html'])?.toString();
        final preloadedText = pageData['text']?.toString();
        return TextReaderColumnPanel(
          imageId: imageId,
          fanzineId: fanzineId,
          preloadedHtml: preloadedHtml,
          preloadedText: preloadedText,
        );
      case BonusRowType.comments:
        return CommentsColumnPanel(
          imageId: imageId,
          fanzineId: fanzineId,
          shortCode: shortCode,
          fanzineTitle: fanzineTitle,
        );
      case BonusRowType.editText:
      case BonusRowType.linkedText:
      case BonusRowType.newPage:
        return EditTextColumnPanel(
          imageId: imageId,
          fanzineId: fanzineId,
          pageNumber: (pageData['pageNumber'] as num?)?.toInt(),
          allPages: pages,
          onNewPageInserted: onNewPageInserted != null
              ? (newId) => onNewPageInserted!(newId, pageIndex)
              : null,
        );
      case BonusRowType.entities:
        return EntitiesColumnPanel(
          imageId: imageId,
          fanzineId: fanzineId,
          isEditingMode: isEditingMode,
          activeScope: _effectiveScope,
        );
      case BonusRowType.tags:
        return HashtagColumnPanel(imageId: imageId);
      case BonusRowType.rawText:
        return RawTextColumnPanel(imageId: imageId);
      case BonusRowType.indicia:
        return IndiciaColumnPanel(
          fanzineId: fanzineId,
          isEditingMode: isEditingMode,
        );
      case BonusRowType.credits:
        return CreditsColumnPanel(imageId: imageId);
      default:
        return div([Component.text('Panel type not implemented in column view.')]);
    }
  }
}
