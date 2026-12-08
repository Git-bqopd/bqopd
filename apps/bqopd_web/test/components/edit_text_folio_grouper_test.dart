import 'package:test/test.dart';
import 'package:bqopd_web/components/readers/edit_text_folio_grouper.dart';

void main() {
  group('groupPagesForEditText', () {
    test('collapses a continuous 24-page manuscript folio into 1 edit box', () {
      final pages = List.generate(
        24,
        (i) => <String, dynamic>{
          'id': 'p_${i + 1}',
          'pageNumber': i + 1,
          'imageId': 'img_${i + 1}',
          'flowSource': 'manuscript',
          'manuscriptSheetIndex': i,
        },
      );

      final groups = groupPagesForEditText(
        fanzineId: 'folio_main',
        fanzineTitle: 'Issue 12',
        pages: pages,
      );

      expect(groups.length, equals(1));
      expect(groups.first.isManuscript, isTrue);
      expect(groups.first.sourceFolioId, equals('folio_main'));
      expect(groups.first.pageIndices.length, equals(24));
      expect(groups.first.headerLabel, equals('PAGES 1–24 · Issue 12'));
      expect(groups.first.sheetIndexForPageIndex(19), equals(19));
    });

    test('groups a 24-page zine with 4 six-page folios into 4 edit boxes', () {
      final List<Map<String, dynamic>> pages = [];
      final Map<String, Map<String, dynamic>> stats = {};

      for (int f = 0; f < 4; f++) {
        final folioId = 'folio_${f + 1}';
        final folioTitle = 'Folio ${f + 1}';
        for (int s = 0; s < 6; s++) {
          final pageNum = f * 6 + s + 1;
          final imgId = 'img_${folioId}_$s';
          pages.add({
            'id': 'p_$pageNum',
            'pageNumber': pageNum,
            'imageId': imgId,
            'flowSource': 'manuscript',
            'manuscriptSheetIndex': s,
          });
          stats[imgId] = {
            'originFolioId': folioId,
            'originFolioTitle': folioTitle,
          };
        }
      }

      final groups = groupPagesForEditText(
        fanzineId: 'zine_bundle_1',
        pages: pages,
        preloadedImageStats: stats,
      );

      expect(groups.length, equals(4));
      expect(groups[0].sourceFolioId, equals('folio_1'));
      expect(groups[0].headerLabel, equals('PAGES 1–6 · Folio 1'));
      expect(groups[1].sourceFolioId, equals('folio_2'));
      expect(groups[1].headerLabel, equals('PAGES 7–12 · Folio 2'));
      expect(groups[2].sourceFolioId, equals('folio_3'));
      expect(groups[2].headerLabel, equals('PAGES 13–18 · Folio 3'));
      expect(groups[3].sourceFolioId, equals('folio_4'));
      expect(groups[3].headerLabel, equals('PAGES 19–24 · Folio 4'));
    });

    test('preserves standalone covers & inserts alongside 1 manuscript edit box', () {
      final pages = <Map<String, dynamic>>[
        {
          'id': 'p_cover',
          'pageNumber': 1,
          'imageId': 'img_cover',
          'flowSource': 'standalone',
        },
        for (int i = 0; i < 10; i++)
          {
            'id': 'p_ms_$i',
            'pageNumber': i + 2,
            'imageId': 'img_ms_$i',
            'flowSource': 'manuscript',
            'manuscriptSheetIndex': i,
          },
        {
          'id': 'p_centerfold',
          'pageNumber': 12,
          'imageId': 'img_centerfold',
        },
        for (int i = 10; i < 20; i++)
          {
            'id': 'p_ms_$i',
            'pageNumber': i + 3,
            'imageId': 'img_ms_$i',
            'flowSource': 'manuscript',
            'manuscriptSheetIndex': i,
          },
        {
          'id': 'p_back',
          'pageNumber': 23,
          'imageId': 'img_back',
          'flowSource': 'standalone',
        },
      ];

      final groups = groupPagesForEditText(
        fanzineId: 'folio_mixed',
        pages: pages,
      );

      // 1 cover + 1 unified manuscript box (all 20 sheets) + 1 centerfold + 1 back cover = 4 boxes
      expect(groups.length, equals(4));
      expect(groups[0].isManuscript, isFalse);
      expect(groups[0].headerLabel, equals('PAGE 1'));

      expect(groups[1].isManuscript, isTrue);
      expect(groups[1].pageIndices.length, equals(20));
      expect(groups[1].headerLabel, equals('PAGES 2–22 · FOLIO MANUSCRIPT'));

      expect(groups[2].isManuscript, isFalse);
      expect(groups[2].headerLabel, equals('PAGE 12'));

      expect(groups[3].isManuscript, isFalse);
      expect(groups[3].headerLabel, equals('PAGE 23'));
    });

    test('forceIncludeCurrentFolioManuscript adds 1 edit box for fresh 0-page folio', () {
      final groups = groupPagesForEditText(
        fanzineId: 'fresh_folio',
        fanzineTitle: 'New Draft',
        pages: const [],
        forceIncludeCurrentFolioManuscript: true,
      );

      expect(groups.length, equals(1));
      expect(groups.first.isManuscript, isTrue);
      expect(groups.first.sourceFolioId, equals('fresh_folio'));
      expect(groups.first.headerLabel, equals('NEW MANUSCRIPT · New Draft'));
    });
  });
}
