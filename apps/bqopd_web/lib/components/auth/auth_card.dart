import 'package:bqopd_core/bqopd_core.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../../utils/web_utils.dart';

/// Active interaction mode rendered by [AuthCard].
enum AuthCardMode {
  login,
  register,
  forgotPassword,
  claimHandle,
}

/// Reusable authentication card supporting Email/Password Login, Registration,
/// Password Reset, Google Sign-In, and post-OAuth `@handle` claiming.
///
/// Mounted across `/login`, `/register`, the global floating modal in `app.dart`,
/// [FanzineHeader], [FanzineReader], and [FanzineSticker] so all authentication
/// flows behave identically everywhere in the web app.
class AuthCard extends StatefulComponent {
  final AuthCardMode initialMode;
  final AuthState? authState;
  final AuthBloc? authBloc;

  /// Optional pre-populated handle suggestion when mounting directly in
  /// [AuthCardMode.claimHandle].
  final String? suggestedHandle;

  /// Optional display name / photo URL forwarded to profile creation when
  /// claiming a handle after Google Sign-In.
  final String? pendingDisplayName;
  final String? pendingPhotoUrl;

  /// Optional initial error banner message (e.g., from a Google redirect error).
  final String? initialError;

  /// Whether to render a top-right `×` close button inside the card.
  final bool showCloseButton;
  final void Function()? onClose;

  /// Invoked when authentication (including any required handle claim) succeeds.
  /// Receives the resolved `@handle` (without `@`) when known, or `null`.
  final void Function(String? handle)? onSuccess;

  /// Invoked whenever the card switches between [AuthCardMode] values.
  final void Function(AuthCardMode mode)? onModeChanged;

  /// Invoked when an asynchronous external auth flow (Google Sign-In or
  /// handle claiming) starts or ends, so host components know not to dismiss
  /// or redirect prematurely while `claimHandle` is still required.
  final void Function(bool isHoldingAuthFlow)? onHoldAuthFlowChanged;

  /// When `true` (default), wraps the card in a `.white-sticker` container.
  /// Set to `false` when already mounted inside a `.white-sticker` (e.g. [PageWrapper]).
  final bool wrapInWhiteSticker;

  /// Optional custom `style` attribute for the `.white-sticker` wrapper.
  final String? containerStyle;

  const AuthCard({
    this.initialMode = AuthCardMode.login,
    this.authState,
    this.authBloc,
    this.suggestedHandle,
    this.pendingDisplayName,
    this.pendingPhotoUrl,
    this.initialError,
    this.showCloseButton = false,
    this.onClose,
    this.onSuccess,
    this.onModeChanged,
    this.onHoldAuthFlowChanged,
    this.wrapInWhiteSticker = true,
    this.containerStyle,
    super.key,
  });

  /// True while any mounted [AuthCard] is actively holding an auth flow
  /// (e.g., Google Sign-In popup/redirect or first-time `@handle` claim).
  static bool get isAnyAuthFlowHeld => _AuthCardState._activeHoldCount > 0;

  /// Normalizes a raw handle string into lowercase `[a-z0-9_-]`.
  static String normalizeHandle(String raw) {
    return HandleValidator.normalize(raw);
  }

  /// Derives a best-effort handle suggestion from an OAuth display name or email.
  static String suggestHandle({String? displayName, String? email}) {
    return HandleValidator.suggest(displayName: displayName, email: email);
  }

