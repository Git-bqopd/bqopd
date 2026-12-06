import 'dart:async';
import 'package:jaspr/jaspr.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../utils/web_firebase_interop.dart';

/// Represents the single active in-memory manuscript page currently being
/// live-previewed in Column 2 without generating or uploading WebP plates.
class ActiveManuscriptPreview {
  final String sourceFolioId;
  final String? folioTitle;
  final PageLayoutSheet sheet;

  /// 0-based index of [sheet] within its manuscript.
  final int sheetIndex;

  /// Total compiled sheets in this manuscript.
  final int totalSheets;

  /// 0-based index into `FanzineLayout.pages` for the matching Column 2 page card,
  /// or `null` when previewing an unrendered draft page with no page slot yet.
  final int? targetPageIndex;

  /// Monotonically incremented token forcing canvas redraw when content updates.
  final int renderRevision;

  final VoidCallback? onPrevSheet;
  final VoidCallback? onNextSheet;

  const ActiveManuscriptPreview({
    required this.sourceFolioId,
    this.folioTitle,
    required this.sheet,
    required this.sheetIndex,
    required this.totalSheets,
    this.targetPageIndex,
    this.renderRevision = 0,
    this.onPrevSheet,
    this.onNextSheet,
  });
}

/// Renders a single [ActiveManuscriptPreview] onto an in-memory HTML5 `<canvas>`
/// inside a 5:8 page frame with a compact Prev / Next / Close overlay bar.
///
/// Switching pages unmounts or redraws the single canvas immediately so at most
/// one preview page is ever rendered in memory at a time.
class ManuscriptCanvasPreview extends StatefulComponent {
  final ActiveManuscriptPreview preview;
  final VoidCallback? onClose;
  final String canvasId;

  const ManuscriptCanvasPreview({
    required this.preview,
    this.onClose,
    required this.canvasId,
    super.key,
  });

  @override
  State<ManuscriptCanvasPreview> createState() =>
      _ManuscriptCanvasPreviewState();
}

class _ManuscriptCanvasPreviewState extends State<ManuscriptCanvasPreview> {
  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _scheduleDraw();
    }
  }

  @override
  void didUpdateComponent(ManuscriptCanvasPreview oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (kIsWeb &&
        (oldComponent.canvasId != component.canvasId ||
            oldComponent.preview.renderRevision !=
                component.preview.renderRevision ||
            oldComponent.preview.sheetIndex != component.preview.sheetIndex ||
            oldComponent.preview.sourceFolioId !=
                component.preview.sourceFolioId ||
            oldComponent.preview.sheet != component.preview.sheet)) {
      _scheduleDraw();
    }
  }

  void _scheduleDraw() {
    final targetCanvasId = component.canvasId;
    final sheetJson = component.preview.sheet.toJson();
    Future.delayed(Duration.zero, () {
      if (mounted) {
        renderSheetPreviewToCanvas(targetCanvasId, sheetJson);
      }
    });
  }

  @override
  Component build(BuildContext context) {
    return Component.element(
      tag: 'canvas',
      id: component.canvasId,
      attributes: const {
        'width': '1000',
        'height': '1600',
        'style':
            'width: 100%; height: 100%; display: block; object-fit: contain; background: #ffffff;'
      },
    );
  }
}
