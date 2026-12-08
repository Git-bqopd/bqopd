import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../repositories/repositories.dart';
import '../../utils/publisher_capacity_helper.dart';
import '../../utils/publisher_compiler.dart';
import '../../utils/web_utils.dart';
import './manuscript_editor_panel.dart';

/// Helper to calculate Levenshtein distance for AI baseline training data.
int calculateEditDistance(String s1, String s2) {
  if (s1 == s2) return 0;
  if (s1.isEmpty) return s2.length;
  if (s2.isEmpty) return s1.length;

  List<int> v0 = List<int>.generate(s2.length + 1, (i) => i);
  List<int> v1 = List<int>.filled(s2.length + 1, 0);

  for (int i = 0; i < s1.length; i++) {
    v1[0] = i + 1;
    for (int j = 0; j < s2.length; j++) {
      int cost = (s1[i] == s2[j]) ? 0 : 1;
      v1[j + 1] = math.min(v1[j] + 1, math.min(v0[j + 1] + 1, v0[j] + cost));
    }
    for (int j = 0; j <= s2.length; j++) {
      v0[j] = v1[j];
    }
  }
  return v1[s2.length];
}

/// Dedicated inline drawer (bonusRow) unified editor for page text, markdown layouts,
/// wikilinks, gallery assets, and live baseline-grid capacity.
class EditTextRowPanel extends StatelessComponent {
  final String imageId;
  final String? fanzineId;
  final int? pageNumber;
  final List<Map<String, dynamic>> allPages;
  final void Function(String newImageId)? onNewPageInserted;

  const EditTextRowPanel({
    required this.imageId,
    this.fanzineId,
    this.pageNumber,
    this.allPages = const [],
    this.onNewPageInserted,
    super.key,
  });

  @override
  Component build(BuildContext context) {
    return _UnifiedEditTextEditor(
      imageId: imageId,
      fanzineId: fanzineId,
      pageNumber: pageNumber,
      allPages: allPages,
      onNewPageInserted: onNewPageInserted,
      isColumnLayout: false,
    );
  }
}

/// Dedicated desktop 3rd column (bonusColumn) unified editor for page text, markdown layouts,
/// wikilinks, gallery assets, and live baseline-grid capacity.
class EditTextColumnPanel extends StatelessComponent {
  final String imageId;
  final String? fanzineId;
  final int? pageNumber;
  final List<Map<String, dynamic>> allPages;
  final void Function(String newImageId)? onNewPageInserted;

  const EditTextColumnPanel({
    required this.imageId,
    this.fanzineId,
    this.pageNumber,
    this.allPages = const [],
    this.onNewPageInserted,
    super.key,
  });

  @override
  Component build(BuildContext context) {
    return _UnifiedEditTextEditor(
      imageId: imageId,
      fanzineId: fanzineId,
      pageNumber: pageNumber,
      allPages: allPages,
      onNewPageInserted: onNewPageInserted,
      isColumnLayout: true,
    );
  }
}

/// Unified stateful editor shared by [EditTextRowPanel] and [EditTextColumnPanel].
class _UnifiedEditTextEditor extends StatefulComponent {
  final String imageId;
  final String? fanzineId;
  final int? pageNumber;
  final List<Map<String, dynamic>> allPages;
  final void Function(String newImageId)? onNewPageInserted;
  final bool isColumnLayout;

  const _UnifiedEditTextEditor({
    required this.imageId,
    this.fanzineId,
    this.pageNumber,
    this.allPages = const [],
    this.onNewPageInserted,
    required this.isColumnLayout,
  });

  @override
  State<_UnifiedEditTextEditor> createState() => _UnifiedEditTextEditorState();
}

class _UnifiedEditTextEditorState extends State<_UnifiedEditTextEditor> {
  String _textValue = '';
  String _aiBaselineText = '';
  bool _loading = true;
  bool _isSaving = false;
  bool _isSplittingOverflow = false;
  String _statusMessage = '';
  bool _isError = false;
  Timer? _statusTimer;
  bool _isTemplate = false;
  bool _detachedOverride = false;

