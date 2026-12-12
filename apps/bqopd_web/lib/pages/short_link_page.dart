import 'dart:async';
import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/server_firestore_client.dart';
import '../utils/server_response.dart';
import '../utils/unsaved_fanzine_registry.dart';
import 'fanzine_reader_page.dart';
import 'profile_page.dart';
import 'edit_info_page.dart';

/// Resolved and pre-rendered matching view utilizing server pre-fetched payloads.
/// Supports clean vanity routing, explicit workspace suffixes (/reader, /curator, /maker),
/// deep-link page anchors, vanity profile editing (/@handle/edit-info), and dynamic SSR
/// OpenGraph / Twitter Card `<head>` metadata.
class ShortLinkPage extends StatefulComponent {
  final String code;
  final String? param1; // Fanzine pageNumber, workspace mode, OR Profile mainTab / 'edit-info'
  final String? param2; // Fanzine pageNumber (if param1 is workspace) OR Profile subtab
  final AuthState? authState;
  final AuthBloc? authBloc;
  final IUserRepository userRepository;
  final IEngagementRepository engagementRepository;

  const ShortLinkPage({
    required this.code,
    this.param1,
    this.param2,
    required this.authState,
    required this.authBloc,
    required this.userRepository,
    required this.engagementRepository,
    super.key,
  });

  static bool isAuthResolving(AuthState? authState, String? currentUid) {
    if (currentUid != null && currentUid.isNotEmpty) return false;
    final status = authState?.status;
    return status == AuthStatus.initial || status == AuthStatus.loading;
  }

  static bool needsClientDraftHydration({
    required String? targetFanzineId,
    required Map<String, dynamic>? fanzineData,
    required bool isUnsavedTemp,
  }) {
    return targetFanzineId != null &&
        targetFanzineId.isNotEmpty &&
        fanzineData == null &&
        !isUnsavedTemp;
  }

  static bool isFanzineOwnerOrCollaborator({
    required Map<String, dynamic>? fanzineData,
    required String? viewerUid,
  }) {
    final cleanUid = viewerUid?.trim() ?? '';
    if (cleanUid.isEmpty || fanzineData == null) return false;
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
    return cleanUid == ownerId ||
        cleanUid == editorId ||
        editors.contains(cleanUid) ||
        curators.contains(cleanUid);
  }

  static bool shouldTriggerClientResolution({
    required bool isWeb,
    required String? targetFanzineId,
    required Map<String, dynamic>? fanzineData,
    required String? targetUserId,
    required bool isUnsavedTemp,
    required AuthState? authState,
    required String? currentUid,
    required String? lastClientResolvedUid,
    required bool isHydrating,
  }) {
    if (!isWeb || isHydrating) return false;
    if (isAuthResolving(authState, currentUid)) return false;

    final cleanUid = currentUid?.trim() ?? '';
    final uidKey = cleanUid.isNotEmpty ? cleanUid : '__guest__';

    if (needsClientDraftHydration(
      targetFanzineId: targetFanzineId,
      fanzineData: fanzineData,
      isUnsavedTemp: isUnsavedTemp,
    )) {
      return lastClientResolvedUid != uidKey;
    }

    if (targetFanzineId == null &&
        targetUserId == null &&
        cleanUid.isNotEmpty) {
      return lastClientResolvedUid != uidKey;
    }

    return false;
  }

  static bool shouldShowDraftLoadingState({
    required bool isWeb,
    required String? targetFanzineId,
    required Map<String, dynamic>? fanzineData,
    required bool isUnsavedTemp,
    required AuthState? authState,
    required String? currentUid,
    required String? lastClientResolvedUid,
    required bool isHydrating,
    required bool isDraft,
    required bool isOwnerOrEditor,
    required bool viewerAccountLoaded,
  }) {
    if (!isWeb) return false;
    if (isHydrating) return true;

    final cleanUid = currentUid?.trim() ?? '';
    final uidKey = cleanUid.isNotEmpty ? cleanUid : '__guest__';

    if (needsClientDraftHydration(
      targetFanzineId: targetFanzineId,
      fanzineData: fanzineData,
      isUnsavedTemp: isUnsavedTemp,
    )) {
      if (isAuthResolving(authState, currentUid) ||
          lastClientResolvedUid != uidKey) {
        return true;
      }
    }

    if (isDraft &&
        !isUnsavedTemp &&
        !isOwnerOrEditor &&
        cleanUid.isNotEmpty &&
        !viewerAccountLoaded) {
      return true;
    }

    return false;
  }

