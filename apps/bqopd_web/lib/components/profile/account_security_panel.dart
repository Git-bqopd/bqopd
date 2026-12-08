import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_router/jaspr_router.dart';

import '../../utils/web_utils.dart';
import '../auth/auth_card.dart';

/// Self-service Account Security & Account Deletion panel.
///
/// Supports:
/// - Changing password (with inline current-password re-authentication) for
///   email/password accounts.
/// - Permanently deleting the user's account via the `delete_my_account`
///   Cloud Function after explicit confirmation and fresh re-authentication.
class AccountSecurityPanel extends StatefulComponent {
  const AccountSecurityPanel({super.key});

  @override
  State<AccountSecurityPanel> createState() => _AccountSecurityPanelState();
}

class _AccountSecurityPanelState extends State<AccountSecurityPanel> {
  // Change password state
  String _currentPassword = '';
  String _newPassword = '';
  String _confirmPassword = '';
  int _pwFormResetVersion = 0;
  bool _changingPassword = false;
  String? _pwFeedback;
  bool _pwIsError = false;

  // Delete account modal state
  bool _showDeleteModal = false;
  String _deletePassword = '';
  String _deleteConfirmText = '';
  bool _deletingAccount = false;
  String? _deleteError;
  void Function()? _escapeDisposer;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _escapeDisposer = listenEscapeKey(() {
        if (_showDeleteModal && !_deletingAccount && mounted) {
          _closeDeleteModal();
        }
      });
    }
  }

  @override
  void dispose() {
    _escapeDisposer?.call();
    super.dispose();
  }

  List<String> get _providerIds =>
      kIsWeb ? getCurrentUserProviderIds() : const [];

  bool get _hasPasswordProvider => _providerIds.contains('password');
  bool get _hasGoogleProvider => _providerIds.contains('google.com');

  static const String _inputStyle =
      'width: 100%; padding: 9px 12px; border: 1px solid #d1d5db; border-radius: 8px; '
      'font-size: 13px; box-sizing: border-box; margin: 0; background: white;';

  Future<void> _handleChangePassword() async {
    if (_changingPassword) return;
    if (_currentPassword.isEmpty ||
        _newPassword.isEmpty ||
        _confirmPassword.isEmpty) {
      setState(() {
        _pwFeedback = 'Please fill in all password fields.';
        _pwIsError = true;
      });
      return;
    }
    if (_newPassword.length < 6) {
      setState(() {
        _pwFeedback = 'New password must be at least 6 characters.';
        _pwIsError = true;
      });
      return;
    }
    if (_newPassword != _confirmPassword) {
      setState(() {
        _pwFeedback = 'New password and confirmation do not match.';
        _pwIsError = true;
      });
      return;
    }

    setState(() {
      _changingPassword = true;
      _pwFeedback = null;
      _pwIsError = false;
    });

    try {
      await changePasswordWithFirebase(_currentPassword, _newPassword);
      if (!mounted) return;
      setState(() {
        _changingPassword = false;
        _currentPassword = '';
        _newPassword = '';
        _confirmPassword = '';
        _pwFormResetVersion++;
        _pwFeedback = 'Password updated successfully.';
        _pwIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      final lower = e.toString().toLowerCase();
      final msg = (lower.contains('wrong-password') ||
              lower.contains('invalid-credential'))
          ? 'Current password is incorrect.'
          : AuthCard.formatAuthError(
              e.toString(),
              fallback: 'Could not update password.',
            );
      setState(() {
        _changingPassword = false;
        _pwFeedback = msg;
        _pwIsError = true;
      });
    }
  }

  void _openDeleteModal() {
    setState(() {
      _showDeleteModal = true;
      _deletePassword = '';
      _deleteConfirmText = '';
      _deletingAccount = false;
      _deleteError = null;
    });
  }

  void _closeDeleteModal() {
    if (_deletingAccount) return;
    setState(() {
      _showDeleteModal = false;
      _deletePassword = '';
      _deleteConfirmText = '';
      _deleteError = null;
    });
  }

  Future<void> _confirmDeleteAccount() async {
    if (_deletingAccount) return;

    if (_deleteConfirmText.trim().toUpperCase() != 'DELETE') {
      setState(() {
        _deleteError = 'Type DELETE to confirm permanent account deletion.';
      });
      return;
    }
    if (_hasPasswordProvider && _deletePassword.isEmpty) {
      setState(() {
        _deleteError = 'Enter your current password to re-authenticate.';
      });
      return;
    }

    setState(() {
      _deletingAccount = true;
      _deleteError = null;
    });

    try {
      if (_hasPasswordProvider) {
        await reauthenticateWithPasswordFirebase(_deletePassword);
      } else if (_hasGoogleProvider) {
        await reauthenticateWithGoogleFirebase();
      }
      await deleteMyAccountWithFirebase();
      if (!mounted) return;
      setState(() {
        _deletingAccount = false;
        _showDeleteModal = false;
      });
      Router.of(context).replace('/');
    } catch (e) {
      if (!mounted) return;
      final lower = e.toString().toLowerCase();
      final msg = (lower.contains('wrong-password') ||
              lower.contains('invalid-credential'))
          ? 'Current password is incorrect.'
          : AuthCard.formatAuthError(
              e.toString(),
              fallback: 'Could not delete account. Please sign in again and retry.',
            );
      setState(() {
        _deletingAccount = false;
        _deleteError = msg;
      });
    }
  }

  @override
  Component build(BuildContext context) {
    final String email = kIsWeb ? (getCurrentUserEmail() ?? '') : '';

    return div(
      classes: 'bg-white rounded-lg p-6 shadow-sm flex-col gap-6',
      attributes: const {
        'style':
            'display: flex; flex-direction: column; gap: 24px; padding: 24px; background: white; border-radius: 8px; box-sizing: border-box; width: 100%;'
      },
      [
        // --- SECTION 1: PASSWORD & SIGN-IN ---
        div(
          attributes: const {
            'style':
                'display: flex; flex-direction: column; gap: 12px; width: 100%; box-sizing: border-box;'
          },
          [
            h3(
              [Component.text('ACCOUNT SECURITY')],
              classes: 'text-xs font-bold text-gray uppercase tracking-wider m-0',
              attributes: const {'style': 'margin: 0; font-size: 11px;'},
            ),
            if (email.isNotEmpty)
              p(
                [Component.text('Signed in as $email')],
                attributes: const {
                  'style': 'margin: 0; font-size: 12px; color: #4b5563;'
                },
              ),
            if (_hasPasswordProvider) ...[
              div(
                attributes: const {
                  'style':
                      'display: flex; flex-direction: column; gap: 10px; max-width: 420px; width: 100%;'
                },
                [
                  div([
                    span(
                      [Component.text('Current Password')],
                      classes: 'text-xs font-bold text-gray-600 block mb-1',
                    ),
                    input(
                      key: ValueKey('sec-curr-pw-$_pwFormResetVersion'),
                      attributes: {
                        'type': 'password',
                        'placeholder': 'Current password',
                        'value': _currentPassword,
                        'autocomplete': 'current-password',
                        'style': _inputStyle,
                      },
                      events: {
                        'input': (e) =>
                            setState(() => _currentPassword = getInputValue(e)),
                      },
                    ),
                  ]),
                  div([
                    span(
                      [Component.text('New Password (min. 6 characters)')],
                      classes: 'text-xs font-bold text-gray-600 block mb-1',
                    ),
                    input(
                      key: ValueKey('sec-new-pw-$_pwFormResetVersion'),
                      attributes: {
                        'type': 'password',
                        'placeholder': 'New password',
                        'value': _newPassword,
                        'autocomplete': 'new-password',
                        'style': _inputStyle,
                      },
                      events: {
                        'input': (e) =>
                            setState(() => _newPassword = getInputValue(e)),
                      },
                    ),
                  ]),
                  div([
                    span(
                      [Component.text('Confirm New Password')],
                      classes: 'text-xs font-bold text-gray-600 block mb-1',
                    ),
                    input(
                      key: ValueKey('sec-conf-pw-$_pwFormResetVersion'),
                      attributes: {
                        'type': 'password',
                        'placeholder': 'Confirm new password',
                        'value': _confirmPassword,
                        'autocomplete': 'new-password',
                        'style': _inputStyle,
                      },
                      events: {
                        'input': (e) =>
                            setState(() => _confirmPassword = getInputValue(e)),
                      },
                    ),
                  ]),
                  if (_pwFeedback != null)
                    p(
                      [Component.text(_pwFeedback!)],
                      attributes: {
                        'style':
                            'margin: 0; font-size: 12px; font-weight: 600; color: ${_pwIsError ? "#dc2626" : "#16a34a"};'
                      },
                    ),
                  button(
                    [
                      Component.text(
                        _changingPassword ? 'updating password...' : 'update password',
                      )
                    ],
                    attributes: {
                      'type': 'button',
                      if (_changingPassword) 'disabled': 'true',
                      'style':
                          'height: 36px; width: 170px; border-radius: 18px; border: none; background-color: #6750A4; color: white; font-size: 12px; font-weight: bold; cursor: pointer;',
                    },
                    events: {'click': (_) => _handleChangePassword()},
                  ),
                ],
              ),
            ] else ...[
              p(
                [
                  Component.text(
                    'You sign in with Google. Password management is handled through your Google account.',
                  )
                ],
                attributes: const {
                  'style':
                      'margin: 0; font-size: 12px; color: #6b7280; background: #f9fafb; padding: 10px 12px; border-radius: 8px; border: 1px solid #e5e7eb;'
                },
              ),
            ],
          ],
        ),

        div([], attributes: const {'style': 'height: 1px; background: #eee;'}),

        // --- SECTION 2: DANGER ZONE (DELETE ACCOUNT) ---
        div(
          attributes: const {
            'style':
                'border: 1px solid #fecaca; background: #fef2f2; border-radius: 8px; padding: 16px; display: flex; flex-direction: column; gap: 10px;'
          },
          [
            h3(
              [Component.text('DELETE ACCOUNT')],
              attributes: const {
                'style':
                    'margin: 0; font-size: 11px; font-weight: 700; color: #991b1b; letter-spacing: 0.05em;'
              },
            ),
            p(
              [
                Component.text(
                  'Permanently deletes your login account, email, private mailing address, profile, @handle, follow connections, draft folios, and unshared uploads. Pages already published in live community folios stay intact with your personal attribution removed.',
                )
              ],
              attributes: const {
                'style':
                    'margin: 0; font-size: 12px; line-height: 1.5; color: #7f1d1d;'
              },
            ),
            div([
              button(
                [Component.text('delete my account')],
                attributes: const {
                  'type': 'button',
                  'style':
                      'padding: 8px 16px; font-size: 12px; font-weight: bold; border-radius: 18px; border: none; background-color: #dc2626; color: white; cursor: pointer;',
                },
                events: {'click': (_) => _openDeleteModal()},
              ),
            ]),
          ],
        ),

        if (_showDeleteModal) _buildDeleteConfirmModal(),
      ],
    );
  }

  Component _buildDeleteConfirmModal() {
    return div(
      classes: 'global-modal-overlay',
      attributes: const {
        'style':
            'position: fixed; top: 0; left: 0; right: 0; bottom: 0; padding: 12px; box-sizing: border-box; background: rgba(0, 0, 0, 0.65); z-index: 10000; display: flex; align-items: center; justify-content: center; backdrop-filter: blur(4px);'
      },
      [
        div(
          classes: 'white-sticker shadow-lg global-modal-dialog',
          attributes: const {
            'role': 'dialog',
            'aria-modal': 'true',
            'aria-label': 'Delete Your Account Forever?',
            'style':
                'width: 100%; max-width: min(440px, calc(100vw - 24px)); max-height: 92vh; overflow-y: auto; height: auto; background: white; border-radius: 12px; padding: 24px; box-sizing: border-box; display: flex; flex-direction: column; gap: 12px; align-items: stretch; justify-content: flex-start;'
          },
          [
            h3(
              [Component.text('Delete Your Account Forever?')],
              attributes: const {
                'style': 'margin: 0; font-size: 16px; font-weight: bold; color: #991b1b;'
              },
            ),
            p(
              [
                Component.text(
                  'This action cannot be undone. Deleted: your Firebase Auth account, email, mailing address, profile, @handle, drafts, and unshared uploads. Preserved (anonymized as "Deleted User"): pages already published in live community folios.',
                )
              ],
              attributes: const {
                'style': 'margin: 0; font-size: 12px; line-height: 1.5; color: #4b5563;'
              },
            ),
            if (_hasPasswordProvider)
              div([
                span(
                  [Component.text('Re-enter Current Password')],
                  classes: 'text-xs font-bold text-gray-600 block mb-1',
                ),
                input(
                  attributes: {
                    'type': 'password',
                    'placeholder': 'Current password',
                    'value': _deletePassword,
                    'autocomplete': 'current-password',
                    'style': _inputStyle,
                  },
                  events: {
                    'input': (e) =>
                        setState(() => _deletePassword = getInputValue(e)),
                  },
                ),
              ])
            else if (_hasGoogleProvider)
              p(
                [
                  Component.text(
                    'When you confirm, a Google sign-in popup will ask you to verify your identity.',
                  )
                ],
                attributes: const {
                  'style':
                      'margin: 0; font-size: 11px; color: #4b5563; background: #f3f4f6; padding: 8px 10px; border-radius: 6px;'
                },
              ),
            div([
              span(
                [Component.text('Type DELETE to confirm')],
                classes: 'text-xs font-bold text-gray-600 block mb-1',
              ),
              input(
                attributes: {
                  'type': 'text',
                  'placeholder': 'DELETE',
                  'value': _deleteConfirmText,
                  'style': _inputStyle,
                },
                events: {
                  'input': (e) =>
                      setState(() => _deleteConfirmText = getInputValue(e)),
                },
              ),
            ]),
            if (_deleteError != null)
              p(
                [Component.text(_deleteError!)],
                attributes: const {
                  'style': 'margin: 0; font-size: 12px; font-weight: 600; color: #dc2626;'
                },
              ),
            div(
              attributes: const {
                'style': 'display: flex; justify-content: flex-end; gap: 10px; margin-top: 6px;'
              },
              [
                button(
                  [Component.text('cancel')],
                  classes: 'profile-btn',
                  attributes: {
                    'type': 'button',
                    if (_deletingAccount) 'disabled': 'true',
                    'style':
                        'padding: 8px 16px; font-size: 12px; font-weight: bold; border: 1px solid #ccc; background: white; color: #374151; border-radius: 6px; cursor: pointer;',
                  },
                  events: {'click': (_) => _closeDeleteModal()},
                ),
                button(
                  [
                    Component.text(
                      _deletingAccount ? 'deleting...' : 'permanently delete',
                    )
                  ],
                  attributes: {
                    'type': 'button',
                    if (_deletingAccount) 'disabled': 'true',
                    'style':
                        'padding: 8px 18px; font-size: 12px; font-weight: bold; border: none; border-radius: 6px; cursor: pointer; color: white; background-color: #dc2626;',
                  },
                  events: {'click': (_) => _confirmDeleteAccount()},
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
