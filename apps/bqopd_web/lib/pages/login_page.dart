import 'dart:convert';

import 'package:bqopd_core/src/blocs/auth/auth_bloc.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_router/jaspr_router.dart';

import '../components/auth/auth_card.dart';
import '../components/legal_footer_links.dart';
import '../components/page_wrapper.dart';
import '../utils/server_response.dart';
import '../utils/web_utils.dart';

/// Dedicated `/login` route (also usable as an inline auth gate when
/// [redirectOnAuth] is `false`).
class LoginPage extends StatefulComponent {
  final AuthState? authState;
  final AuthBloc authBloc;

  /// When `true` (default), automatically redirects authenticated users to
  /// `/@handle` (or `/` if no handle is resolved).
  final bool redirectOnAuth;

  const LoginPage({
    required this.authState,
    required this.authBloc,
    this.redirectOnAuth = true,
    super.key,
  });

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool _holdingAuthFlow = false;
  bool _redirecting = false;
  bool _hasRedirected = false;
  bool _checkingGoogleStatus = false;

  bool _needsHandleClaim = false;
  String? _suggestedHandle;
  String? _pendingDisplayName;
  String? _pendingPhotoUrl;
  String? _redirectError;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      Future.microtask(() => _checkGoogleStatusAndAuth());
    }
  }

  @override
  void didUpdateComponent(LoginPage oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (!kIsWeb) return;

    final wasAuthed = oldComponent.authState?.status == AuthStatus.authenticated;
    final isAuthed = component.authState?.status == AuthStatus.authenticated;

    if (!wasAuthed && isAuthed && !_holdingAuthFlow) {
      _checkGoogleStatusAndAuth();
    } else if (wasAuthed && !isAuthed) {
      setState(() {
        _needsHandleClaim = false;
        _suggestedHandle = null;
        _pendingDisplayName = null;
        _pendingPhotoUrl = null;
        _holdingAuthFlow = false;
      });
    }
  }

  Future<void> _checkGoogleStatusAndAuth() async {
    if (!kIsWeb || _checkingGoogleStatus || _hasRedirected || _holdingAuthFlow) {
      return;
    }
    _checkingGoogleStatus = true;
    try {
      final res = await checkGoogleAuthStatusFirebase(consumeError: true);
      if (!mounted) return;

      final status = res['status'] as String?;
      if (status == 'error') {
        setState(() {
          _redirectError = AuthCard.formatAuthError(
            res['error'] as String?,
            fallback: 'Google sign-in failed.',
          );
        });
        return;
      }

      final needsHandle = res['needsHandle'] == true || status == 'needs_handle';
      if (needsHandle) {
        final displayName = res['displayName'] as String?;
        final email = res['email'] as String?;
        final jsSuggested = (res['suggestedHandle'] as String?)?.trim();
        setState(() {
          _holdingAuthFlow = true;
          _needsHandleClaim = true;
          _suggestedHandle = (jsSuggested != null && jsSuggested.isNotEmpty)
              ? jsSuggested
              : AuthCard.suggestHandle(displayName: displayName, email: email);
          _pendingDisplayName = displayName;
          _pendingPhotoUrl = res['photoUrl'] as String?;
          _redirectError = null;
        });
        return;
      }

      if (component.redirectOnAuth &&
          (status == 'authenticated' ||
              component.authState?.status == AuthStatus.authenticated)) {
        final knownHandle = (res['username'] as String?)?.trim();
        await _redirectAfterAuth(knownHandle: knownHandle);
      }
    } catch (_) {
      if (mounted &&
          component.redirectOnAuth &&
          component.authState?.status == AuthStatus.authenticated &&
          !_holdingAuthFlow) {
        await _redirectAfterAuth();
      }
    } finally {
      _checkingGoogleStatus = false;
    }
  }

  Future<void> _redirectAfterAuth({String? knownHandle}) async {
    if (!kIsWeb || !component.redirectOnAuth || _hasRedirected || _redirecting) {
      return;
    }

    setState(() => _redirecting = true);

    String? handle = knownHandle?.trim();
    if (handle == null || handle.isEmpty) {
      handle = await _resolveCurrentUserHandle();
    }

    if (!mounted || _hasRedirected) return;
    _hasRedirected = true;

    if (handle != null && handle.isNotEmpty) {
      Router.of(context).replace('/@$handle');
    } else {
      Router.of(context).replace('/');
    }
  }

  Future<String?> _resolveCurrentUserHandle() async {
    final uid = component.authState?.user?.uid ?? getCurrentUserId();
    if (uid == null || uid.isEmpty) return null;

    try {
      final profileRes = await fsGetDoc('profiles/$uid');
      final profileDoc = jsonDecode(profileRes);
      if (profileDoc is Map && profileDoc['exists'] == true) {
        final username = (profileDoc['data']?['username'] as String?)?.trim();
        if (username != null && username.isNotEmpty) {
          return username;
        }
      }

      final userRes = await fsGetDoc('Users/$uid');
      final userDoc = jsonDecode(userRes);
      if (userDoc is Map && userDoc['exists'] == true) {
        final username = (userDoc['data']?['username'] as String?)?.trim();
        if (username != null && username.isNotEmpty) {
          return username;
        }
      }
    } catch (e) {
      print('[LoginPage] Error resolving user handle for redirect: $e');
    }
    return null;
  }

  @override
  Component build(BuildContext context) {
    if (!kIsWeb) {
      setServerHeader(context, 'Cache-Control', 'no-store');
    }
    final headComponent = Document.head(
      title: 'Sign In | bqopd',
      meta: const {'robots': 'noindex'},
    );

    final isAuthed = component.authState?.status == AuthStatus.authenticated;
    if (isAuthed && component.redirectOnAuth && !_holdingAuthFlow && !_needsHandleClaim && !_checkingGoogleStatus) {
      return div(
        classes: 'flex-col items-center justify-center w-full',
        attributes: const {'style': 'min-height: 100vh;'},
        [
          headComponent,
          div(
            attributes: const {
              'style': 'width: 100%; max-width: 420px; padding: 16px; box-sizing: border-box;',
            },
            [
              PageWrapper(
                child: div(classes: 'flex-col items-center gap-4', [
                  p([Component.text('Redirecting...')]),
                ]),
              ),
            ],
          ),
        ],
      );
    }

    return div(
      classes: 'flex-col items-center justify-center w-full',
      attributes: const {'style': 'min-height: 100vh;'},
      [
        headComponent,
        div(
          attributes: const {
            'style': 'width: 100%; max-width: 420px; padding: 16px; box-sizing: border-box;',
          },
          [
            PageWrapper(
              child: AuthCard(
                initialMode: _needsHandleClaim ? AuthCardMode.claimHandle : AuthCardMode.login,
                authState: component.authState,
                authBloc: component.authBloc,
                suggestedHandle: _suggestedHandle,
                pendingDisplayName: _pendingDisplayName,
                pendingPhotoUrl: _pendingPhotoUrl,
                initialError: _redirectError,
                wrapInWhiteSticker: false,
                onHoldAuthFlowChanged: (holding) {
                  if (mounted) {
                    setState(() => _holdingAuthFlow = holding);
                  } else {
                    _holdingAuthFlow = holding;
                  }
                },
                onModeChanged: (mode) {
                  if (mounted && mode != AuthCardMode.claimHandle) {
                    setState(() {
                      _needsHandleClaim = false;
                      _redirectError = null;
                    });
                  }
                },
                onSuccess: (handle) {
                  if (mounted) {
                    setState(() {
                      _needsHandleClaim = false;
                      _holdingAuthFlow = false;
                      _redirectError = null;
                    });
                  }
                  if (component.redirectOnAuth) {
                    _redirectAfterAuth(knownHandle: handle);
                  }
                },
              ),
            ),
          ],
        ),
        const LegalFooterLinks(marginTop: '8px', includeHome: true),
      ],
    );
  }
}
