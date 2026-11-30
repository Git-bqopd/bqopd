import 'dart:async';
import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/web_utils.dart';
import '../utils/web_firebase_interop.dart';
import 'auth/auth_card.dart';

/// The pinned header sliver bar that pops up at the top of Column 1 (`#fanzine-grid-area`).
/// Remains completely hidden (`display: none`) while at the top of the publication,
/// and pops up instantly (no animation) with the navigation pill the moment the top
/// of FanzineHeader touches the top of the visible column (`scrollTop > 20`).
class FanzineStickyHeader extends StatefulComponent {
  final AuthState? authState;
  final AuthBloc? authBloc;

  const FanzineStickyHeader({
    this.authState,
    this.authBloc,
    super.key,
  });

  @override
  State<FanzineStickyHeader> createState() => _FanzineStickyHeaderState();
}

class _FanzineStickyHeaderState extends State<FanzineStickyHeader> {
  String _displayUrl = 'login / register';
  String? _username;
  bool _isScrolled = false;
  void Function()? _scrollCleanup;

  @override
  void initState() {
    super.initState();
    _resolveDisplayUrl();
    if (kIsWeb) {
      Future.microtask(() => _attachScrollListener());
    }
  }

  void _attachScrollListener([int retries = 5]) {
    if (!kIsWeb || !mounted) return;
    _scrollCleanup?.call();
    _scrollCleanup = listenScrollThreshold(
      containerId: 'fanzine-grid-area',
      threshold: 20,
      onScroll: (isNowScrolled) {
        if (isNowScrolled != _isScrolled && mounted) {
          setState(() => _isScrolled = isNowScrolled);
        }
      },
    );
    if (_scrollCleanup == null && retries > 0) {
      Future.delayed(const Duration(milliseconds: 50), () {
        if (mounted) _attachScrollListener(retries - 1);
      });
    }
  }

  @override
  void didUpdateComponent(FanzineStickyHeader oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.authState != component.authState) {
      _resolveDisplayUrl();
    }
  }

  @override
  void dispose() {
    _scrollCleanup?.call();
    _scrollCleanup = null;
    super.dispose();
  }

  Future<void> _resolveDisplayUrl() async {
    if (!kIsWeb) return;
    final uid = getCurrentUserId();
    if (uid == null) {
      if (mounted) {
        setState(() {
          _displayUrl = 'login / register';
          _username = null;
        });
      } else {
        _displayUrl = 'login / register';
        _username = null;
      }
    } else {
      try {
        final res = await fsGetDoc('profiles/$uid');
        final data = jsonDecode(res);
        if (data['exists'] == true) {
          final String handle = data['data']['username'] ?? 'archival';
          final resolvedUrl = 'bqopd.com/@$handle';
          if (mounted) {
            setState(() {
              _displayUrl = resolvedUrl;
              _username = handle;
            });
          } else {
            _displayUrl = resolvedUrl;
            _username = handle;
          }
        }
      } catch (e) {
        print("Error resolving sticky display URL: $e");
      }
    }
  }

  @override
  Component build(BuildContext context) {
    // If not scrolled off, keep completely hidden with no footprint
    if (!_isScrolled) {
      return div(
        classes: 'grid-sticky-header hidden',
        attributes: const {'style': 'display: none !important;'},
        [],
      );
    }

    final navLink = button(
      classes: 'nav-pill',
      attributes: const {'style': 'margin-bottom: 0;'},
      events: {
        'click': (e) {
          final uid = getCurrentUserId();
          if (uid == null) {
            GlobalModalBus.show();
          } else {
            if (_username != null && _username!.isNotEmpty) {
              Router.of(context).push('/@$_username');
            } else {
              Router.of(context).push('/profile');
            }
          }
        }
      },
      [Component.text(_displayUrl)],
    );

    return div(
      classes: 'grid-sticky-header',
      [navLink],
    );
  }
}

/// The dedicated Column 1 (Grid View Spread) cover card envelope.
/// Displays the navigation pill and white logo sticker (or inline login/register forms) on Spread 0.
class FanzineHeader extends StatefulComponent {
  final AuthState? authState;
  final AuthBloc? authBloc;
  final bool showNavPill;

