import 'dart:async';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/bqopd_core.dart';
import 'repositories/repositories.dart';
import 'utils/web_firebase_interop.dart';
import 'utils/web_utils.dart';
import 'components/auth/auth_card.dart';
import 'pages/home_page.dart';
import 'pages/login_page.dart';
import 'pages/register_page.dart';
import 'pages/profile_page.dart';
import 'pages/edit_info_page.dart';
import 'pages/fanzine_reader_page.dart';
import 'pages/short_link_page.dart';
import 'pages/publisher_page.dart';
import 'pages/sitemap_page.dart';
import 'pages/terminal_admin_page.dart';
import 'pages/legal_page.dart';
import 'pages/auth_action_page.dart';

/// Client and Server-side master routing configuration.
class App extends StatefulComponent {
  const App({super.key});

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  late final IAuthRepository authRepository;
  late final IFanzineRepository fanzineRepository;
  late final IEngagementRepository engagementRepository;
  late final IPipelineRepository pipelineRepository;
  late final IUploadRepository uploadRepository;
  late final IUserRepository userRepository;
  late final AuthBloc authBloc;
  late final UploadBloc uploadBloc;
  late final InteractionBloc interactionBloc;
  AuthState? authState;
  StreamSubscription? _sub;
  StreamSubscription? _modalSub;
  void Function()? _escapeDisposer;
  bool _hasError = false;
  String _errorMsg = '';
  bool _showGlobalLoginModal = false;
  bool _globalModalHoldingAuthFlow = false;
  AuthCardMode _globalModalInitialMode = AuthCardMode.login;
  String? _globalModalSuggestedHandle;
  String? _globalModalPendingDisplayName;
  String? _globalModalPendingPhotoUrl;
  String? _globalModalInitialError;

  @override
  void initState() {
    super.initState();
    try {
      authRepository = createAuthRepository();
      fanzineRepository = createFanzineRepository();
      engagementRepository = createEngagementRepository();
      pipelineRepository = createPipelineRepository();
      uploadRepository = createUploadRepository();
      userRepository = createUserRepository();

      uploadBloc = UploadBloc(repository: uploadRepository);
      interactionBloc = InteractionBloc(repository: engagementRepository);
      authBloc = AuthBloc(repository: authRepository)..add(AuthSubscriptionRequested());

      authState = authBloc.state;

      if (kIsWeb) {
        _sub = authBloc.stream.listen((state) {
          setState(() {
            authState = state;
            if (state.status == AuthStatus.authenticated &&
                _showGlobalLoginModal &&
                !_globalModalHoldingAuthFlow) {
              _showGlobalLoginModal = false;
            }
          });
        });

        // Listen for global modal bus events (e.g. when a guest clicks Like)
        _modalSub = GlobalModalBus.stream.listen((show) {
          setState(() {
            _showGlobalLoginModal = show;
            if (show) {
              _globalModalInitialMode = AuthCardMode.login;
              _globalModalSuggestedHandle = null;
              _globalModalPendingDisplayName = null;
              _globalModalPendingPhotoUrl = null;
              _globalModalInitialError = null;
              _globalModalHoldingAuthFlow = false;
            } else {
              _globalModalHoldingAuthFlow = false;
            }
          });
        });

        _escapeDisposer = listenEscapeKey(() {
          if (_showGlobalLoginModal && mounted) {
            _closeGlobalLoginModal();
          }
        });

        Future.microtask(() => _checkPendingGoogleRedirectOrHandle());
      }
    } catch (e) {
      _hasError = true;
      _errorMsg = e.toString();
    }
  }

  bool _isDedicatedAuthRoute() {
    try {
      final path = Uri.base.path;
      return path == '/login' || path == '/register';
    } catch (_) {
      return false;
    }
  }

