import 'dart:async';
import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/unsaved_fanzine_registry.dart';
import '../repositories/repositories.dart';
import '../components/fanzine_header.dart';
import '../components/fanzine_reader.dart';
import '../components/fanzine_editor.dart';
import '../components/fanzine_curator.dart';
import '../components/fanzine_layout.dart';
import '../utils/firebase_mocks.dart';
import '../utils/web_utils.dart';

/// Top-level coordinator page for public readers, editors, and curators.
/// Manages real-time data streaming, likes pipeline, dynamic `<head>` metadata,
/// and responsive layout delegation. Preserves pre-baked static HTML across
/// page structures for instant zero-latency reading.
class FanzineReaderPage extends StatefulComponent {
  /// Resolves whether [viewerUid] / [viewerAccount] is authorized to open the
  /// editor or curator workspace for [fanzineData]. Unauthorized visitors are
  /// downgraded to [ToolScope.reader].
  static bool canViewerEditFanzine({
    required String fanzineId,
    required Map<String, dynamic> fanzineData,
    required String? viewerUid,
    UserAccount? viewerAccount,
    bool isUnsavedTemp = false,
  }) {
    if (fanzineId.startsWith('ugc_')) return false;
    if (isUnsavedTemp) return true;
    final cleanUid = viewerUid?.trim() ?? '';
    if (cleanUid.isEmpty) return false;

    final ownerId = (fanzineData['ownerId'] ?? '').toString();
    final editorId = (fanzineData['editorId'] ?? '').toString();
    final editors = (fanzineData['editors'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    final curators = (fanzineData['curators'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];

    final bool isMember = cleanUid == ownerId ||
        cleanUid == editorId ||
        editors.contains(cleanUid) ||
        curators.contains(cleanUid);
    final bool isStaff = viewerAccount != null &&
        (viewerAccount.isAdmin ||
            viewerAccount.isModerator ||
            viewerAccount.isCuratorRole ||
            viewerAccount.isCurator);
    return isMember || isStaff;
  }

  /// Resolves the authorized [ToolScope], downgrading direct `/editor/:id`
  /// navigation by guests or non-owners to [ToolScope.reader].
  static ToolScope resolveAuthorizedToolScope({
    required String fanzineId,
    required Map<String, dynamic> fanzineData,
    required bool isEditingMode,
    required ToolScope? requestedScope,
    required String? viewerUid,
    UserAccount? viewerAccount,
    bool isUnsavedTemp = false,
  }) {
    final String fanzineType = (fanzineData['type'] ?? 'ingested').toString();
    final ToolScope desiredScope = requestedScope ??
        (isEditingMode
            ? (fanzineType == 'folio' || fanzineType == 'calendar'
                ? ToolScope.editor
                : ToolScope.curator)
            : ToolScope.reader);
    if (desiredScope == ToolScope.reader) {
      return ToolScope.reader;
    }
    final bool canEdit = canViewerEditFanzine(
      fanzineId: fanzineId,
      fanzineData: fanzineData,
      viewerUid: viewerUid,
      viewerAccount: viewerAccount,
      isUnsavedTemp: isUnsavedTemp,
    );
    return canEdit ? desiredScope : ToolScope.reader;
  }

  final String fanzineId;
  final int? initialPageNumber;
  final Map<String, dynamic>? preloadedFanzine;
  final List<Map<String, dynamic>>? preloadedPages;
  final Map<String, Map<String, dynamic>>? preloadedCreatorProfiles;
  final Map<String, Map<String, dynamic>>? preloadedImageStats;
  final AuthState? authState;
  final AuthBloc? authBloc;
  final bool isEditingMode;
  final ToolScope? activeScope;

  const FanzineReaderPage({
    required this.fanzineId,
    this.initialPageNumber,
    this.preloadedFanzine,
    this.preloadedPages,
    this.preloadedCreatorProfiles,
    this.preloadedImageStats,
    this.authState,
    this.authBloc,
    this.isEditingMode = false,
    this.activeScope,
    super.key,
  });

  @override
  State<FanzineReaderPage> createState() => _FanzineReaderPageState();
}

class _FanzineReaderPageState extends State<FanzineReaderPage> {
  Map<String, dynamic>? _fanzine;
  List<Map<String, dynamic>> _pages = [];
  Map<String, Map<String, dynamic>> _creatorProfiles = {};
  Map<String, Map<String, dynamic>> _imageStats = {};
  bool _loading = true;
  Set<String> _likedImageIds = {};
  dynamic _likesUnsub;
  dynamic _fanzineUnsub;
  dynamic _pagesUnsub;
  bool? _overriddenTwoPage;
  UserAccount? _viewerAccount;
  String? _checkedUid;
  StreamSubscription<UserAccount?>? _viewerAccountSub;

  /// Seeds `_imageStats` with page-level content fields (`text`, `youtubeId`, `isGame`, `isIndiciaPage`)
  /// so first-paint toolbar button visibility (`Text`, `Entities`, `YouTube`, `Terminal`)
  /// resolves accurately on frame 1 even before live Firestore snapshots arrive.
  Map<String, Map<String, dynamic>> _enrichStatsWithPageData(
      List<Map<String, dynamic>> pagesList,
      Map<String, Map<String, dynamic>> baseStats,
      ) {
    final enriched = baseStats.map(
          (k, v) => MapEntry(k, Map<String, dynamic>.from(v)),
    );
    for (final page in pagesList) {
      final imgId = page['imageId']?.toString() ?? '';
      if (imgId.isEmpty) continue;
      final existing = enriched[imgId] ?? <String, dynamic>{};
      final pageText = page['text']?.toString() ?? '';
      if (pageText.isNotEmpty &&
          (existing['text'] == null || existing['text'].toString().isEmpty) &&
          (existing['text_corrected'] == null ||
              existing['text_corrected'].toString().isEmpty)) {
        existing['text'] = pageText;
      }
      if (page['youtubeId'] != null && existing['youtubeId'] == null) {
        existing['youtubeId'] = page['youtubeId'];
      }
      if (page['isGame'] == true && existing['isGame'] == null) {
        existing['isGame'] = true;
      }
      if (page['isIndiciaPage'] == true && existing['isIndiciaPage'] == null) {
        existing['isIndiciaPage'] = true;
      }
      if (page['shortCode'] != null && existing['shortCode'] == null) {
        existing['shortCode'] = page['shortCode'];
      }
      if (page['originShortCode'] != null &&
          existing['originShortCode'] == null) {
        existing['originShortCode'] = page['originShortCode'];
      }
      if (page['originFolioId'] != null && existing['originFolioId'] == null) {
        existing['originFolioId'] = page['originFolioId'];
      }
      if (page['originFolioTitle'] != null &&
          existing['originFolioTitle'] == null) {
        existing['originFolioTitle'] = page['originFolioTitle'];
      }
      enriched[imgId] = existing;
    }
    return enriched;
  }

  @override
  void initState() {
    super.initState();
    if (component.preloadedFanzine != null && component.preloadedPages != null) {
      _fanzine = component.preloadedFanzine;
      _pages = component.preloadedPages!.map((p) {
        final map = Map<String, dynamic>.from(p);
        if (map['textHtml'] == null && map['text_html'] != null) {
          map['textHtml'] = map['text_html'];
        }
        return map;
      }).toList();
      _creatorProfiles = component.preloadedCreatorProfiles ?? {};
      _imageStats = _enrichStatsWithPageData(
        _pages,
        component.preloadedImageStats ?? {},
      );

      for (var page in _pages) {
        final imgId = page['imageId']?.toString();
        if (imgId != null && _imageStats.containsKey(imgId)) {
          final statsData = _imageStats[imgId]!;
          if (page['textHtml'] == null || page['textHtml'].toString().isEmpty) {
            final tHtml = statsData['text_html'] ?? statsData['textHtml'];
            if (tHtml != null && tHtml.toString().isNotEmpty) {
              page['textHtml'] = tHtml.toString();
              page['text_html'] = tHtml.toString();
            }
          }
        }
      }

      _loading = false;
      if (kIsWeb) {
        final shortCode = _fanzine?['shortCode'];
        if (shortCode != null && shortCode.toString().isNotEmpty) {
          redirectFanzinePath(context, shortCode.toString());
        }
        _listenToFanzineDoc();
        _listenToPagesDoc();
      }
    } else if (kIsWeb) {
      _loadData();
      _listenToFanzineDoc();
      _listenToPagesDoc();
    }
    _setupLikesPipeline();
    _listenToViewerAccount();
  }

  @override
  void didUpdateComponent(FanzineReaderPage oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (!kIsWeb) return;
    if (oldComponent.authState?.user?.uid != component.authState?.user?.uid ||
        oldComponent.authState?.status != component.authState?.status) {
      _listenToViewerAccount();
    }
  }

  void _listenToViewerAccount() {
    if (!kIsWeb) return;
    final uid = component.authState?.user?.uid ?? getCurrentUserId();
    if (uid == null || uid.isEmpty || isCurrentUserAnonymous()) {
      _viewerAccountSub?.cancel();
      _viewerAccountSub = null;
      _checkedUid = null;
      if (mounted && _viewerAccount != null) {
        setState(() => _viewerAccount = null);
      }
      return;
    }
    if (uid == _checkedUid && _viewerAccountSub != null) return;
    _viewerAccountSub?.cancel();
    _checkedUid = uid;
    _viewerAccountSub = createUserRepository().watchUserAccount(uid).listen((account) {
      if (mounted) {
        setState(() => _viewerAccount = account);
      }
    });
  }

  void _setupLikesPipeline() {
    if (kIsWeb) {
      _listenToUserLikes();
      onAuthStateChangedListener((uid, email) {
        _listenToUserLikes();
        _listenToViewerAccount();
      });
    }
  }

  void _cancelSubscription(dynamic unsub) {
    if (unsub == null) return;
    if (unsub is StreamSubscription) {
      unsub.cancel();
    } else if (unsub is FirebaseSubscription) {
      unsub.callAsFunction();
    }
  }

  void _listenToUserLikes() {
    _cancelSubscription(_likesUnsub);
    _likesUnsub = null;
    final uid = getCurrentUserId();
    if (uid == null || uid.isEmpty || isCurrentUserAnonymous()) {
      if (mounted) setState(() => _likedImageIds = {});
      return;
    }
    _likesUnsub = fsListenQuery(
      'Users/$uid/activity/likes/images',
      '',
      '',
      '',
      '',
      false,
          (jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr);
          final Set<String> likedIds = decoded
              .map((d) {
            final data = d['data'] as Map<String, dynamic>? ?? {};
            return data['imageId']?.toString() ??
                d['id']?.toString() ??
                '';
          })
              .where((id) => id.isNotEmpty)
              .toSet();
          if (mounted) {
            setState(() {
              _likedImageIds = likedIds;
            });
          }
        } catch (e) {
          print("Error parsing unified likes structure: $e");
        }
      },
    );
  }

  void _listenToFanzineDoc() {
    _cancelSubscription(_fanzineUnsub);
    _fanzineUnsub = null;
    if (component.fanzineId.startsWith('ugc_')) {
      return;
    }
    if (UnsavedFanzineRegistry.fanzines.containsKey(component.fanzineId)) {
      _fanzineUnsub =
          UnsavedFanzineRegistry.watchFanzine(component.fanzineId).listen((fz) {
            if (mounted) {
              setState(() {
                _fanzine = {
                  'id': fz.id,
                  'title': fz.title,
                  'volume': fz.volume,
                  'issue': fz.issue,
                  'wholeNumber': fz.wholeNumber,
                  'type': fz.type.name,
                  'isLive': fz.isLive,
                  'processingStatus': fz.processingStatus,
                  'ownerId': fz.ownerId,
                  'editors': fz.editors,
                  'twoPage': fz.twoPage,
                  'hasCover': fz.hasCover,
                  'shortCode': fz.shortCode,
                  'sourceFile': fz.sourceFile,
                  'draftEntities': fz.draftEntities,
                  'masterCreators': fz.masterCreators,
                  'masterIndicia': fz.masterIndicia,
                  'indiciaPageId': fz.indiciaPageId,
                  'startMonth': fz.startMonth,
                  'startYear': fz.startYear,
                  'isSoftPublished': fz.isSoftPublished,
                  'series': fz.series,
                  'publishedDate': fz.publishedDate,
                  'hasManuscript': fz.hasManuscript,
                  'manuscriptSheetCount': fz.manuscriptSheetCount,
                };
                _overriddenTwoPage = null;
              });
            }
          });
      return;
    }
    _fanzineUnsub =
        fsListenDoc('fanzines/${component.fanzineId}', (String jsonStr) {
          try {
            final decoded = jsonDecode(jsonStr);
            if (decoded['exists'] == true && mounted) {
              final fzData = decoded['data'];
              final shortCode = fzData['shortCode'];
              if (shortCode != null && shortCode.toString().isNotEmpty) {
                redirectFanzinePath(context, shortCode.toString());
              }
              setState(() {
                _fanzine = fzData;
                _overriddenTwoPage = null;
              });
            }
          } catch (e) {
            print("Error listening to fanzine doc: $e");
          }
        });
  }

  void _listenToPagesDoc() {
    _cancelSubscription(_pagesUnsub);
    _pagesUnsub = null;
    if (component.fanzineId.startsWith('ugc_')) {
      return;
    }
    if (UnsavedFanzineRegistry.fanzines.containsKey(component.fanzineId)) {
      _pagesUnsub =
          UnsavedFanzineRegistry.watchPages(component.fanzineId).listen((pgs) {
            if (mounted) {
              final mapped = pgs
                  .map((p) => {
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
                if (p.flowSource != null) 'flowSource': p.flowSource,
                if (p.sheetHash != null) 'sheetHash': p.sheetHash,
                if (p.manuscriptSheetIndex != null)
                  'manuscriptSheetIndex': p.manuscriptSheetIndex,
              })
                  .toList();
              setState(() {
                _pages = mapped;
                _imageStats = _enrichStatsWithPageData(mapped, _imageStats);
              });
            }
          });
      return;
    }
    _pagesUnsub = fsListenQuery(
      'fanzines/${component.fanzineId}/pages',
      '',
      '',
      '',
      'pageNumber',
      false,
          (String jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr);
          final pagesList = decoded.map((d) {
            final data = restoreTimestamps(d['data'] as Map<String, dynamic>);
            data['__id'] = d['id'];
            if (data['textHtml'] == null && data['text_html'] != null) {
              data['textHtml'] = data['text_html'];
            }
            return data;
          }).toList();
          if (mounted) {
            setState(() {
              _pages = pagesList;
              _imageStats = _enrichStatsWithPageData(pagesList, _imageStats);
            });
          }
        } catch (e) {
          print("Error listening to pages stream: $e");
        }
      },
    );
  }

  @override
  void dispose() {
    _viewerAccountSub?.cancel();
    _cancelSubscription(_likesUnsub);
    _cancelSubscription(_fanzineUnsub);
    _cancelSubscription(_pagesUnsub);
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      if (UnsavedFanzineRegistry.fanzines.containsKey(component.fanzineId)) {
        final fz = UnsavedFanzineRegistry.fanzines[component.fanzineId]!;
        _fanzine = {
          'id': fz.id,
          'title': fz.title,
          'volume': fz.volume,
          'issue': fz.issue,
          'wholeNumber': fz.wholeNumber,
          'type': fz.type.name,
          'isLive': fz.isLive,
          'processingStatus': fz.processingStatus,
          'ownerId': fz.ownerId,
          'editors': fz.editors,
          'twoPage': fz.twoPage,
          'hasCover': fz.hasCover,
          'shortCode': fz.shortCode,
          'sourceFile': fz.sourceFile,
          'draftEntities': fz.draftEntities,
          'masterCreators': fz.masterCreators,
          'masterIndicia': fz.masterIndicia,
          'indiciaPageId': fz.indiciaPageId,
          'startMonth': fz.startMonth,
          'startYear': fz.startYear,
          'isSoftPublished': fz.isSoftPublished,
          'series': fz.series,
          'publishedDate': fz.publishedDate,
          'hasManuscript': fz.hasManuscript,
          'manuscriptSheetCount': fz.manuscriptSheetCount,
        };
        final pgs = UnsavedFanzineRegistry.pages[component.fanzineId] ?? [];
        _pages = pgs
            .map((p) => {
          '__id': p.id,
          'pageNumber': p.pageNumber,
          'imageId': p.imageId,
          'imageUrl': p.imageUrl,
          'gridUrl': p.gridUrl,
          'listUrl': p.listUrl,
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
          if (p.flowSource != null) 'flowSource': p.flowSource,
          if (p.sheetHash != null) 'sheetHash': p.sheetHash,
          if (p.manuscriptSheetIndex != null)
            'manuscriptSheetIndex': p.manuscriptSheetIndex,
        })
            .toList();
        _creatorProfiles = {};
        _imageStats = _enrichStatsWithPageData(_pages, {});
        _loading = false;
        return;
      }
      final fzRes = await fsGetDoc('fanzines/${component.fanzineId}');
      final fzDoc = jsonDecode(fzRes);
      if (fzDoc['exists']) {
        _fanzine = fzDoc['data'];
        final shortCode = _fanzine?['shortCode'];
        if (shortCode != null && shortCode.toString().isNotEmpty) {
          redirectFanzinePath(context, shortCode.toString());
        }
        final pagesRes = await fsQuery(
          'fanzines/${component.fanzineId}/pages',
          '',
          '',
          '',
          'pageNumber',
        );
        final List pagesList = jsonDecode(pagesRes);
        _pages = pagesList.map((p) {
          final data = p['data'] as Map<String, dynamic>;
          data['__id'] = p['id'];
          if (data['textHtml'] == null && data['text_html'] != null) {
            data['textHtml'] = data['text_html'];
          }
          return data;
        }).toList();
        final creators = _fanzine!['masterCreators'] as List? ?? [];
        final Map<String, Map<String, dynamic>> profiles = {};
        final Map<String, Map<String, dynamic>> stats = {};
        final Set<String> uidsToFetch = creators
            .map((c) => c['uid'] as String?)
            .where((uid) => uid != null && uid.isNotEmpty)
            .cast<String>()
            .toSet();
        final List<Future<void>> parallelFetches = [];
        for (final uid in uidsToFetch) {
          parallelFetches.add(
            fsGetDoc('profiles/$uid').then((pRes) {
              final pDoc = jsonDecode(pRes);
              if (pDoc['exists']) profiles[uid] = pDoc['data'];
            }),
          );
        }
        for (final page in _pages) {
          final imageId = page['imageId'] as String?;
          if (imageId != null && imageId.isNotEmpty) {
            parallelFetches.add(
              fsGetDoc('images/$imageId').then((imgRes) {
                final imgDoc = jsonDecode(imgRes);
                if (imgDoc['exists']) {
                  final imgData = imgDoc['data'] as Map<String, dynamic>? ?? {};
                  stats[imageId] = imgData;

                  // Backfill pre-baked static HTML directly from the images document
                  if (page['textHtml'] == null ||
                      page['textHtml'].toString().isEmpty) {
                    final tHtml = imgData['text_html'] ?? imgData['textHtml'];
                    if (tHtml != null && tHtml.toString().isNotEmpty) {
                      page['textHtml'] = tHtml.toString();
                      page['text_html'] = tHtml.toString();
                    }
                  }
                  if (page['text'] == null || page['text'].toString().isEmpty) {
                    final t = imgData['text'] ??
                        imgData['text_corrected'] ??
                        imgData['text_linked'];
                    if (t != null && t.toString().isNotEmpty) {
                      page['text'] = t.toString();
                    }
                  }
                }
              }),
            );
          }
        }
        await Future.wait(parallelFetches);
        _creatorProfiles = profiles;
        _imageStats = _enrichStatsWithPageData(_pages, stats);
      }
    } catch (e) {
      print("Error loading fanzine: $e");
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  /// Builds dynamic `<head>` / OpenGraph metadata when `FanzineReaderPage` is mounted
  /// directly (e.g., `/reader/:fanzineId`), respecting the `isLive` privacy guard.
  Component _buildDocumentHead() {
    const String defaultTitle = 'bqopd';
    const String defaultDescription =
        'The Fanzine Platform — Upload, Curate, and Share archival works.';
    const String defaultImage = 'https://bqopd.com/assets/og-default.png';

    String title = defaultTitle;
    String description = defaultDescription;
    String imageUrl = defaultImage;
    String canonicalUrl = 'https://bqopd.com/reader/${component.fanzineId}';
    String ogType = 'website';

    if (_fanzine != null) {
      final bool isPublicFanzine =
          _fanzine!['isLive'] == true || _fanzine!['status'] == 'live';

      if (isPublicFanzine) {
        final String rawTitle =
        (_fanzine!['title'] ?? 'Untitled Fanzine').toString().trim();
        final String sc = (_fanzine!['shortCode'] ?? '').toString().trim();
        final int activePageNum =
        (component.initialPageNumber != null &&
            component.initialPageNumber! > 0)
            ? component.initialPageNumber!
            : 1;

        title = activePageNum > 1
            ? '$rawTitle — Page $activePageNum | bqopd'
            : '$rawTitle | bqopd';
        ogType = 'article';
        if (sc.isNotEmpty) {
          canonicalUrl = activePageNum > 1
              ? 'https://bqopd.com/$sc/$activePageNum'
              : 'https://bqopd.com/$sc';
        }

        final List<String> metaParts = [];
        final String vol = (_fanzine!['volume'] ?? '').toString().trim();
        final String issue = (_fanzine!['issue'] ?? '').toString().trim();
        final String whole =
        (_fanzine!['wholeNumber'] ?? '').toString().trim();
        if (vol.isNotEmpty) metaParts.add('Vol. $vol');
        if (issue.isNotEmpty) metaParts.add('No. $issue');
        if (whole.isNotEmpty) metaParts.add('(#$whole)');

        final String indicia = (_fanzine!['masterIndicia'] ?? '')
            .toString()
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (indicia.isNotEmpty) {
          final String clipped =
          indicia.length > 160 ? '${indicia.substring(0, 157)}...' : indicia;
          metaParts.add(clipped);
        }
        if (metaParts.isNotEmpty) {
          description = metaParts.join(' · ');
        }

        Map<String, dynamic>? targetPage;
        if (_pages.isNotEmpty) {
          for (final p in _pages) {
            if ((p['pageNumber'] as num?)?.toInt() == activePageNum) {
              targetPage = p;
              break;
            }
          }
          targetPage ??= _pages.first;
        }

        final String? pageImg = (targetPage?['listUrl'] ??
            targetPage?['imageUrl'] ??
            targetPage?['gridUrl'] ??
            _fanzine!['gridCoverImage'] ??
            _fanzine!['coverImage'])
            ?.toString()
            .trim();

        if (pageImg != null &&
            pageImg.isNotEmpty &&
            pageImg.startsWith('http')) {
          imageUrl = pageImg;
        }
      }
    }

    return Document.head(
      title: title,
      meta: {
        'description': description,
        'og:site_name': 'bqopd',
        'og:type': ogType,
        'og:title': title,
        'og:description': description,
        'og:image': imageUrl,
        'og:url': canonicalUrl,
        'twitter:card': 'summary_large_image',
        'twitter:title': title,
        'twitter:description': description,
        'twitter:image': imageUrl,
      },
      children: [
        link(rel: 'canonical', href: canonicalUrl),
      ],
    );
  }

  @override
  Component build(BuildContext context) {
    final headComponent = _buildDocumentHead();

    if (_loading) {
      return div(
        [
          headComponent,
          p([Component.text('Loading fanzine...')]),
        ],
        classes: 'flex-col items-center justify-center w-full',
        attributes: const {'style': 'min-height: 100vh;'},
      );
    }
    if (_fanzine == null) {
      return div(
        [
          headComponent,
          p([Component.text('Fanzine not found.')]),
          a(href: '/', [Component.text('Go Home')])
        ],
        classes: 'flex-col items-center justify-center w-full',
        attributes: const {'style': 'min-height: 100vh;'},
      );
    }
    final String fanzineType = _fanzine!['type'] ?? 'ingested';
    final String? shortCode = _fanzine!['shortCode'];
    final String? viewerUid = component.authState?.user?.uid ?? getCurrentUserId();
    final bool isUnsavedTemp =
        UnsavedFanzineRegistry.fanzines.containsKey(component.fanzineId);
    final bool isDraft =
        _fanzine!['isLive'] != true && _fanzine!['status'] != 'live';
    final bool canEdit = FanzineReaderPage.canViewerEditFanzine(
      fanzineId: component.fanzineId,
      fanzineData: _fanzine!,
      viewerUid: viewerUid,
      viewerAccount: _viewerAccount,
      isUnsavedTemp: isUnsavedTemp,
    );

    if (isDraft && !canEdit && !isUnsavedTemp && !component.fanzineId.startsWith('ugc_')) {
      return div(
        classes: 'flex flex-col items-center justify-center w-full px-4 text-center bg-gray-50',
        attributes: const {'style': 'min-height: 100vh;'},
        [
          headComponent,
          div(
            classes: 'max-w-md w-full bg-white border border-gray-200 rounded-xl p-8 shadow-sm flex flex-col items-center',
            [
              div(classes: 'text-5xl mb-4', [Component.text('🔒')]),
              h3(classes: 'text-xl font-bold text-gray-800 mb-2', [Component.text('This Fanzine is Private')]),
              p(classes: 'text-gray-500 mb-6 text-sm', [
                Component.text('The editor or curator has set this fanzine visibility to hidden. Only creators with management access can view it.')
              ]),
              a(
                href: '/',
                classes: 'inline-flex items-center justify-center px-5 py-2.5 text-sm font-medium text-white bg-blue-600 hover:bg-blue-700 rounded-lg shadow transition duration-200',
                [Component.text('Return Home')],
              ),
            ],
          ),
        ],
      );
    }

    final ToolScope effectiveScope = FanzineReaderPage.resolveAuthorizedToolScope(
      fanzineId: component.fanzineId,
      fanzineData: _fanzine!,
      isEditingMode: component.isEditingMode,
      requestedScope: component.activeScope,
      viewerUid: viewerUid,
      viewerAccount: _viewerAccount,
      isUnsavedTemp: isUnsavedTemp,
    );

    final Component listHeader;
    if (effectiveScope == ToolScope.curator) {
      listHeader = FanzineCurator(
        frefFanzineId: component.fanzineId,
        shortCode: shortCode,
        fanzineData: _fanzine,
        creatorProfiles: _creatorProfiles,
        imageStats: _imageStats,
        pageStructure: _pages,
        authState: component.authState,
        authBloc: component.authBloc,
        twoPage: _overriddenTwoPage ?? _fanzine!['twoPage'] ?? true,
        onTwoPageChanged: (val) {
          setState(() {
            _overriddenTwoPage = val;
          });
        },
      );
    } else if (effectiveScope == ToolScope.editor) {
      listHeader = FanzineEditor(
        frefFanzineId: component.fanzineId,
        shortCode: shortCode,
        fanzineData: _fanzine,
        creatorProfiles: _creatorProfiles,
        imageStats: _imageStats,
        pageStructure: _pages,
        authState: component.authState,
        authBloc: component.authBloc,
        twoPage: _overriddenTwoPage ?? _fanzine!['twoPage'] ?? true,
        onTwoPageChanged: (val) {
          setState(() {
            _overriddenTwoPage = val;
          });
        },
      );
    } else {
      listHeader = FanzineReader(
        fanzineId: component.fanzineId,
        shortCode: shortCode,
        fanzineData: _fanzine,
        creatorProfiles: _creatorProfiles,
        imageStats: _imageStats,
        pageStructure: _pages,
        authState: component.authState,
        authBloc: component.authBloc,
      );
    }

    final Component gridHeader = FanzineHeader(
      authState: component.authState,
      authBloc: component.authBloc,
    );

    final Component gridStickyHeader = FanzineStickyHeader(
      authState: component.authState,
      authBloc: component.authBloc,
    );

    return div(
      [
        headComponent,
        FanzineLayout(
          fanzineId: component.fanzineId,
          shortCode: shortCode,
          fanzineType: fanzineType,
          pages: _pages,
          hasCover: _fanzine!['hasCover'] ?? true,
          twoPage: _overriddenTwoPage ?? _fanzine!['twoPage'] ?? true,
          initialPageNumber: component.initialPageNumber,
          preloadedImageStats: _imageStats,
          likedImageIds: _likedImageIds,
          authState: component.authState,
          authBloc: component.authBloc,
          isEditingMode: effectiveScope != ToolScope.reader,
          activeScope: effectiveScope,
          gridHeader: gridHeader,
          gridStickyHeader: gridStickyHeader,
          listHeader: listHeader,
        )
      ],
      classes: 'w-full h-full',
    );
  }
}