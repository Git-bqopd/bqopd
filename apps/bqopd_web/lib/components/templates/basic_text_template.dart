import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';

/// Highly authentic HTML/CSS-driven Web rendering of the 2000x3200 Publisher text template.
/// Replicates multi-column text flow on the strict 63-row (49px) baseline grid,
/// custom heading styles with Anton (60/46/40), body/bullet/caption text with Arimo (40),
/// and full-column-width natural-aspect-ratio images.
class BasicTextTemplate extends StatelessComponent {
  final String textContent;

  /// Preview baseline row height in CSS pixels (proportionally scaled from 49px plate row).
  static const int _kPreviewRowPx = 18;

  const BasicTextTemplate({required this.textContent, super.key});

  @override
  Component build(BuildContext context) {
    final parsedParagraphs = _parseMarkdownBlocks(textContent);

    return div(
      classes: 'basic-text-template-paper',
      attributes: const {
        'style':
        'width: 100%; height: 100%; background: #ffffff; border: 8px solid #000000; '
            'box-sizing: border-box; padding: 24px; display: flex; flex-direction: column; '
            'overflow: hidden; font-family: "Arimo", sans-serif; position: relative;'
      },
      [
        div(
          classes: 'template-content-columns',
          attributes: const {
            'style':
            'column-count: 3; column-gap: 36px; column-rule: 4px solid #000000; '
                'height: 100%; width: 100%; box-sizing: border-box; text-align: justify; '
                'overflow: hidden; line-height: 18px;'
          },
          parsedParagraphs,
        )
      ],
    );
  }

  /// Strips optional dimension parameter tokens (`WxH`, `width=...`, `height=...`, `ratio=...`)
  /// from Template 1 caption segments so only the visible caption text is displayed.
  String _stripDimensionTokens(String raw) {
    final segments = raw
        .split('|')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .where((s) => !RegExp(
      r'^(?:\d+\s*[xX]\s*\d+|(?:width|height|ratio|aspectRatio)=\d+(?:\.\d+)?)$',
      caseSensitive: false,
    ).hasMatch(s))
        .toList();
    return segments.join(' | ');
  }