  Future<void> _checkPendingGoogleRedirectOrHandle() async {
    if (!kIsWeb || _isDedicatedAuthRoute() || AuthCard.isAnyAuthFlowHeld) {
      return;
    }
    try {
      final res = await checkGoogleAuthStatusFirebase(consumeError: true);
      if (!mounted || _isDedicatedAuthRoute() || AuthCard.isAnyAuthFlowHeld) {
        return;
      }
      final status = res['status'] as String?;
      if (status == 'error') {
        setState(() {
          _globalModalInitialMode = AuthCardMode.login;
          _globalModalSuggestedHandle = null;
          _globalModalPendingDisplayName = null;
          _globalModalPendingPhotoUrl = null;
          _globalModalInitialError = AuthCard.formatAuthError(
            res['error'] as String?,
            fallback: 'Google sign-in failed.',
          );
          _globalModalHoldingAuthFlow = false;
          _showGlobalLoginModal = true;
        });
        return;
      }

      final needsHandle = res['needsHandle'] == true || status == 'needs_handle';
      if (needsHandle) {
        final displayName = res['displayName'] as String?;
        final email = res['email'] as String?;
        final jsSuggested = (res['suggestedHandle'] as String?)?.trim();
        setState(() {
          _globalModalInitialMode = AuthCardMode.claimHandle;
          _globalModalSuggestedHandle = (jsSuggested != null && jsSuggested.isNotEmpty)
              ? jsSuggested
              : AuthCard.suggestHandle(displayName: displayName, email: email);
          _globalModalPendingDisplayName = displayName;
          _globalModalPendingPhotoUrl = res['photoUrl'] as String?;
          _globalModalInitialError = null;
          _globalModalHoldingAuthFlow = true;
          _showGlobalLoginModal = true;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _escapeDisposer?.call();
    _sub?.cancel();
    _modalSub?.cancel();
    if (!_hasError) {
      authBloc.close();
      uploadBloc.close();
      interactionBloc.close();
    }
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    if (_hasError) {
      return div(classes: 'error-msg', [
        Component.text('Error loading app: $_errorMsg'),
      ]);
    }

    return div(id: 'app-root', [
      Router(
        routes: [
          Route(
            path: '/',
            builder: (context, state) => HomePage(authState: authState, authBloc: authBloc),
          ),
          Route(
            path: '/login',
            builder: (context, state) => LoginPage(authState: authState, authBloc: authBloc),
          ),
          Route(
            path: '/register',
            builder: (context, state) => RegisterPage(authState: authState, authBloc: authBloc),
          ),
          // Branded Firebase Auth email action handler (verify email / reset password / recover email)
          Route(
            path: '/auth/action',
            builder: (context, state) => AuthActionPage(
              mode: state.queryParams['mode'],
              oobCode: state.queryParams['oobCode'],
              continueUrl: state.queryParams['continueUrl'],
            ),
          ),
          Route(
            path: '/profile',
            builder: (context, state) {
              if (state.queryParams['userId'] == null && authState?.status != AuthStatus.authenticated) {
                return LoginPage(
                  authState: authState,
                  authBloc: authBloc,
                  redirectOnAuth: false,
                );
              }
              return ProfilePage(
                authState: authState,
                authBloc: authBloc,
                userRepository: userRepository,
                engagementRepository: engagementRepository,
                userId: state.queryParams['userId'],
              );
            },
          ),
          // EDIT INFO ROUTE: Registered explicitly before wildcard matchers
          Route(
            path: '/edit-info',
            builder: (context, state) {
              if (authState?.status != AuthStatus.authenticated && state.queryParams['userId'] == null) {
                return LoginPage(
                  authState: authState,
                  authBloc: authBloc,
                  redirectOnAuth: false,
                );
              }
              return EditInfoPage(
                authState: authState,
                authBloc: authBloc,
                userRepository: userRepository,
                targetUserId: state.queryParams['userId'],
              );
            },
          ),
          // UNCONDITIONAL ROUTES: Accessible by both server and browser environments.
          Route(
            path: '/reader/:fanzineId',
            builder: (context, state) => FanzineReaderPage(
              fanzineId: state.params['fanzineId']!,
              authState: authState,
              authBloc: authBloc,
            ),
          ),
          // MASTER FOLIO WEB EDITOR ROUTE
          Route(
            path: '/editor/:fanzineId',
            builder: (context, state) => FanzineReaderPage(
              fanzineId: state.params['fanzineId']!,
              isEditingMode: true,
              authState: authState,
              authBloc: authBloc,
            ),
          ),
          // DEDICATED PUBLISHER PRODUCTION DESK ROUTE
          // Placed ahead of wildcard matchers to prevent interception as a shortcode
          Route(
            path: '/publisher',
            builder: (context, state) => PublisherPage(
              authState: authState,
              authBloc: authBloc,
              userRepository: userRepository,
              engagementRepository: engagementRepository,
            ),
          ),
          // DEDICATED TERMINAL GAME ADMINISTRATION PORTAL ROUTE
          Route(
            path: '/terminal',
            builder: (context, state) => TerminalAdminPage(
              authState: authState,
              authBloc: authBloc,
              userRepository: userRepository,
              engagementRepository: engagementRepository,
            ),
          ),
          // Dynamic XML sitemap for search crawlers (placed before /:code wildcard)
          Route(
            path: '/sitemap.xml',
            builder: (context, state) => const SitemapPage(),
          ),
          // Public legal & policy pages (placed before /:code wildcard)
          Route(
            path: '/privacy',
            builder: (context, state) =>
                const LegalPage(docType: LegalDocType.privacy),
          ),
          Route(
            path: '/terms',
            builder: (context, state) =>
                const LegalPage(docType: LegalDocType.terms),
          ),
          Route(
            path: '/dmca',
            builder: (context, state) =>
                const LegalPage(docType: LegalDocType.dmca),
          ),
          // Shortlink matcher
          Route(
            path: '/:code',
            builder: (context, state) => ShortLinkPage(
              code: state.params['code']!,
              authState: authState,
              authBloc: authBloc,
              userRepository: userRepository,
              engagementRepository: engagementRepository,
            ),
          ),
          // ULTRA-SHORT HIERARCHY PATTERN (/:code/:param1) -> Fanzine Page OR Profile Main Tab
          Route(
            path: '/:code/:param1',
            builder: (context, state) => ShortLinkPage(
              code: state.params['code']!,
              param1: state.params['param1'],
              authState: authState,
              authBloc: authBloc,
              userRepository: userRepository,
              engagementRepository: engagementRepository,
            ),
          ),
          // PROFILE SUFFIX PATTERN (/:code/:param1/:param2) -> Profile Main Tab + Subtab
          Route(
            path: '/:code/:param1/:param2',
            builder: (context, state) => ShortLinkPage(
              code: state.params['code']!,
              param1: state.params['param1'],
              param2: state.params['param2'],
              authState: authState,
              authBloc: authBloc,
              userRepository: userRepository,
              engagementRepository: engagementRepository,
            ),
          ),
        ],
      ),
      // Center Screen Floating Login Modal Layer
      if (_showGlobalLoginModal)
        _buildGlobalLoginModalOverlay(),
    ]);
  }

  void _closeGlobalLoginModal() {
    setState(() {
      _showGlobalLoginModal = false;
      _globalModalHoldingAuthFlow = false;
      _globalModalInitialError = null;
    });
  }

  Component _buildGlobalLoginModalOverlay() {
    return div(
        classes: 'global-modal-overlay',
        attributes: const {
          'style': 'position: fixed; top: 0; left: 0; right: 0; bottom: 0; padding: 12px; box-sizing: border-box; background: rgba(0,0,0,0.6); z-index: 10000; display: flex; align-items: center; justify-content: center; backdrop-filter: blur(4px);'
        },
        [
          div(
              classes: 'manila-envelope global-modal-dialog',
              attributes: const {
                'role': 'dialog',
                'aria-modal': 'true',
                'aria-label': 'Sign in or create account',
                'style': 'width: 100%; max-width: min(400px, calc(100vw - 24px)); max-height: 92vh; overflow-y: auto; border-radius: 12px; position: relative; box-sizing: border-box;'
              },
              [
                // High-fidelity Floating Close Button
                button(
                    classes: 'modal-close-btn',
                    attributes: const {
                      'type': 'button',
                      'aria-label': 'Close dialog',
                      'style': 'position: absolute; top: 12px; right: 12px; border: none; background: rgba(255,255,255,0.8); border-radius: 50%; width: 32px; height: 32px; display: flex; align-items: center; justify-content: center; cursor: pointer; font-size: 16px; font-weight: bold; z-index: 200;'
                    },
                    events: {
                      'click': (e) => _closeGlobalLoginModal(),
                    },
                    [Component.text('✕')]
                ),
                AuthCard(
                  initialMode: _globalModalInitialMode,
                  authState: authState,
                  authBloc: authBloc,
                  suggestedHandle: _globalModalSuggestedHandle,
                  pendingDisplayName: _globalModalPendingDisplayName,
                  pendingPhotoUrl: _globalModalPendingPhotoUrl,
                  initialError: _globalModalInitialError,
                  onHoldAuthFlowChanged: (holding) {
                    _globalModalHoldingAuthFlow = holding;
                  },
                  onSuccess: (_) {
                    setState(() {
                      _showGlobalLoginModal = false;
                      _globalModalHoldingAuthFlow = false;
                      _globalModalInitialMode = AuthCardMode.login;
                      _globalModalSuggestedHandle = null;
                      _globalModalPendingDisplayName = null;
                      _globalModalPendingPhotoUrl = null;
                      _globalModalInitialError = null;
                    });
                  },
                ),
              ]
          )
        ]
    );
  }
}