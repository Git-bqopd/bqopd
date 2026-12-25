import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import '../components/legal_footer_links.dart';
import '../utils/server_response.dart';

enum LegalDocType {
  privacy,
  terms,
  dmca,
}

/// Static SSR-friendly legal policy page for `/privacy`, `/terms`, and `/dmca`.
class LegalPage extends StatelessComponent {
  final LegalDocType docType;

  const LegalPage({
    super.key,
    required this.docType,
  });

  static const String operatorName = 'Kevin Jacobson';
  static const String effectiveDate = 'December 24, 2026';
  static const String supportEmail = 'support@bqopd.com';
  static const String privacyEmail = 'privacy@bqopd.com';
  static const String dmcaEmail = 'dmca@bqopd.com';
  static const List<String> mailingAddressLines = [
    'Kevin Jacobson',
    'PO Box 372',
    'La Crosse, WI 54603',
  ];

  String get _path => switch (docType) {
        LegalDocType.privacy => '/privacy',
        LegalDocType.terms => '/terms',
        LegalDocType.dmca => '/dmca',
      };

  String get _pageTitle => switch (docType) {
        LegalDocType.privacy => 'Privacy Policy — bqopd',
        LegalDocType.terms => 'Terms of Service — bqopd',
        LegalDocType.dmca => 'Copyright & DMCA Policy — bqopd',
      };

  String get _heading => switch (docType) {
        LegalDocType.privacy => 'Privacy Policy',
        LegalDocType.terms => 'Terms of Service',
        LegalDocType.dmca => 'Copyright & DMCA Policy',
      };

  String get _description => switch (docType) {
        LegalDocType.privacy =>
          'How bqopd collects, uses, protects, and deletes account, profile, mailing address, and usage information.',
        LegalDocType.terms =>
          'Community guidelines, user content license, account rules, and terms governing use of bqopd.',
        LegalDocType.dmca =>
          'How to submit copyright infringement and DMCA takedown notices for bqopd.',
      };

  Component _buildDocumentHead() {
    final canonicalUrl = 'https://bqopd.com$_path';
    return Document.head(
      title: _pageTitle,
      meta: {
        'description': _description,
        'og:title': _pageTitle,
        'og:description': _description,
        'og:url': canonicalUrl,
        'og:type': 'website',
        'og:site_name': 'bqopd',
        'twitter:card': 'summary',
        'twitter:title': _pageTitle,
        'twitter:description': _description,
      },
      children: [
        link(rel: 'canonical', href: canonicalUrl),
      ],
    );
  }

  Component _section(String title, List<Component> body) {
    return section(
      attributes: const {'style': 'margin-top: 22px;'},
      [
        h2(
          [Component.text(title)],
          attributes: const {
            'style':
                "margin: 0 0 8px 0; font-family: 'Arimo', sans-serif; "
                'font-size: 16px; font-weight: 700; color: #111827;',
          },
        ),
        ...body,
      ],
    );
  }

  Component _p(List<Component> children) {
    return p(
      children,
      attributes: const {
        'style':
            'margin: 0 0 10px 0; font-size: 14px; line-height: 1.6; '
            'color: #374151;',
      },
    );
  }

  Component _ul(List<List<Component>> items) {
    return ul(
      items
          .map(
            (children) => li(
              children,
              attributes: const {
                'style':
                    'margin-bottom: 6px; font-size: 14px; line-height: 1.55; '
                    'color: #374151;',
              },
            ),
          )
          .toList(),
      attributes: const {
        'style': 'margin: 0 0 12px 0; padding-left: 20px;',
      },
    );
  }

  Component _emailLink(String email) {
    return a(
      [Component.text(email)],
      href: 'mailto:$email',
      attributes: const {
        'style': 'color: #111827; text-decoration: underline; font-weight: 600;',
      },
    );
  }

  Component _inlineLink(String label, String href) {
    return a(
      [Component.text(label)],
      href: href,
      attributes: const {
        'style': 'color: #111827; text-decoration: underline; font-weight: 600;',
      },
    );
  }

  Component _addressBlock() {
    return div(
      attributes: const {
        'style':
            'margin: 8px 0 12px 0; padding: 12px 14px; background: #f9fafb; '
            'border: 1px solid #e5e7eb; border-radius: 6px; '
            'font-size: 14px; line-height: 1.55; color: #111827;',
      },
      [
        for (int i = 0; i < mailingAddressLines.length; i++) ...[
          if (i > 0) br(),
          Component.text(mailingAddressLines[i]),
        ],
      ],
    );
  }