  @override
  State<ShortLinkPage> createState() => _ShortLinkPageState();
}

class _ShortLinkPageState extends State<ShortLinkPage>
    with PreloadStateMixin, SyncStateMixin<ShortLinkPage, String> {
  String _preloadedJson = '{}';

  Map<String, dynamic> get _preloadedData {
    try {
      return jsonDecode(_preloadedJson) as Map<String, dynamic>;
    } catch (e) {
      print('[SHORTLINK STATE] Exception decoding preloaded state JSON: $e');
      return {};
    }
  }

  bool _isResolved = false;
  String _status = "Resolving link...";
  String? _targetFanzineId;
  int? _targetPageNumber;
  String? _targetUserId;
  Map<String, dynamic>? _fanzineData;
  Map<String, dynamic>? _profileData;
  List<Map<String, dynamic>> _pagesData = [];
  Map<String, Map<String, dynamic>> _creatorProfiles = {};
  Map<String, Map<String, dynamic>> _imageStats = {};

  // Real-time account listener to determine active viewer permissions
  UserAccount? _viewerAccount;
  bool _viewerAccountLoaded = false;
  StreamSubscription? _accountSub;
  bool _isHydratingClientPayload = false;
  String? _lastClientResolvedUid;
  int _resolveGeneration = 0;

  void _logVerbose(String message) {
    if (ServerFirestoreClient.verboseLogging) {
      print(message);
    }
  }

  String? get _resolvedCurrentUid =>
      component.authState?.user?.uid ?? (kIsWeb ? getCurrentUserId() : null);

  bool get _isUnsavedTemp =>
      _targetFanzineId != null &&
      UnsavedFanzineRegistry.fanzines.containsKey(_targetFanzineId);

  @override
  Future<void> preloadState() async {
    _logVerbose('[SHORTLINK STATE] preloadState starting on server for code: "${component.code}"');
    try {
      final payload = await ServerFirestoreClient.resolveFullPayload(component.code);
      _preloadedJson = jsonEncode(payload);
      if (!kIsWeb) {
        _logVerbose('[SHORTLINK STATE] Preloading active on server. Injecting raw HTML state immediately.');
        _applyPayload(payload);
      }
    } catch (e, stack) {
      print('[SHORTLINK STATE EXCEPTION] PreloadState server loop failed: $e\n$stack');
    }
  }

  @override
  String getState() => _preloadedJson;

  @override
  void updateState(String value) {
    _logVerbose('[SHORTLINK STATE] updateState called on client during hydration phase.');
    _preloadedJson = value;
  }

  @override
  void initState() {
    super.initState();
    final data = _preloadedData;
    if (data.isNotEmpty) {
      _logVerbose('[SHORTLINK STATE] Successfully read preloaded server state in client. Instantly hydrating widgets.');
      _applyPayload(data);
      if (kIsWeb &&
          ShortLinkPage.shouldTriggerClientResolution(
            isWeb: true,
            targetFanzineId: _targetFanzineId,
            fanzineData: _fanzineData,
            targetUserId: _targetUserId,
            isUnsavedTemp: _isUnsavedTemp,
            authState: component.authState,
            currentUid: _resolvedCurrentUid,
            lastClientResolvedUid: _lastClientResolvedUid,
            isHydrating: _isHydratingClientPayload,
          )) {
        _isHydratingClientPayload = true;
        Future.microtask(() {
          if (mounted) _resolveOnClient(notifyStart: false);
        });
      }
    } else if (kIsWeb) {
      _logVerbose('[SHORTLINK STATE WARNING] Preloaded server state was completely EMPTY in client. Hydrating fallback resolver.');
      _isHydratingClientPayload = true;
      Future.microtask(() {
        if (mounted) _resolveOnClient(notifyStart: false);
      });
    }
    _listenToViewerAccount();
  }

  @override
  void didUpdateComponent(ShortLinkPage oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (!kIsWeb) return;

    // Re-resolve payload if the target code entity changes
    if (oldComponent.code != component.code) {
      _logVerbose('[SHORTLINK STATE] Route code changed from "${oldComponent.code}" to "${component.code}". Re-triggering resolution.');
      _lastClientResolvedUid = null;
      _resolveOnClient();
      return;
    }

    final uidChanged = oldComponent.authState?.user?.uid != component.authState?.user?.uid;
    final statusChanged = oldComponent.authState?.status != component.authState?.status;

    if (uidChanged) {
      _listenToViewerAccount();
    }

    if ((uidChanged || statusChanged) &&
        ShortLinkPage.shouldTriggerClientResolution(
          isWeb: true,
          targetFanzineId: _targetFanzineId,
          fanzineData: _fanzineData,
          targetUserId: _targetUserId,
          isUnsavedTemp: _isUnsavedTemp,
          authState: component.authState,
          currentUid: _resolvedCurrentUid,
          lastClientResolvedUid: _lastClientResolvedUid,
          isHydrating: _isHydratingClientPayload,
        )) {
      Future.microtask(() {
        if (mounted) _resolveOnClient();
      });
    }
  }

  @override
  void dispose() {
    _accountSub?.cancel();
    super.dispose();
  }

  void _listenToViewerAccount() {
    _accountSub?.cancel();
    _accountSub = null;
    if (kIsWeb) {
      final uid = component.authState?.user?.uid ?? getCurrentUserId();
      if (uid != null && uid.isNotEmpty) {
        _viewerAccountLoaded = false;
        _accountSub = component.userRepository.watchUserAccount(uid).listen(
          (account) {
            if (mounted) {
              setState(() {
                _viewerAccount = account;
                _viewerAccountLoaded = true;
              });
            }
          },
          onError: (_) {
            if (mounted) {
              setState(() {
                _viewerAccountLoaded = true;
              });
            }
          },
        );
      } else {
        _viewerAccount = null;
        _viewerAccountLoaded = true;
      }
    }
  }

  void _applyPayload(Map<String, dynamic> data) {
    _status = data['status'] ?? '';
    _targetFanzineId = data['targetFanzineId'];
    _targetPageNumber = (data['targetPageNumber'] as num?)?.toInt();
    _targetUserId = data['targetUserId'];
    _fanzineData = data['fanzineData'];
    _profileData = data['profileData'] is Map
        ? Map<String, dynamic>.from(data['profileData'] as Map)
        : null;
    _pagesData = data['pages'] != null
        ? List<Map<String, dynamic>>.from(data['pages'])
        : [];
    _creatorProfiles = data['creatorProfiles'] != null
        ? Map<String, Map<String, dynamic>>.from(
            (data['creatorProfiles'] as Map).map(
              (k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)),
            ),
          )
        : {};
    _imageStats = data['imageStats'] != null
        ? Map<String, Map<String, dynamic>>.from(
            (data['imageStats'] as Map).map(
              (k, v) => MapEntry(k.toString(), Map<String, dynamic>.from(v as Map)),
            ),
          )
        : {};
    _isResolved = true;
    _logVerbose('[SHORTLINK STATE] Payload applied successfully. Mapped Fanzine ID: "$_targetFanzineId" | Page: "$_targetPageNumber" | Mapped User ID: "$_targetUserId"');
  }

  /// Client-side fallback & draft-hydration routine.
  Future<void> _resolveOnClient({bool notifyStart = true}) async {
    if (!mounted) return;
    final gen = ++_resolveGeneration;
    final cleanUid = _resolvedCurrentUid?.trim() ?? '';
    _lastClientResolvedUid = cleanUid.isNotEmpty ? cleanUid : '__guest__';
    _isHydratingClientPayload = true;
    if (notifyStart) {
      setState(() {
        _status = "Resolving link...";
        _targetPageNumber = null;
        _isResolved = false;
      });
    } else {
      _status = "Resolving link...";
      _targetPageNumber = null;
      _isResolved = false;
    }
    try {
      final payload = await ServerFirestoreClient.resolveFullPayload(component.code);
      if (!mounted || gen != _resolveGeneration) return;
      setState(() {
        _isHydratingClientPayload = false;
        _applyPayload(payload);
      });
    } catch (e) {
      if (!mounted || gen != _resolveGeneration) return;
      setState(() {
        _isHydratingClientPayload = false;
        _status = "Error resolving link: $e";
        _isResolved = true;
      });
    }
  }

  bool _isWorkspaceSlug(String? val) {
    if (val == null) return false;
    final s = val.trim().toLowerCase();
    return s == 'reader' || s == 'curator' || s == 'maker' || s == 'editor';
  }

  /// Resolves the requested 1-indexed page number from route params or image shortcode lookup.
  int? _resolveRequestedPageNumber() {
    final int? param1AsNumber = int.tryParse(component.param1?.trim() ?? '');
    if (param1AsNumber != null) {
      return param1AsNumber;
    }
    if (_isWorkspaceSlug(component.param1)) {
      final int? param2AsNumber = int.tryParse(component.param2?.trim() ?? '');
      if (param2AsNumber != null) {
        return param2AsNumber;
      }
    }
    return _targetPageNumber;
  }

  /// Builds dynamic `<head>` / OpenGraph / Twitter Card tags for SSR link previews.
  /// Private/draft fanzines fall back to generic `bqopd` metadata so draft titles
  /// and cover art never leak in unfurled links.
  Component _buildDocumentHead({
    bool isNotFound = false,
    bool forceNoIndex = false,
  }) {
    const String defaultTitle = 'bqopd';
    const String defaultDescription =
        'Those who cannot remember the past are condemned to repeat it: bqopd.';
    const String defaultImage = 'https://bqopd.com/assets/og-default.png';

    if (isNotFound) {
      return Document.head(
        title: 'Not Found | bqopd',
        meta: {
          'description': defaultDescription,
          'robots': 'noindex',
          'og:site_name': 'bqopd',
          'og:type': 'website',
          'og:title': 'Page Not Found | bqopd',
          'og:description': 'The requested zine or profile link could not be found.',
          'og:image': defaultImage,
        },
      );
    }

    String title = defaultTitle;
    String description = defaultDescription;
    String imageUrl = defaultImage;
    String canonicalUrl = 'https://bqopd.com/${Uri.encodeComponent(component.code)}';
    String ogType = 'website';

    if (_targetFanzineId != null && _fanzineData != null) {
      final bool isPublicFanzine = _fanzineData!['isLive'] == true ||
          _fanzineData!['status'] == 'live';

      if (isPublicFanzine) {
        final String rawTitle =
        (_fanzineData!['title'] ?? 'Untitled Fanzine').toString().trim();
        final String sc = (_fanzineData!['shortCode'] ?? component.code)
            .toString()
            .trim();
        final int? reqPage = _resolveRequestedPageNumber();
        final int activePageNum = (reqPage != null && reqPage > 0) ? reqPage : 1;

        title = activePageNum > 1
            ? '$rawTitle — Page $activePageNum | bqopd'
            : '$rawTitle | bqopd';
        ogType = 'article';
        canonicalUrl = activePageNum > 1
            ? 'https://bqopd.com/$sc/$activePageNum'
            : 'https://bqopd.com/$sc';

        // Build concise description from volume/issue & indicia
        final List<String> metaParts = [];
        final String vol = (_fanzineData!['volume'] ?? '').toString().trim();
        final String issue = (_fanzineData!['issue'] ?? '').toString().trim();
        final String whole =
        (_fanzineData!['wholeNumber'] ?? '').toString().trim();
        if (vol.isNotEmpty) metaParts.add('Vol. $vol');
        if (issue.isNotEmpty) metaParts.add('No. $issue');
        if (whole.isNotEmpty) metaParts.add('(#$whole)');

        final String indicia = (_fanzineData!['masterIndicia'] ?? '')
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

        // Resolve page-specific image (or cover fallback)
        Map<String, dynamic>? targetPage;
        if (_pagesData.isNotEmpty) {
          for (final p in _pagesData) {
            if ((p['pageNumber'] as num?)?.toInt() == activePageNum) {
              targetPage = p;
              break;
            }
          }
          targetPage ??= _pagesData.first;
        }

        final String? pageImg = (targetPage?['listUrl'] ??
            targetPage?['imageUrl'] ??
            targetPage?['gridUrl'] ??
            _fanzineData!['gridCoverImage'] ??
            _fanzineData!['coverImage'])
            ?.toString()
            .trim();

        if (pageImg != null &&
            pageImg.isNotEmpty &&
            pageImg.startsWith('http')) {
          imageUrl = pageImg;
        }
      }
    } else if (_targetUserId != null && _profileData != null) {
      final String username =
      (_profileData!['username'] ?? component.code.replaceFirst('@', ''))
          .toString()
          .trim();
      final String displayName =
      (_profileData!['displayName'] ?? username).toString().trim();
      final String bio = (_profileData!['bio'] ?? '')
          .toString()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final String photoUrl =
      (_profileData!['photoUrl'] ?? '').toString().trim();

      title = displayName.isNotEmpty && displayName != username
          ? '$displayName (@$username) | bqopd'
          : '@$username | bqopd';
      description = bio.isNotEmpty ? bio : '@$username on bqopd';
      ogType = 'profile';
      canonicalUrl = 'https://bqopd.com/@$username';
      if (photoUrl.isNotEmpty && photoUrl.startsWith('http')) {
        imageUrl = photoUrl;
      }
    }

    return Document.head(
      title: title,
      meta: {
        'description': description,
        if (forceNoIndex) 'robots': 'noindex',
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
      children: forceNoIndex
          ? const []
          : [
              link(rel: 'canonical', href: canonicalUrl),
            ],
    );
  }

  @override
  Component build(BuildContext context) {
    _logVerbose('[SHORTLINK RENDER] Render loop called. Mapped Fanzine: "$_targetFanzineId" | User: "$_targetUserId" | Status: "$_status"');

    if (!_isResolved) {
      if (!kIsWeb) {
        setServerHeader(context, 'Cache-Control', 'no-store');
      }
      return div(
          classes: 'flex-col items-center justify-center w-full',
          attributes: const {'style': 'min-height: 100vh;'},
          [
            _buildDocumentHead(forceNoIndex: true),
            div(classes: 'text-lg font-bold', [Component.text(_status)]),
          ]);
    }

    if (_targetFanzineId != null) {
      final int? param1AsNumber = int.tryParse(component.param1?.trim() ?? '');
      final bool param1IsMode = _isWorkspaceSlug(component.param1);
      int? initialPage;
      String? requestedWorkspace;

      if (param1AsNumber != null) {
        initialPage = param1AsNumber;
        if (_isWorkspaceSlug(component.param2)) {
          requestedWorkspace = component.param2?.trim().toLowerCase();
        }
      } else if (param1IsMode) {
        requestedWorkspace = component.param1?.trim().toLowerCase();
        initialPage = int.tryParse(component.param2?.trim() ?? '');
      }

      final int? effectiveInitialPageNumber = initialPage ?? _targetPageNumber;

      if (requestedWorkspace == 'editor') {
        requestedWorkspace = 'maker';
      }

      final bool isVirtualUgc = _targetFanzineId!.startsWith('ugc_');
      final bool isUnsavedTemp = UnsavedFanzineRegistry.fanzines.containsKey(_targetFanzineId);
      final currentUid = _resolvedCurrentUid;
      final bool isOwnerOrEditor = ShortLinkPage.isFanzineOwnerOrCollaborator(
        fanzineData: _fanzineData,
        viewerUid: currentUid,
      );
      final bool isViewerAdmin = _viewerAccount?.isAdmin ?? false;
      final bool isViewerModerator = _viewerAccount?.isModerator ?? false;
      final bool isViewerCurator = _viewerAccount?.isCuratorRole ?? (_viewerAccount?.isCurator ?? false);
      final bool canEdit = !isVirtualUgc && (isOwnerOrEditor || isViewerAdmin || isViewerModerator || isViewerCurator);
      final bool isDraft = _fanzineData?['isLive'] != true && _fanzineData?['status'] != 'live';
      final bool isNonReaderWorkspace =
          requestedWorkspace != null && requestedWorkspace != 'reader';
      final bool isPubliclyCacheable =
          !isDraft && !isNonReaderWorkspace && !isUnsavedTemp;
      if (!kIsWeb) {
        setServerHeader(
          context,
          'Cache-Control',
          isPubliclyCacheable
              ? 'public, max-age=0, s-maxage=60, stale-while-revalidate=300'
              : 'no-store',
        );
      }
      final fanzineHead = _buildDocumentHead(forceNoIndex: !isPubliclyCacheable);

      if (ShortLinkPage.shouldShowDraftLoadingState(
        isWeb: kIsWeb,
        targetFanzineId: _targetFanzineId,
        fanzineData: _fanzineData,
        isUnsavedTemp: isUnsavedTemp,
        authState: component.authState,
        currentUid: currentUid,
        lastClientResolvedUid: _lastClientResolvedUid,
        isHydrating: _isHydratingClientPayload,
        isDraft: isDraft,
        isOwnerOrEditor: isOwnerOrEditor,
        viewerAccountLoaded: _viewerAccountLoaded,
      )) {
        return div(
          classes: 'flex-col items-center justify-center w-full',
          attributes: const {'style': 'min-height: 100vh;'},
          [
            fanzineHead,
            div(classes: 'text-lg font-bold', [Component.text('Loading fanzine...')]),
          ],
        );
      }

      if (isDraft && !canEdit && !isUnsavedTemp && !(isVirtualUgc && isOwnerOrEditor)) {
        return div(
            classes: 'flex flex-col items-center justify-center w-full px-4 text-center bg-gray-50',
            attributes: const {'style': 'min-height: 100vh;'},
            [
              fanzineHead,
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
                        [Component.text('Return Home')]
                    )
                  ]
              )
            ]
        );
      }

      String effectiveMode = 'reader';
      if (isVirtualUgc) {
        effectiveMode = 'reader';
      } else if (requestedWorkspace != null) {
        if (requestedWorkspace == 'reader') {
          effectiveMode = 'reader';
        } else if (canEdit || isUnsavedTemp) {
          effectiveMode = requestedWorkspace;
        } else {
          effectiveMode = 'reader';
        }
      } else {
        if (isDraft && (canEdit || isUnsavedTemp)) {
          final String type = _fanzineData?['type'] ?? 'ingested';
          effectiveMode = (type == 'folio' || type == 'calendar') ? 'maker' : 'curator';
        } else {
          effectiveMode = 'reader';
        }
      }

      final ToolScope effectiveScope = ToolScopeRouting.fromRouteSlug(effectiveMode);
      final bool shouldEdit = effectiveScope != ToolScope.reader;

      return div(
        classes: 'w-full h-full',
        [
          fanzineHead,
          FanzineReaderPage(
            key: ValueKey('$_targetFanzineId:${effectiveInitialPageNumber ?? 0}'),
            fanzineId: _targetFanzineId!,
            initialPageNumber: effectiveInitialPageNumber,
            preloadedFanzine: _fanzineData,
            preloadedPages: _pagesData,
            preloadedCreatorProfiles: _creatorProfiles,
            preloadedImageStats: _imageStats,
            authState: component.authState,
            authBloc: component.authBloc,
            isEditingMode: shouldEdit,
            activeScope: effectiveScope,
          ),
        ],
      );
    }

    if (_targetUserId != null && component.authBloc != null) {
      // CANONICAL VANITY ROUTE: /@handle/edit-info
      final sub = component.param1?.trim().toLowerCase();
      if (sub == 'edit-info' || sub == 'edit') {
        return div(
          classes: 'w-full h-full',
          [
            EditInfoPage(
              authState: component.authState,
              authBloc: component.authBloc!,
              userRepository: component.userRepository,
              targetUserId: _targetUserId,
            ),
          ],
        );
      }

      if (!kIsWeb) {
        setServerHeader(
          context,
          'Cache-Control',
          'public, max-age=0, s-maxage=60, stale-while-revalidate=300',
        );
      }
      return div(
        classes: 'w-full h-full',
        [
          _buildDocumentHead(),
          ProfilePage(
            authState: component.authState,
            authBloc: component.authBloc!,
            userRepository: component.userRepository,
            engagementRepository: component.engagementRepository,
            userId: _targetUserId,
            initialTab: component.param1,
            initialSubTab: component.param2,
          ),
        ],
      );
    }

    if (!kIsWeb) {
      setServerStatusCode(context, 404);
      setServerHeader(context, 'Cache-Control', 'no-store');
    }
    final notFoundHead = _buildDocumentHead(isNotFound: true);

    return div(
      classes: 'flex-col items-center justify-center w-full px-4',
      attributes: const {
        'style': 'min-height: 100vh; background-color: #e5e5e5; box-sizing: border-box;'
      },
      [
        notFoundHead,
        div(
          classes: 'manila-envelope-flexible rounded-lg p-6 shadow-md',
          attributes: const {
            'style': 'max-width: 440px; width: 100%; border-radius: 12px; background-color: #F1B255; padding: 20px; box-sizing: border-box;'
          },
          [
            div(
              classes: 'white-sticker-flexible bg-white rounded-lg p-6',
              attributes: const {
                'style': 'background: white; border-radius: 8px; padding: 28px 24px; text-align: center; display: flex; flex-direction: column; align-items: center; gap: 12px;'
              },
              [
                img(
                  src: '/assets/logo200.gif',
                  alt: 'bqopd',
                  attributes: const {'style': 'width: 72px; height: 72px; object-fit: contain;'},
                ),
                h1(
                  [Component.text('404 — Not Found')],
                  attributes: const {
                    'style': "margin: 0; font-family: 'Anton', sans-serif; font-size: 28px; letter-spacing: 0.02em; color: #111;"
                  },
                ),
                p(
                  [Component.text('We could not find "${component.code}" on bqopd.')],
                  attributes: const {'style': 'margin: 0; font-size: 13px; line-height: 1.5; color: #4b5563;'},
                ),
                div(
                  attributes: const {
                    'style': 'display: flex; gap: 10px; flex-wrap: wrap; justify-content: center; margin-top: 6px;'
                  },
                  [
                    a(
                      [Component.text('Go to Current Issue')],
                      href: '/',
                      attributes: const {
                        'style': 'display: inline-flex; align-items: center; justify-content: center; padding: 9px 20px; border-radius: 999px; background: #111; color: white; font-size: 12px; font-weight: bold; text-decoration: none;'
                      },
                    ),
                    a(
                      [Component.text('Sign In')],
                      href: '/login',
                      attributes: const {
                        'style': 'display: inline-flex; align-items: center; justify-content: center; padding: 9px 18px; border-radius: 999px; border: 1px solid #d1d5db; background: white; color: #374151; font-size: 12px; font-weight: bold; text-decoration: none;'
                      },
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}