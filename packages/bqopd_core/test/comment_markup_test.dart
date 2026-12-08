import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('CommentMarkupParser', () {
    test('parses multi-paragraph {{COMMENT}} and paired {{REPLY | to=...}} blocks', () {
      const md = '''
# SANDMAN LETTERS

{{COMMENT: cmt_neil_91}}
Dear Sandfolk,

Neil has an uncanny way of topping [[Neil Gaiman|user:uid_gaiman]] every issue.

Yours till waking,
Neil Ahlquist
{{/COMMENT}}

{{REPLY: cmt_ed_reply_91 | to=cmt_neil_91}}
Every time I try to remember how far the Sandman's realm extends, I feel drowsy.
{{/REPLY}}
''';

      final blocks = CommentMarkupParser.parseBlocks(md);
      expect(blocks.length, equals(2));

      expect(blocks[0].commentId, equals('cmt_neil_91'));
      expect(blocks[0].isReply, isFalse);
      expect(blocks[0].replyToCommentId, isNull);
      expect(blocks[0].body, contains('Dear Sandfolk,'));
      expect(blocks[0].body, contains('[[Neil Gaiman|user:uid_gaiman]]'));
      expect(blocks[0].body, contains('Neil Ahlquist'));

      expect(blocks[1].commentId, equals('cmt_ed_reply_91'));
      expect(blocks[1].isReply, isTrue);
      expect(blocks[1].replyToCommentId, equals('cmt_neil_91'));
      expect(blocks[1].body, contains('Every time I try to remember'));

      expect(
        CommentMarkupParser.extractReferencedCommentIds(md),
        equals(['cmt_neil_91', 'cmt_ed_reply_91']),
      );
    });

    test('replaceBlockBody updates only the targeted comment body in place', () {
      const md = '''
{{COMMENT: cmt_1}}
First body.
{{/COMMENT}}

{{REPLY: cmt_2 | to=cmt_1}}
Reply body.
{{/REPLY}}''';

      final updated = CommentMarkupParser.replaceBlockBody(
        md,
        'cmt_1',
        'Updated first body.\n\nSecond paragraph.',
      );

      final blocks = CommentMarkupParser.parseBlocks(updated);
      expect(blocks.length, equals(2));
      expect(
        blocks[0].body,
        equals('Updated first body.\n\nSecond paragraph.'),
      );
      expect(blocks[1].body, equals('Reply body.'));
      expect(blocks[1].replyToCommentId, equals('cmt_1'));
    });
  });

  group('TextHtmlRenderer + HtmlSanitizer comment & reply rendering', () {
    test('renders <article> comment & italicized reply blocks and survives HtmlSanitizer', () {
      const md = '''
{{COMMENT: cmt_neil_91}}
First paragraph with [[Sandman #20]].

Second paragraph of letter.
{{/COMMENT}}

{{REPLY: cmt_ed_reply_91 | to=cmt_neil_91}}
Editor italicized reply here.
{{/REPLY}}
''';

      final metadata = {
        'cmt_neil_91': const CommentMarkupMetadata(
          commentId: 'cmt_neil_91',
          displayName: 'Neil Ahlquist',
          username: 'neil-ahlquist',
          authorUid: 'uid_neil',
          location: 'Minneapolis, MN',
          historicalDate: 'August, 1991',
        ),
        'cmt_ed_reply_91': const CommentMarkupMetadata(
          commentId: 'cmt_ed_reply_91',
          displayName: 'Alisa Kwitney',
          username: 'alisa_kwitney',
          historicalDate: 'August, 1991',
          replyToCommentId: 'cmt_neil_91',
        ),
      };

      final rawHtml = TextHtmlRenderer.renderToHtml(
        md,
        commentMetadata: metadata,
      );
      final sanitized = HtmlSanitizer.sanitize(rawHtml);

      expect(sanitized, contains('<article '));
      expect(sanitized, contains('data-comment-id="cmt_neil_91"'));
      expect(sanitized, contains('data-comment-id="cmt_ed_reply_91"'));
      expect(sanitized, contains('data-reply-to="cmt_neil_91"'));
      expect(sanitized, contains('href="/@neil-ahlquist"'));
      expect(sanitized, contains('Minneapolis, MN'));
      expect(sanitized, contains('August, 1991'));
      expect(sanitized, contains('First paragraph with'));
      expect(sanitized, contains('Second paragraph of letter.'));
      expect(sanitized, contains('reader-reply-block'));
      expect(sanitized, contains('font-style: italic'));
      expect(sanitized, contains('Editor italicized reply here.'));
    });
  });

  group('PublisherLayoutEngine comment markup & sheetHash', () {
    test('typesets multi-paragraph comments, italicizes {{REPLY}} blocks, and tracks per-sheet referencedCommentIds', () {
      const md = '''
{{COMMENT: cmt_p1}}
Paragraph one on page one.

Paragraph two on page one.
{{/COMMENT}}

{{REPLY: cmt_p1_reply | to=cmt_p1}}
Italicized editor reply on page one.
{{/REPLY}}

{{PAGE_BREAK}}

{{COMMENT: cmt_p2}}
Letter exclusively on page two.
{{/COMMENT}}
''';

      final metadata = {
        'cmt_p1': const CommentMarkupMetadata(
          commentId: 'cmt_p1',
          displayName: 'Neil Ahlquist',
          username: 'neil-ahlquist',
          authorUid: 'uid_neil',
          location: 'Minneapolis, MN',
          historicalDate: 'August, 1991',
        ),
        'cmt_p1_reply': const CommentMarkupMetadata(
          commentId: 'cmt_p1_reply',
          displayName: 'Alisa Kwitney',
          replyToCommentId: 'cmt_p1',
        ),
        'cmt_p2': const CommentMarkupMetadata(
          commentId: 'cmt_p2',
          displayName: 'John Regehr',
          location: 'Manhattan, KS 66502',
        ),
      };

      final displayList = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'sandman_29',
        rawMarkdown: md,
        commentMetadata: metadata,
      );

      expect(displayList.pageCount, equals(2));

      final sheet1 = displayList.pages[0];
      final sheet2 = displayList.pages[1];

      expect(
        sheet1.referencedCommentIds,
        equals(['cmt_p1', 'cmt_p1_reply']),
      );
      expect(sheet2.referencedCommentIds, equals(['cmt_p2']));

      // Verify Page 1 text commands include resolved header and italicized reply body
      final p1TextCmds =
          sheet1.commands.whereType<DrawTextCommand>().toList();
      expect(
        p1TextCmds.any((c) => c.text.contains('Neil Ahlquist')),
        isTrue,
      );
      expect(
        p1TextCmds.any((c) => c.text.contains('Paragraph one on page one.') && !c.isItalic),
        isTrue,
      );
      final italicReplyLines = p1TextCmds
          .where((c) => c.isItalic && c.fontSize == 40.0)
          .map((c) => c.text)
          .join(' ');
      expect(
        italicReplyLines,
        contains('Italicized editor reply on page one.'),
      );

      // Verify HTML slice on Sheet 1 preserves comment markup and excludes Sheet 2's comment
      expect(sheet1.sheetHtml, contains('data-comment-id="cmt_p1"'));
      expect(sheet1.sheetHtml, contains('data-reply-to="cmt_p1"'));
      expect(sheet1.sheetHtml, isNot(contains('cmt_p2')));
      expect(sheet2.sheetHtml, contains('data-comment-id="cmt_p2"'));
      expect(sheet2.sheetHtml, isNot(contains('cmt_p1')));

      // Verify JSON round-trip preserves referencedCommentIds
      final roundTripped = PageLayoutSheet.fromJson(sheet1.toJson());
      expect(
        roundTripped.referencedCommentIds,
        equals(['cmt_p1', 'cmt_p1_reply']),
      );
      expect(roundTripped.computeSheetHash(), equals(sheet1.computeSheetHash()));
    });

    test('computeSheetHash() changes when comment body or resolved comment metadata changes without affecting other sheets', () {
      String buildMd({required String p1Body}) => '''
{{COMMENT: cmt_1}}
$p1Body
{{/COMMENT}}

{{PAGE_BREAK}}

{{COMMENT: cmt_2}}
Unchanged page two letter.
{{/COMMENT}}
''';

      const metaV1 = {
        'cmt_1': CommentMarkupMetadata(
          commentId: 'cmt_1',
          displayName: 'Neil Ahlquist',
          username: 'neil-ahlquist',
          location: 'Minneapolis, MN',
        ),
        'cmt_2': CommentMarkupMetadata(
          commentId: 'cmt_2',
          displayName: 'John Regehr',
        ),
      };

      const metaV2HandleChanged = {
        'cmt_1': CommentMarkupMetadata(
          commentId: 'cmt_1',
          displayName: 'Neil Ahlquist',
          username: 'neil_ahlquist_91',
          location: 'Minneapolis, MN',
        ),
        'cmt_2': CommentMarkupMetadata(
          commentId: 'cmt_2',
          displayName: 'John Regehr',
        ),
      };

      final base = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'hash_test',
        rawMarkdown: buildMd(p1Body: 'Original body text.'),
        commentMetadata: metaV1,
        includeHtml: false,
      );

      final editedBody = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'hash_test',
        rawMarkdown: buildMd(p1Body: 'Edited body text.'),
        commentMetadata: metaV1,
        includeHtml: false,
      );

      final editedMetadata = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'hash_test',
        rawMarkdown: buildMd(p1Body: 'Original body text.'),
        commentMetadata: metaV2HandleChanged,
        includeHtml: false,
      );

      // Body edit invalidates Page 1 only
      expect(
        editedBody.pages[0].computeSheetHash(),
        isNot(equals(base.pages[0].computeSheetHash())),
      );
      expect(
        editedBody.pages[1].computeSheetHash(),
        equals(base.pages[1].computeSheetHash()),
      );

      // Resolved metadata change (e.g. @handle update) invalidates Page 1 only
      expect(
        editedMetadata.pages[0].computeSheetHash(),
        isNot(equals(base.pages[0].computeSheetHash())),
      );
      expect(
        editedMetadata.pages[1].computeSheetHash(),
        equals(base.pages[1].computeSheetHash()),
      );
    });

    test('records referencedCommentIds on both sheets when a long comment overflows across a page boundary', () {
      final longBody = List.generate(
        185,
        (i) => 'Line filler sentence number $i in a very long letter.',
      ).join('\n\n');

      final md = '''
{{COMMENT: cmt_long}}
$longBody
{{/COMMENT}}
''';

      final dl = PublisherLayoutEngine.compileToDisplayList(
        fanzineId: 'overflow_comment',
        rawMarkdown: md,
        commentMetadata: const {
          'cmt_long': CommentMarkupMetadata(
            commentId: 'cmt_long',
            displayName: 'Long Writer',
          ),
        },
        includeHtml: false,
      );

      expect(dl.pageCount, greaterThanOrEqualTo(2));
      expect(dl.pages[0].referencedCommentIds, contains('cmt_long'));
      expect(dl.pages[1].referencedCommentIds, contains('cmt_long'));
    });

    test('CommentThreadBuilder merges, deduplicates, orders printed-first, and enforces 2-level nesting', () {
      final rawComments = <Map<String, dynamic>>[
        // App comment written about this page, printed in Fractilezine #7
        {
          '_id': 'cmt_app_printed',
          'aboutImageId': 'img_sandman_p2',
          'contentId': 'img_sandman_p2',
          'printStatus': 'printed',
          'genesisImageId': 'img_fract_p14',
          'printedImageIds': ['img_fract_p14'],
          'printAppearances': [
            {
              'fanzineId': 'fz_fract_7',
              'fanzineTitle': 'Fractilezine #7',
              'shortCode': 'FRACT07',
              'imageId': 'img_fract_p14',
              'pageNumber': 14,
              'isGenesis': true,
            },
          ],
          'text': 'whatever',
          'createdAt': DateTime(2026, 4, 2, 10, 0),
        },
        // Duplicate copy returned by a second query
        {
          '_id': 'cmt_neil',
          'printedImageIds': ['img_sandman_p2', 'img_radius_p12'],
          'genesisImageId': 'img_sandman_p2',
          'printStatus': 'printed',
          'text': 'Dear Sandfolk...',
          'createdAt': DateTime(1991, 8, 1),
        },
        // Printed reply to Neil
        {
          '_id': 'cmt_neil_reply',
          'replyToCommentId': 'cmt_neil',
          'printedImageIds': ['img_sandman_p2'],
          'printStatus': 'printed',
          'text': 'Thanks for writing!',
          'createdAt': DateTime(1991, 8, 2),
        },
        // Queued reply to Neil from an app reader
        {
          '_id': 'cmt_queued_reply',
          'aboutImageId': 'img_sandman_p2',
          'replyToCommentId': 'cmt_neil',
          'printStatus': 'queued',
          'text': 'Great letter Neil!',
          'createdAt': DateTime(2026, 4, 3),
        },
        // 3rd-level reply pointing to cmt_neil_reply (must flatten to cmt_neil, max depth = 2)
        {
          '_id': 'cmt_depth3_guard',
          'aboutImageId': 'img_sandman_p2',
          'replyToCommentId': 'cmt_neil_reply',
          'printStatus': 'queued',
          'text': 'Flattened reply.',
          'createdAt': DateTime(2026, 4, 4),
        },
        // Queued root app comment
        {
          '_id': 'cmt_app_queued',
          'aboutImageId': 'img_sandman_p2',
          'printStatus': 'queued',
          'text': 'Pending print root comment.',
          'createdAt': DateTime(2026, 4, 5),
        },
        // Duplicate of cmt_neil
        {
          '_id': 'cmt_neil',
          'printedImageIds': ['img_sandman_p2', 'img_radius_p12'],
          'genesisImageId': 'img_sandman_p2',
          'printStatus': 'printed',
          'text': 'Dear Sandfolk...',
          'createdAt': DateTime(1991, 8, 1),
        },
      ];

      final feed = CommentThreadBuilder.buildUnifiedFeed(
        currentImageId: 'img_sandman_p2',
        comments: rawComments,
        printedOrderIds: const ['cmt_neil', 'cmt_neil_reply'],
      );

      expect(feed.printedHere, hasLength(1));
      expect(feed.printedHere.first.root['_id'], equals('cmt_neil'));
      expect(feed.printedHere.first.isPrintedHere, isTrue);
      expect(
        feed.printedHere.first.replies.map((r) => r['_id']).toList(),
        equals(['cmt_neil_reply', 'cmt_queued_reply', 'cmt_depth3_guard']),
      );

      expect(feed.aboutHere, hasLength(2));
      expect(feed.aboutHere[0].root['_id'], equals('cmt_app_printed'));
      expect(feed.aboutHere[1].root['_id'], equals('cmt_app_queued'));

      // Badge resolution
      expect(
        CommentThreadBuilder.resolvePrintBadge(
          feed.printedHere.first.root,
          currentImageId: 'img_sandman_p2',
        ),
        isNull,
      );
      final printedElsewhereBadge = CommentThreadBuilder.resolvePrintBadge(
        feed.aboutHere[0].root,
        currentImageId: 'img_sandman_p2',
      );
      expect(printedElsewhereBadge, isNotNull);
      expect(printedElsewhereBadge!.isQueued, isFalse);
      expect(printedElsewhereBadge.label, equals('Printed in Fractilezine #7 · p. 14'));
      expect(printedElsewhereBadge.shortCode, equals('FRACT07'));

      final queuedBadge = CommentThreadBuilder.resolvePrintBadge(
        feed.aboutHere[1].root,
        currentImageId: 'img_sandman_p2',
      );
      expect(queuedBadge, isNotNull);
      expect(queuedBadge!.isQueued, isTrue);
      expect(queuedBadge.label, equals('Pending print'));
    });
  });
}