  Component _buildNavTabs() {
    WidgetTab(LegalDocType type, String label, String href) {
      final isActive = docType == type;
      return a(
        [Component.text(label)],
        href: href,
        attributes: {
          if (isActive) 'aria-current': 'page',
          'style': isActive
              ? 'display: inline-block; padding: 6px 12px; border-radius: 999px; '
                  'background: #111827; color: #ffffff; font-size: 12px; '
                  'font-weight: 700; text-decoration: none;'
              : 'display: inline-block; padding: 6px 12px; border-radius: 999px; '
                  'background: #f3f4f6; color: #374151; font-size: 12px; '
                  'font-weight: 600; text-decoration: none;',
        },
      );
    }

    return nav(
      attributes: const {
        'aria-label': 'Legal documents',
        'style': 'display: flex; flex-wrap: wrap; gap: 8px; margin-top: 14px;',
      },
      [
        WidgetTab(LegalDocType.terms, 'Terms of Service', '/terms'),
        WidgetTab(LegalDocType.privacy, 'Privacy Policy', '/privacy'),
        WidgetTab(LegalDocType.dmca, 'Copyright & DMCA', '/dmca'),
      ],
    );
  }

  List<Component> _buildPrivacyContent() {
    return [
      _p([
        Component.text(
          'This Privacy Policy explains how bqopd ("we," "us," or "our"), '
          'operated by $operatorName, collects, uses, shares, and protects '
          'information when you use bqopd.com and related services.',
        ),
      ]),
      _section('1. Information We Collect', [
        _ul([
          [
            strong([Component.text('Account & authentication data: ')]),
            Component.text(
              'Email address, password (stored by Firebase Authentication, never '
              'in plain text by us), @handle, display name, profile photo, and '
              'basic Google account information if you choose Google Sign-In.',
            ),
          ],
          [
            strong([Component.text('Optional profile & social links: ')]),
            Component.text(
              'Bio, business hours (for business profiles), and optional links '
              'to X, Instagram, GitHub, or Wikipedia. Each social/Wikipedia link '
              'can be hidden from your public profile using its visibility toggle.',
            ),
          ],
          [
            strong([Component.text('Optional mailing address: ')]),
            Component.text(
              'If you add a physical mailing address (for example, to support '
              'print mailings or local radius features), we geocode it to '
              'approximate coordinates and geohashes.',
            ),
          ],
          [
            strong([Component.text('Content & activity: ')]),
            Component.text(
              'Uploaded images, fanzines/folios, comments, replies, likes, '
              'follows, hashtag votes, view counts, and moderation reports you submit.',
            ),
          ],
          [
            strong([Component.text('Technical & usage data: ')]),
            Component.text(
              'Standard server logs, page views, and deduplicated client error '
              'events collected for reliability, security, and abuse prevention.',
            ),
          ],
        ]),
      ]),
      _section('2. Mailing Address & Profile Visibility Controls', [
        _p([
          Component.text(
            'You control how much of an optional mailing address is displayed on '
            'your public profile:',
          ),
        ]),
        _ul([
          [
            strong([Component.text('Private: ')]),
            Component.text('Your street address, city, and state are kept off your public profile.'),
          ],
          [
            strong([Component.text('State only: ')]),
            Component.text('Only your state/region and country (and coarse region geohash) are public.'),
          ],
          [
            strong([Component.text('City: ')]),
            Component.text('Only your city, state/region, and country (and coarse city geohash) are public.'),
          ],
          [
            strong([Component.text('Full address: ')]),
            Component.text('Your full mailing address is shown publicly (useful for PO boxes or public zine shops).'),
          ],
        ]),
        _p([
          Component.text(
            'Non-GIF images uploaded through the web uploader are re-encoded in '
            'your browser before upload to strip embedded EXIF metadata '
            '(including GPS camera coordinates).',
          ),
        ]),
      ]),
      _section('3. How We Use Information', [
        _ul([
          [Component.text('To operate, display, and maintain accounts, folios, comments, and community features.')],
          [Component.text('To send transactional auth emails such as email verification and password resets.')],
          [Component.text('To power optional location-based features you choose to use.')],
          [Component.text('To prevent spam, fraud, and unauthorized access, and to review moderation reports.')],
          [Component.text('To measure aggregate site usage and diagnose bugs or outages.')],
        ]),
      ]),
      _section('4. Third-Party Services We Use', [
        _p([
          Component.text('We rely on trusted infrastructure providers to run bqopd:'),
        ]),
        _ul([
          [
            strong([Component.text('Firebase & Google Cloud Platform: ')]),
            Component.text(
              'Authentication, Cloud Firestore database, Cloud Storage, Cloud '
              'Functions, Cloud Run, and Hosting.',
            ),
          ],
          [
            strong([Component.text('Google Maps Platform: ')]),
            Component.text(
              'Geocoding and static map imagery when you add an address or use '
              'map-based features.',
            ),
          ],
          [
            strong([Component.text('Google Analytics (Measurement ID G-83CTK9L3NR): ')]),
            Component.text(
              'Aggregate page-view analytics and deduplicated client exception '
              'telemetry to help us improve site reliability.',
            ),
          ],
          [
            strong([Component.text('Google Fraud Defense (reCAPTCHA Enterprise) & Firebase App Check: ')]),
            Component.text(
              'Automated bot and abuse protection for our web app and backend APIs.',
            ),
          ],
        ]),
        _p([
          Component.text(
            'We do not sell your personal information to third parties.',
          ),
        ]),
      ]),
      _section('5. Account Deletion & Retention', [
        _p([
          Component.text(
            'You can delete your account at any time from your account settings '
            'on Edit Info (recent sign-in required). When you delete your account:',
          ),
        ]),
        _ul([
          [
            Component.text(
              'Your login account, private user document, public profile, '
              'claimed @handle/shortcode, private drafts, and unreferenced '
              'uploads under your account folder are deleted.',
            ),
          ],
          [
            Component.text(
              'Comments you posted are anonymized ("Deleted User" / '
              '"deleted_user") and personal location/coordinate fields are cleared.',
            ),
          ],
          [
            Component.text(
              'Contributions already published in live or printed community '
              'fanzines and their digital versions remain intact so public '
              'issues stay readable, with personal attribution changed to '
              '"Deleted User."',
            ),
          ],
        ]),
        _p([
          Component.text(
            'Encrypted database backups and minimal security/audit logs may '
            'persist briefly under standard retention schedules before '
            'automatic expiration. Copyright takedowns are handled separately '
            'under our ',
          ),
          _inlineLink('Copyright & DMCA Policy', '/dmca'),
          Component.text('.'),
        ]),
      ]),
      _section('6. Children\'s Privacy', [
        _p([
          Component.text(
            'bqopd is intended for users age 13 and older. We do not knowingly '
            'collect personal information from children under 13. If you believe '
            'a child under 13 has provided personal information, please contact ',
          ),
          _emailLink(privacyEmail),
          Component.text(' and we will remove it.'),
        ]),
      ]),
      _section('7. Your Choices & Contact', [
        _p([
          Component.text(
            'You can update your profile, visibility toggles, and address '
            'settings at any time, or request help with privacy or data '
            'questions by emailing ',
          ),
          _emailLink(privacyEmail),
          Component.text(' (or '),
          _emailLink(supportEmail),
          Component.text(') or writing to:'),
        ]),
        _addressBlock(),
      ]),
      _section('8. Changes to This Policy', [
        _p([
          Component.text(
            'We may update this Privacy Policy as bqopd evolves. Material '
            'changes will be reflected by updating the effective date at the '
            'top of this page.',
          ),
        ]),
      ]),
    ];
  }

