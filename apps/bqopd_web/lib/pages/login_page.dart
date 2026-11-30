import 'dart:convert';

import 'package:bqopd_core/src/blocs/auth/auth_bloc.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_router/jaspr_router.dart';

import '../components/auth/auth_card.dart';
import '../components/page_wrapper.dart';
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

  @override
  void initState() {
    super.initState();
    if (kIsWeb &&
        component.redirectOnAuth &&
        component.authState?.status == AuthStatus.authenticated) {
      Future.microtask(() => _redirectAfterAuth());
    }
  }

  @override
  void didUpdateComponent(LoginPage oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (!kIsWeb || !component.redirectOnAuth) return;

    final wasAuthed = oldComponent.authState?.status == AuthStatus.authenticated;
    final isAuthed = component.authState?.status == AuthStatus.authenticated;

    if (!wasAuthed && isAuthed && !_holdingAuthFlow) {
      _redirectAfterAuth();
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
    final isAuthed = component.authState?.status == AuthStatus.authenticated;
    if (isAuthed && component.redirectOnAuth && !_holdingAuthFlow) {
      return div(
        classes: 'flex-col items-center justify-center w-full',
        attributes: const {'style': 'min-height: 100vh;'},
        [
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
        div(
          attributes: const {
            'style': 'width: 100%; max-width: 420px; padding: 16px; box-sizing: border-box;',
          },
          [
            PageWrapper(
              child: AuthCard(
                initialMode: AuthCardMode.login,
                authState: component.authState,
                authBloc: component.authBloc,
                wrapInWhiteSticker: false,
                onHoldAuthFlowChanged: (holding) {
                  if (mounted) {
                    setState(() => _holdingAuthFlow = holding);
                  } else {
                    _holdingAuthFlow = holding;
                  }
                },
                onSuccess: (handle) {
                  if (component.redirectOnAuth) {
                    _redirectAfterAuth(knownHandle: handle);
                  }
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
