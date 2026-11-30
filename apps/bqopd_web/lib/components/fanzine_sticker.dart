import 'dart:convert';

import 'package:bqopd_core/bqopd_core.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_router/jaspr_router.dart';

import '../utils/web_utils.dart';
import 'auth/auth_card.dart';

/// Fallback sticker header rendered on [HomePage] when no default zine redirect
/// is configured. Mounts the shared [AuthCard] for login/registration.
class FanzineSticker extends StatefulComponent {
  final AuthState? authState;
  final AuthBloc? authBloc;

  const FanzineSticker({this.authState, this.authBloc, super.key});

  @override
  State<FanzineSticker> createState() => _FanzineStickerState();
}

class _FanzineStickerState extends State<FanzineSticker> {
  bool _showAuthCard = false;
  bool _holdingAuthFlow = false;
  AuthCardMode _authCardMode = AuthCardMode.login;
  String? _username;

  @override
  void initState() {
    super.initState();
    _resolveHandle();
  }

  @override
  void didUpdateComponent(FanzineSticker oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.authState != component.authState) {
      if (component.authState?.status == AuthStatus.authenticated &&
          !_holdingAuthFlow &&
          _showAuthCard) {
        _showAuthCard = false;
      }
      _resolveHandle();
    }
  }

  Future<void> _resolveHandle() async {
    if (!kIsWeb) return;
    final uid = component.authState?.user?.uid ?? getCurrentUserId();
    if (uid == null) {
      if (mounted) {
        setState(() => _username = null);
      } else {
        _username = null;
      }
      return;
    }

    try {
      final res = await fsGetDoc('profiles/$uid');
      final data = jsonDecode(res);
      if (data is Map && data['exists'] == true) {
        final handle = (data['data']?['username'] as String?)?.trim();
        if (handle != null && handle.isNotEmpty) {
          if (mounted) {
            setState(() => _username = handle);
          } else {
            _username = handle;
          }
          return;
        }
      }
      if (mounted) {
        setState(() => _username = null);
      } else {
        _username = null;
      }
    } catch (_) {}
  }

  @override
  Component build(BuildContext context) {
    final isLoggedIn = component.authState?.status == AuthStatus.authenticated;
    final hasHandle = _username != null && _username!.isNotEmpty;
    final linkText = !isLoggedIn
        ? 'login / register'
        : hasHandle
            ? 'bqopd.com/@$_username'
            : 'choose @handle';

    if (_showAuthCard) {
      return div(
        classes: 'manila-envelope',
        attributes: const {
          'style': 'max-width: 400px;',
        },
        [
          AuthCard(
            key: const ValueKey('sticker_auth_card'),
            initialMode: _authCardMode,
            authState: component.authState,
            authBloc: component.authBloc,
            showCloseButton: true,
            onClose: () => setState(() {
              _showAuthCard = false;
              _holdingAuthFlow = false;
            }),
            onHoldAuthFlowChanged: (holding) {
              _holdingAuthFlow = holding;
            },
            onSuccess: (handle) {
              setState(() {
                _showAuthCard = false;
                _holdingAuthFlow = false;
                if (handle != null && handle.isNotEmpty) {
                  _username = handle;
                }
              });
              _resolveHandle();
            },
          ),
        ],
      );
    }

    return div(
      classes: 'manila-envelope',
      attributes: const {
        'style': 'max-width: 400px;',
      },
      [
        div(classes: 'flex-row justify-center', [
          button(
            classes: 'nav-pill',
            events: {
              'click': (e) {
                if (isLoggedIn) {
                  if (hasHandle) {
                    Router.of(context).push('/@$_username');
                  } else {
                    setState(() {
                      _authCardMode = AuthCardMode.claimHandle;
                      _holdingAuthFlow = true;
                      _showAuthCard = true;
                    });
                  }
                } else {
                  setState(() {
                    _authCardMode = AuthCardMode.login;
                    _showAuthCard = true;
                  });
                }
              },
            },
            [Component.text(linkText)],
          ),
        ]),
        div(classes: 'white-sticker', [
          h1(classes: 'font-bold text-lg text-center', [Component.text('bqopd')]),
          p(classes: 'text-center mt-4 text-sm', [Component.text('The Fanzine Platform')]),
          p(
            classes: 'text-center mt-2 text-xs text-gray',
            [Component.text('Upload, Curate, and Share archival works.')],
          ),
        ]),
      ],
    );
  }
}