  List<Component> _buildTermsContent() {
    return [
      _p([
        Component.text(
          'Welcome to bqopd, operated by $operatorName. By accessing or using '
          'bqopd.com, you agree to these Terms of Service and our ',
        ),
        _inlineLink('Privacy Policy', '/privacy'),
        Component.text('. If you do not agree, please do not use the service.'),
      ]),
      _section('1. Eligibility & Accounts', [
        _ul([
          [Component.text('You must be at least 13 years old to create an account or use bqopd.')],
          [Component.text('Provide accurate account information and keep your login credentials secure.')],
          [Component.text('Handles and shortcodes must follow our format rules and may not impersonate others or reserve system/brand slugs.')],
          [Component.text('Email verification is required before publishing live content, posting comments, filing reports, or using certain server tools.')],
        ]),
      ]),
      _section('2. User Content & License', [
        _p([
          Component.text(
            'You retain ownership of original artwork, text, fanzines, comments, '
            'and other material ("User Content") you upload or submit to bqopd. '
            'You are responsible for ensuring you have the rights needed to share '
            'what you post.',
          ),
        ]),
        _p([
          Component.text(
            'By posting or publishing User Content on bqopd, you grant bqopd a '
            'non-exclusive, worldwide, royalty-free license to host, reproduce, '
            'format (including generating thumbnails, readable HTML, and print '
            'or digital folio layouts), display, and distribute that content as '
            'part of operating the platform and any community/printed issues it '
            'is published into.',
          ),
        ]),
        _p([
          Component.text(
            'If you delete your account, private drafts and profile data are '
            'deleted, while contributions already published in live or printed '
            'community fanzines (and their digital versions) remain viewable '
            'with personal attribution changed to "Deleted User."',
          ),
        ]),
      ]),
      _section('3. Community Rules & Prohibited Conduct', [
        _p([Component.text('You agree not to:')]),
        _ul([
          [Component.text('Post illegal content, malware, phishing links, or content that infringes copyright or privacy rights.')],
          [Component.text('Harass, threaten, dox, or impersonate other users or real people.')],
          [Component.text('Bypass authentication, App Check, rate limits, or security controls, or scrape/abuse server resources.')],
          [Component.text('Post spam, automated junk, or misleading moderation reports.')],
        ]),
      ]),
      _section('4. Moderation & Enforcement', [
        _p([
          Component.text(
            'Users can report comments, pages, profiles, or fanzines through '
            'in-app reporting controls. We may review reports, remove or hide '
            'content, and suspend or terminate accounts that violate these Terms '
            'or pose a security or legal risk.',
          ),
        ]),
      ]),
      _section('5. Copyright & DMCA', [
        _p([
          Component.text(
            'We respect intellectual property rights and comply with valid DMCA '
            'takedown notices. See our ',
          ),
          _inlineLink('Copyright & DMCA Policy', '/dmca'),
          Component.text(' for how to submit a notice.'),
        ]),
      ]),
      _section('6. Disclaimers & Limitation of Liability', [
        _p([
          Component.text(
            'bqopd is provided "as is" and "as available" without warranties of '
            'any kind, express or implied. To the fullest extent permitted by '
            'law, $operatorName and bqopd will not be liable for indirect, '
            'incidental, special, consequential, or punitive damages, or loss of '
            'data, arising from your use of or inability to use the service.',
          ),
        ]),
      ]),
      _section('7. Governing Law', [
        _p([
          Component.text(
            'These Terms are governed by the laws of the State of Wisconsin, '
            'United States, without regard to conflict-of-law principles.',
          ),
        ]),
      ]),
      _section('8. Changes & Contact', [
        _p([
          Component.text(
            'We may update these Terms from time to time. Continued use of bqopd '
            'after updates take effect constitutes acceptance of the revised '
            'Terms. Questions? Contact ',
          ),
          _emailLink(supportEmail),
          Component.text(' or write to:'),
        ]),
        _addressBlock(),
      ]),
    ];
  }

