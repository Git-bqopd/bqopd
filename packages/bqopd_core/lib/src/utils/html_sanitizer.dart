/// Strict allowlist HTML sanitizer for pre-baked reader HTML (`text_html`).
///
/// Designed for pure Dart (both server-side SSR and browser/mobile clients)
/// with zero external dependencies. Uses a scanner/tokenizer rather than regex
/// replacements to prevent nested-tag, entity-obfuscated URL, and mXSS bypasses.
class HtmlSanitizer {
  static const Set<String> _allowedTags = {
    'div',
    'p',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'span',
    'strong',
    'b',
    'em',
    'i',
    'del',
    's',
    'u',
    'code',
    'pre',
    'blockquote',
    'ul',
    'ol',
    'li',
    'hr',
    'br',
    'a',
    'figure',
    'figcaption',
    'img',
    'table',
    'thead',
    'tbody',
    'tr',
    'th',
    'td',
    'article',
  };

  /// Tags whose entire inner body (text + nested markup) must be discarded.
  static const Set<String> _dropContentTags = {
    'script',
    'style',
    'iframe',
    'frame',
    'frameset',
    'object',
    'embed',
    'applet',
    'svg',
    'math',
    'template',
    'noscript',
    'textarea',
    'title',
    'xmp',
    'select',
    'option',
  };

  static const Set<String> _voidTags = {'br', 'hr', 'img'};

  static const Set<String> _globalAllowedAttrs = {
    'class',
    'style',
    'title',
    'dir',
    'lang',
  };

  static const Map<String, Set<String>> _tagAllowedAttrs = {
    'a': {'href', 'target', 'rel'},
    'img': {'src', 'alt', 'width', 'height', 'loading'},
    'article': {'data-comment-id', 'data-reply-to'},
  };

  static final RegExp _safeDataIdRe = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

