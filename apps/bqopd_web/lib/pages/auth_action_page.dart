import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import '../components/legal_footer_links.dart';
import '../utils/server_response.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/web_utils.dart';

enum _AuthActionStatus {
  loading,
  verifySuccess,
  resetForm,
  resetSuccess,
  recoverSuccess,
  error,
}

/// Branded in-app handler for Firebase Auth email action URLs (`/auth/action`).
/// Supports `verifyEmail`, `resetPassword`, and `recoverEmail` modes using
/// the `mode` and `oobCode` query parameters.
class AuthActionPage extends StatefulComponent {
  final String? mode;
  final String? oobCode;
  final String? continueUrl;

  const AuthActionPage({
    super.key,
    this.mode,
    this.oobCode,
    this.continueUrl,
  });

  /// Formats Firebase Auth action error codes into friendly user-facing copy.
  static String formatActionError(Object err) {
    final raw = err.toString().trim();
    final lower = raw.toLowerCase();
    if (lower.contains('expired-action-code')) {
      return 'This link has expired. Please request a new email and try again.';
    }
    if (lower.contains('invalid-action-code')) {
      return 'This link is invalid or has already been used. Please request a new email.';
    }
    if (lower.contains('user-disabled')) {
      return 'This account has been disabled. Please contact support@bqopd.com.';
    }
    if (lower.contains('user-not-found')) {
      return 'No account matches this link.';
    }
    if (lower.contains('weak-password')) {
      return 'Please choose a stronger password (at least 6 characters).';
    }
    if (lower.contains('network-request-failed')) {
      return 'Network error. Please check your connection and try again.';
    }
    return raw
        .replaceFirst(RegExp(r'^Exception:\s*'), '')
        .replaceFirst(RegExp(r'^Firebase:\s*'), '')
        .trim();
  }

  /// Validates that [continueUrl] is a safe same-origin path or bqopd.com URL.
  static String? safeContinueHref(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('/') && !trimmed.startsWith('//')) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.scheme == 'https' &&
        (uri.host == 'bqopd.com' || uri.host == 'www.bqopd.com')) {
      return uri.toString();
    }
    return null;
  }

  @override
  State<AuthActionPage> createState() => _AuthActionPageState();
}

class _AuthActionPageState extends State<AuthActionPage> {
  _AuthActionStatus _status = _AuthActionStatus.loading;
  String _message = '';
  String _targetEmail = '';
  String _newPassword = '';
  String _confirmPassword = '';
  String? _formError;
  bool _submitting = false;
  bool _started = false;

  static const String _inputStyle =
      'width: 100%; padding: 10px 12px; border: 1px solid #d1d5db; '
      'border-radius: 6px; font-size: 13px; box-sizing: border-box; '
      'background: #ffffff; color: #111827;';

  static const String _primaryBtnStyle =
      'width: 100%; padding: 10px 18px; border-radius: 999px; border: none; '
      'background: #111827; color: #ffffff; font-size: 13px; '
      'font-weight: 700; cursor: pointer; text-decoration: none; '
      'display: inline-flex; align-items: center; justify-content: center; '
      'box-sizing: border-box;';