  List<Map<String, dynamic>> _userImages = [];
  bool _loadingImages = true;
  dynamic _imagesUnsub;

  String get _textareaId => component.isColumnLayout
      ? 'edit-text-textarea-${component.imageId}'
      : 'edit-text-row-textarea-${component.imageId}';

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _loadText();
      _listenToUserImages();
    }
  }

  @override
  void didUpdateComponent(_UnifiedEditTextEditor oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.imageId != component.imageId && kIsWeb) {
      _detachedOverride = false;
      _loadText();
    }
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _imagesUnsub?.cancel();
    super.dispose();
  }

  Future<void> _loadText() async {
    if (component.imageId.isEmpty) {
      setState(() {
        _textValue = '';
        _loading = false;
      });
      return;
    }

    if (!mounted) return;
    setState(() => _loading = true);

    try {
      final res = await fsGetDoc('images/${component.imageId}');
      final doc = jsonDecode(res);
      if (doc['exists'] == true && mounted) {
        final data = doc['data'] as Map<String, dynamic>;
        setState(() {
          _textValue = data['text_linked'] ??
              data['text_corrected'] ??
              data['text_raw'] ??
              data['text'] ??
              '';
          _aiBaselineText = data['text_corrected_ai'] ?? '';
          _isTemplate = data['type'] == 'template' ||
              data['templateId'] == 'basic_text' ||
              data['isGenerated'] == true;
          _loading = false;
        });
      } else if (mounted) {
        setState(() {
          _textValue = '';
          _loading = false;
        });
      }
    } catch (e) {
      print('[EDIT TEXT PANEL ERROR] Loading failed: $e');
      if (mounted) {
        setState(() {
          _textValue = '';
          _loading = false;
        });
      }
    }
  }

  void _listenToUserImages() {
    _imagesUnsub?.cancel();
    _imagesUnsub = null;
    final uid = getCurrentUserId();
    if (uid == null) {
      setState(() {
        _userImages = [];
        _loadingImages = false;
      });
      return;
    }

    _imagesUnsub = fsListenQuery(
      'images',
      'uploaderId',
      '==',
      jsonEncode(uid),
      '',
      false,
      (String jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr);
          final images = decoded.map((d) {
            final data = d['data'] as Map<String, dynamic>;
            data['id'] = d['id'];
            return data;
          }).toList();
          if (mounted) {
            setState(() {
              _userImages = images;
              _loadingImages = false;
            });
          }
        } catch (_) {}
      },
    );
  }

  List<String> _extractManualEntities(String text) {
    final regex = RegExp(r'\[\[(.*?)\]\]');
    final matches = regex.allMatches(text);
    final List<String> manualEntities = [];
    for (final m in matches) {
      final content = m.group(1) ?? '';
      final parts = content.split('|');
      if (parts.isNotEmpty && parts[0].trim().isNotEmpty) {
        manualEntities.add(parts[0].trim());
      }
    }
    return manualEntities;
  }

  Future<void> _persistPageText(String textToSave) async {
    final manualEntities = _extractManualEntities(textToSave);
    final referencedCommentIds =
        CommentMarkupParser.extractReferencedCommentIds(textToSave);
    final commentMetadata = referencedCommentIds.isEmpty
        ? const <String, CommentMarkupMetadata>{}
        : await PublisherCompiler.fetchCommentMetadataMap(referencedCommentIds);

    // Genesis write-back vs. Reprint local override for {{COMMENT}} / {{REPLY}} blocks
    if (referencedCommentIds.isNotEmpty) {
      await PublisherCompiler.syncCommentMarkupOnSave(
        targetImageId: component.imageId,
        markdown: textToSave,
        knownMetadata: commentMetadata,
      );
    }

    final updates = <String, dynamic>{
      'text': textToSave,
      'text_corrected': textToSave,
      'text_linked': textToSave,
      'referencedCommentIds': referencedCommentIds,
      'detected_entities': manualEntities,
      'needs_linking': false,
    };

    if (_aiBaselineText.isNotEmpty) {
      final int score = calculateEditDistance(_aiBaselineText, textToSave);
      updates['human_correction_score'] = score;
      if (score > 0) {
        updates['isTrainingData'] = true;
      }
    }

    if (_isTemplate) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Re-compiling WebP page layouts...';
        });
      }
      final fanzineId = component.fanzineId ?? 'unknown_fanzine';
      final compiledUrls = await PublisherCompiler.compileAndPublish(
        fanzineId: fanzineId,
        imageId: component.imageId,
        text: textToSave,
        commentMetadata: commentMetadata,
      );
      updates.addAll(compiledUrls);
    } else if (referencedCommentIds.isNotEmpty) {
      final fanzineId = component.fanzineId ?? '';
      final resolvedForHtml = await PublisherCompiler.prepareTextForCompilation(
        fanzineId: fanzineId,
        text: textToSave,
      );
      final rebuiltHtml = TextHtmlRenderer.renderToHtml(
        resolvedForHtml,
        commentMetadata: commentMetadata,
      );
      if (rebuiltHtml.isNotEmpty) {
        updates['text_html'] = rebuiltHtml;
      }
    }

    await fsUpdateDoc('images/${component.imageId}', jsonEncode(updates));

    if (component.fanzineId != null && manualEntities.isNotEmpty) {
      await fsUpdateDoc(
        'fanzines/${component.fanzineId}',
        jsonEncode({
          'draftEntities': WebFieldValue.arrayUnion(manualEntities),
        }),
      );
    }
  }

  Future<void> _saveText() async {
    if (component.imageId.isEmpty || _isSaving || _isSplittingOverflow) return;

    setState(() {
      _isSaving = true;
      _statusMessage = component.isColumnLayout
          ? 'Saving text and updating wikilinks...'
          : 'Saving page text and links...';
      _isError = false;
    });

    try {
      await _persistPageText(_textValue);
      if (mounted) {
        setState(() {
          _isSaving = false;
          _statusMessage = component.isColumnLayout
              ? 'Saved page text and wikilinks!'
              : 'Saved successfully!';
          _isError = false;
        });
        _resetStatusTimer();
      }
    } catch (e) {
      print('[EDIT TEXT PANEL ERROR] Save failed: $e');
      if (mounted) {
        setState(() {
          _isSaving = false;
          _statusMessage = 'Failed to save: ${e.toString()}';
          _isError = true;
        });
      }
    }
  }

  Future<void> _splitOverflowToNextPage(
    Map<String, Map<String, dynamic>> shortNameImages,
  ) async {
    if (component.imageId.isEmpty ||
        _isSaving ||
        _isSplittingOverflow ||
        component.fanzineId == null ||
        component.fanzineId!.isEmpty) {
      return;
    }

    final split = splitOverflowText(_textValue, shortNameImages: shortNameImages);
    if (split.overflowText.isEmpty) {
      setState(() {
        _statusMessage = 'Text already fits on 1 page.';
        _isError = false;
      });
      _resetStatusTimer();
      return;
    }

    setState(() {
      _isSplittingOverflow = true;
      _statusMessage = 'Splitting overflow onto a new page...';
      _isError = false;
    });

    try {
      // 1. Trim current page text to Page 1 capacity and recompile it
      setTextareaValueById(_textareaId, split.page1Text);
      setState(() {
        _textValue = split.page1Text;
      });
      await _persistPageText(split.page1Text);

      // 2. Insert the overflow text as a new publisher page right after this page
      final fanzinePages = component.allPages
          .map((p) => FanzinePage.fromMap(
                (p['__id'] ?? p['id'] ?? '').toString(),
                p,
              ))
          .toList();
      final int idxInAll =
          fanzinePages.indexWhere((p) => p.imageId == component.imageId);
      final int afterPageNum = component.pageNumber ??
          (idxInAll != -1 ? fanzinePages[idxInAll].pageNumber : fanzinePages.length);

      final String newImageId = await createFanzineRepository().insertPublisherPage(
        component.fanzineId!,
        afterPageNum,
        split.overflowText,
        fanzinePages,
      );

      if (!mounted) return;
      setState(() {
        _isSplittingOverflow = false;
        _statusMessage = 'Split overflow to next page!';
        _isError = false;
      });
      _resetStatusTimer();

      if (newImageId.isNotEmpty && component.onNewPageInserted != null) {
        component.onNewPageInserted!(newImageId);
      }
    } catch (e) {
      print('[EDIT TEXT PANEL ERROR] Split overflow failed: $e');
      if (mounted) {
        setState(() {
          _isSplittingOverflow = false;
          _statusMessage = 'Split failed: ${e.toString()}';
          _isError = true;
        });
      }
    }
  }

  void _resetStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = Timer(const Duration(seconds: 4), () {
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
      _textValue,
      snippet,
      wrapPrefix: wrapPrefix,
      wrapSuffix: wrapSuffix,
      ensureNewlineBefore: ensureNewlineBefore,
    );
    setState(() {
      _textValue = next;
    });
  }

  void _insertImageAsset(String shortName) {
    _insertSnippet('\n{{$shortName}}\n');
  }

  void _insertTemplateAsset(String shortName, int templateNum) {
    _insertSnippet('\n{{$templateNum|$shortName|Caption text}}\n');
  }

  @override
  Component build(BuildContext context) {
    // 3.1.2 EditTextPanel Integration:
    // If a user clicks on a page in Columns 1/2 whose `flowSource == 'manuscript'`,
    // open the Manuscript Editor (with sheet banner & secondary "Detach as Standalone Page" action)
    // rather than silently detaching it as an isolated 1-page overflow box.
    if (!_detachedOverride &&
        component.fanzineId != null &&
        component.fanzineId!.isNotEmpty) {
      Map<String, dynamic>? matchedPageMap;
      int manuscriptSeqIdx = 0;
      int? matchedManuscriptSeqIdx;

      for (final p in component.allPages) {
        final bool isMs = p['flowSource'] == 'manuscript';
        final String pImgId = (p['imageId'] ?? '').toString();
        final int? pNum = (p['pageNumber'] as num?)?.toInt();
        final bool matches = (component.imageId.isNotEmpty &&
                pImgId == component.imageId) ||
            (component.pageNumber != null &&
                pNum != null &&
                pNum == component.pageNumber);

        if (matches) {
          matchedPageMap = p;
          if (isMs) {
            matchedManuscriptSeqIdx =
                (p['manuscriptSheetIndex'] as num?)?.toInt() ?? manuscriptSeqIdx;
          }
          break;
        }
        if (isMs) {
          manuscriptSeqIdx++;
        }
      }

      if (matchedPageMap != null && matchedPageMap['flowSource'] == 'manuscript') {
        final String pageId =
            (matchedPageMap['__id'] ?? matchedPageMap['id'] ?? '').toString();
        final int? pageNum =
            (matchedPageMap['pageNumber'] as num?)?.toInt() ??
                component.pageNumber;

        if (component.isColumnLayout) {
          return ManuscriptEditorColumnPanel(
            fanzineId: component.fanzineId!,
            allPages: component.allPages,
            focusedSheetIndex: matchedManuscriptSeqIdx,
            focusedPageNumber: pageNum,
            focusedPageId: pageId,
            focusedImageId: component.imageId,
            onDetachFocusedPage: () {
              if (mounted) {
                setState(() {
                  _detachedOverride = true;
                });
              }
            },
          );
        } else {
          return ManuscriptEditorRowPanel(
            fanzineId: component.fanzineId!,
            allPages: component.allPages,
            focusedSheetIndex: matchedManuscriptSeqIdx,
            focusedPageNumber: pageNum,
            focusedPageId: pageId,
            focusedImageId: component.imageId,
            onDetachFocusedPage: () {
              if (mounted) {
                setState(() {
                  _detachedOverride = true;
                });
              }
            },
          );
        }
      }
    }

    if (_loading) {
      return div(
        [
          div([], classes: 'skeleton-line shimmer-bg', attributes: const {'style': 'height: 12px; border-radius: 4px; width: 100%;'}),
          div([], classes: 'skeleton-line medium shimmer-bg', attributes: const {'style': 'height: 12px; border-radius: 4px; width: 85%;'}),
          if (component.isColumnLayout)
            div([], classes: 'skeleton-line shimmer-bg', attributes: const {'style': 'height: 12px; border-radius: 4px; width: 70%;'}),
        ],
        classes: 'flex-col gap-2 py-4',
        attributes: const {'style': 'display: flex; flex-direction: column; gap: 8px; width: 100%;'},
      );
    }

    final folioImages = _userImages.where((img) {
      if (component.fanzineId == null || component.fanzineId!.isEmpty) {
        return false;
      }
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

    final Map<String, String> imageShortNames = {};
    final Map<String, Map<String, dynamic>> shortNameImages = {};
    for (int i = 0; i < folioImages.length; i++) {
      final String id = folioImages[i]['id'] ?? '';
      if (id.isNotEmpty) {
        final shortName = 'img${(i + 1).toString().padLeft(2, '0')}';
        imageShortNames[id] = shortName;
        shortNameImages[shortName] = folioImages[i];
      }
    }

    final PublisherPageCapacity? capacity = _isTemplate
        ? analyzePublisherCapacity(_textValue, shortNameImages: shortNameImages)
        : null;

    final bool isBusy = _isSaving || _isSplittingOverflow;
    final String saveLabel = _isSaving
        ? 'Saving...'
        : (component.isColumnLayout ? 'Save Text & Links' : 'Save Text');

    return div(
      [
        if (component.isColumnLayout)
          div(
            [
              span([Component.text('EDIT TEXT & WIKILINKS')], attributes: const {
                'style':
                    'font-size: 11px; font-weight: bold; color: #475569; letter-spacing: 0.5px; text-transform: uppercase;'
              }),
              span([Component.text('Format markdown, insert gallery images & [[Name]]')], attributes: const {
                'style': 'font-size: 10px; color: #94a3b8;'
              }),
            ],
            attributes: const {
              'style':
                  'display: flex; justify-content: space-between; align-items: baseline; margin-bottom: 8px; width: 100%; flex-wrap: wrap; gap: 4px;'
            },
          ),

        // Quick-insert formatting chips
        _buildFormattingChips(),

        // Auto-growing markdown & wikilink textarea
        div(
          [
            textarea(
              id: _textareaId,
              classes: 'border border-gray-300 rounded-md',
              attributes: {
                'placeholder':
                    'Type page text here. Use markdown (# H1, ## H2, ---) or [[Wiki-Links]] to tag profiles directly.',
                'oninput': 'this.parentNode.dataset.replicatedValue = this.value',
                if (component.isColumnLayout) 'style': 'min-height: 140px;',
              },
              events: {
                'input': (e) {
                  setState(() {
                    _textValue = getInputValue(e);
                  });
                }
              },
              [Component.text(_textValue)],
            )
          ],
          classes: 'grow-wrap',
          attributes: {
            'data-replicated-value': _textValue,
          },
        ),

        // Live Capacity / Overflow Gauge (Zero-Latency Pure Dart)
        if (capacity != null) _buildCapacityIndicator(capacity, shortNameImages, isBusy),

        // Status message + Save button
        div(
          [
            span(
              [Component.text(_statusMessage)],
              classes: _isError
                  ? 'text-xs text-red-500 font-bold'
                  : 'text-xs text-green-600 font-bold',
            ),
            button(
              [Component.text(saveLabel)],
              classes: 'btn-primary nav-pill mb-0',
              attributes: {
                'style':
                    'padding: 8px ${component.isColumnLayout ? "18px" : "16px"}; font-size: 12px; height: 32px; display: inline-flex; align-items: center; width: auto; background-color: #6750A4; border: none; border-radius: 50px; color: white; cursor: pointer;',
                if (isBusy) 'disabled': 'true'
              },
              events: {
                'click': (e) => _saveText(),
              },
            )
          ],
          classes: 'flex flex-row justify-between items-center mt-3',
          attributes: const {
            'style':
                'display: flex; flex-direction: row; justify-content: space-between; align-items: center; margin-top: 12px; gap: 8px;'
          },
        ),

        // Gallery Asset Picker
        if (component.fanzineId != null && component.fanzineId!.isNotEmpty) ...[
          div([], attributes: const {'style': 'height: 1px; background-color: #eee; margin: 12px 0 8px 0;'}),
          _buildGalleryPicker(folioImages, imageShortNames),
        ],
      ],
      classes: 'flex-col text-left',
      attributes: const {
        'style': 'display: flex; flex-direction: column; width: 100%;'
      },
    );
  }

  Component _buildFormattingChips() {
    const chipStyle =
        'background-color: #f1f5f9; color: #334155; border: 1px solid #cbd5e1; border-radius: 14px; padding: 3px 9px; font-size: 10px; font-weight: 600; font-family: monospace; cursor: pointer; line-height: 1.4;';

    return div(
      [
        button(
          [Component.text('# H1')],
          attributes: const {'type': 'button', 'style': chipStyle, 'title': 'Insert Heading 1'},
          events: {'click': (e) => _insertSnippet('# ', ensureNewlineBefore: true)},
        ),
        button(
          [Component.text('## H2')],
          attributes: const {'type': 'button', 'style': chipStyle, 'title': 'Insert Heading 2'},
          events: {'click': (e) => _insertSnippet('## ', ensureNewlineBefore: true)},
        ),
        button(
          [Component.text('--- Rule')],
          attributes: const {'type': 'button', 'style': chipStyle, 'title': 'Insert Horizontal Rule'},
          events: {'click': (e) => _insertSnippet('\n---\n')},
        ),
        button(
          [Component.text('{{COLUMN_BREAK}}')],
          attributes: const {'type': 'button', 'style': chipStyle, 'title': 'Jump to Next Column'},
          events: {'click': (e) => _insertSnippet('\n{{COLUMN_BREAK}}\n')},
        ),
        button(
          [Component.text('[[Person]]')],
          attributes: const {'type': 'button', 'style': chipStyle, 'title': 'Tag a Person or Place Wiki-Link'},
          events: {
            'click': (e) => _insertSnippet('Name', wrapPrefix: '[[', wrapSuffix: ']]'),
          },
        ),
      ],
      attributes: const {
        'style':
            'display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 8px; width: 100%;'
      },
    );
  }

  Component _buildCapacityIndicator(
    PublisherPageCapacity capacity,
    Map<String, Map<String, dynamic>> shortNameImages,
    bool isBusy,
  ) {
    final double pct =
        (capacity.linesUsedOnPage / capacity.maxLinesPerPage * 100.0).clamp(0.0, 100.0);
    final bool isOverflow = capacity.isOverflowing;
    final bool isNearFull = !isOverflow && pct >= 85.0;
    final String barColor = isOverflow
        ? '#dc2626'
        : isNearFull
            ? '#d97706'
            : '#6750A4';
    final String textColor = isOverflow
        ? '#b91c1c'
        : isNearFull
            ? '#b45309'
            : '#475569';

    return div(
      [
        div(
          [
            span(
              [
                Component.text(
                  'Column ${capacity.currentColumn} of ${capacity.totalColumns} · ${capacity.linesUsedOnPage} / ${capacity.maxLinesPerPage} lines used',
                ),
              ],
              attributes: {
                'style': 'font-size: 11px; font-weight: 600; color: $textColor;'
              },
            ),
            span(
              [
                Component.text(
                  isOverflow
                      ? 'Page 1 full (+${capacity.overflowLines} overflow)'
                      : '${capacity.maxLinesPerPage - capacity.linesUsedOnPage} left',
                ),
              ],
              attributes: {
                'style': 'font-size: 10px; color: ${isOverflow ? "#dc2626" : "#64748b"}; font-weight: ${isOverflow ? "bold" : "normal"};'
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
                    'height: 100%; width: ${pct.toStringAsFixed(1)}%; background-color: $barColor; border-radius: 3px; transition: width 0.12s ease;'
              },
            )
          ],
          attributes: const {
            'style':
                'width: 100%; height: 5px; background-color: #e2e8f0; border-radius: 3px; overflow: hidden;'
          },
        ),
        if (isOverflow)
          div(
            [
              span(
                [
                  Component.text(
                    "Overflows by ${capacity.overflowLines} ${capacity.overflowLines == 1 ? 'line' : 'lines'} — click 'Split Overflow to Next Page' or trim text",
                  ),
                ],
                attributes: const {
                  'style':
                      'font-size: 11px; font-weight: 600; color: #991b1b; line-height: 1.35;'
                },
              ),
              button(
                [
                  Component.text(
                    _isSplittingOverflow
                        ? 'Splitting...'
                        : 'Split Overflow to Next Page',
                  ),
                ],
                attributes: {
                  'type': 'button',
                  'style':
                      'align-self: flex-start; background-color: #dc2626; color: #ffffff; border: none; border-radius: 16px; padding: 5px 12px; font-size: 11px; font-weight: bold; cursor: pointer;',
                  if (isBusy) 'disabled': 'true',
                },
                events: {
                  'click': (e) => _splitOverflowToNextPage(shortNameImages),
                },
              ),
            ],
            attributes: const {
              'style':
                  'display: flex; flex-direction: column; gap: 6px; margin-top: 8px; padding: 8px 10px; background-color: #fef2f2; border: 1px solid #fecaca; border-radius: 6px;'
            },
          ),
      ],
      attributes: const {
        'style':
            'display: flex; flex-direction: column; width: 100%; margin-top: 10px;'
      },
    );
  }

  Component _buildGalleryPicker(
    List<Map<String, dynamic>> folioImages,
    Map<String, String> imageShortNames,
  ) {
    final String minTileWidth = component.isColumnLayout ? '76px' : '64px';

    return div(
      [
        p(
          [Component.text('INSERT FROM YOUR GALLERY')],
          attributes: const {
            'style':
                'font-size: 10px; font-weight: bold; color: #888; margin: 0 0 8px 0;'
          },
        ),
        if (_loadingImages)
          div(
            [],
            classes: 'skeleton-line shimmer-bg',
            attributes: const {
              'style': 'height: 16px; width: 100%; border-radius: 4px;'
            },
          )
        else if (folioImages.isEmpty)
          p(
            [Component.text('No images in this folio.')],
            classes: 'text-xs text-gray italic',
          )
        else
          div(
            [
              for (var img in folioImages)
                div(
                  [
                    div(
                      [],
                      attributes: {
                        'style':
                            'width: 100%; aspect-ratio: 5/8; background-color: #f1f1f1; background-image: url("${img['gridUrl'] ?? img['fileUrl'] ?? ''}"); background-size: cover; background-position: center; border-radius: 4px; border: 1px solid #ddd; cursor: pointer;'
                      },
                      events: {
                        'click': (e) => _insertImageAsset(
                              imageShortNames[img['id']] ?? 'img',
                            ),
                      },
                    ),
                    span(
                      [Component.text('{{${imageShortNames[img['id']] ?? 'img'}}}')],
                      attributes: const {
                        'style':
                            'font-size: 9px; color: #6750A4; font-family: monospace;'
                      },
                    ),
                    button(
                      [Component.text('+ T1')],
                      attributes: const {
                        'type': 'button',
                        'style': 'font-size: 8px; cursor: pointer;'
                      },
                      events: {
                        'click': (e) => _insertTemplateAsset(
                              imageShortNames[img['id']] ?? 'img',
                              1,
                            ),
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
                  'display: grid; grid-template-columns: repeat(auto-fill, minmax($minTileWidth, 1fr)); gap: 10px; width: 100%;'
            },
          ),
      ],
      classes: 'flex-col gap-2',
    );
  }
}

/// Backwards-compatible alias for the default row panel
typedef EditTextPanel = EditTextRowPanel;