  static final RegExp _controlAndSpaceRe = RegExp(r'[\x00-\x20\x7f]+');
  static final RegExp _schemeRe = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*):');
  static final RegExp _dangerousCssRe = RegExp(
    r'(?:expression\s*\(|javascript\s*:|vbscript\s*:|data\s*:|url\s*\(|@import|-moz-binding|behavior\s*:|\\)',
    caseSensitive: false,
  );
  static final RegExp _safeClassRe = RegExp(r'[^a-zA-Z0-9_\-\s]');
  static final RegExp _htmlEntityRe = RegExp(
    r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);?',
  );

  /// Sanitizes [rawHtml] against a strict tag, attribute, URL, and CSS allowlist.
  static String sanitize(String? rawHtml) {
    if (rawHtml == null || rawHtml.isEmpty) return '';

    final out = StringBuffer();
    final len = rawHtml.length;
    int pos = 0;
    String? activeDropTag;

    while (pos < len) {
      final lt = rawHtml.indexOf('<', pos);
      if (lt == -1) {
        if (activeDropTag == null) {
          out.write(_escapeTextSegment(rawHtml.substring(pos)));
        }
        break;
      }

      if (lt > pos && activeDropTag == null) {
        out.write(_escapeTextSegment(rawHtml.substring(pos, lt)));
      }

      // Skip HTML comments <!-- ... -->
      if (rawHtml.startsWith('<!--', lt)) {
        final commentEnd = rawHtml.indexOf('-->', lt + 4);
        pos = commentEnd == -1 ? len : commentEnd + 3;
        continue;
      }

      // Skip declarations / processing instructions <!...> or <?...>
      if (lt + 1 < len &&
          (rawHtml[lt + 1] == '!' || rawHtml[lt + 1] == '?')) {
        final declEnd = rawHtml.indexOf('>', lt + 2);
        pos = declEnd == -1 ? len : declEnd + 1;
        continue;
      }

      final tagClose = _findTagClose(rawHtml, lt + 1);
      if (tagClose == -1) {
        if (activeDropTag == null) {
          out.write(_escapeTextSegment(rawHtml.substring(lt)));
        }
        break;
      }

      final rawTagBody = rawHtml.substring(lt + 1, tagClose).trim();
      pos = tagClose + 1;

      if (rawTagBody.isEmpty) {
        continue;
      }

      final bool isClosing = rawTagBody.startsWith('/');
      final String bodyWithoutSlash =
          isClosing ? rawTagBody.substring(1).trimLeft() : rawTagBody;

      final tagNameMatch = RegExp(r'^([a-zA-Z][a-zA-Z0-9:-]*)')
          .firstMatch(bodyWithoutSlash);
      if (tagNameMatch == null) {
        continue;
      }

      final String tagName = tagNameMatch.group(1)!.toLowerCase();

      if (activeDropTag != null) {
        if (isClosing && tagName == activeDropTag) {
          activeDropTag = null;
        }
        continue;
      }

      if (isClosing) {
        if (_allowedTags.contains(tagName) && !_voidTags.contains(tagName)) {
          out.write('</$tagName>');
        }
        continue;
      }

      if (_dropContentTags.contains(tagName)) {
        final bool selfClosing = rawTagBody.endsWith('/');
        if (!selfClosing) {
          activeDropTag = tagName;
        }
        continue;
      }

      if (!_allowedTags.contains(tagName)) {
        // Strip unrecognized tag wrapper, keeping inner text nodes.
        continue;
      }

      final attrRaw = bodyWithoutSlash.substring(tagNameMatch.end);
      final parsedAttrs = _parseAttributes(attrRaw);
      final safeAttrs = _filterAttributes(tagName, parsedAttrs);

      out.write('<$tagName');
      for (final entry in safeAttrs.entries) {
        out.write(' ${entry.key}="${_escapeAttr(entry.value)}"');
      }
      if (_voidTags.contains(tagName)) {
        out.write(' />');
      } else {
        out.write('>');
      }
    }

    return out.toString();
  }

  /// Validates and normalizes an `href` value. Returns `null` if unsafe.
  static String? sanitizeHref(String? rawUrl) {
    if (rawUrl == null) return null;
    final decoded = _decodeEntities(rawUrl).trim();
    if (decoded.isEmpty) return null;
    final normalized = decoded.replaceAll(_controlAndSpaceRe, '');
    if (normalized.isEmpty) return null;

    if (normalized.startsWith('/') && !normalized.startsWith('//')) {
      return decoded;
    }
    if (normalized.startsWith('#')) {
      return decoded;
    }

    final schemeMatch = _schemeRe.firstMatch(normalized);
    if (schemeMatch == null) {
      // Relative path without colon/scheme (e.g. "page/2"), disallow protocol-relative "//"
      if (normalized.startsWith('//')) return null;
      return decoded;
    }

    final scheme = schemeMatch.group(1)!.toLowerCase();
    if (scheme == 'http' || scheme == 'https' || scheme == 'mailto') {
      return decoded;
    }
    return null;
  }

  /// Validates and normalizes an image `src` value. Returns `null` if unsafe.
  static String? sanitizeImageSrc(String? rawUrl) {
    if (rawUrl == null) return null;
    final decoded = _decodeEntities(rawUrl).trim();
    if (decoded.isEmpty) return null;
    final normalized = decoded.replaceAll(_controlAndSpaceRe, '');
    if (normalized.isEmpty) return null;

    if (normalized.startsWith('/') && !normalized.startsWith('//')) {
      return decoded;
    }

    final schemeMatch = _schemeRe.firstMatch(normalized);
    if (schemeMatch == null) {
      if (normalized.startsWith('//')) return null;
      return decoded;
    }

    final scheme = schemeMatch.group(1)!.toLowerCase();
    if (scheme == 'http' || scheme == 'https') {
      return decoded;
    }
    return null;
  }

  static int _findTagClose(String input, int start) {
    String? quote;
    for (int i = start; i < input.length; i++) {
      final ch = input[i];
      if (quote != null) {
        if (ch == quote) {
          quote = null;
        }
      } else {
        if (ch == '"' || ch == "'") {
          quote = ch;
        } else if (ch == '>') {
          return i;
        }
      }
    }
    return -1;
  }

  static Map<String, String> _parseAttributes(String raw) {
    final attrs = <String, String>{};
    int i = 0;
    final len = raw.length;

    while (i < len) {
      while (i < len && _isWhitespaceOrSlash(raw.codeUnitAt(i))) {
        i++;
      }
      if (i >= len) break;

      final nameStart = i;
      while (i < len &&
          !_isWhitespaceOrSlash(raw.codeUnitAt(i)) &&
          raw[i] != '=') {
        i++;
      }
      final name = raw.substring(nameStart, i).toLowerCase();
      if (name.isEmpty) {
        i++;
        continue;
      }

      while (i < len && _isWhitespace(raw.codeUnitAt(i))) {
        i++;
      }

      String value = '';
      if (i < len && raw[i] == '=') {
        i++;
        while (i < len && _isWhitespace(raw.codeUnitAt(i))) {
          i++;
        }
        if (i < len && (raw[i] == '"' || raw[i] == "'")) {
          final quote = raw[i];
          i++;
          final valStart = i;
          while (i < len && raw[i] != quote) {
            i++;
          }
          value = raw.substring(valStart, i);
          if (i < len && raw[i] == quote) i++;
        } else {
          final valStart = i;
          while (i < len &&
              !_isWhitespace(raw.codeUnitAt(i)) &&
              raw[i] != '>') {
            i++;
          }
          value = raw.substring(valStart, i);
          if (value.endsWith('/') && i >= len) {
            value = value.substring(0, value.length - 1);
          }
        }
      }

      attrs.putIfAbsent(name, () => value);
    }

    return attrs;
  }

  static Map<String, String> _filterAttributes(
    String tagName,
    Map<String, String> parsed,
  ) {
    final allowedForTag = _tagAllowedAttrs[tagName] ?? const <String>{};
    final result = <String, String>{};

    for (final entry in parsed.entries) {
      final key = entry.key;
      if (key.startsWith('on')) continue;
      if (!_globalAllowedAttrs.contains(key) && !allowedForTag.contains(key)) {
        continue;
      }

      final decodedVal = _decodeEntities(entry.value);

      if (key == 'class') {
        final safeClass = decodedVal.replaceAll(_safeClassRe, '').trim();
        if (safeClass.isNotEmpty) result['class'] = safeClass;
      } else if (key == 'style') {
        final safeStyle = _sanitizeStyle(decodedVal);
        if (safeStyle.isNotEmpty) result['style'] = safeStyle;
      } else if (key == 'href') {
        final safeHref = sanitizeHref(entry.value);
        if (safeHref != null) result['href'] = safeHref;
      } else if (key == 'src') {
        final safeSrc = sanitizeImageSrc(entry.value);
        if (safeSrc != null) result['src'] = safeSrc;
      } else if (key == 'target') {
        final t = decodedVal.trim().toLowerCase();
        if (t == '_blank' || t == '_self') {
          result['target'] = t;
        }
      } else if (key == 'loading') {
        final l = decodedVal.trim().toLowerCase();
        if (l == 'lazy' || l == 'eager') {
          result['loading'] = l;
        }
      } else if (key == 'width' || key == 'height') {
        final numVal = decodedVal.trim();
        if (RegExp(r'^\d{1,4}(px|%)?$').hasMatch(numVal)) {
          result[key] = numVal;
        }
      } else if (key == 'data-comment-id' || key == 'data-reply-to') {
        final idVal = decodedVal.trim();
        if (_safeDataIdRe.hasMatch(idVal)) {
          result[key] = idVal;
        }
      } else {
        result[key] = decodedVal;
      }
    }

    if (tagName == 'a' && result['target'] == '_blank') {
      result['rel'] = 'noopener noreferrer';
    }

    return result;
  }

  static String _sanitizeStyle(String style) {
    final safeDecls = <String>[];
    for (final rawDecl in style.split(';')) {
      final decl = rawDecl.trim();
      if (decl.isEmpty) continue;
      final colonIdx = decl.indexOf(':');
      if (colonIdx <= 0) continue;

      final prop = decl.substring(0, colonIdx).trim().toLowerCase();
      final val = decl.substring(colonIdx + 1).trim();
      if (!RegExp(r'^[a-z-]+$').hasMatch(prop)) continue;
      if (_dangerousCssRe.hasMatch(val)) continue;
      if (prop == 'position') {
        final lowerVal = val.toLowerCase();
        if (lowerVal.contains('fixed') || lowerVal.contains('sticky')) {
          continue;
        }
      }
      safeDecls.add('$prop: $val');
    }
    return safeDecls.join('; ');
  }

  static String _escapeTextSegment(String text) {
    // Preserve already-encoded entities (e.g. &amp; &lt;) while ensuring no
    // unescaped '<' or '>' can leak back into the DOM.
    return text.replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  }

  static String _escapeAttr(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  static String _decodeEntities(String input) {
    return input.replaceAllMapped(_htmlEntityRe, (m) {
      final token = m.group(1)!;
      if (token.startsWith('#x') || token.startsWith('#X')) {
        final code = int.tryParse(token.substring(2), radix: 16);
        if (code != null && code > 0 && code <= 0x10FFFF) {
          return String.fromCharCode(code);
        }
        return '';
      }
      if (token.startsWith('#')) {
        final code = int.tryParse(token.substring(1), radix: 10);
        if (code != null && code > 0 && code <= 0x10FFFF) {
          return String.fromCharCode(code);
        }
        return '';
      }
      return switch (token.toLowerCase()) {
        'amp' => '&',
        'lt' => '<',
        'gt' => '>',
        'quot' => '"',
        'apos' => "'",
        'colon' => ':',
        'tab' => '\t',
        'newline' => '\n',
        'nbsp' => ' ',
        _ => m.group(0)!,
      };
    });
  }

  static bool _isWhitespace(int code) =>
      code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D || code == 0x0C;

  static bool _isWhitespaceOrSlash(int code) =>
      _isWhitespace(code) || code == 0x2F;
}
