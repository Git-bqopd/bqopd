import 'package:bqopd_web/utils/publisher_capacity_helper.dart';
import 'package:test/test.dart';

void main() {
  group('analyzePublisherCapacity', () {
    test('returns 0 / 189 lines and Column 1 of 3 for empty input', () {
      final cap = analyzePublisherCapacity('');
      expect(cap.pageCount, equals(0));
      expect(cap.currentColumn, equals(1));
      expect(cap.totalColumns, equals(3));
      expect(cap.linesUsedOnPage, equals(0));
      expect(cap.maxLinesPerPage, equals(189));
      expect(cap.overflowLines, equals(0));
      expect(cap.isOverflowing, isFalse);
    });

    test('tracks column progress accurately across 189-line page grid', () {
      // 70 single-line paragraphs: 1 line + 1 blank row = 2 rows each -> 31 items fit in Col 1 (62 rows),
      // remaining flow into Col 2.
      final markdown = List.generate(40, (i) => 'Line$i').join('\n\n');
      final cap = analyzePublisherCapacity(markdown);
      expect(cap.pageCount, equals(1));
      expect(cap.currentColumn, equals(2));
      expect(cap.linesUsedOnPage, greaterThan(63));
      expect(cap.linesUsedOnPage, lessThanOrEqualTo(126));
      expect(cap.isOverflowing, isFalse);
    });

    test('detects overflow lines when content exceeds 3 columns (189 rows)', () {
      // 100 short paragraphs * 2 rows = 200 rows -> overflows 189 rows onto page 2
      final markdown = List.generate(100, (i) => 'Line$i').join('\n\n');
      final cap = analyzePublisherCapacity(markdown);
      expect(cap.pageCount, equals(2));
      expect(cap.currentColumn, equals(3));
      expect(cap.linesUsedOnPage, equals(189));
      expect(cap.overflowLines, greaterThan(0));
      expect(cap.isOverflowing, isTrue);
    });

    test('expands gallery shorthand {{img01}} using natural dimensions', () {
      final shortNameImages = {
        'img01': {
          'fileUrl': 'https://example.com/photo.jpg',
          'width': 1000,
          'height': 1600,
        },
      };
      final cap = analyzePublisherCapacity(
        '{{img01}}\n\nShort caption',
        shortNameImages: shortNameImages,
      );
      expect(cap.pageCount, equals(1));
      // 1000x1600 at 608px wide = 972.8px -> 20 rows + 1 caption row = 21 rows
      expect(cap.linesUsedOnPage, equals(21));
    });
  });

  group('splitOverflowText', () {
    test('splits overflowing markdown into single-page prefix and non-empty overflow', () {
      final markdown = List.generate(110, (i) => 'Item$i [[Person$i]]').join('\n\n');
      final split = splitOverflowText(markdown);

      expect(split.page1Text, isNotEmpty);
      expect(split.overflowText, isNotEmpty);

      final page1Cap = analyzePublisherCapacity(split.page1Text);
      expect(page1Cap.pageCount, equals(1));
      expect(page1Cap.isOverflowing, isFalse);

      // Preserves raw wikilinks without expanding or duplicating
      expect(split.page1Text, contains('Item0 [[Person0]]'));
      expect(split.overflowText, contains('Item109 [[Person109]]'));
    });

    test('splits a single giant overflowing paragraph at a word boundary', () {
      final words = List.generate(1400, (i) => 'word$i').join(' ');
      final split = splitOverflowText(words);

      expect(split.page1Text, isNotEmpty);
      expect(split.overflowText, isNotEmpty);

      final page1Cap = analyzePublisherCapacity(split.page1Text);
      expect(page1Cap.pageCount, equals(1));
      expect(page1Cap.isOverflowing, isFalse);
      expect(split.overflowText, contains('word1399'));
    });

    test('returns original text and empty overflow when content fits on 1 page', () {
      const text = '# Title\n\nShort paragraph.';
      final split = splitOverflowText(text);
      expect(split.page1Text, equals(text));
      expect(split.overflowText, isEmpty);
    });
  });
}
