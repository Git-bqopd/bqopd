import 'dart:convert';
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../../utils/web_firebase_interop.dart';
import '../../utils/web_utils.dart';
import '../auth/email_verification_notice.dart';

/// Lightweight moderation report modal for comments, images/pages, and profiles.
/// Writes directly to `reports/{reportId}` (guarded by `firestore.rules`).
class ReportModal extends StatefulComponent {
  final String targetType; // 'comment' | 'image' | 'profile' | 'fanzine'
  final String targetId;
  final String targetLabel;
  final String? targetOwnerUid;
  final VoidCallback onClose;

  const ReportModal({
    required this.targetType,
    required this.targetId,
    required this.targetLabel,
    this.targetOwnerUid,
    required this.onClose,
    super.key,
  });

  @override
  State<ReportModal> createState() => _ReportModalState();
}

class _ReportModalState extends State<ReportModal> {
  static const List<String> _reasons = [
    'Spam or misleading',
    'Harassment or hate speech',
    'Copyright / DMCA violation',
    'Unsafe or non-consensual content',
    'Other',
  ];

  String _selectedReason = _reasons.first;
  String _details = '';
  bool _submitting = false;
  bool _submitted = false;
  bool _needsEmailVerification = false;
  String? _error;
  void Function()? _escapeDisposer;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _escapeDisposer = listenEscapeKey(() {
        if (!_submitting && mounted) {
          component.onClose();
        }
      });
    }
  }

  @override
  void dispose() {
    _escapeDisposer?.call();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || _submitted) return;
    final uid = getCurrentUserId();
    if (uid == null || uid.isEmpty) {
      component.onClose();
      GlobalModalBus.show();
      return;
    }
    if (!isCurrentUserEmailVerified()) {
      setState(() {
        _needsEmailVerification = true;
        _error = null;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
      _needsEmailVerification = false;
    });

    try {
      final cleanLabel = component.targetLabel.trim();
      final clippedLabel =
          cleanLabel.length > 280 ? cleanLabel.substring(0, 280) : cleanLabel;
      final cleanDetails = _details.trim();
      final clippedDetails = cleanDetails.length > 1800
          ? cleanDetails.substring(0, 1800)
          : cleanDetails;

      await fsAddDoc(
        'reports',
        jsonEncode({
          'reporterUid': uid,
          'targetType': component.targetType,
          'targetId': component.targetId,
          'targetLabel': clippedLabel,
          if (component.targetOwnerUid != null &&
              component.targetOwnerUid!.trim().isNotEmpty)
            'targetOwnerUid': component.targetOwnerUid!.trim(),
          'reason': _selectedReason,
          if (clippedDetails.isNotEmpty) 'details': clippedDetails,
          'status': 'open',
          'createdAt': WebFieldValue.serverTimestamp(),
        }),
      );

      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitted = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Could not submit report. Please try again.';
      });
    }
  }

  @override
  Component build(BuildContext context) {
    final String kindTitle = switch (component.targetType) {
      'comment' => 'Report Comment',
      'image' => 'Report Page / Image',
      'profile' => 'Report Profile',
      'fanzine' => 'Report Fanzine',
      _ => 'Report Content',
    };

    return div(
      classes: 'global-modal-overlay',
      attributes: const {
        'style':
            'position: fixed; top: 0; left: 0; right: 0; bottom: 0; padding: 12px; box-sizing: border-box; background: rgba(0, 0, 0, 0.65); z-index: 10050; display: flex; align-items: center; justify-content: center; backdrop-filter: blur(4px);'
      },
      [
        div(
          classes: 'white-sticker shadow-lg global-modal-dialog',
          attributes: {
            'role': 'dialog',
            'aria-modal': 'true',
            'aria-label': kindTitle,
            'style':
                'width: 100%; max-width: min(440px, calc(100vw - 24px)); max-height: 92vh; overflow-y: auto; height: auto; background: white; border-radius: 12px; padding: 24px; box-sizing: border-box; display: flex; flex-direction: column; gap: 12px; text-align: left; justify-content: flex-start; align-items: stretch;'
          },
          [
            div(
              attributes: const {
                'style':
                    'display: flex; justify-content: space-between; align-items: center;'
              },
              [
                h3(
                  [Component.text(kindTitle)],
                  attributes: const {
                    'style': 'margin: 0; font-size: 16px; font-weight: bold; color: #111;'
                  },
                ),
                button(
                  [
                    span(
                      [Component.text('close')],
                      classes: 'material-symbols-outlined',
                      attributes: const {'style': 'font-size: 18px;'},
                    )
                  ],
                  attributes: const {
                    'type': 'button',
                    'aria-label': 'Close dialog',
                    'style':
                        'border: none; background: transparent; cursor: pointer; color: #6b7280; padding: 2px;'
                  },
                  events: {'click': (_) => component.onClose()},
                ),
              ],
            ),
            if (component.targetLabel.trim().isNotEmpty)
              p(
                [Component.text(component.targetLabel.trim())],
                attributes: const {
                  'style':
                      'margin: 0; font-size: 11px; color: #4b5563; background: #f3f4f6; padding: 8px 10px; border-radius: 6px; overflow: hidden; text-overflow: ellipsis;'
                },
              ),
            if (_submitted) ...[
              p(
                [
                  Component.text(
                    'Thank you — your report has been submitted for moderator review.',
                  )
                ],
                attributes: const {
                  'style':
                      'margin: 4px 0; font-size: 13px; color: #15803d; font-weight: 600;'
                },
              ),
              div(
                attributes: const {
                  'style': 'display: flex; justify-content: flex-end; margin-top: 6px;'
                },
                [
                  button(
                    [Component.text('done')],
                    attributes: const {
                      'type': 'button',
                      'style':
                          'padding: 8px 18px; font-size: 12px; font-weight: bold; border: none; border-radius: 18px; background: #111; color: white; cursor: pointer;'
                    },
                    events: {'click': (_) => component.onClose()},
                  ),
                ],
              ),
            ] else ...[
              div(
                attributes: const {
                  'style': 'display: flex; flex-direction: column; gap: 6px;'
                },
                [
                  span(
                    [Component.text('Reason')],
                    attributes: const {
                      'style': 'font-size: 11px; font-weight: bold; color: #4b5563;'
                    },
                  ),
                  for (final reason in _reasons)
                    button(
                      [Component.text(reason)],
                      attributes: {
                        'type': 'button',
                        'style': _selectedReason == reason
                            ? 'text-align: left; padding: 8px 10px; font-size: 12px; font-weight: 700; border-radius: 6px; border: 1px solid #6750A4; background: #f3e8ff; color: #4c1d95; cursor: pointer;'
                            : 'text-align: left; padding: 8px 10px; font-size: 12px; border-radius: 6px; border: 1px solid #e5e7eb; background: white; color: #374151; cursor: pointer;',
                      },
                      events: {
                        'click': (_) => setState(() => _selectedReason = reason),
                      },
                    ),
                ],
              ),
              div([
                span(
                  [Component.text('Additional details (optional)')],
                  attributes: const {
                    'style':
                        'font-size: 11px; font-weight: bold; color: #4b5563; display: block; margin-bottom: 4px;'
                  },
                ),
                textarea(
                  attributes: const {
                    'placeholder': 'Share any helpful context...',
                    'maxlength': '1000',
                    'style':
                        'width: 100%; min-height: 70px; padding: 8px 10px; font-size: 12px; border: 1px solid #d1d5db; border-radius: 6px; box-sizing: border-box; margin: 0; background: white;'
                  },
                  events: {
                    'input': (e) => setState(() => _details = getInputValue(e)),
                  },
                  [Component.text(_details)],
                ),
              ]),
              if (_needsEmailVerification)
                EmailVerificationNotice(
                  actionLabel: 'submit moderation reports',
                  onVerified: () =>
                      setState(() => _needsEmailVerification = false),
                ),
              if (_error != null)
                p(
                  [Component.text(_error!)],
                  attributes: const {
                    'style': 'margin: 0; font-size: 12px; font-weight: 600; color: #dc2626;'
                  },
                ),
              div(
                attributes: const {
                  'style': 'display: flex; justify-content: flex-end; gap: 8px; margin-top: 4px;'
                },
                [
                  button(
                    [Component.text('cancel')],
                    attributes: {
                      'type': 'button',
                      if (_submitting) 'disabled': 'true',
                      'style':
                          'padding: 8px 14px; font-size: 12px; font-weight: bold; border: 1px solid #d1d5db; border-radius: 18px; background: white; color: #374151; cursor: pointer;'
                    },
                    events: {'click': (_) => component.onClose()},
                  ),
                  button(
                    [Component.text(_submitting ? 'submitting...' : 'submit report')],
                    attributes: {
                      'type': 'button',
                      if (_submitting) 'disabled': 'true',
                      'style':
                          'padding: 8px 16px; font-size: 12px; font-weight: bold; border: none; border-radius: 18px; background: #dc2626; color: white; cursor: pointer;'
                    },
                    events: {'click': (_) => _submit()},
                  ),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}
