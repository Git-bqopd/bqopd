import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import '../../utils/web_utils.dart';

/// Reusable inline prompt shown when an unverified email/password user attempts
/// a public or cost-bearing action (commenting, reporting, hashtag voting,
/// publishing live works, or invoking server compilers).
class EmailVerificationNotice extends StatefulComponent {
  final String actionLabel;
  final VoidCallback? onVerified;
  final VoidCallback? onDismiss;

  const EmailVerificationNotice({
    required this.actionLabel,
    this.onVerified,
    this.onDismiss,
    super.key,
  });

  @override
  State<EmailVerificationNotice> createState() =>
      _EmailVerificationNoticeState();
}

class _EmailVerificationNoticeState extends State<EmailVerificationNotice> {
  bool _sending = false;
  bool _checking = false;
  String? _feedback;
  bool _feedbackIsError = false;
  void Function()? _emailVerifiedDisposer;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _emailVerifiedDisposer = listenEmailVerifiedEvent(() {
        if (!mounted) return;
        setState(() {
          _feedback = 'Email verified!';
          _feedbackIsError = false;
        });
        component.onVerified?.call();
      });
    }
  }

  @override
  void dispose() {
    _emailVerifiedDisposer?.call();
    super.dispose();
  }

  Future<void> _resend() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _feedback = null;
      _feedbackIsError = false;
    });
    try {
      final result = await sendEmailVerificationFirebase();
      if (!mounted) return;
      if (result == 'already_verified') {
        setState(() {
          _sending = false;
          _feedback = 'Your email is already verified!';
          _feedbackIsError = false;
        });
        component.onVerified?.call();
      } else {
        setState(() {
          _sending = false;
          _feedback =
              'Verification email sent — check your inbox (and spam), then click refresh.';
          _feedbackIsError = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      final lower = e.toString().toLowerCase();
      setState(() {
        _sending = false;
        _feedbackIsError = true;
        _feedback = lower.contains('too-many-requests')
            ? 'Verification email was sent recently. Please wait a minute before trying again.'
            : 'Could not send verification email right now.';
      });
    }
  }

  Future<void> _refresh() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _feedback = null;
      _feedbackIsError = false;
    });
    try {
      final verified = await reloadAndCheckEmailVerified();
      if (!mounted) return;
      if (verified) {
        setState(() {
          _checking = false;
          _feedback = 'Email verified!';
          _feedbackIsError = false;
        });
        component.onVerified?.call();
      } else {
        setState(() {
          _checking = false;
          _feedback =
              'Still unverified — open the link in your verification email, then click refresh.';
          _feedbackIsError = true;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _feedback = 'Could not refresh verification status.';
        _feedbackIsError = true;
      });
    }
  }

  @override
  Component build(BuildContext context) {
    final email = getCurrentUserEmail();
    return div(
      attributes: const {
        'style':
            'width: 100%; box-sizing: border-box; padding: 10px 12px; margin: 8px 0; '
            'border-radius: 8px; border: 1px solid #f59e0b; background: #fffbeb; '
            'display: flex; flex-direction: column; gap: 8px; text-align: left;'
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; align-items: flex-start; justify-content: space-between; gap: 8px;'
          },
          [
            p(
              [
                Component.text(
                  email != null && email.isNotEmpty
                      ? 'Verify your email ($email) to ${component.actionLabel}.'
                      : 'Verify your email address to ${component.actionLabel}.',
                ),
              ],
              attributes: const {
                'style':
                    'margin: 0; font-size: 12px; font-weight: 600; color: #92400e; line-height: 1.4;'
              },
            ),
            if (component.onDismiss != null)
              button(
                [Component.text('✕')],
                attributes: const {
                  'type': 'button',
                  'aria-label': 'Dismiss',
                  'style':
                      'border: none; background: transparent; color: #92400e; cursor: pointer; font-size: 12px; font-weight: bold; padding: 0 2px;'
                },
                events: {'click': (_) => component.onDismiss?.call()},
              ),
          ],
        ),
        div(
          attributes: const {
            'style': 'display: flex; flex-wrap: wrap; align-items: center; gap: 8px;'
          },
          [
            button(
              [
                Component.text(
                    _sending ? 'sending...' : 'resend verification email'),
              ],
              attributes: {
                'type': 'button',
                if (_sending) 'disabled': 'true',
                'style':
                    'padding: 6px 12px; font-size: 11px; font-weight: 700; border-radius: 999px; '
                    'border: none; background: #6750A4; color: white; cursor: pointer;'
              },
              events: {'click': (_) => _resend()},
            ),
            button(
              [
                Component.text(_checking ? 'checking...' : 'refresh status'),
              ],
              attributes: {
                'type': 'button',
                if (_checking) 'disabled': 'true',
                'style':
                    'padding: 6px 10px; font-size: 11px; font-weight: 600; border-radius: 999px; '
                    'border: 1px solid #d97706; background: white; color: #92400e; cursor: pointer;'
              },
              events: {'click': (_) => _refresh()},
            ),
          ],
        ),
        if (_feedback != null)
          p(
            [Component.text(_feedback!)],
            attributes: {
              'style':
                  'margin: 0; font-size: 11px; font-weight: 600; color: ${_feedbackIsError ? "#b45309" : "#15803d"};'
            },
          ),
      ],
    );
  }
}