  /// Cleans Firebase / Dart exception strings into concise, readable UI copy.
  static String formatAuthError(
    String? rawError, {
    String fallback = 'Authentication failed.',
  }) {
    if (rawError == null || rawError.trim().isEmpty) {
      return fallback;
    }
    final lower = rawError.toLowerCase();
    if (lower.contains('auth/invalid-credential') ||
        lower.contains('auth/wrong-password') ||
        lower.contains('auth/user-not-found') ||
        lower.contains('invalid_login_credentials')) {
      return 'Invalid email or password.';
    }
    if (lower.contains('auth/email-already-in-use')) {
      return 'An account with this email already exists.';
    }
    if (lower.contains('auth/weak-password')) {
      return 'Password should be at least 6 characters.';
    }
    if (lower.contains('auth/invalid-email')) {
      return 'Please enter a valid email address.';
    }
    if (lower.contains('auth/too-many-requests')) {
      return 'Too many attempts. Please try again later.';
    }
    if (lower.contains('auth/account-exists-with-different-credential')) {
      if (lower.contains('already exists')) {
        return rawError
            .replaceFirst(RegExp(r'^Exception:\s*', caseSensitive: false), '')
            .replaceFirst(RegExp(r'^Error:\s*', caseSensitive: false), '')
            .replaceAll(RegExp(r'\s*\(auth/[^)]+\)\.?$'), '')
            .trim();
      }
      return 'An account already exists with this email using a different sign-in method. Please sign in with your email and password instead.';
    }
    if (lower.contains('auth/popup-closed-by-user') ||
        lower.contains('auth/cancelled-popup-request') ||
        lower.contains('auth/redirect-cancelled-by-user')) {
      return 'Google sign-in was cancelled.';
    }
    if (lower.contains('auth/popup-blocked')) {
      return 'Popup was blocked by your browser. Please allow popups and try again.';
    }
    if (lower.contains('auth/unauthorized-domain')) {
      return 'This domain is not authorized for Google sign-in yet.';
    }
    if (lower.contains('auth/network-request-failed')) {
      return 'Network error. Please check your connection and try again.';
    }
    if (lower.contains('auth/user-disabled')) {
      return 'This account has been disabled.';
    }

    final cleaned = rawError
        .replaceFirst(RegExp(r'^Exception:\s*', caseSensitive: false), '')
        .replaceFirst(RegExp(r'^Error:\s*', caseSensitive: false), '')
        .replaceFirst(RegExp(r'^FirebaseError:\s*', caseSensitive: false), '')
        .replaceFirst(RegExp(r'^Firebase:\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\(auth/[^)]+\)\.?$'), '')
        .trim();

    return cleaned.isEmpty ? fallback : cleaned;
  }

  @override
  State<AuthCard> createState() => _AuthCardState();
}

class _AuthCardState extends State<AuthCard> {
  static int _activeHoldCount = 0;

  late AuthCardMode _mode;
  String _email = '';
  String _password = '';
  String _username = '';
  String _handleInput = '';
  String? _pendingDisplayName;
  String? _pendingPhotoUrl;

  bool _loading = false;
  bool _submittingViaBloc = false;
  bool _holdingAuthFlow = false;
  String? _submittedHandle;
  String? _error;
  String? _infoMessage;

  static const String _defaultStickerStyle =
      'padding: 20px 24px; position: relative; display: flex; flex-direction: column; '
      'justify-content: center; align-items: center; width: 85%; height: 82%; '
      'box-sizing: border-box; overflow-y: auto;';

  static const String _inputStyle =
      'width: 100%; padding: 9px 12px; border: 1px solid #ccc; border-radius: 8px; '
      'font-size: 13px; box-sizing: border-box; margin: 0; outline: none; background: white;';

  static const String _primaryBtnStyle =
      'width: 100%; padding: 10px 12px; background-color: #8e8e8e; color: white; '
      'border: none; border-radius: 8px; font-size: 13px; font-weight: bold; '
      'cursor: pointer; transition: background-color 0.2s; margin-top: 2px;';

  static const String _googleBtnStyle =
      'width: 100%; padding: 9px 12px; background-color: #ffffff; color: #3c4043; '
      'border: 1px solid #dadce0; border-radius: 8px; font-size: 13px; font-weight: 600; '
      'cursor: pointer; display: flex; align-items: center; justify-content: center; '
      'gap: 8px; box-sizing: border-box; transition: background-color 0.15s;';