  List<Component> _buildDmcaContent() {
    return [
      _p([
        Component.text(
          'bqopd respects the rights of creators and copyright holders and '
          'complies with valid notices under the Digital Millennium Copyright '
          'Act ("DMCA").',
        ),
      ]),
      _section('1. How Copyright Removals Work on bqopd', [
        _p([
          Component.text(
            'If we receive a valid DMCA takedown notice identifying infringing '
            'material hosted on bqopd, we will promptly remove or disable access '
            'to the digital copy on the web and app — including for archived, '
            'historical, or previously printed fanzine pages.',
          ),
        ]),
        _p([
          Component.text(
            '(Note: this is separate from ordinary account deletion, where a '
            'user\'s previously published community contributions remain '
            'visible under "Deleted User" attribution.)',
          ),
        ]),
      ]),
      _section('2. Submitting a Takedown Notice', [
        _p([
          Component.text(
            'Please send a written notice including the following details (per '
            '17 U.S.C. § 512(c)(3)):',
          ),
        ]),
        _ul([
          [Component.text('Your full legal name and contact information (email address, and optionally phone number or mailing address).')],
          [Component.text('Identification of the copyrighted work claimed to have been infringed.')],
          [Component.text('The exact bqopd URL(s) or shortcode(s)/page number(s) of the material you want removed.')],
          [Component.text('A statement that you have a good-faith belief that the disputed use is not authorized by the copyright owner, its agent, or the law.')],
          [Component.text('A statement, under penalty of perjury, that the information in your notice is accurate and that you are the copyright owner or authorized to act on the owner\'s behalf.')],
          [Component.text('Your physical or electronic signature.')],
        ]),
      ]),
      _section('3. Designated Agent Contact', [
        _p([
          Component.text('Email (fastest response): '),
          _emailLink(dmcaEmail),
        ]),
        _p([Component.text('Mailing address:')]),
        _addressBlock(),
      ]),
      _section('4. Counter-Notices & Repeat Infringers', [
        _p([
          Component.text(
            'If you believe material you posted was removed by mistake or '
            'misidentification, you may send a written counter-notice containing '
            'the elements required under 17 U.S.C. § 512(g)(3) to ',
          ),
          _emailLink(dmcaEmail),
          Component.text(
            '. Accounts that repeatedly infringe the intellectual property '
            'rights of others may be suspended or terminated.',
          ),
        ]),
      ]),
    ];
  }

