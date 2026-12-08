import 'dart:async';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../repositories/repositories.dart';
import '../utils/server_response.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/unsaved_fanzine_registry.dart';
import '../components/fanzine_header.dart';
import '../components/fanzine_editor.dart';
import '../components/fanzine_layout.dart';

/// Top-level coordinator page for the dedicated `/terminal` game administration portal.
///
/// Mirrors the 3-column production desk layout of `/publisher` ([PublisherPage]):
/// - Columns 1 & 2 display live 5:8 sheets synthesized from the canonical single-world
///   state (Overhead Tactical Grids, Player & NPC Dossiers with Possessions, and 1p Drama Ads),
///   complete with active `[terminal]` social buttons for live testing.
/// - Column 3 hosts [TerminalAdminColumnPanel] (`BonusRowType.terminalAdmin`) for full
///   Create / Read / Update / Delete administration of Players, Possessions, Stats,
///   NPCs, World Rooms, Props (`MooObject`), and Digital Twin Encounters.
class TerminalAdminPage extends StatefulComponent {
  final AuthState? authState;
  final AuthBloc? authBloc;
  final IUserRepository? userRepository;
  final IEngagementRepository? engagementRepository;

  const TerminalAdminPage({
    this.authState,
    this.authBloc,
    this.userRepository,
    this.engagementRepository,
    super.key,
  });

  @override
  State<TerminalAdminPage> createState() => _TerminalAdminPageState();
}

class _TerminalAdminPageState extends State<TerminalAdminPage> {
  static const String _previewFanzineId = 'terminal_admin_live_atlas';
  static const String _previewShortCode = 'TRMADM';

  late final IGameService _gameService;
  StreamSubscription<WorldStateSnapshot>? _worldSub;
  StreamSubscription<CharacterbookDraft?>? _characterbookSub;

  WorldStateSnapshot _worldState = TerminalWorldEngine.seedSector7G();
  CharacterbookDraft? _activeCharacterbook;

  Map<String, dynamic>? _fanzineData;
  List<Map<String, dynamic>> _pages = [];
  Map<String, Map<String, dynamic>> _imageStats = {};
  bool? _overriddenTwoPage;

  bool _authorized = false;
  bool _authCheckCompleted = false;
  String? _checkedUid;
  StreamSubscription<UserAccount?>? _viewerAccountSub;

  @override
  void initState() {
    super.initState();
    _gameService = createGameService();
    _worldState = TerminalWorldEngine.seedSector7G();
    final defaultPlayer =
        _worldState.entities.values
            .where((e) => e.role == EntityRole.player)
            .firstOrNull ??
        _worldState.entities.values.firstOrNull;
    _activeCharacterbook =
        UnsavedFanzineRegistry.activeTerminalCharacterbook ??
        (defaultPlayer != null
            ? CharacterbookDraft.fromWorldEntity(defaultPlayer, _worldState)
            : const CharacterbookDraft(
                entityId: 'starter_hero',
                characterName: 'ZeroCool',
              ));
    _syncPreviewFanzine();

    if (kIsWeb) {
      _checkAuthorization();
      _worldSub = _gameService.watchCanonicalWorld().listen((snap) {
        if (mounted) {
          setState(() {
            _worldState = snap;
            _syncPreviewFanzine();
          });
        }
      });
      _characterbookSub = UnsavedFanzineRegistry
          .watchActiveTerminalCharacterbook()
          .listen((draft) {
            if (mounted) {
              setState(() {
                _activeCharacterbook = draft;
                _syncPreviewFanzine();
              });
            }
          });
    }
  }

  @override
  void didUpdateComponent(TerminalAdminPage oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (!kIsWeb) return;
    if (oldComponent.authState?.user?.uid != component.authState?.user?.uid ||
        oldComponent.authState?.status != component.authState?.status) {
      _checkAuthorization();
    }
  }

