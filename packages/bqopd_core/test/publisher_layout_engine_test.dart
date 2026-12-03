import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('PublisherLayoutEngine — 63-Row (49px) Baseline Grid Geometry', () {
    test('divides usable column height into exactly 63 rows of 49px', () {
      expect(PublisherLayoutEngine.kGridTop, equals(33.0));
      expect(PublisherLayoutEngine.kMaxY, equals(3120.0));
      expect(PublisherLayoutEngine.kUsableColumnHeight, equals(3087.0));
      expect(PublisherLayoutEngine.kRowHeight, equals(49.0));
      expect(
        PublisherLayoutEngine.kUsableColumnHeight /
            PublisherLayoutEngine.kRowHeight,
        equals(63.0),
      );
    });

    test('calculates strict grid-multiple row steps for every font size', () {
      expect(PublisherLayoutEngine.gridStepForFontSize(40.0), equals(49.0));
      expect(PublisherLayoutEngine.gridStepForFontSize(46.0), equals(49.0));
      expect(PublisherLayoutEngine.gridStepForFontSize(49.0), equals(49.0));
      expect(PublisherLayoutEngine.gridStepForFontSize(60.0), equals(98.0));
    });

    test('fits exactly 63 body-text lines in Column 1 before overflowing to Column 2', () {
      // Build a single continuous paragraph long enough to wrap past 63 lines
      // at 40px Arimo inside a 608px column.
      final longParagraph = List.generate(
        400,
            (i) => 'word${i.toString().padLeft(3, '0')}',
      ).join(' ');

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_grid_63',
        rawMarkdown: longParagraph,
        includeChrome: false,
      );

      expect(displayList.pages, isNotEmpty);
      final page1 = displayList.pages.first;
      expect(page1.metadata['baselineRowHeight'], equals(49.0));
      expect(page1.metadata['rowsPerColumn'], equals(63));

      final textCmds = page1.commands.whereType<DrawTextCommand>().toList();
      final col1Cmds = textCmds
          .where((c) => c.x == PublisherLayoutEngine.kColumnsX[0])
          .toList();
      final col2Cmds = textCmds
          .where((c) => c.x == PublisherLayoutEngine.kColumnsX[1])
          .toList();

      // Column 1 must hold exactly 63 rows (y = 33.0 .. 3071.0)
      expect(col1Cmds, hasLength(63));
      expect(col1Cmds.first.y, equals(33.0));
      expect(col1Cmds.last.y, equals(33.0 + (62 * 49.0))); // 3071.0
      expect(col1Cmds.last.y + 49.0, equals(PublisherLayoutEngine.kMaxY));

      // Line 64 must overflow cleanly to the top of Column 2
      expect(col2Cmds, isNotEmpty);
      expect(col2Cmds.first.y, equals(33.0));

      // Every single text command must sit strictly on a 49px grid line
      for (final cmd in textCmds) {
        expect(cmd.fontFamily, equals('Arimo'));
        expect(cmd.fontSize, equals(40.0));
        expect(
          (cmd.y - PublisherLayoutEngine.kGridTop) %
              PublisherLayoutEngine.kRowHeight,
          closeTo(0.0, 0.001),
        );
      }
    });
  });

  group('PublisherLayoutEngine — Typography & Strict Grid Alignment', () {
    test('assigns Anton 60/46/40 for headings and Arimo 40 for body/bullets on strict 49px grid', () {
      const markdown = '''
# FIRST HEADLINE THAT WRAPS ACROSS TWO FULL LINES IN COLUMN ONE

## Section Subheading Level Two

### Minor Heading Level Three

Standard body paragraph text flowing cleanly on the baseline grid.

- Bullet point item on the grid
''';

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_typography',
        rawMarkdown: markdown,
        includeChrome: false,
      );

      final cmds = displayList.pages.first.commands
          .whereType<DrawTextCommand>()
          .toList();

      final h1Cmds = cmds.where((c) => c.fontSize == 60.0).toList();
      final h2Cmds = cmds.where((c) => c.fontSize == 46.0).toList();
      final h3Cmds = cmds
          .where((c) => c.fontSize == 40.0 && c.fontFamily == 'Anton')
          .toList();
      final bodyAndBulletCmds = cmds
          .where((c) => c.fontSize == 40.0 && c.fontFamily == 'Arimo')
          .toList();

      // Verify H1 is Anton 60px and wraps across 2+ lines stepping by 98px (2 rows)
      expect(h1Cmds.length, greaterThanOrEqualTo(2));
      for (final c in h1Cmds) {
        expect(c.fontFamily, equals('Anton'));
      }
      expect(h1Cmds[0].y, equals(33.0));
      expect(h1Cmds[1].y, equals(33.0 + 98.0)); // 131.0

      // Verify H2 is Anton 46px
      expect(h2Cmds, isNotEmpty);
      for (final c in h2Cmds) {
        expect(c.fontFamily, equals('Anton'));
      }

      // Verify H3 is Anton 40px
      expect(h3Cmds, isNotEmpty);

      // Verify Body and Bullet are Arimo 40px
      expect(bodyAndBulletCmds, isNotEmpty);

      // Verify every single line across all block types lands strictly on a 49px grid line
      for (final cmd in cmds) {
        expect(
          (cmd.y - PublisherLayoutEngine.kGridTop) %
              PublisherLayoutEngine.kRowHeight,
          closeTo(0.0, 0.001),
          reason: 'Line "${cmd.text}" at y=${cmd.y} must align to 49px grid',
        );
      }
    });

    test('moves a 2-row H1 (98px) to the next column when only 1 row remains at Row 63', () {
      final filler = List.generate(31, (i) => 'Line$i').join('\n\n');
      final markdown = '$filler\n\n# TOP';

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_h1_overflow',
        rawMarkdown: markdown,
        includeChrome: false,
      );

      final cmds = displayList.pages.first.commands
          .whereType<DrawTextCommand>()
          .toList();
      final h1 = cmds.firstWhere((c) => c.fontSize == 60.0);

      // Only 1 row (49px) remained at Row 63, so 2-row H1 (98px) must move to Column 2 top
      expect(h1.x, equals(PublisherLayoutEngine.kColumnsX[1]));
      expect(h1.y, equals(PublisherLayoutEngine.kGridTop));
    });

    test('renders --- horizontal rule occupying 1 exact 49px baseline row', () {
      const markdown = '''
First letter paragraph

---

Second letter paragraph
''';

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_horizontal_rule',
        rawMarkdown: markdown,
        includeChrome: false,
      );

      final page = displayList.pages.first;
      final textCmds = page.commands.whereType<DrawTextCommand>().toList();
      final ruleCmds = page.commands.whereType<DrawRuleCommand>().toList();

      expect(textCmds, hasLength(2));
      expect(ruleCmds, hasLength(1));

      // Row 1 (y = 33.0): First letter paragraph
      // Row 2 (y = 82.0): Blank row after paragraph
      // Row 3 (y = 131.0): Horizontal rule centered at 131.0 + 24.5 = 155.5
      // Row 4 (y = 180.0): Second letter paragraph
      final rule = ruleCmds.single;
      expect(rule.x1, equals(33.0));
      expect(rule.x2, equals(33.0 + 608.0));
      expect(rule.y1, closeTo(33.0 + (2 * 49.0) + 24.5, 0.001));
      expect(rule.y2, closeTo(rule.y1, 0.001));
      expect(rule.strokeColor, equals('#000000'));
      expect(rule.strokeWidth, equals(3.0));

      expect(textCmds[0].y, equals(33.0));
      expect(textCmds[1].y, equals(33.0 + (3 * 49.0))); // 180.0
    });
  });

  group('PublisherLayoutEngine — Bottom-Aligned Natural-Aspect-Ratio Images', () {
    test('preserves natural aspect ratio and bottom-aligns square, landscape, and portrait images', () {
      const markdown = '''
{{IMAGE: https://example.com/square.jpg | 1000x1000}}

After square

{{COLUMN_BREAK}}

{{IMAGE: https://example.com/landscape.jpg | 1600x900}}

After landscape

{{COLUMN_BREAK}}

{{IMAGE: https://example.com/portrait.jpg | 1000x1600}}

After portrait
''';

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_images',
        rawMarkdown: markdown,
        includeChrome: false,
      );

      final page = displayList.pages.first;
      final imgCmds = page.commands.whereType<DrawImageCommand>().toList();
      final textCmds = page.commands.whereType<DrawTextCommand>().toList();

      expect(imgCmds, hasLength(3));
      expect(textCmds, hasLength(3));

      // 1. Square (1000x1000 -> 608x608, ceil(608/49) = 13 rows = 637px)
      final squareImg = imgCmds[0];
      expect(squareImg.width, equals(608.0));
      expect(squareImg.height, closeTo(608.0, 0.01));
      expect(squareImg.y, closeTo(33.0 + (637.0 - 608.0), 0.01)); // 62.0
      expect(squareImg.y + squareImg.height, closeTo(33.0 + 13 * 49.0, 0.01));
      expect(textCmds[0].y, closeTo(33.0 + 13 * 49.0, 0.01));

      // 2. Landscape (1600x900 -> 608x342, ceil(342/49) = 7 rows = 343px)
      final landImg = imgCmds[1];
      expect(landImg.width, equals(608.0));
      expect(landImg.height, closeTo(342.0, 0.01));
      expect(landImg.y, closeTo(33.0 + (343.0 - 342.0), 0.01)); // 34.0
      expect(landImg.y + landImg.height, closeTo(33.0 + 7 * 49.0, 0.01));
      expect(textCmds[1].y, closeTo(33.0 + 7 * 49.0, 0.01));

      // 3. Portrait (1000x1600 -> 608x972.8, ceil(972.8/49) = 20 rows = 980px)
      final portImg = imgCmds[2];
      expect(portImg.width, equals(608.0));
      expect(portImg.height, closeTo(972.8, 0.01));
      expect(portImg.y, closeTo(33.0 + (980.0 - 972.8), 0.01)); // 40.2
      expect(portImg.y + portImg.height, closeTo(33.0 + 20 * 49.0, 0.01));
      expect(textCmds[2].y, closeTo(33.0 + 20 * 49.0, 0.01));
    });

    test('renders Template 1 image bottom-aligned with 40px Arimo caption on the next grid line', () {
      const markdown =
          '{{TEMPLATE_1: https://example.com/photo.jpg | 1000x1000 | Caption line for template one}}';

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_template_1',
        rawMarkdown: markdown,
        includeChrome: false,
      );

      final page = displayList.pages.first;
      final img = page.commands.whereType<DrawImageCommand>().single;
      final captions = page.commands.whereType<DrawTextCommand>().toList();

      expect(img.width, equals(608.0));
      expect(img.height, closeTo(608.0, 0.01));
      expect(img.y + img.height, closeTo(33.0 + 13 * 49.0, 0.01));

      expect(captions, isNotEmpty);
      expect(captions.first.fontFamily, equals('Arimo'));
      expect(captions.first.fontSize, equals(40.0));
      expect(captions.first.y, closeTo(img.y + img.height, 0.01));

      for (final cap in captions) {
        expect(
          (cap.y - PublisherLayoutEngine.kGridTop) %
              PublisherLayoutEngine.kRowHeight,
          closeTo(0.0, 0.001),
        );
      }
    });
  });

  group('PageDisplayList & PageTemplateRegistry defaults', () {
    test('uses 40px default font size on DrawTextCommand and 49px/63-row registry metadata', () {
      const cmd = DrawTextCommand(text: 'Hello', x: 33.0, y: 33.0);
      expect(cmd.fontSize, equals(40.0));

      final fromMap = DrawTextCommand.fromMap({'type': 'text', 'text': 'Hi'});
      expect(fromMap.fontSize, equals(40.0));

      final basicText = PageTemplateRegistry.getTemplate('basic_text');
      expect(basicText?.metadata['rowHeight'], equals(49));
      expect(basicText?.metadata['rowsPerColumn'], equals(63));
      expect(basicText?.allowedBlockIds, contains('horizontal_rule'));
      expect(basicText?.allowedBlockIds, contains('page_break'));
    });
  });

  group('Phase 1 — Cohesive Manuscript Models, {{PAGE_BREAK}}, Per-Sheet Slices & computeSheetHash()', () {
    test('Fanzine, FanzinePage, and FolioManuscript deserialize legacy and manuscript documents cleanly', () {
      // 1. Legacy Fanzine document without manuscript fields
      final legacyFanzine = Fanzine.fromMap('fz_legacy', {
        'title': 'Legacy Anthology',
        'type': 'folio',
        'isLive': true,
      });
      expect(legacyFanzine.hasManuscript, isFalse);
      expect(legacyFanzine.manuscriptSheetCount, equals(0));

      // 2. Manuscript-enabled Fanzine document
      final manuscriptFanzine = Fanzine.fromMap('fz_ms', {
        'title': 'Cohesive Folio',
        'type': 'folio',
        'isLive': false,
        'hasManuscript': true,
        'manuscriptSheetCount': 24,
      });
      expect(manuscriptFanzine.hasManuscript, isTrue);
      expect(manuscriptFanzine.manuscriptSheetCount, equals(24));

      // 3. Legacy standalone FanzinePage vs Manuscript FanzinePage
      final standalonePage = FanzinePage.fromMap('pg_cover', {
        'pageNumber': 1,
        'imageId': 'img_cover',
        'status': 'ready',
      });
      expect(standalonePage.flowSource, isNull);
      expect(standalonePage.sheetHash, isNull);
      expect(standalonePage.manuscriptSheetIndex, isNull);
      expect(standalonePage.isManuscriptPage, isFalse);

      final msPage = FanzinePage.fromMap('pg_ms_0', {
        'pageNumber': 2,
        'imageId': 'img_ms_0',
        'status': 'ready',
        'flowSource': 'manuscript',
        'sheetHash': 'sh_abcdef0123456789',
        'manuscriptSheetIndex': 0,
      });
      expect(msPage.flowSource, equals('manuscript'));
      expect(msPage.sheetHash, equals('sh_abcdef0123456789'));
      expect(msPage.manuscriptSheetIndex, equals(0));
      expect(msPage.isManuscriptPage, isTrue);

      final detachedPage = msPage.copyWith(
        clearFlowSource: true,
        clearSheetHash: true,
        clearManuscriptSheetIndex: true,
      );
      expect(detachedPage.flowSource, isNull);
      expect(detachedPage.sheetHash, isNull);
      expect(detachedPage.manuscriptSheetIndex, isNull);

      // 4. FolioManuscript & FolioManuscriptAsset round-trip and tag expansion
      final manuscript = FolioManuscript(
        rawMarkdown: '# CHAPTER 1\n\n{{img01}}\n\n{{1|img02|Archival photo caption}}',
        assets: const {
          'img01': FolioManuscriptAsset(
            key: 'img01',
            url: 'https://example.com/img01.webp',
            width: 1000,
            height: 1000,
            imageId: 'id_01',
          ),
          'img02': FolioManuscriptAsset(
            key: 'img02',
            url: 'https://example.com/img02.webp',
            width: 1600,
            height: 900,
            imageId: 'id_02',
          ),
        },
        targetMaxPages: 24,
        recycledManuscriptImageIds: const ['recycled_img_23', 'recycled_img_24'],
      );

      final restored = FolioManuscript.fromJson(manuscript.toJson());
      expect(restored.rawMarkdown, equals(manuscript.rawMarkdown));
      expect(restored.assets['img01']?.width, equals(1000));
      expect(restored.recycledManuscriptImageIds, equals(['recycled_img_23', 'recycled_img_24']));

      final expanded = restored.expandAssetTags();
      expect(
        expanded,
        contains('{{IMAGE: https://example.com/img01.webp | 1000x1000}}'),
      );
      expect(
        expanded,
        contains(
          '{{TEMPLATE_1: https://example.com/img02.webp | 1600x900 | Archival photo caption}}',
        ),
      );
    });

    test('compiles multi-page markdown with {{PAGE_BREAK}} and {{COLUMN_BREAK}} without extra blank pages', () {
      const markdown = '''
# PAGE ONE HEADLINE

First column text on page one.

{{COLUMN_BREAK}}

Second column text on page one.

{{PAGE_BREAK}}

# PAGE TWO HEADLINE

First column text on page two.

{{PAGE_BREAK}}

# PAGE THREE HEADLINE

First column text on page three.
''';

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_page_breaks',
        rawMarkdown: markdown,
        includeChrome: false,
      );

      expect(displayList.pageCount, equals(3));

      // Page 1 has Col 0 and Col 1 text
      final p1Cmds = displayList.pages[0].commands.whereType<DrawTextCommand>().toList();
      expect(p1Cmds.any((c) => c.x == PublisherLayoutEngine.kColumnsX[0]), isTrue);
      expect(p1Cmds.any((c) => c.x == PublisherLayoutEngine.kColumnsX[1]), isTrue);
      expect(p1Cmds.any((c) => c.x == PublisherLayoutEngine.kColumnsX[2]), isFalse);

      // Page 2 starts at Col 0, Row 0 (y = 33.0)
      final p2Cmds = displayList.pages[1].commands.whereType<DrawTextCommand>().toList();
      expect(p2Cmds.first.x, equals(PublisherLayoutEngine.kColumnsX[0]));
      expect(p2Cmds.first.y, equals(PublisherLayoutEngine.kGridTop));
      expect(p2Cmds.first.text, contains('PAGE TWO'));

      // Page 3 starts at Col 0, Row 0 (y = 33.0)
      final p3Cmds = displayList.pages[2].commands.whereType<DrawTextCommand>().toList();
      expect(p3Cmds.first.x, equals(PublisherLayoutEngine.kColumnsX[0]));
      expect(p3Cmds.first.y, equals(PublisherLayoutEngine.kGridTop));
      expect(p3Cmds.first.text, contains('PAGE THREE'));
    });

    test('avoids creating extra blank page when {{PAGE_BREAK}} lands on an already fresh page unless explicitly repeated', () {
      // Leading {{PAGE_BREAK}} at Column 0, Row 0 should not create a leading blank page
      const leadingBreakMd = '{{PAGE_BREAK}}\n\nPage one content.';
      final leadingList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_leading_pb',
        rawMarkdown: leadingBreakMd,
        includeChrome: false,
      );
      expect(leadingList.pageCount, equals(1));

      // Explicit double {{PAGE_BREAK}} creates an intentional blank page between Page 1 and Page 3
      const doubleBreakMd = 'Page one content.\n\n{{PAGE_BREAK}}\n\n{{PAGE_BREAK}}\n\nPage three content.';
      final doubleList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_double_pb',
        rawMarkdown: doubleBreakMd,
        includeChrome: false,
      );
      expect(doubleList.pageCount, equals(3));
      expect(doubleList.pages[0].sheetText, contains('Page one content.'));
      expect(doubleList.pages[1].sheetText, isEmpty);
      expect(doubleList.pages[2].sheetText, contains('Page three content.'));
    });

    test('per-sheet sheetText and sheetHtml contain ONLY that specific page content', () {
      const markdown = '''
# FIRST PAGE TITLE

Alpha paragraph on page one with [[Maureen Hanley|user:uid_1]].

{{COLUMN_BREAK}}

Beta paragraph in column two of page one.

{{PAGE_BREAK}}

# SECOND PAGE TITLE

Gamma paragraph on page two with [[Camp Douglas|address:Camp Douglas, WI]].

{{PAGE_BREAK}}

# THIRD PAGE TITLE

Delta paragraph exclusively on page three.
''';

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'test_per_sheet_slices',
        rawMarkdown: markdown,
        userHandles: const {'uid_1': 'maureen'},
      );

      expect(displayList.pageCount, equals(3));

      final sheet1 = displayList.pages[0];
      final sheet2 = displayList.pages[1];
      final sheet3 = displayList.pages[2];

      // Sheet 1 contains only Page 1 content
      expect(sheet1.sheetText, contains('FIRST PAGE TITLE'));
      expect(sheet1.sheetText, contains('Alpha paragraph'));
      expect(sheet1.sheetText, contains('Beta paragraph'));
      expect(sheet1.sheetText, isNot(contains('SECOND PAGE TITLE')));
      expect(sheet1.sheetText, isNot(contains('Gamma paragraph')));
      expect(sheet1.sheetText, isNot(contains('THIRD PAGE TITLE')));
      expect(sheet1.sheetHtml, contains('/@maureen'));
      expect(sheet1.sheetHtml, isNot(contains('Gamma paragraph')));

      // Sheet 2 contains only Page 2 content
      expect(sheet2.sheetText, contains('SECOND PAGE TITLE'));
      expect(sheet2.sheetText, contains('Gamma paragraph'));
      expect(sheet2.sheetText, isNot(contains('FIRST PAGE TITLE')));
      expect(sheet2.sheetText, isNot(contains('THIRD PAGE TITLE')));
      expect(sheet2.sheetHtml, contains('google.com/maps'));
      expect(sheet2.sheetHtml, isNot(contains('/@maureen')));

      // Sheet 3 contains only Page 3 content
      expect(sheet3.sheetText, contains('THIRD PAGE TITLE'));
      expect(sheet3.sheetText, contains('Delta paragraph'));
      expect(sheet3.sheetText, isNot(contains('FIRST PAGE TITLE')));
      expect(sheet3.sheetText, isNot(contains('SECOND PAGE TITLE')));
    });

    test('computeSheetHash() changes ONLY on Page 2 when a typo is fixed on Page 2 while Pages 1 and 3+ remain identical', () {
      String buildManuscript({required String page2Word}) {
        return '''
# PAGE ONE ARCHIVE

This is page one body text that remains completely unchanged across edits.

{{PAGE_BREAK}}

# PAGE TWO ARCHIVE

Here is a paragraph on page two containing the word $page2Word inside the middle column flow.

{{IMAGE: https://example.com/plate02.webp | 1000x1000}}

{{PAGE_BREAK}}

# PAGE THREE ARCHIVE

This is page three body text that does not shift when a typo on page two is fixed.

{{PAGE_BREAK}}

# PAGE FOUR ARCHIVE

Final page four text in the multi-page folio manuscript.
''';
      }

      final beforeList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'folio_hash_test',
        rawMarkdown: buildManuscript(page2Word: 'teh'),
      );
      final afterList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'folio_hash_test',
        rawMarkdown: buildManuscript(page2Word: 'the'),
      );

      expect(beforeList.pageCount, equals(4));
      expect(afterList.pageCount, equals(4));

      // Page 1 hash must be 100% identical
      expect(
        afterList.pages[0].computeSheetHash(),
        equals(beforeList.pages[0].computeSheetHash()),
      );

      // Page 2 hash must change due to the typo fix ('teh' -> 'the')
      expect(
        afterList.pages[1].computeSheetHash(),
        isNot(equals(beforeList.pages[1].computeSheetHash())),
      );

      // Pages 3 and 4 hashes must remain 100% identical
      expect(
        afterList.pages[2].computeSheetHash(),
        equals(beforeList.pages[2].computeSheetHash()),
      );
      expect(
        afterList.pages[3].computeSheetHash(),
        equals(beforeList.pages[3].computeSheetHash()),
      );
    });

    test('includeHtml: false skips HTML baking while keeping identical commands and sheetHash', () {
      const markdown = '''
# FIRST PAGE

Hello [[Maureen Hanley|user:uid_1]] on page one.

{{PAGE_BREAK}}

# SECOND PAGE

Second page prose with [[Camp Douglas|address:Camp Douglas, WI]].
''';

      final full = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'folio_fast_preview',
        rawMarkdown: markdown,
        includeHtml: true,
      );
      final fast = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'folio_fast_preview',
        rawMarkdown: markdown,
        includeHtml: false,
      );

      expect(fast.pageCount, equals(full.pageCount));
      for (int i = 0; i < full.pageCount; i++) {
        expect(fast.pages[i].commands, equals(full.pages[i].commands));
        expect(
          fast.pages[i].computeSheetHash(),
          equals(full.pages[i].computeSheetHash()),
        );
        expect(fast.pages[i].extractedTextHtml, isEmpty);
        expect(full.pages[i].extractedTextHtml, isNotEmpty);
      }
    });

    test('resolveSheetIndexForCursor maps source offsets to the exact manuscript sheet', () {
      const markdown = '''# PAGE ONE

Opening paragraph on sheet one.

{{PAGE_BREAK}}

# PAGE TWO

Middle paragraph on sheet two.

{{PAGE_BREAK}}

# PAGE THREE

Closing paragraph on sheet three.''';

      final dl = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'folio_cursor_map',
        rawMarkdown: markdown,
        includeHtml: false,
      );

      expect(dl.pageCount, equals(3));

      final p1Offset = markdown.indexOf('Opening paragraph');
      final p2Offset = markdown.indexOf('Middle paragraph');
      final p3Offset = markdown.indexOf('Closing paragraph');

      expect(
        PublisherLayoutEngine.resolveSheetIndexForCursor(dl, 0),
        equals(0),
      );
      expect(
        PublisherLayoutEngine.resolveSheetIndexForCursor(dl, p1Offset),
        equals(0),
      );
      expect(
        PublisherLayoutEngine.resolveSheetIndexForCursor(dl, p2Offset),
        equals(1),
      );
      expect(
        PublisherLayoutEngine.resolveSheetIndexForCursor(dl, p3Offset),
        equals(2),
      );
      expect(
        PublisherLayoutEngine.resolveSheetIndexForCursor(dl, markdown.length),
        equals(2),
      );
    });

    test('records word-exact mid-paragraph sourceEndOffset and sourceStartOffset on overflow splits', () {
      // Fill 2 full columns and nearly all of column 3, then add a paragraph that overflows to Page 2
      final filler = List.generate(
        180,
        (i) => 'Line filler word alpha beta gamma delta number $i.',
      ).join('\n\n');
      const overflowParagraph =
          'I had gotten quite used to instant Internet email. I found having to periodically telnet over to locke to check my mail annoying. What I wanted was for my mail to be delivered on snark so that I would be notified when it arrived and could handle it using all my local tools.';

      final markdown = '$filler\n\n$overflowParagraph';
      final dl = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'folio_exact_split',
        rawMarkdown: markdown,
        includeHtml: false,
      );

      expect(dl.pageCount, greaterThanOrEqualTo(2));
      final p1End = dl.pages[0].metadata['sourceEndOffset'] as int?;
      final p2Start = dl.pages[1].metadata['sourceStartOffset'] as int?;
      expect(p1End, isNotNull);
      expect(p2Start, isNotNull);
      expect(p2Start!, greaterThanOrEqualTo(p1End!));

      // Verify Page 1's source slice ends cleanly at a word boundary and Page 2's starts cleanly at the next word
      final page1Tail = markdown.substring(0, p1End).trimRight();
      final page2Head = markdown.substring(p2Start).trimLeft();
      expect(page1Tail.isNotEmpty, isTrue);
      expect(page2Head.isNotEmpty, isTrue);
      // The character right before p2Start in markdown must be whitespace or newline (clean word boundary)
      if (p2Start > 0) {
        expect(markdown[p2Start - 1].trim().isEmpty, isTrue);
      }
    });

    test('wraps 60px Anton H1 heading cleanly inside 608px column width', () {
      final dl = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'folio_anton_wrap',
        rawMarkdown: '# The Cathedral and the Bazaar',
        includeHtml: false,
      );

      expect(dl.pageCount, equals(1));
      final textCmds = dl.pages.first.commands
          .whereType<DrawTextCommand>()
          .toList();
      expect(textCmds.length, equals(2));
      expect(textCmds[0].fontFamily, equals('Anton'));
      expect(textCmds[0].fontSize, equals(60.0));
      expect(
        FontMetrics.measureString(
          textCmds[0].text,
          fontFamily: 'Anton',
          fontSize: 60.0,
        ),
        lessThanOrEqualTo(PublisherLayoutEngine.kColumnWidth),
      );
      expect(
        FontMetrics.measureString(
          textCmds[1].text,
          fontFamily: 'Anton',
          fontSize: 60.0,
        ),
        lessThanOrEqualTo(PublisherLayoutEngine.kColumnWidth),
      );
    });
  });
}