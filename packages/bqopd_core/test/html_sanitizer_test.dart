import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('HtmlSanitizer', () {
    test('preserves valid TextHtmlRenderer output verbatim', () {
      const markdown = '''
# Issue Header
#### by [[Jane Doe|user:uid123]]

Hello **world** and *friends* with [site](https://bqopd.com/ABC).

* Item 1
* Item 2

{{IMAGE: https://firebasestorage.googleapis.com/v0/b/bqopd-9ce06.appspot.com/o/page.webp}}
''';

      final rendered = TextHtmlRenderer.renderToHtml(
        markdown,
        userHandles: {'uid123': 'janedoe'},
      );
      final sanitized = HtmlSanitizer.sanitize(rendered);

      expect(sanitized, contains('<h1 '));
      expect(sanitized, contains('href="/@janedoe"'));
      expect(sanitized, contains('href="https://bqopd.com/ABC"'));
      expect(sanitized, contains('rel="noopener noreferrer"'));
      expect(sanitized, contains('<strong>world</strong>'));
      expect(sanitized, contains('<em>friends</em>'));
      expect(sanitized, contains('<img '));
      expect(sanitized, contains('https://firebasestorage.googleapis.com/'));
    });

    test('strips script, svg, iframe, style, and nested tag bypasses', () {
      const payload =
          '<p>Safe</p>'
          '<script>alert(1)</script>'
          '<scr<script>ipt>alert(2)</script>'
          '<svg onload=alert(3)><circle /></svg>'
          '<iframe src="https://evil.example"></iframe>'
          '<style>body{display:none}</style>'
          '<p>Tail</p>';

      final clean = HtmlSanitizer.sanitize(payload);

      expect(clean, isNot(contains('<script')));
      expect(clean, isNot(contains('alert(1)')));
      expect(clean, isNot(contains('alert(3)')));
      expect(clean, isNot(contains('<svg')));
      expect(clean, isNot(contains('<iframe')));
      expect(clean, isNot(contains('<style')));
      expect(clean, contains('<p>Safe</p>'));
      expect(clean, contains('<p>Tail</p>'));
    });

    test('strips event handlers (quoted, single-quoted, unquoted) and dangerous attributes', () {
      const payload =
          '<img src="https://bqopd.com/a.png" onerror=alert(1) ONLOAD="alert(2)" onclick=\'alert(3)\' id="clobber" />'
          '<div onmouseover="fetch(1)">Hi</div>';

      final clean = HtmlSanitizer.sanitize(payload);

      expect(clean, isNot(contains('onerror')));
      expect(clean, isNot(contains('onload')));
      expect(clean, isNot(contains('ONLOAD')));
      expect(clean, isNot(contains('onclick')));
      expect(clean, isNot(contains('onmouseover')));
      expect(clean, isNot(contains('id=')));
      expect(clean, contains('<img src="https://bqopd.com/a.png" />'));
      expect(clean, contains('<div>Hi</div>'));
    });

    test('blocks javascript:, vbscript:, data:, and entity-obfuscated URLs', () {
      const payload =
          '<a href="javascript:alert(1)">a</a>'
          '<a href="&#106;&#97;&#118;&#97;&#115;&#99;&#114;&#105;&#112;&#116;&#58;alert(1)">b</a>'
          '<a href="java&#x09;script:alert(1)">c</a>'
          '<a href="//evil.example/phish">d</a>'
          '<img src="data:image/svg+xml,<svg onload=alert(1)>" />';

      final clean = HtmlSanitizer.sanitize(payload);

      expect(clean, isNot(contains('javascript:')));
      expect(clean, isNot(contains('data:')));
      expect(clean, isNot(contains('//evil.example')));
      expect(clean, contains('<a>a</a>'));
      expect(clean, contains('<a>b</a>'));
      expect(clean, contains('<a>c</a>'));
      expect(clean, contains('<a>d</a>'));
      expect(clean, contains('<img />'));
    });

    test('strips dangerous CSS declarations while keeping typography styles', () {
      const payload =
          '<p style="font-family: \'Arimo\', sans-serif; background: url(https://evil.com/track); width: expression(alert(1)); position: fixed; color: #2d3748;">Text</p>';

      final clean = HtmlSanitizer.sanitize(payload);

      expect(clean, contains('font-family:'));
      expect(clean, contains('color: #2d3748'));
      expect(clean, isNot(contains('url(')));
      expect(clean, isNot(contains('expression(')));
      expect(clean, isNot(contains('position: fixed')));
    });

    test('TextHtmlRenderer neutralizes javascript: markdown links and image tokens', () {
      const md =
          'Click [bad](javascript:alert1) or [good](https://bqopd.com)\n'
          '{{IMAGE: javascript:alert(1)}}';
      final html = TextHtmlRenderer.renderToHtml(md);

      expect(html, isNot(contains('javascript:')));
      expect(html, contains('Click bad or'));
      expect(html, contains('href="https://bqopd.com"'));
      expect(html, isNot(contains('<img')));
    });
  });
}
