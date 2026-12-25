import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';

/// Subtle horizontal link bar to `/privacy`, `/terms`, and `/dmca`.
class LegalFooterLinks extends StatelessComponent {
  final String textColor;
  final String marginTop;
  final bool includeHome;

  const LegalFooterLinks({
    super.key,
    this.textColor = '#555555',
    this.marginTop = '12px',
    this.includeHome = false,
  });

  @override
  Component build(BuildContext context) {
    final linkStyle =
        'color: $textColor; text-decoration: none; font-size: 11px; '
        'letter-spacing: 0.01em;';
    final sepStyle = 'color: #9ca3af; font-size: 11px; user-select: none;';

    return div(
      classes: 'legal-footer-links',
      attributes: {
        'role': 'contentinfo',
        'style':
            'margin-top: $marginTop; display: flex; flex-wrap: wrap; '
            'align-items: center; justify-content: center; gap: 8px; '
            'padding: 4px 8px;',
      },
      [
        if (includeHome) ...[
          a([Component.text('Home')], href: '/', attributes: {'style': linkStyle}),
          span([Component.text('·')], attributes: {'style': sepStyle, 'aria-hidden': 'true'}),
        ],
        a([Component.text('Terms')], href: '/terms', attributes: {'style': linkStyle}),
        span([Component.text('·')], attributes: {'style': sepStyle, 'aria-hidden': 'true'}),
        a([Component.text('Privacy')], href: '/privacy', attributes: {'style': linkStyle}),
        span([Component.text('·')], attributes: {'style': sepStyle, 'aria-hidden': 'true'}),
        a([Component.text('DMCA')], href: '/dmca', attributes: {'style': linkStyle}),
      ],
    );
  }
}