  @override
  void initState() {
    super.initState();
    _mode = component.initialMode;
    _handleInput = component.suggestedHandle ?? '';
    _pendingDisplayName = component.pendingDisplayName;
    _pendingPhotoUrl = component.pendingPhotoUrl;
    _error = component.initialError;
    if (_mode == AuthCardMode.claimHandle) {
      _holdingAuthFlow = true;
      _activeHoldCount++;
    }
  }

  @override
  void dispose() {
    if (_holdingAuthFlow) {
      _holdingAuthFlow = false;
      if (_activeHoldCount > 0) _activeHoldCount--;
    }
    super.dispose();
  }

  @override
  void didUpdateComponent(AuthCard oldComponent) {
    super.didUpdateComponent(oldComponent);

    if (oldComponent.initialMode != component.initialMode && !_loading) {
      _mode = component.initialMode;
      _error = component.initialError;
      _infoMessage = null;
      _pendingDisplayName = component.pendingDisplayName;
      _pendingPhotoUrl = component.pendingPhotoUrl;
      if (component.suggestedHandle != null) {
        _handleInput = component.suggestedHandle!;
      }
      _setHoldAuthFlow(component.initialMode == AuthCardMode.claimHandle);
    }

    if (oldComponent.initialError != component.initialError &&
        component.initialError != null) {
      _error = component.initialError;
    }

    if (oldComponent.suggestedHandle != component.suggestedHandle &&
        component.suggestedHandle != null &&
        _handleInput.isEmpty) {
      _handleInput = component.suggestedHandle!;
    }

    if (oldComponent.pendingDisplayName != component.pendingDisplayName &&
        component.pendingDisplayName != null) {
      _pendingDisplayName = component.pendingDisplayName;
    }

    if (oldComponent.pendingPhotoUrl != component.pendingPhotoUrl &&
        component.pendingPhotoUrl != null) {
      _pendingPhotoUrl = component.pendingPhotoUrl;
    }

    final prevStatus = oldComponent.authState?.status;
    final nextStatus = component.authState?.status;

    if (_submittingViaBloc && prevStatus != nextStatus) {
      if (nextStatus == AuthStatus.authenticated) {
        final handle = _submittedHandle;
        _submittingViaBloc = false;
        _submittedHandle = null;
        _loading = false;
        _error = null;
        component.onSuccess?.call(handle);
      } else if (nextStatus == AuthStatus.passwordResetSent) {
        _submittingViaBloc = false;
        _submittedHandle = null;
        _loading = false;
        _error = null;
        _infoMessage = component.authState?.infoMessage ??
            AuthBloc.passwordResetConfirmationMessage;
      } else if (nextStatus == AuthStatus.failure) {
        _submittingViaBloc = false;
        _submittedHandle = null;
        _loading = false;
        _error = AuthCard.formatAuthError(
          component.authState?.errorMessage,
          fallback: switch (_mode) {
            AuthCardMode.register => 'Registration failed.',
            AuthCardMode.forgotPassword => 'Could not send reset link.',
            _ => 'Login failed.',
          },
        );
      }
    }
  }

  void _setHoldAuthFlow(bool hold) {
    if (_holdingAuthFlow == hold) return;
    _holdingAuthFlow = hold;
    if (hold) {
      _activeHoldCount++;
    } else if (_activeHoldCount > 0) {
      _activeHoldCount--;
    }
    component.onHoldAuthFlowChanged?.call(hold);
  }

  void _switchMode(AuthCardMode nextMode) {
    if (_loading) return;
    setState(() {
      _mode = nextMode;
      _error = null;
      _infoMessage = null;
      _submittingViaBloc = false;
      _submittedHandle = null;
    });
    _setHoldAuthFlow(nextMode == AuthCardMode.claimHandle);
    component.onModeChanged?.call(nextMode);
  }