  static const String _secondaryBtnStyle =
      'padding: 9px 18px; border-radius: 999px; border: 1px solid #d1d5db; '
      'background: #ffffff; color: #111827; font-size: 12px; '
      'font-weight: 600; cursor: pointer; text-decoration: none; '
      'display: inline-flex; align-items: center; justify-content: center; '
      'box-sizing: border-box;';

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      Future.microtask(_runInitialAction);
    }
  }

  Future<void> _runInitialAction() async {
    if (_started || !mounted) return;
    _started = true;

    final mode = (component.mode ?? '').trim();
    final oobCode = (component.oobCode ?? '').trim();

    if (mode.isEmpty || oobCode.isEmpty) {
      setState(() {
        _status = _AuthActionStatus.error;
        _message = 'This link is missing required verification details.';
      });
      return;
    }

    try {
      switch (mode) {
        case 'verifyEmail':
          await applyEmailActionCodeFirebase(oobCode);
          if (!mounted) return;
          setState(() {
            _status = _AuthActionStatus.verifySuccess;
            _message = 'Your email address has been verified.';
          });
          break;
        case 'resetPassword':
          final email = await verifyPasswordResetCodeFirebase(oobCode);
          if (!mounted) return;
          setState(() {
            _targetEmail = email.trim();
            _status = _AuthActionStatus.resetForm;
          });
          break;
        case 'recoverEmail':
          final restored = await checkAndApplyRecoverEmailFirebase(oobCode);
          if (!mounted) return;
          setState(() {
            _targetEmail = restored.trim();
            _status = _AuthActionStatus.recoverSuccess;
            _message = _targetEmail.isNotEmpty
                ? 'Your account email has been restored to $_targetEmail.'
                : 'Your account email has been restored.';
          });
          break;
        default:
          setState(() {
            _status = _AuthActionStatus.error;
            _message = 'Unsupported account action link.';
          });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = _AuthActionStatus.error;
        _message = AuthActionPage.formatActionError(e);
      });
    }
  }

  Future<void> _submitPasswordReset() async {
    if (_submitting) return;
    final oobCode = (component.oobCode ?? '').trim();
    if (_newPassword.length < 6) {
      setState(() => _formError = 'Password must be at least 6 characters.');
      return;
    }
    if (_newPassword != _confirmPassword) {
      setState(() => _formError = 'Passwords do not match.');
      return;
    }

    setState(() {
      _submitting = true;
      _formError = null;
    });

    try {
      await confirmPasswordResetFirebase(oobCode, _newPassword);
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _status = _AuthActionStatus.resetSuccess;
        _message = 'Your password has been updated. You can sign in now.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _formError = AuthActionPage.formatActionError(e);
      });
    }
  }

  void _onEnterKey(dynamic event, Future<void> Function() action) {
    if (getEventKey(event) == 'Enter') {
      action();
    }
  }

  Component _buildDocumentHead() {
    return Document.head(
      title: 'Account Action — bqopd',
      meta: const {
        'robots': 'noindex, nofollow',
        'referrer': 'no-referrer',
      },
    );
  }

  List<Component> _buildBodyContent() {
    final safeContinue = AuthActionPage.safeContinueHref(component.continueUrl);

    return switch (_status) {
      _AuthActionStatus.loading => [
          h1(
            [Component.text('Checking link...')],
            attributes: const {
              'style':
                  "margin: 6px 0 8px 0; font-family: 'Anton', sans-serif; "
                  'font-size: 28px; color: #111827;',
            },
          ),
          p(
            [Component.text('One moment while we process your request.')],
            attributes: const {
              'style': 'margin: 0; font-size: 13px; color: #4b5563; line-height: 1.5;',
            },
          ),
        ],
      _AuthActionStatus.verifySuccess => [
          h1(
            [Component.text('Email Verified')],
            attributes: const {
              'style':
                  "margin: 6px 0 8px 0; font-family: 'Anton', sans-serif; "
                  'font-size: 30px; color: #111827;',
            },
          ),
          p(
            [Component.text(_message)],
            attributes: const {
              'style': 'margin: 0 0 18px 0; font-size: 14px; color: #374151; line-height: 1.55;',
            },
          ),
          div(
            attributes: const {
              'style': 'display: flex; flex-wrap: wrap; gap: 10px; justify-content: center; width: 100%;',
            },
            [
              a(
                [Component.text(safeContinue != null ? 'Continue' : 'Open bqopd')],
                href: safeContinue ?? '/',
                attributes: const {'style': _primaryBtnStyle},
              ),
              if (safeContinue == null)
                a(
                  [Component.text('Edit Profile')],
                  href: '/edit-info',
                  attributes: const {'style': _secondaryBtnStyle},
                ),
            ],
          ),
        ],
      _AuthActionStatus.resetForm => [
          h1(
            [Component.text('Reset Password')],
            attributes: const {
              'style':
                  "margin: 6px 0 6px 0; font-family: 'Anton', sans-serif; "
                  'font-size: 30px; color: #111827;',
            },
          ),
          if (_targetEmail.isNotEmpty)
            p(
              [
                Component.text('Choose a new password for '),
                strong([Component.text(_targetEmail)]),
                Component.text('.'),
              ],
              attributes: const {
                'style': 'margin: 0 0 16px 0; font-size: 13px; color: #4b5563; line-height: 1.5;',
              },
            )
          else
            p(
              [Component.text('Choose a new password for your account.')],
              attributes: const {
                'style': 'margin: 0 0 16px 0; font-size: 13px; color: #4b5563; line-height: 1.5;',
              },
            ),
          div(
            attributes: const {
              'style': 'display: flex; flex-direction: column; gap: 10px; width: 100%; text-align: left;',
            },
            [
              input(
                attributes: {
                  'type': 'password',
                  'placeholder': 'New password (min 6 characters)',
                  'autocomplete': 'new-password',
                  'value': _newPassword,
                  'style': _inputStyle,
                },
                events: {
                  'input': (e) => _newPassword = getInputValue(e),
                  'keydown': (e) => _onEnterKey(e, _submitPasswordReset),
                },
              ),
              input(
                attributes: {
                  'type': 'password',
                  'placeholder': 'Confirm new password',
                  'autocomplete': 'new-password',
                  'value': _confirmPassword,
                  'style': _inputStyle,
                },
                events: {
                  'input': (e) => _confirmPassword = getInputValue(e),
                  'keydown': (e) => _onEnterKey(e, _submitPasswordReset),
                },
              ),
              if (_formError != null && _formError!.isNotEmpty)
                div(
                  attributes: const {
                    'role': 'alert',
                    'style':
                        'padding: 8px 10px; border-radius: 6px; '
                        'background: #fef2f2; border: 1px solid #fecaca; '
                        'color: #b91c1c; font-size: 12px; line-height: 1.4;',
                  },
                  [Component.text(_formError!)],
                ),
              button(
                attributes: {
                  'type': 'button',
                  if (_submitting) 'disabled': 'true',
                  'style': _primaryBtnStyle,
                },
                events: {'click': (e) => _submitPasswordReset()},
                [Component.text(_submitting ? 'Updating...' : 'Save New Password')],
              ),
            ],
          ),
        ],
      _AuthActionStatus.resetSuccess => [
          h1(
            [Component.text('Password Updated')],
            attributes: const {
              'style':
                  "margin: 6px 0 8px 0; font-family: 'Anton', sans-serif; "
                  'font-size: 30px; color: #111827;',
            },
          ),
          p(
            [Component.text(_message)],
            attributes: const {
              'style': 'margin: 0 0 18px 0; font-size: 14px; color: #374151; line-height: 1.55;',
            },
          ),
          a(
            [Component.text('Go to Login')],
            href: '/login',
            attributes: const {'style': _primaryBtnStyle},
          ),
        ],
      _AuthActionStatus.recoverSuccess => [
          h1(
            [Component.text('Email Restored')],
            attributes: const {
              'style':
                  "margin: 6px 0 8px 0; font-family: 'Anton', sans-serif; "
                  'font-size: 30px; color: #111827;',
            },
          ),
          p(
            [
              Component.text(
                '$_message If you did not request that email change, please '
                'reset your password right away.',
              ),
            ],
            attributes: const {
              'style': 'margin: 0 0 18px 0; font-size: 14px; color: #374151; line-height: 1.55;',
            },
          ),
          a(
            [Component.text('Go to Login')],
            href: '/login',
            attributes: const {'style': _primaryBtnStyle},
          ),
        ],
      _AuthActionStatus.error => [
          h1(
            [Component.text('Link Problem')],
            attributes: const {
              'style':
                  "margin: 6px 0 8px 0; font-family: 'Anton', sans-serif; "
                  'font-size: 30px; color: #111827;',
            },
          ),
          p(
            [Component.text(_message)],
            attributes: const {
              'style': 'margin: 0 0 18px 0; font-size: 14px; color: #374151; line-height: 1.55;',
            },
          ),
          div(
            attributes: const {
              'style': 'display: flex; flex-wrap: wrap; gap: 10px; justify-content: center; width: 100%;',
            },
            [
              a(
                [Component.text('Go to Login')],
                href: '/login',
                attributes: const {'style': _primaryBtnStyle},
              ),
              a(
                [Component.text('Back Home')],
                href: '/',
                attributes: const {'style': _secondaryBtnStyle},
              ),
            ],
          ),
        ],
    };
  }

  @override
  Component build(BuildContext context) {
    if (!kIsWeb) {
      setServerHeader(context, 'Cache-Control', 'no-store');
      setServerHeader(context, 'Referrer-Policy', 'no-referrer');
    }

    return div(
      classes: 'auth-action-page-root',
      attributes: const {
        'style':
            'min-height: 100vh; width: 100%; background-color: #e5e5e5; '
            'padding: 28px 16px 40px 16px; box-sizing: border-box; '
            'display: flex; flex-direction: column; align-items: center; '
            'justify-content: center;',
      },
      [
        _buildDocumentHead(),
        div(
          classes: 'manila-envelope-flexible',
          attributes: const {
            'style':
                'width: 100%; max-width: 440px; background-color: #F1B255; '
                'border-radius: 12px; padding: 18px; box-sizing: border-box; '
                'box-shadow: 0 4px 18px rgba(0, 0, 0, 0.12);',
          },
          [
            div(
              classes: 'white-sticker-flexible',
              attributes: const {
                'style':
                    'background: #ffffff; border-radius: 8px; '
                    'padding: 28px 24px; box-sizing: border-box; '
                    'text-align: center; display: flex; flex-direction: column; '
                    'align-items: center;',
              },
              [
                a(
                  [
                    img(
                      src: '/assets/logo200.gif',
                      alt: 'bqopd',
                      attributes: const {
                        'style': 'width: 56px; height: 56px; object-fit: contain; display: block;',
                      },
                    ),
                  ],
                  href: '/',
                ),
                ..._buildBodyContent(),
              ],
            ),
          ],
        ),
        const LegalFooterLinks(marginTop: '14px', includeHome: true),
      ],
    );
  }
}