  List<Component> _parseMarkdownBlocks(String rawText) {
    final List<Component> elements = [];
    final lines = rawText.split('\n');
    final hrRegex = RegExp(r'^(?:-{3,}|\*{3,}|_{3,})$');
    String currentParagraph = "";
    int currentRow = 0; // Track vertical row lines on the baseline grid
    bool forceNextColumn = false;

    void commitParagraph() {
      final pText = currentParagraph.trim();
      if (pText.isEmpty) return;

      final imageRegex = RegExp(r'^(?:\{\{|\[\[)IMAGE(?::\s*(.*?))?(?:\}\}|\]\])$', caseSensitive: false);
      final templateRegex = RegExp(r'^(?:\{\{|\[\[)TEMPLATE_(\d+):\s*([^|]+)\s*\|\s*(.*?)(?:\}\}|\]\])$', caseSensitive: false);
      final colBreakRegex = RegExp(r'^(?:\{\{|\[\[)COLUMN_BREAK(?:\}\}|\]\])$', caseSensitive: false);

      final imageMatch = imageRegex.firstMatch(pText);
      final templateMatch = templateRegex.firstMatch(pText);
      final colBreakMatch = colBreakRegex.firstMatch(pText);

      if (colBreakMatch != null || pText.toLowerCase() == 'column-break' || pText.toLowerCase() == 'column_break') {
        forceNextColumn = true;
        currentRow = 0;
      } else if (hrRegex.hasMatch(pText)) {
        final String hrStyle =
            'border: 0; border-top: 2px solid #000000; width: 100%; height: 0; '
            'margin: 8px 0 10px 0; break-inside: avoid;'
            '${forceNextColumn ? " break-before: column;" : ""}';
        elements.add(
          hr(
            attributes: {'style': hrStyle},
          ),
        );
        currentRow += 1;
        forceNextColumn = false;
      } else if (templateMatch != null) {
        final templateNum = templateMatch.group(1) ?? '1';
        final url = templateMatch.group(2)?.trim() ?? '';
        final restContent = templateMatch.group(3)?.trim() ?? '';
        String caption = restContent;
        int? targetRow;

        final rowMatch = RegExp(r'^row=(\d+)\s*\|\s*(.*)$', caseSensitive: false).firstMatch(restContent);
        if (rowMatch != null) {
          targetRow = int.tryParse(rowMatch.group(1) ?? '');
          caption = rowMatch.group(2)!.trim();
        }
        caption = _stripDimensionTokens(caption);

        if (templateNum == '1') {
          const int imgRows = 8;
          final int captionRows = caption.isEmpty ? 0 : (caption.length / 42).ceil();
          bool hasRowOffset = false;

          if (targetRow != null) {
            final int targetTopRow = targetRow - imgRows;
            if (currentRow < targetTopRow) {
              hasRowOffset = true;
              final int blankRows = targetTopRow - currentRow;
              elements.add(
                div(
                  attributes: {
                    'style': 'break-before: column; height: ${blankRows * _kPreviewRowPx}px; width: 100%;',
                  },
                  [],
                ),
              );
            }
            currentRow = targetRow + captionRows;
          } else {
            currentRow += imgRows + captionRows;
          }

          final String wrapperStyle =
              'display: block; width: 100%; break-after: column; ${hasRowOffset ? "" : "break-before: column;"}';

          elements.add(
            div(
              attributes: {
                'style': wrapperStyle,
              },
              [
                div(
                  classes: 'template-span-all-container',
                  attributes: const {
                    'style':
                    'width: 100%; margin: 0 0 18px 0; display: flex; flex-direction: column; '
                        'align-items: stretch; overflow: hidden; background: #ffffff; break-inside: avoid;'
                  },
                  [
                    if (url.isNotEmpty)
                      img(
                        src: url,
                        attributes: const {
                          'style':
                          'width: 100%; max-width: 100%; height: auto; display: block; object-fit: contain;'
                        },
                      ),
                    if (caption.isNotEmpty)
                      div(
                        attributes: const {
                          'style': 'padding-top: 0; text-align: left;'
                        },
                        [
                          p(
                            [Component.text(caption)],
                            attributes: const {
                              'style':
                              'font-family: "Arimo", sans-serif; font-size: 14.5px; color: #1a1a1a; '
                                  'margin: 0; line-height: 18px;'
                            },
                          )
                        ],
                      )
                  ],
                )
              ],
            ),
          );
          forceNextColumn = true;
          currentRow = 0;
        } else {
          elements.add(p([Component.text('Unknown Template $templateNum: $caption')]));
        }
      } else if (imageMatch != null) {
        final rawArg = imageMatch.group(1)?.trim() ?? '';
        final url = rawArg.split('|').first.trim();
        final finalUrl = url.isNotEmpty
            ? url
            : 'https://placehold.co/600x400/png?text=Image+Asset';
        final String styleStr =
            'width: 100%; max-width: 100%; height: auto; margin: 0 0 18px 0; '
            'display: block; object-fit: contain; break-inside: avoid;'
            '${forceNextColumn ? " break-before: column;" : ""}';
        elements.add(
          img(
            src: finalUrl,
            attributes: {'style': styleStr},
          ),
        );
        currentRow += 10;
        forceNextColumn = false;
      } else if (pText.startsWith('### ')) {
        // H3: 40px Anton on plate -> 1 row (18px) per line + 1 blank row
        final String styleStr =
            'font-family: "Anton", sans-serif; font-size: 14.5px; margin: 0 0 18px 0; '
            'text-transform: uppercase; letter-spacing: 0.4px; line-height: 18px; break-inside: avoid;'
            '${forceNextColumn ? " break-before: column;" : ""}';
        elements.add(
          h3(
            [Component.text(pText.substring(4).trim())],
            attributes: {'style': styleStr},
          ),
        );
        currentRow += 2;
        forceNextColumn = false;
      } else if (pText.startsWith('## ')) {
        // H2: 46px Anton on plate -> 1 row (18px) per line + 1 blank row
        final String styleStr =
            'font-family: "Anton", sans-serif; font-size: 17px; margin: 0 0 18px 0; '
            'text-transform: uppercase; letter-spacing: 0.4px; line-height: 18px; break-inside: avoid;'
            '${forceNextColumn ? " break-before: column;" : ""}';
        elements.add(
          h2(
            [Component.text(pText.substring(3).trim())],
            attributes: {'style': styleStr},
          ),
        );
        currentRow += 2;
        forceNextColumn = false;
      } else if (pText.startsWith('# ')) {
        // H1: 60px Anton on plate -> 2 rows (36px) per line + 1 blank row
        final String styleStr =
            'font-family: "Anton", sans-serif; font-size: 22px; margin: 0 0 18px 0; '
            'text-transform: uppercase; letter-spacing: 0.4px; line-height: 36px; break-inside: avoid;'
            '${forceNextColumn ? " break-before: column;" : ""}';
        elements.add(
          h1(
            [Component.text(pText.substring(2).trim())],
            attributes: {'style': styleStr},
          ),
        );
        currentRow += 3;
        forceNextColumn = false;
      } else if (pText.startsWith('* ') || pText.startsWith('- ')) {
        // Bullet: 40px Arimo on plate -> 1 row (18px) per line + 1 blank row
        final String styleStr =
            'font-family: "Arimo", sans-serif; font-size: 14.5px; line-height: 18px; color: #1a1a1a; '
            'margin: 0 0 18px 0; padding-left: 14px; text-indent: -14px; break-inside: avoid;'
            '${forceNextColumn ? " break-before: column;" : ""}';
        elements.add(
          div(
            [
              span([Component.text('• ')], attributes: const {'style': 'font-weight: bold; margin-right: 6px;'}),
              Component.text(pText.substring(2).trim()),
            ],
            attributes: {'style': styleStr},
          ),
        );
        currentRow += 2;
        forceNextColumn = false;
      } else {
        // Body: 40px Arimo on plate -> 1 row (18px) per line + 1 blank row
        final String styleStr =
            'font-family: "Arimo", sans-serif; font-size: 14.5px; line-height: 18px; color: #1a1a1a; '
            'margin: 0 0 18px 0; text-align: justify;'
            '${forceNextColumn ? " break-before: column;" : ""}';
        elements.add(
          p(
            [Component.text(pText)],
            attributes: {'style': styleStr},
          ),
        );
        currentRow += (pText.length / 42).ceil() + 1;
        forceNextColumn = false;
      }
      currentParagraph = "";
    }

    for (var line in lines) {
      final cleanLine = line.trim();
      if (cleanLine.isEmpty) {
        commitParagraph();
      } else if (cleanLine.startsWith('# ') ||
          cleanLine.startsWith('## ') ||
          cleanLine.startsWith('### ') ||
          cleanLine.startsWith('* ') ||
          cleanLine.startsWith('- ') ||
          cleanLine.startsWith('{{') ||
          cleanLine.startsWith('[[') ||
          hrRegex.hasMatch(cleanLine)) {
        commitParagraph();
        currentParagraph = cleanLine;
        commitParagraph();
      } else {
        if (currentParagraph.isNotEmpty) {
          currentParagraph += " " + cleanLine;
        } else {
          currentParagraph = cleanLine;
        }
      }
    }
    commitParagraph();
    return elements;
  }
}