  @override
  Component build(BuildContext context) {
    if (kIsWeb == false) {
      setServerHeader(
        context,
        'Cache-Control',
        'public, max-age=3600, s-maxage=3600',
      );
    }

    final bodySections = switch (docType) {
      LegalDocType.privacy => _buildPrivacyContent(),
      LegalDocType.terms => _buildTermsContent(),
      LegalDocType.dmca => _buildDmcaContent(),
    };

    return div(
      classes: 'legal-page-root',
      attributes: const {
        'style':
            'min-height: 100vh; width: 100%; background-color: #e5e5e5; '
            'padding: 28px 16px 40px 16px; box-sizing: border-box; '
            'display: flex; flex-direction: column; align-items: center;',
      },
      [
        _buildDocumentHead(),
        div(
          classes: 'manila-envelope-flexible',
          attributes: const {
            'style':
                'width: 100%; max-width: 780px; background-color: #F1B255; '
                'border-radius: 12px; padding: 18px; box-sizing: border-box; '
                'box-shadow: 0 4px 18px rgba(0, 0, 0, 0.12);',
          },
          [
            article(
              classes: 'white-sticker-flexible',
              attributes: const {
                'style':
                    'background: #ffffff; border-radius: 8px; '
                    'padding: 28px 32px; box-sizing: border-box; '
                    'text-align: left;',
              },
              [
                div(
                  attributes: const {
                    'style':
                        'display: flex; align-items: center; gap: 12px; '
                        'margin-bottom: 10px;',
                  },
                  [
                    a(
                      [
                        img(
                          src: '/assets/logo200.gif',
                          alt: 'bqopd home',
                          attributes: const {
                            'style':
                                'width: 40px; height: 40px; object-fit: contain; display: block;',
                          },
                        ),
                      ],
                      href: '/',
                    ),
                    div([
                      a(
                        [Component.text('bqopd')],
                        href: '/',
                        attributes: const {
                          'style':
                              "font-family: 'Anton', sans-serif; font-size: 22px; "
                              'color: #111827; text-decoration: none; letter-spacing: 0.02em;',
                        },
                      ),
                    ]),
                  ],
                ),
                h1(
                  [Component.text(_heading)],
                  attributes: const {
                    'style':
                        "margin: 8px 0 4px 0; font-family: 'Anton', sans-serif; "
                        'font-size: 32px; letter-spacing: 0.01em; color: #111827;',
                  },
                ),
                p(
                  [Component.text('Effective date: $effectiveDate')],
                  attributes: const {
                    'style': 'margin: 0; font-size: 12px; color: #6b7280;',
                  },
                ),
                _buildNavTabs(),
                div(
                  attributes: const {
                    'style':
                        'height: 1px; background-color: #e5e7eb; margin: 20px 0 16px 0;',
                  },
                  [],
                ),
                ...bodySections,
              ],
            ),
          ],
        ),
        const LegalFooterLinks(marginTop: '16px', includeHome: true),
      ],
    );
  }
}