  const FanzineHeader({
    this.authState,
    this.authBloc,
    this.showNavPill = true,
    // Optional legacy parameters accepted for backwards compatibility
    String? fanzineId,
    String? shortCode,
    Map<String, dynamic>? fanzineData,
    Map<String, Map<String, dynamic>> creatorProfiles = const {},
    Map<String, Map<String, dynamic>> imageStats = const {},
    List<Map<String, dynamic>> pageStructure = const [],
    bool isStickerOnly = true,
    super.key,
  });

  @override
  State<FanzineHeader> createState() => _FanzineHeaderState();
}

class _FanzineHeaderState extends State<FanzineHeader> {
  String _displayUrl = 'login / register';
  String? _username;
  bool _hasProfile = false;

  // Inline AuthCard toggle state
  bool _showAuthCard = false;
  bool _holdingAuthFlow = false;
  AuthCardMode _authCardMode = AuthCardMode.login;

  @override
  void initState() {
    super.initState();
    _resolveDisplayUrl();
  }

  @override
  void didUpdateComponent(FanzineHeader oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.authState != component.authState) {
      if (component.authState?.status == AuthStatus.authenticated &&
          !_holdingAuthFlow &&
          _showAuthCard) {
        _showAuthCard = false;
      }
      _resolveDisplayUrl();
    }
  }

  Future<void> _resolveDisplayUrl() async {
    if (!kIsWeb) return;
    final uid = getCurrentUserId();
    if (uid == null) {
      if (mounted) {
        setState(() {
          _displayUrl = 'login / register';
          _username = null;
          _hasProfile = false;
        });
      } else {
        _displayUrl = 'login / register';
        _username = null;
        _hasProfile = false;
      }
    } else {
      try {
        final res = await fsGetDoc('profiles/$uid');
        final data = jsonDecode(res);
        final profileUsername = (data['exists'] == true)
            ? (data['data']?['username'] as String?)?.trim()
            : null;
        if (profileUsername != null && profileUsername.isNotEmpty) {
          final resolvedUrl = 'bqopd.com/@$profileUsername';
          if (mounted) {
            setState(() {
              _displayUrl = resolvedUrl;
              _username = profileUsername;
              _hasProfile = true;
            });
          } else {
            _displayUrl = resolvedUrl;
            _username = profileUsername;
            _hasProfile = true;
          }
        } else {
          if (mounted) {
            setState(() {
              _displayUrl = 'choose @handle';
              _username = null;
              _hasProfile = false;
            });
          } else {
            _displayUrl = 'choose @handle';
            _username = null;
            _hasProfile = false;
          }
        }
      } catch (e) {
        print("Error resolving display URL: $e");
      }
    }
  }

  @override
  Component build(BuildContext context) {
    final navLink = button(
      classes: 'nav-pill',
      events: {
        'click': (e) {
          final uid = getCurrentUserId();
          if (uid == null) {
            setState(() {
              _authCardMode = AuthCardMode.login;
              _showAuthCard = true;
            });
          } else if (!_hasProfile || _username == null || _username!.isEmpty) {
            setState(() {
              _authCardMode = AuthCardMode.claimHandle;
              _holdingAuthFlow = true;
              _showAuthCard = true;
            });
          } else {
            Router.of(context).push('/@$_username');
          }
        }
      },
      [Component.text(_displayUrl)],
    );

    return div(classes: 'flex-col items-center w-full h-full p-2', [
      if (component.showNavPill) navLink,
      div(
        classes: 'flex-1 flex-col justify-center items-center w-full',
        [
          if (_showAuthCard)
            AuthCard(
              key: const ValueKey('header_auth_card'),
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
                    _hasProfile = true;
                    _displayUrl = 'bqopd.com/@$handle';
                  }
                });
                _resolveDisplayUrl();
              },
            )
          else
            div(
              classes: 'white-sticker',
              [
                img(
                  src: 'assets/logo200.gif',
                  attributes: {'style': 'width: 100px; height: auto; display: block;'},
                )
              ],
            )
        ],
      )
    ]);
  }
}

/// Backwards-compatible alias for the cover card component
typedef FanzineCoverSticker = FanzineHeader;