import 'package:bqopd_core/bqopd_core.dart';
import 'package:bqopd_web/components/historical_letter_card.dart';
import 'package:bqopd_web/services/address_radius_letters.dart';
import 'package:bqopd_web/utils/publisher_compiler.dart';
import 'package:test/test.dart';

void main() {
  group('Phase 3: Curator & Publisher Comment Markup Sync', () {
    test('upsertCommentBlockInPageText inserts replies right after parent and updates in place', () {
      const initial = 'Intro header';
      final withRoot = PublisherCompiler.upsertCommentBlockInPageText(
        existingText: initial,
        commentId: 'cmt_root',
        body: 'Dear Sandman...',
      );
      expect(withRoot, contains('{{COMMENT: cmt_root}}\nDear Sandman...\n{{/COMMENT}}'));

      final withOther = PublisherCompiler.upsertCommentBlockInPageText(
        existingText: withRoot,
        commentId: 'cmt_other',
        body: 'Second letter.',
      );

      final withReply = PublisherCompiler.upsertCommentBlockInPageText(
        existingText: withOther,
        commentId: 'cmt_reply',
        body: 'Thanks for writing!',
        isReply: true,
        replyToCommentId: 'cmt_root',
      );

      final replyIndex = withReply.indexOf('{{REPLY: cmt_reply | to=cmt_root}}');
      final otherIndex = withReply.indexOf('{{COMMENT: cmt_other}}');
      expect(replyIndex, greaterThan(withReply.indexOf('{{COMMENT: cmt_root}}')));
      expect(replyIndex, lessThan(otherIndex));

      // Editing an existing comment updates it in place
      final updated = PublisherCompiler.upsertCommentBlockInPageText(
        existingText: withReply,
        commentId: 'cmt_root',
        body: 'Dear Sandman (edited)!',
      );
      expect(updated, contains('{{COMMENT: cmt_root}}\nDear Sandman (edited)!\n{{/COMMENT}}'));
      expect(
        RegExp(r'\{\{COMMENT:\s*cmt_root\}\}').allMatches(updated).length,
        equals(1),
      );

      // Removing a comment leaves remaining blocks intact
      final removed = PublisherCompiler.removeCommentBlockFromPageText(
        existingText: updated,
        commentId: 'cmt_reply',
      );
      expect(removed, isNot(contains('cmt_reply')));
      expect(removed, contains('cmt_root'));
      expect(removed, contains('cmt_other'));
    });

    test('syncCommentMarkupOnSave writes back on genesis page and preserves canonical text on reprint', () async {
      final dbDocs = <String, Map<String, dynamic>>{
        'cmt_genesis': {
          'displayName': 'Neil',
          'username': 'neil',
          'genesisImageId': 'img_genesis_p2',
          'text': 'Original genesis text.',
        },
        'cmt_reprint': {
          'displayName': 'Todd',
          'username': 'todd',
          'genesisImageId': 'img_sandman_p1',
          'text': 'Long canonical letter in Sandman.',
        },
      };
      final writtenBack = <String, String>{};

      final res = await PublisherCompiler.syncCommentMarkupOnSave(
        targetImageId: 'img_genesis_p2',
        markdown: '''
{{COMMENT: cmt_genesis}}
Updated genesis text!
{{/COMMENT}}

{{COMMENT: cmt_reprint}}
Shortened reprint excerpt.
{{/COMMENT}}
''',
        docFetcher: (id) async => dbDocs[id],
        commentTextUpdater: (id, updatedText) async {
          writtenBack[id] = updatedText;
        },
      );

      expect(res.writtenBackIds, equals(['cmt_genesis']));
      expect(res.localOverrideIds, equals(['cmt_reprint']));
      expect(writtenBack['cmt_genesis'], equals('Updated genesis text!'));
      expect(writtenBack.containsKey('cmt_reprint'), isFalse);
    });

    test('AddressRadiusLetters.buildLetterMarkdown emits paired {{COMMENT}} block for identified letters', () {
      const entry = HistoricalLetterEntry(
        commentId: 'cmt_123',
        fanzineId: 'fz_1',
        fanzineTitle: 'The Sandman',
        wholeNumber: '29',
        publishedDate: 'Aug 1991',
        letterText: 'Hello from [[Minneapolis, MN|user:u1]].',
        authorName: 'Jane Doe',
        authorHandle: 'janedoe',
        location: 'Minneapolis, MN',
      );

      final md = AddressRadiusLetters.buildLetterMarkdown(entry);
      expect(md, contains('{{COMMENT: cmt_123}}'));
      expect(md, contains('{{/COMMENT}}'));
      expect(md, isNot(contains('### [[Jane Doe')));
    });

    test('compileManuscriptDisplayList hydrates referencedCommentIds and renders comment blocks', () {
      final manuscript = FolioManuscript(
        rawMarkdown: '''
{{COMMENT: cmt_a}}
First letter body.
{{/COMMENT}}

{{REPLY: cmt_b | to=cmt_a}}
Editor reply body.
{{/REPLY}}
''',
      );

      final dl = PublisherCompiler.compileManuscriptDisplayList(
        fanzineId: 'fz_test',
        manuscript: manuscript,
        commentMetadata: const {
          'cmt_a': CommentMarkupMetadata(
            commentId: 'cmt_a',
            displayName: 'Alice Reader',
            username: 'alice',
            cityStateZipLine: 'Minneapolis, MN',
          ),
          'cmt_b': CommentMarkupMetadata(
            commentId: 'cmt_b',
            displayName: 'Bob Editor',
            username: 'bob',
            replyToCommentId: 'cmt_a',
          ),
        },
      );

      expect(dl.pages, isNotEmpty);
      expect(dl.pages.first.referencedCommentIds, equals(['cmt_a', 'cmt_b']));
      expect(dl.pages.first.extractedTextHtml, contains('data-comment-id="cmt_a"'));
      expect(dl.pages.first.extractedTextHtml, contains('data-reply-to="cmt_a"'));
    });
  });
}
