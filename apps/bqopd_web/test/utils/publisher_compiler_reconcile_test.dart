import 'package:bqopd_core/bqopd_core.dart';
import 'package:bqopd_web/services/address_radius_letters.dart';
import 'package:bqopd_web/utils/publisher_compiler.dart';
import 'package:bqopd_web/utils/unsaved_fanzine_registry.dart';
import 'package:test/test.dart';

void main() {
  setUp(() {
    UnsavedFanzineRegistry.fanzines.clear();
    UnsavedFanzineRegistry.pages.clear();
    UnsavedFanzineRegistry.manuscripts.clear();
  });

  group('PublisherCompiler.withCacheBuster', () {
    test('appends or replaces cb query parameter on storage URLs', () {
      const base =
          'https://firebasestorage.googleapis.com/v0/b/bucket/o/path%2Foriginal.webp?alt=media&token=abc';
      final url1 = PublisherCompiler.withCacheBuster(base, 1700000000001);
      expect(url1, endsWith('&cb=1700000000001'));

      final url2 = PublisherCompiler.withCacheBuster(url1, 1700000000999);
      expect(url2, endsWith('&cb=1700000000999'));
      expect('cb='.allMatches(url2).length, equals(1));
    });
  });

  group('PublisherCompiler.previewManuscriptDiff & reconcileAndPublishManuscript', () {
    test('compiles fresh 3-page manuscript and populates flowSource, sheetHash, and manuscriptSheetIndex', () async {
      const fanzineId = 'folio_test_fresh';
      const fz = Fanzine(
        id: fanzineId,
        title: 'Fresh Manuscript Folio',
        type: FanzineType.folio,
        isLive: false,
        processingStatus: 'complete',
        ownerId: 'user_1',
        shortCode: 'ABCD234',
      );
      UnsavedFanzineRegistry.add(fz, []);

      const markdown = '''
# Page One Heading
First page paragraph content.

{{PAGE_BREAK}}

# Page Two Heading
Second page paragraph content.

{{PAGE_BREAK}}

# Page Three Heading
Third page paragraph content.
''';

      const manuscript = FolioManuscript(
        rawMarkdown: markdown,
        templateId: 'basic_text',
      );

      final List<ManuscriptRenderProgress> progressEvents = [];
      final result = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: fanzineId,
        manuscript: manuscript,
        onProgress: progressEvents.add,
      );

      expect(result.totalSheets, equals(3));
      expect(result.dirtySheetsRendered, equals(3));
      expect(result.cleanSheetsSkipped, equals(0));
      expect(result.pages.length, equals(3));
      expect(progressEvents, isNotEmpty);
      expect(progressEvents.last.dirtySheetsCompleted, equals(3));

      for (int i = 0; i < 3; i++) {
        final p = result.pages[i];
        expect(p.pageNumber, equals(i + 1));
        expect(p.flowSource, equals('manuscript'));
        expect(p.manuscriptSheetIndex, equals(i));
        expect(p.sheetHash, isNotNull);
        expect(p.sheetHash, startsWith('sh_'));
        expect(p.imageId, isNotNull);
        expect(p.text, isNotEmpty);
        expect(p.textHtml, isNotEmpty);
      }

      // Verify Per-Sheet text isolation (Page 1 text does not leak onto Page 2)
      expect(result.pages[0].text, contains('Page One Heading'));
      expect(result.pages[0].text, isNot(contains('Page Two Heading')));
      expect(result.pages[1].text, contains('Page Two Heading'));
      expect(result.pages[1].text, isNot(contains('Page Three Heading')));
    });

    test('Scenario 2: 1-word typo fix on Page 2 marks only Page 2 dirty and reuses all existing imageIds', () async {
      const fanzineId = 'folio_test_typo';
      const fz = Fanzine(
        id: fanzineId,
        title: 'Typo Test Folio',
        type: FanzineType.folio,
        isLive: false,
        processingStatus: 'complete',
        ownerId: 'user_1',
      );

      const initialMarkdown = '''
# Page One
Alpha paragraph stays completely unchanged.

{{PAGE_BREAK}}

# Page Two
Bravo paragraph has a small tpyo here.

{{PAGE_BREAK}}

# Page Three
Charlie paragraph stays completely unchanged.
''';

      const initialMs = FolioManuscript(rawMarkdown: initialMarkdown);
      final initialCompiled = PublisherCompiler.compileManuscriptDisplayList(
        fanzineId: fanzineId,
        manuscript: initialMs,
      );

      final existingPages = List.generate(3, (k) {
        final sheet = initialCompiled.pages[k];
        return FanzinePage(
          id: 'page_slot_$k',
          pageNumber: k + 1,
          imageId: 'existing_img_$k',
          imageUrl: 'https://storage.example.com/existing_img_$k/original.webp?cb=100',
          gridUrl: 'https://storage.example.com/existing_img_$k/grid.webp?cb=100',
          listUrl: 'https://storage.example.com/existing_img_$k/list.webp?cb=100',
          status: 'ready',
          templateId: 'basic_text',
          flowSource: 'manuscript',
          manuscriptSheetIndex: k,
          sheetHash: sheet.computeSheetHash(),
          text: sheet.sheetText,
          textHtml: sheet.sheetHtml,
        );
      });

      UnsavedFanzineRegistry.add(fz, existingPages, manuscript: initialMs);

      const editedMarkdown = '''
# Page One
Alpha paragraph stays completely unchanged.

{{PAGE_BREAK}}

# Page Two
Bravo paragraph has a small typo fixed here.

{{PAGE_BREAK}}

# Page Three
Charlie paragraph stays completely unchanged.
''';
      const editedMs = FolioManuscript(rawMarkdown: editedMarkdown);

      // 1. Verify previewManuscriptDiff detects exactly 1 dirty page (sheet index 1 = Page 2)
      final diffPreview = PublisherCompiler.previewManuscriptDiff(
        fanzineId: fanzineId,
        manuscript: editedMs,
        existingPages: existingPages,
      );
      expect(diffPreview.totalSheets, equals(3));
      expect(diffPreview.dirtySheetsRendered, equals(1));
      expect(diffPreview.cleanSheetsSkipped, equals(2));
      expect(diffPreview.dirtySheetIndices, equals([1]));

      // 2. Run full reconciliation and verify existing imageIds and page IDs are preserved
      final reconciled = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: fanzineId,
        manuscript: editedMs,
        currentPages: existingPages,
      );

      expect(reconciled.totalSheets, equals(3));
      expect(reconciled.dirtySheetsRendered, equals(1));
      expect(reconciled.cleanSheetsSkipped, equals(2));
      expect(reconciled.dirtySheetIndices, equals([1]));

      expect(reconciled.pages[0].id, equals('page_slot_0'));
      expect(reconciled.pages[0].imageId, equals('existing_img_0'));
      expect(reconciled.pages[0].sheetHash, equals(existingPages[0].sheetHash));

      expect(reconciled.pages[1].id, equals('page_slot_1'));
      expect(reconciled.pages[1].imageId, equals('existing_img_1'));
      expect(reconciled.pages[1].sheetHash, isNot(equals(existingPages[1].sheetHash)));
      expect(reconciled.pages[1].text, contains('typo fixed'));

      expect(reconciled.pages[2].id, equals('page_slot_2'));
      expect(reconciled.pages[2].imageId, equals('existing_img_2'));
      expect(reconciled.pages[2].sheetHash, equals(existingPages[2].sheetHash));
    });

    test('Scenario 4: Mixed Signatures preserve Front Cover and Back Cover around manuscript flow', () async {
      const fanzineId = 'folio_test_hybrid';
      const fz = Fanzine(
        id: fanzineId,
        title: 'Hybrid Signature Folio',
        type: FanzineType.folio,
        isLive: false,
        processingStatus: 'complete',
        ownerId: 'user_1',
      );

      const frontCover = FanzinePage(
        id: 'front_cover_page',
        pageNumber: 1,
        imageId: 'cover_img_front',
        imageUrl: 'https://storage.example.com/front.webp',
        status: 'ready',
        templateId: 'map_cover',
      );
      const backCover = FanzinePage(
        id: 'back_cover_page',
        pageNumber: 2,
        imageId: 'cover_img_back',
        imageUrl: 'https://storage.example.com/back.webp',
        status: 'ready',
        spreadPosition: 'back_cover',
      );

      UnsavedFanzineRegistry.add(fz, [frontCover, backCover]);

      const manuscript = FolioManuscript(
        rawMarkdown: '# Sheet 1\nBody 1\n\n{{PAGE_BREAK}}\n\n# Sheet 2\nBody 2',
      );

      final res = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: fanzineId,
        manuscript: manuscript,
      );

      expect(res.pages.length, equals(4));
      // Page 1: Standalone Front Cover
      expect(res.pages[0].id, equals('front_cover_page'));
      expect(res.pages[0].pageNumber, equals(1));
      expect(res.pages[0].isManuscriptPage, isFalse);

      // Pages 2 & 3: Manuscript sheets 0 and 1
      expect(res.pages[1].pageNumber, equals(2));
      expect(res.pages[1].isManuscriptPage, isTrue);
      expect(res.pages[1].manuscriptSheetIndex, equals(0));

      expect(res.pages[2].pageNumber, equals(3));
      expect(res.pages[2].isManuscriptPage, isTrue);
      expect(res.pages[2].manuscriptSheetIndex, equals(1));

      // Page 4: Standalone Back Cover
      expect(res.pages[3].id, equals('back_cover_page'));
      expect(res.pages[3].pageNumber, equals(4));
      expect(res.pages[3].isManuscriptPage, isFalse);
    });

    test('Shrinking manuscript recycles trailing imageIds and growing manuscript reclaims them', () async {
      const fanzineId = 'folio_test_recycle';
      const fz = Fanzine(
        id: fanzineId,
        title: 'Recycle Test Folio',
        type: FanzineType.folio,
        isLive: false,
        processingStatus: 'complete',
        ownerId: 'user_1',
      );
      UnsavedFanzineRegistry.add(fz, []);

      // 1. Start with 3 manuscript sheets
      const ms3 = FolioManuscript(
        rawMarkdown: 'Page 1\n\n{{PAGE_BREAK}}\n\nPage 2\n\n{{PAGE_BREAK}}\n\nPage 3',
      );
      final res3 = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: fanzineId,
        manuscript: ms3,
      );
      expect(res3.pages.length, equals(3));
      final thirdImageId = res3.pages[2].imageId!;

      // 2. Shrink to 2 manuscript sheets
      final ms2 = res3.manuscript.copyWith(
        rawMarkdown: 'Page 1\n\n{{PAGE_BREAK}}\n\nPage 2',
      );
      final res2 = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: fanzineId,
        manuscript: ms2,
      );
      expect(res2.pages.length, equals(2));
      expect(res2.manuscript.recycledManuscriptImageIds, contains(thirdImageId));

      // 3. Grow back to 3 manuscript sheets and verify thirdImageId is reclaimed!
      final ms3Again = res2.manuscript.copyWith(
        rawMarkdown: 'Page 1\n\n{{PAGE_BREAK}}\n\nPage 2\n\n{{PAGE_BREAK}}\n\nPage 3 Reclaimed',
      );
      final res3Again = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: fanzineId,
        manuscript: ms3Again,
      );
      expect(res3Again.pages.length, equals(3));
      expect(res3Again.pages[2].imageId, equals(thirdImageId));
      expect(res3Again.manuscript.recycledManuscriptImageIds, isEmpty);
    });

    test('Scenario 5 (AddressRadiusLetters): extractManuscriptAssetsFromMarkdown builds {{imgXX}} manuscript and reconciles non-destructively', () async {
      const fanzineId = 'folio_radius_test';
      const fz = Fanzine(
        id: fanzineId,
        title: 'Letters near Camp Douglas, WI',
        type: FanzineType.folio,
        isLive: false,
        processingStatus: 'complete',
        ownerId: 'user_1',
      );

      const mapCover = FanzinePage(
        id: 'folio_radius_test_page_1',
        pageNumber: 1,
        imageId: 'map_cover_img_1',
        imageUrl: 'https://storage.example.com/map_cover.webp',
        status: 'ready',
        templateId: 'map_cover',
        flowSource: 'standalone',
      );
      UnsavedFanzineRegistry.add(fz, [mapCover]);

      const rawGroupedMarkdown = '''
{{IMAGE: https://storage.example.com/covers/fz1.webp | 1000x1600}}

### YANDRO (142)
{{NO_GAP}}
March, 1965
{{NO_GAP}}

{{IMAGE: https://storage.example.com/scans/scan1.webp | 1200x1800}}

### [[Maureen Hanley|user:uid_maureen|address:Camp Douglas, WI]]
{{NO_GAP}}
#### @maureen
{{NO_GAP}}
Camp Douglas, WI
{{NO_GAP}}
---

Dear Buck and Juanita, thank you for the wonderful issue of Yandro!

---

{{PAGE_BREAK}}

{{IMAGE: https://storage.example.com/covers/fz2.webp | ratio=0.6250}}

### CAPRICORN (12)
{{NO_GAP}}
July, 1966
{{NO_GAP}}

### [[Phil Seuling|user:uid_phil|address:Brooklyn, NY]]
{{NO_GAP}}
#### @phil_seuling
{{NO_GAP}}
Brooklyn, NY
{{NO_GAP}}
---

Great editorial and letters column in this issue.

---
''';

      final manuscript = AddressRadiusLetters.extractManuscriptAssetsFromMarkdown(
        rawGroupedMarkdown,
        targetMaxPages: 23,
      );

      // Verify inline {{IMAGE: ...}} directives were converted into {{img01}}, {{img02}}, {{img03}}
      expect(manuscript.rawMarkdown, contains('{{img01}}'));
      expect(manuscript.rawMarkdown, contains('{{img02}}'));
      expect(manuscript.rawMarkdown, contains('{{img03}}'));
      expect(manuscript.rawMarkdown, isNot(contains('{{IMAGE:')));
      expect(manuscript.assets.keys, containsAll(['img01', 'img02', 'img03']));
      expect(manuscript.assets['img01']!.width, equals(1000));
      expect(manuscript.assets['img01']!.height, equals(1600));
      expect(manuscript.assets['img02']!.width, equals(1200));
      expect(manuscript.assets['img02']!.height, equals(1800));
      expect(manuscript.assets['img03']!.aspectRatio, closeTo(0.625, 0.0001));

      // Reconcile initial Radius Letter manuscript onto the Folio with Page 1 map_cover
      final firstRun = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: fanzineId,
        manuscript: manuscript,
        currentPages: [mapCover],
      );

      expect(firstRun.totalSheets, equals(2));
      expect(firstRun.dirtySheetsRendered, equals(2));
      expect(firstRun.pages.length, equals(3)); // Page 1 Map Cover + Pages 2-3 Manuscript
      expect(firstRun.pages[0].id, equals('folio_radius_test_page_1'));
      expect(firstRun.pages[0].templateId, equals('map_cover'));
      expect(firstRun.pages[1].flowSource, equals('manuscript'));
      expect(firstRun.pages[2].flowSource, equals('manuscript'));

      final page2ImageId = firstRun.pages[1].imageId;
      final page3ImageId = firstRun.pages[2].imageId;

      // Populate mock rendered URLs on the firstRun pages (in pure Dart VM tests,
      // Cloud Functions & HTML5 canvas interop are stubbed, so imageUrl is empty unless populated).
      final publishedFirstRunPages = [
        firstRun.pages[0],
        firstRun.pages[1].copyWith(
          imageUrl: 'https://storage.example.com/$page2ImageId/original.webp?cb=1',
          gridUrl: 'https://storage.example.com/$page2ImageId/grid.webp?cb=1',
          listUrl: 'https://storage.example.com/$page2ImageId/list.webp?cb=1',
        ),
        firstRun.pages[2].copyWith(
          imageUrl: 'https://storage.example.com/$page3ImageId/original.webp?cb=1',
          gridUrl: 'https://storage.example.com/$page3ImageId/grid.webp?cb=1',
          listUrl: 'https://storage.example.com/$page3ImageId/list.webp?cb=1',
        ),
      ];

      // Simulate curator opening ManuscriptEditorPanel and editing prose on Sheet 1 (Page 3)
      final editedMs = firstRun.manuscript.copyWith(
        rawMarkdown: firstRun.manuscript.rawMarkdown.replaceFirst(
          'Great editorial and letters column in this issue.',
          'Great editorial, convention report, and letters column in this issue.',
        ),
      );

      // Re-reconcile and verify Sheet 0 (Page 2) is skipped and Sheet 1 (Page 3) updates in place reusing page3ImageId
      final secondRun = await PublisherCompiler.reconcileAndPublishManuscript(
        fanzineId: fanzineId,
        manuscript: editedMs,
        currentPages: publishedFirstRunPages,
      );

      expect(secondRun.totalSheets, equals(2));
      expect(secondRun.cleanSheetsSkipped, equals(1));
      expect(secondRun.dirtySheetsRendered, equals(1));
      expect(secondRun.dirtySheetIndices, equals([1]));
      expect(secondRun.pages[1].imageId, equals(page2ImageId));
      expect(secondRun.pages[2].imageId, equals(page3ImageId));
      expect(secondRun.pages[2].text, contains('convention report'));
    });
  });
}