  Future<void> _handleLogin() async {
    if (_loading) return;
    final cleanEmail = _email.trim();
    if (cleanEmail.isEmpty || _password.isEmpty) {
      setState(() {
        _error = 'Please fill all fields.';
        _infoMessage = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
    });

    if (component.authBloc != null) {
      _submittingViaBloc = true;
      _submittedHandle = null;
      component.authBloc!.add(LoginRequested(cleanEmail, _password));
      return;
    }

    try {
      await loginWithFirebase(cleanEmail, _password);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = null;
      });
      component.onSuccess?.call(null);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = AuthCard.formatAuthError(
          e.toString(),
          fallback: 'Login failed.',
        );
        _loading = false;
      });
    }
  }

  Future<void> _handleRegister() async {
    if (_loading) return;
    final cleanHandle = AuthCard.normalizeHandle(_username);
    final handleError = HandleValidator.validate(_username);
    final cleanEmail = _email.trim();
    if (handleError != null) {
      setState(() {
        _error = handleError;
        _infoMessage = null;
      });
      return;
    }
    if (cleanEmail.isEmpty || _password.isEmpty) {
      setState(() {
        _error = 'Please fill all fields.';
        _infoMessage = null;
      });
      return;
    }

    // Hold the host auth flow until the atomic Firestore batch (Users, profiles,
    // usernames, shortcodes) finishes committing so host pages/modals do not
    // redirect or dismiss prematurely when onAuthStateChanged fires mid-commit.
    _setHoldAuthFlow(true);
    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
      _submittingViaBloc = false;
    });

    try {
      await registerWithFirebase(cleanEmail, _password, cleanHandle);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = null;
      });
      _setHoldAuthFlow(false);
      component.onSuccess?.call(cleanHandle);
    } catch (e) {
      if (!mounted) return;
      _setHoldAuthFlow(false);
      setState(() {
        _error = AuthCard.formatAuthError(
          e.toString(),
          fallback: 'Registration failed.',
        );
        _loading = false;
      });
    }
  }

  Future<void> _handleForgotPassword() async {
    if (_loading) return;
    final cleanEmail = _email.trim();
    if (cleanEmail.isEmpty) {
      setState(() {
        _error = 'Please enter your email address.';
        _infoMessage = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
    });

    if (component.authBloc != null) {
      _submittingViaBloc = true;
      _submittedHandle = null;
      component.authBloc!.add(PasswordResetRequested(cleanEmail));
      return;
    }

    try {
      await sendPasswordResetEmail(cleanEmail);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = null;
        _infoMessage = AuthBloc.passwordResetConfirmationMessage;
      });
    } catch (e) {
      if (!mounted) return;
      if (e.toString().toLowerCase().contains('auth/user-not-found')) {
        setState(() {
          _loading = false;
          _error = null;
          _infoMessage = AuthBloc.passwordResetConfirmationMessage;
        });
        return;
      }
      setState(() {
        _loading = false;
        _error = AuthCard.formatAuthError(
          e.toString(),
          fallback: 'Could not send reset link.',
        );
      });
    }
  }

  Future<void> _handleGoogleSignIn() async {
    if (_loading) return;
    _setHoldAuthFlow(true);
    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
      _submittingViaBloc = false;
    });

    try {
      final result = await signInWithGoogleFirebase();
      if (!mounted) return;

      final status = result['status'] as String?;
      if (status == 'redirecting') {
        // Browser is navigating to Google OAuth via signInWithRedirect fallback.
        return;
      }

      final needsHandle = result['needsHandle'] == true || status == 'needs_handle';
      final existingUsername = (result['username'] as String?)?.trim();

      if (needsHandle) {
        final displayName = result['displayName'] as String?;
        final email = result['email'] as String?;
        final photoUrl = result['photoUrl'] as String?;
        final jsSuggested = (result['suggestedHandle'] as String?)?.trim();
        final suggested = (jsSuggested != null && jsSuggested.isNotEmpty)
            ? jsSuggested
            : AuthCard.suggestHandle(
                displayName: displayName,
                email: email,
              );

        setState(() {
          _loading = false;
          _error = null;
          _infoMessage = null;
          _pendingDisplayName = displayName;
          _pendingPhotoUrl = photoUrl;
          _handleInput = suggested;
          _mode = AuthCardMode.claimHandle;
        });
        component.onModeChanged?.call(AuthCardMode.claimHandle);
      } else {
        setState(() {
          _loading = false;
          _error = null;
        });
        _setHoldAuthFlow(false);
        component.onSuccess?.call(
          existingUsername != null && existingUsername.isNotEmpty
              ? existingUsername
              : null,
        );
      }
    } catch (e) {
      if (!mounted) return;
      _setHoldAuthFlow(false);
      setState(() {
        _loading = false;
        _error = AuthCard.formatAuthError(
          e.toString(),
          fallback: 'Google sign-in failed.',
        );
      });
    }
  }

  Future<void> _handleClaimHandle() async {
    if (_loading) return;
    final cleanHandle = AuthCard.normalizeHandle(_handleInput);
    final handleError = HandleValidator.validate(_handleInput);
    if (handleError != null) {
      setState(() {
        _error = handleError;
        _infoMessage = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
    });

    try {
      final claimed = await claimHandleWithFirebase(
        cleanHandle,
        displayName: _pendingDisplayName,
        photoUrl: _pendingPhotoUrl,
      );
      if (!mounted) return;
      final finalHandle = claimed.trim().isNotEmpty ? claimed.trim() : cleanHandle;
      setState(() {
        _loading = false;
        _error = null;
      });
      _setHoldAuthFlow(false);
      component.onSuccess?.call(finalHandle);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AuthCard.formatAuthError(
          e.toString(),
          fallback: 'Could not claim handle.',
        );
      });
    }
  }

  Future<void> _handleCancelClaimHandle() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _infoMessage = null;
    });
    try {
      if (component.authBloc != null) {
        component.authBloc!.add(LogoutRequested());
      } else {
        await logoutFromFirebase();
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _loading = false;
      _handleInput = '';
      _pendingDisplayName = null;
      _pendingPhotoUrl = null;
      _mode = AuthCardMode.login;
    });
    _setHoldAuthFlow(false);
    component.onModeChanged?.call(AuthCardMode.login);
  }

  void _onEnterKey(dynamic event, Future<void> Function() action) {
    if ((event as dynamic).key == 'Enter') {
      action();
    }
  }

  @override
  Component build(BuildContext context) {
    final isBlocLoading =
        _submittingViaBloc && component.authState?.status == AuthStatus.loading;
    final isBusy = _loading || isBlocLoading;

    final children = <Component>[
      if (component.showCloseButton && component.onClose != null)
        button(
          classes: 'close-btn',
          attributes: const {
            'type': 'button',
            'aria-label': 'Close',
            'style':
                'position: absolute; top: 10px; right: 14px; background: none; border: none; '
                'font-size: 22px; font-weight: bold; cursor: pointer; color: #555; '
                'line-height: 1; transition: color 0.15s; outline: none;',
          },
          events: {'click': (e) => component.onClose!()},
          [Component.text('×')],
        ),
      img(
        src: 'assets/logo200.gif',
        attributes: const {
          'style': 'width: 64px; height: auto; display: block; margin-bottom: 6px;',
        },
      ),
      div(
        attributes: const {
          'style':
              'font-size: 15px; font-weight: 500; color: #222; margin-bottom: 14px; '
              'font-family: inherit; letter-spacing: 0.5px;',
        },
        [Component.text('bqopd')],
      ),
      ...switch (_mode) {
        AuthCardMode.login => _buildLoginBody(isBusy),
        AuthCardMode.register => _buildRegisterBody(isBusy),
        AuthCardMode.forgotPassword => _buildForgotPasswordBody(isBusy),
        AuthCardMode.claimHandle => _buildClaimHandleBody(isBusy),
      },
      if (_infoMessage != null)
        p(
          attributes: const {
            'style':
                'color: #1b5e20; background: #e8f5e9; border: 1px solid #c8e6c9; '
                'border-radius: 6px; padding: 8px 10px; font-size: 11px; '
                'margin-top: 8px; text-align: center; width: 100%; box-sizing: border-box;',
          },
          [Component.text(_infoMessage!)],
        ),
      if (_error != null)
        p(
          classes: 'error-msg',
          attributes: const {
            'style':
                'color: #d9534f; font-size: 11px; font-weight: 600; '
                'margin-top: 8px; margin-bottom: 0; text-align: center;',
          },
          [Component.text(_error!)],
        ),
      _buildFooter(isBusy),
    ];

    if (!component.wrapInWhiteSticker) {
      return div(
        key: ValueKey('auth_card_inner_${_mode.name}'),
        attributes: const {
          'style':
              'position: relative; display: flex; flex-direction: column; '
              'justify-content: center; align-items: center; width: 100%; '
              'box-sizing: border-box;',
        },
        children,
      );
    }

    return div(
      key: ValueKey('auth_card_${_mode.name}'),
      classes: 'white-sticker',
      attributes: {
        'style': component.containerStyle ?? _defaultStickerStyle,
      },
      children,
    );
  }

  List<Component> _buildLoginBody(bool isBusy) {
    return [
      div(
        classes: 'flex-col w-full',
        attributes: const {
          'style': 'display: flex; flex-direction: column; width: 100%; gap: 8px;',
        },
        [
          input(
            attributes: {
              'type': 'email',
              'placeholder': 'email',
              'autocomplete': 'email',
              'value': _email,
              'style': _inputStyle,
            },
            events: {
              'input': (e) => _email = getInputValue(e),
              'keydown': (e) => _onEnterKey(e, _handleLogin),
            },
          ),
          input(
            attributes: {
              'type': 'password',
              'placeholder': 'password',
              'autocomplete': 'current-password',
              'value': _password,
              'style': _inputStyle,
            },
            events: {
              'input': (e) => _password = getInputValue(e),
              'keydown': (e) => _onEnterKey(e, _handleLogin),
            },
          ),
          div(
            attributes: const {
              'style': 'width: 100%; text-align: right; margin-top: -2px;',
            },
            [
              span(
                attributes: const {
                  'style':
                      'font-size: 11px; color: #555; text-decoration: underline; '
                      'cursor: pointer;',
                },
                events: {
                  'click': (e) {
                    if (!isBusy) _switchMode(AuthCardMode.forgotPassword);
                  },
                },
                [Component.text('forgot password?')],
              ),
            ],
          ),
          button(
            classes: 'btn-primary',
            attributes: {
              'type': 'button',
              if (isBusy) 'disabled': 'true',
              'style': _primaryBtnStyle,
            },
            events: {'click': (e) => _handleLogin()},
            [Component.text(isBusy ? 'loading...' : 'login')],
          ),
        ],
      ),
      _buildOrDivider(),
      _buildGoogleButton(isBusy),
    ];
  }

  List<Component> _buildRegisterBody(bool isBusy) {
    return [
      div(
        classes: 'flex-col w-full',
        attributes: const {
          'style': 'display: flex; flex-direction: column; width: 100%; gap: 8px;',
        },
        [
          input(
            attributes: {
              'type': 'text',
              'placeholder': 'username',
              'autocomplete': 'username',
              'value': _username,
              'style': _inputStyle,
            },
            events: {
              'input': (e) => _username = getInputValue(e),
              'keydown': (e) => _onEnterKey(e, _handleRegister),
            },
          ),
          input(
            attributes: {
              'type': 'email',
              'placeholder': 'email',
              'autocomplete': 'email',
              'value': _email,
              'style': _inputStyle,
            },
            events: {
              'input': (e) => _email = getInputValue(e),
              'keydown': (e) => _onEnterKey(e, _handleRegister),
            },
          ),
          input(
            attributes: {
              'type': 'password',
              'placeholder': 'password',
              'autocomplete': 'new-password',
              'value': _password,
              'style': _inputStyle,
            },
            events: {
              'input': (e) => _password = getInputValue(e),
              'keydown': (e) => _onEnterKey(e, _handleRegister),
            },
          ),
          button(
            classes: 'btn-primary',
            attributes: {
              'type': 'button',
              if (isBusy) 'disabled': 'true',
              'style': _primaryBtnStyle,
            },
            events: {'click': (e) => _handleRegister()},
            [Component.text(isBusy ? 'loading...' : 'register')],
          ),
        ],
      ),
      _buildOrDivider(),
      _buildGoogleButton(isBusy),
      _buildLegalAgreementNote(),
    ];
  }

  Component _buildLegalAgreementNote() {
    const linkStyle =
        'color: #374151; text-decoration: underline; font-weight: 600;';
    return p(
      attributes: const {
        'style':
            'margin: 10px 0 0 0; font-size: 10.5px; line-height: 1.45; '
            'color: #6b7280; text-align: center;',
      },
      [
        Component.text('By creating an account, you agree to our '),
        a([Component.text('Terms')], href: '/terms', attributes: const {'style': linkStyle, 'target': '_blank', 'rel': 'noopener noreferrer'}),
        Component.text(' and '),
        a([Component.text('Privacy Policy')], href: '/privacy', attributes: const {'style': linkStyle, 'target': '_blank', 'rel': 'noopener noreferrer'}),
        Component.text(' (must be 13+).'),
      ],
    );
  }

  List<Component> _buildForgotPasswordBody(bool isBusy) {
    return [
      p(
        attributes: const {
          'style':
              'font-size: 12px; color: #555; text-align: center; '
              'margin: 0 0 12px 0; line-height: 1.4;',
        },
        [Component.text('Enter your email address and we will send you a password reset link.')],
      ),
      div(
        classes: 'flex-col w-full',
        attributes: const {
          'style': 'display: flex; flex-direction: column; width: 100%; gap: 8px;',
        },
        [
          input(
            attributes: {
              'type': 'email',
              'placeholder': 'email',
              'autocomplete': 'email',
              'value': _email,
              'style': _inputStyle,
            },
            events: {
              'input': (e) => _email = getInputValue(e),
              'keydown': (e) => _onEnterKey(e, _handleForgotPassword),
            },
          ),
          button(
            classes: 'btn-primary',
            attributes: {
              'type': 'button',
              if (isBusy) 'disabled': 'true',
              'style': _primaryBtnStyle,
            },
            events: {'click': (e) => _handleForgotPassword()},
            [Component.text(isBusy ? 'sending...' : 'send reset link')],
          ),
        ],
      ),
    ];
  }

  List<Component> _buildClaimHandleBody(bool isBusy) {
    final preview = AuthCard.normalizeHandle(_handleInput);
    return [
      p(
        attributes: const {
          'style':
              'font-size: 12px; color: #444; text-align: center; '
              'margin: 0 0 10px 0; line-height: 1.4;',
        },
        [Component.text('Choose your @handle to finish creating your account.')],
      ),
      div(
        classes: 'flex-col w-full',
        attributes: const {
          'style': 'display: flex; flex-direction: column; width: 100%; gap: 8px;',
        },
        [
          input(
            attributes: {
              'type': 'text',
              'placeholder': 'handle (e.g. zine_maker)',
              'autocomplete': 'username',
              'value': _handleInput,
              'style': _inputStyle,
            },
            events: {
              'input': (e) => setState(() => _handleInput = getInputValue(e)),
              'keydown': (e) => _onEnterKey(e, _handleClaimHandle),
            },
          ),
          div(
            attributes: const {
              'style':
                  'font-size: 11px; color: #666; text-align: center; '
                  'min-height: 16px;',
            },
            [
              Component.text(
                preview.isNotEmpty
                    ? 'bqopd.com/@$preview'
                    : 'letters, numbers, hyphens, or underscores',
              ),
            ],
          ),
          button(
            classes: 'btn-primary',
            attributes: {
              'type': 'button',
              if (isBusy) 'disabled': 'true',
              'style': _primaryBtnStyle,
            },
            events: {'click': (e) => _handleClaimHandle()},
            [Component.text(isBusy ? 'claiming...' : 'claim handle')],
          ),
          _buildLegalAgreementNote(),
        ],
      ),
    ];
  }

  Component _buildOrDivider() {
    return div(
      attributes: const {
        'style':
            'display: flex; align-items: center; width: 100%; gap: 8px; '
            'margin: 10px 0;',
      },
      [
        div(
          attributes: const {
            'style': 'flex: 1; height: 1px; background-color: #e0e0e0;',
          },
          [],
        ),
        span(
          attributes: const {
            'style': 'font-size: 11px; color: #888; text-transform: lowercase;',
          },
          [Component.text('or')],
        ),
        div(
          attributes: const {
            'style': 'flex: 1; height: 1px; background-color: #e0e0e0;',
          },
          [],
        ),
      ],
    );
  }

  Component _buildGoogleButton(bool isBusy) {
    return button(
      classes: 'btn-google',
      attributes: {
        'type': 'button',
        if (isBusy) 'disabled': 'true',
        'style': _googleBtnStyle,
      },
      events: {'click': (e) => _handleGoogleSignIn()},
      [
        RawText(
          '<svg width="16" height="16" viewBox="0 0 24 24" aria-hidden="true">'
          '<path fill="#4285F4" d="M23.49 12.27c0-.79-.07-1.54-.2-2.27H12v4.3h6.44a5.5 5.5 0 0 1-2.39 3.61v3h3.87c2.26-2.08 3.57-5.15 3.57-8.64z"/>'
          '<path fill="#34A853" d="M12 24c3.24 0 5.95-1.07 7.93-2.91l-3.87-3c-1.07.72-2.45 1.15-4.06 1.15-3.12 0-5.77-2.11-6.72-4.94H1.28v3.09A12 12 0 0 0 12 24z"/>'
          '<path fill="#FBBC05" d="M5.28 14.3a7.2 7.2 0 0 1 0-4.6V6.61H1.28a12 12 0 0 0 0 10.78l4-3.09z"/>'
          '<path fill="#EA4335" d="M12 4.76c1.76 0 3.34.61 4.59 1.8l3.44-3.44C17.95 1.19 15.24 0 12 0A12 12 0 0 0 1.28 6.61l4 3.09c.95-2.83 3.6-4.94 6.72-4.94z"/>'
          '</svg>',
        ),
        span([Component.text('Continue with Google')]),
      ],
    );
  }

  Component _buildFooter(bool isBusy) {
    return div(
      attributes: const {
        'style': 'margin-top: 14px; font-size: 11px; color: #555; text-align: center;',
      },
      switch (_mode) {
        AuthCardMode.login => [
          Component.text('not cool yet? '),
          span(
            attributes: const {
              'style':
                  'text-decoration: underline; cursor: pointer; font-weight: bold; color: #000;',
            },
            events: {
              'click': (e) {
                if (!isBusy) _switchMode(AuthCardMode.register);
              },
            },
            [Component.text('register here.')],
          ),
        ],
        AuthCardMode.register => [
          Component.text('already cool? '),
          span(
            attributes: const {
              'style':
                  'text-decoration: underline; cursor: pointer; font-weight: bold; color: #000;',
            },
            events: {
              'click': (e) {
                if (!isBusy) _switchMode(AuthCardMode.login);
              },
            },
            [Component.text('login here.')],
          ),
        ],
        AuthCardMode.forgotPassword => [
          Component.text('remembered it? '),
          span(
            attributes: const {
              'style':
                  'text-decoration: underline; cursor: pointer; font-weight: bold; color: #000;',
            },
            events: {
              'click': (e) {
                if (!isBusy) _switchMode(AuthCardMode.login);
              },
            },
            [Component.text('back to login.')],
          ),
        ],
        AuthCardMode.claimHandle => [
          span(
            attributes: const {
              'style':
                  'text-decoration: underline; cursor: pointer; font-weight: bold; color: #555;',
            },
            events: {
              'click': (e) {
                if (!isBusy) _handleCancelClaimHandle();
              },
            },
            [Component.text('use a different account')],
          ),
        ],
      },
    );
  }
}