  void _checkAuthorization() {
    final uid = component.authState?.user?.uid ?? getCurrentUserId();
    if (uid == null || component.userRepository == null) {
      _viewerAccountSub?.cancel();
      _viewerAccountSub = null;
      _checkedUid = null;
      final isAuthStillLoading =
          component.authState?.status == AuthStatus.initial ||
          component.authState?.status == AuthStatus.loading;
      if (mounted) {
        setState(() {
          _authorized = false;
          _authCheckCompleted = !isAuthStillLoading;
        });
      }
      return;
    }

    if (uid == _checkedUid && _viewerAccountSub != null) return;

    _viewerAccountSub?.cancel();
    _checkedUid = uid;
    if (mounted) {
      setState(() {
        _authCheckCompleted = false;
      });
    }

    _viewerAccountSub = component.userRepository!.watchUserAccount(uid).listen((account) {
      if (mounted) {
        final bool canAccess = account != null && account.isTerminalGM;
        setState(() {
          _authorized = canAccess;
          _authCheckCompleted = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _viewerAccountSub?.cancel();
    _worldSub?.cancel();
    _characterbookSub?.cancel();
    super.dispose();
  }

  void _syncPreviewFanzine() {
    final uid =
        component.authState?.user?.uid ?? getCurrentUserId() ?? 'system';
    final draft = _activeCharacterbook;
    final List<FanzinePage> previewPages = draft != null
        ? CharacterbookBuilder.build24Pages(draft)
        : TerminalAdminEngine.buildAdminPreviewPages(_worldState);
    final String title = draft != null
        ? '${draft.bookTitle} (Ed. ${draft.editionNumber.toString().padLeft(2, "0")})'
        : 'terminal // canonical world (${_worldState.currentWeekId})';
    final String shortCode = draft != null ? draft.shortCode : _previewShortCode;

    final fanzine = Fanzine(
      id: _previewFanzineId,
      title: title,
      ownerId: uid,
      curators: [uid],
      collections: [uid],
      type: FanzineType.folio,
      isLive: false,
      processingStatus: 'complete',
      shortCode: shortCode,
      twoPage: true,
      hasCover: true,
    );

    UnsavedFanzineRegistry.add(fanzine, previewPages);

    _fanzineData = {
      'id': fanzine.id,
      'title': fanzine.title,
      'type': fanzine.type.name,
      'isLive': fanzine.isLive,
      'processingStatus': fanzine.processingStatus,
      'ownerId': fanzine.ownerId,
      'curators': fanzine.curators,
      'collections': fanzine.collections,
      'twoPage': fanzine.twoPage,
      'hasCover': fanzine.hasCover,
      'shortCode': fanzine.shortCode,
    };

    final stats = <String, Map<String, dynamic>>{};
    _pages = previewPages.map((p) {
      final imgId = p.imageId ?? p.id;
      stats[imgId] = {
        'isGame': true,
        'likeCount': 0,
        'commentCount': 0,
      };
      return {
        '__id': p.id,
        'imageId': p.imageId,
        'imageUrl': p.imageUrl,
        'gridUrl': p.gridUrl,
        'listUrl': p.listUrl,
        'pageNumber': p.pageNumber,
        'status': p.status,
        'templateId': p.templateId,
        'spreadPosition': p.spreadPosition,
        'sidePreference': p.sidePreference,
        'width': p.width,
        'height': p.height,
        'is5x8': p.is5x8 ?? true,
        'text': p.text,
        'textHtml': p.textHtml,
        'text_html': p.textHtml,
      };
    }).toList();
    _imageStats = stats;
  }

  @override
  Component build(BuildContext context) {
    if (!kIsWeb) {
      setServerHeader(context, 'Cache-Control', 'no-store');
    }
    final headComponent = Document.head(
      title: 'Terminal Admin | bqopd',
      meta: const {'robots': 'noindex'},
    );

    if (!_authCheckCompleted) {
      return div(
        classes: 'flex-col items-center justify-center w-full',
        attributes: const {'style': 'min-height: 100vh;'},
        [
          headComponent,
          p([Component.text('Verifying terminal GM credentials...')]),
        ],
      );
    }

    if (!_authorized) {
      return div(
        classes: 'flex-col items-center justify-center w-full p-8',
        attributes: const {'style': 'min-height: 100vh; text-align: center;'},
        [
          headComponent,
          h2([Component.text('Terminal GM Console Restricted')], classes: 'font-bold text-lg text-black mb-2'),
          p([Component.text('The /terminal workspace is restricted to users holding the terminalGM capability role.')], classes: 'text-sm text-gray mb-4'),
          a(
            href: '/',
            classes: 'text-sm font-bold text-black border border-black px-4 py-2 rounded-md',
            events: {
              'click': (e) {
                e.preventDefault();
                Router.of(context).push('/');
              }
            },
            [Component.text('Return Home')],
          ),
        ],
      );
    }

    final listHeader = FanzineEditor(
      frefFanzineId: _previewFanzineId,
      shortCode: _previewShortCode,
      fanzineData: _fanzineData,
      creatorProfiles: const {},
      imageStats: _imageStats,
      pageStructure: _pages,
      authState: component.authState,
      authBloc: component.authBloc,
      twoPage: _overriddenTwoPage ?? true,
      onTwoPageChanged: (val) {
        setState(() {
          _overriddenTwoPage = val;
        });
      },
    );

    final gridHeader = FanzineHeader(
      authState: component.authState,
      authBloc: component.authBloc,
    );

    final gridStickyHeader = FanzineStickyHeader(
      authState: component.authState,
      authBloc: component.authBloc,
    );

    return div(
      classes: 'w-full h-full',
      [
        headComponent,
        FanzineLayout(
          fanzineId: _previewFanzineId,
          shortCode: _previewShortCode,
          fanzineType: 'folio',
          pages: _pages,
          hasCover: true,
          twoPage: _overriddenTwoPage ?? true,
          preloadedImageStats: _imageStats,
          likedImageIds: const {},
          authState: component.authState,
          authBloc: component.authBloc,
          isEditingMode: true,
          activeScope: ToolScope.editor,
          initialPanel: BonusRowType.terminalAdmin,
          gridHeader: gridHeader,
          gridStickyHeader: gridStickyHeader,
          listHeader: listHeader,
        ),
      ],
    );
  }
}
