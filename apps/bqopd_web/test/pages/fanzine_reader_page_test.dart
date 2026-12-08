import 'package:bqopd_core/bqopd_core.dart';
import 'package:bqopd_web/pages/fanzine_reader_page.dart';
import 'package:test/test.dart';

void main() {
  group('FanzineReaderPage.resolveAuthorizedToolScope', () {
    final liveFolio = <String, dynamic>{
      'ownerId': 'owner_1',
      'editorId': 'editor_2',
      'editors': ['coeditor_3'],
      'curators': ['curator_4'],
      'type': 'folio',
      'isLive': true,
    };

    test('downgrades guest and unauthorized user on /editor/:fanzineId to ToolScope.reader', () {
      expect(
        FanzineReaderPage.resolveAuthorizedToolScope(
          fanzineId: 'fz_1',
          fanzineData: liveFolio,
          isEditingMode: true,
          requestedScope: null,
          viewerUid: null,
        ),
        equals(ToolScope.reader),
      );

      expect(
        FanzineReaderPage.resolveAuthorizedToolScope(
          fanzineId: 'fz_1',
          fanzineData: liveFolio,
          isEditingMode: true,
          requestedScope: null,
          viewerUid: 'stranger_99',
          viewerAccount: UserAccount(
            uid: 'stranger_99',
            email: 'stranger@example.com',
          ),
        ),
        equals(ToolScope.reader),
      );
    });

    test('allows owner, editor, curator, and staff into editor/curator scopes', () {
      for (final uid in ['owner_1', 'editor_2', 'coeditor_3', 'curator_4']) {
        expect(
          FanzineReaderPage.resolveAuthorizedToolScope(
            fanzineId: 'fz_1',
            fanzineData: liveFolio,
            isEditingMode: true,
            requestedScope: null,
            viewerUid: uid,
          ),
          equals(ToolScope.editor),
        );
      }

      expect(
        FanzineReaderPage.resolveAuthorizedToolScope(
          fanzineId: 'fz_1',
          fanzineData: {...liveFolio, 'type': 'ingested'},
          isEditingMode: true,
          requestedScope: null,
          viewerUid: 'staff_mod',
          viewerAccount: UserAccount(
            uid: 'staff_mod',
            email: 'mod@example.com',
            isModerator: true,
          ),
        ),
        equals(ToolScope.curator),
      );
    });

    test('always forces ToolScope.reader for virtual ugc_ payloads', () {
      expect(
        FanzineReaderPage.resolveAuthorizedToolScope(
          fanzineId: 'ugc_img_1',
          fanzineData: liveFolio,
          isEditingMode: true,
          requestedScope: null,
          viewerUid: 'owner_1',
        ),
        equals(ToolScope.reader),
      );
    });
  });
}
