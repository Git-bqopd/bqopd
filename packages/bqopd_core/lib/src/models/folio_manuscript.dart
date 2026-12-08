import 'dart:convert';
import 'package:equatable/equatable.dart';

/// Represents a shared image or illustration asset in a Folio's manuscript asset pool
/// (e.g., mapped to short tag keys like `img01`, `img02`).
class FolioManuscriptAsset extends Equatable {
  final String key;
  final String url;
  final String? gridUrl;
  final String? listUrl;
  final String? imageId;
  final String? shortCode;
  final int? width;
  final int? height;
  final double? aspectRatio;
  final String? caption;

  const FolioManuscriptAsset({
    required this.key,
    required this.url,
    this.gridUrl,
    this.listUrl,
    this.imageId,
    this.shortCode,
    this.width,
    this.height,
    this.aspectRatio,
    this.caption,
  });

  /// Formats an inline dimension suffix (` | WxH` or ` | ratio=R`) for [PublisherLayoutEngine]
  /// so natural aspect ratios are preserved during layout calculation.
  String get dimensionSuffix {
    if (width != null && height != null && width! > 0 && height! > 0) {
      return ' | ${width}x$height';
    }
    if (aspectRatio != null && aspectRatio! > 0) {
      return ' | ratio=${aspectRatio!.toStringAsFixed(4)}';
    }
    return '';
  }

  factory FolioManuscriptAsset.fromMap(String key, Map<String, dynamic> map) {
    return FolioManuscriptAsset(
      key: (map['key'] ?? key).toString(),
      url: (map['url'] ?? map['fileUrl'] ?? map['imageUrl'] ?? '').toString(),
      gridUrl: map['gridUrl']?.toString(),
      listUrl: map['listUrl']?.toString(),
      imageId: map['imageId']?.toString(),
      shortCode: map['shortCode']?.toString(),
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
      aspectRatio: (map['aspectRatio'] as num?)?.toDouble(),
      caption: map['caption']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'key': key,
      'url': url,
      if (gridUrl != null) 'gridUrl': gridUrl,
      if (listUrl != null) 'listUrl': listUrl,
      if (imageId != null) 'imageId': imageId,
      if (shortCode != null) 'shortCode': shortCode,
      if (width != null) 'width': width,
      if (height != null) 'height': height,
      if (aspectRatio != null) 'aspectRatio': aspectRatio,
      if (caption != null) 'caption': caption,
    };
  }

  FolioManuscriptAsset copyWith({
    String? key,
    String? url,
    String? gridUrl,
    String? listUrl,
    String? imageId,
    String? shortCode,
    int? width,
    int? height,
    double? aspectRatio,
    String? caption,
  }) {
    return FolioManuscriptAsset(
      key: key ?? this.key,
      url: url ?? this.url,
      gridUrl: gridUrl ?? this.gridUrl,
      listUrl: listUrl ?? this.listUrl,
      imageId: imageId ?? this.imageId,
      shortCode: shortCode ?? this.shortCode,
      width: width ?? this.width,
      height: height ?? this.height,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      caption: caption ?? this.caption,
    );
  }

  @override
  List<Object?> get props => [
    key,
    url,
    gridUrl,
    listUrl,
    imageId,
    shortCode,
    width,
    height,
    aspectRatio,
    caption,
  ];
}

/// Canonical model for a Folio's unified multi-page manuscript (`fanzines/{fanzineId}/manuscript/main`).
///
/// Serves as the Folio-owned source of truth for continuous multi-page Markdown text
/// and its shared pool of keyed image assets (`img01`, `img02`, etc.).
class FolioManuscript extends Equatable {
  /// The unified multi-page Markdown source text.
  final String rawMarkdown;

  /// Shared Folio asset pool mapping keys like `img01`, `img02` to [FolioManuscriptAsset].
  final Map<String, FolioManuscriptAsset> assets;

  /// Layout template identifier (defaults to `'basic_text'`).
  final String templateId;

  /// Soft target/warning threshold for maximum pages in UI (defaults to `24`).
  final int? targetMaxPages;

  /// Optional future-ready flag for rendering running headers on manuscript sheets.
  final bool showRunningHeaders;

  /// Last modification timestamp.
  final DateTime? updatedAt;

  /// Recycled `images/{imageId}` IDs from previously shrunk manuscript slots that can be
  /// reclaimed if the manuscript grows again, preserving social history and avoiding orphaned docs.
  final List<String> recycledManuscriptImageIds;

  const FolioManuscript({
    this.rawMarkdown = '',
    this.assets = const {},
    this.templateId = 'basic_text',
    this.targetMaxPages = 24,
    this.showRunningHeaders = false,
    this.updatedAt,
    this.recycledManuscriptImageIds = const [],
  });

  /// Expands shorthand asset tags (e.g. `{{img01}}`, `{{1|img01|Caption}}`, `{{1|img01|5|Caption}}`)
  /// in [markdownOverride] (or [rawMarkdown]) using the manuscript's [assets] pool in pure Dart,
  /// returning both the expanded text and a fast [toRawOffset] mapper that converts any
  /// character offset in the expanded text back to the exact offset in the raw markdown.
  ({String expanded, int Function(int expandedOffset) toRawOffset})
      expandAssetTagsWithOffsetMap([String? markdownOverride]) {
    final String source = markdownOverride ?? rawMarkdown;
    if (source.isEmpty || assets.isEmpty) {
      return (
        expanded: source,
        toRawOffset: (int offset) => offset.clamp(0, source.length),
      );
    }

    final Map<String, FolioManuscriptAsset> normalizedAssets = {
      for (final entry in assets.entries) entry.key.toLowerCase(): entry.value,
    };

    final tokenRegex = RegExp(
      r'(?:\{\{|\[\[)(?:(\d+)\|([^|]+)\|(.*?)|(\s*[A-Za-z0-9_-]+\s*))(?:\}\}|\]\])',
    );

    final buffer = StringBuffer();
    final List<({int expStart, int expEnd, int rawStart, int rawEnd})> spans =
        [];
    int lastRawPos = 0;

    for (final match in tokenRegex.allMatches(source)) {
      String? replacement;
      final String? templateNum = match.group(1);

      if (templateNum != null) {
        final imgShortCode = match.group(2)?.trim().toLowerCase() ?? '';
        final rest = match.group(3)?.trim() ?? '';
        var captionText = rest;
        String? rowOffset;

        final rowMatch = RegExp(r'^(\d+)\|(.*)$').firstMatch(rest);
        if (rowMatch != null) {
          rowOffset = rowMatch.group(1);
          captionText = rowMatch.group(2)!.trim();
        }

        if ((captionText.startsWith("'") && captionText.endsWith("'")) ||
            (captionText.startsWith('"') && captionText.endsWith('"'))) {
          if (captionText.length >= 2) {
            captionText =
                captionText.substring(1, captionText.length - 1).trim();
          }
        }

        final asset = normalizedAssets[imgShortCode];
        if (asset != null && asset.url.isNotEmpty) {
          final dimSuffix = asset.dimensionSuffix;
          final resolvedCaption =
              captionText.isNotEmpty ? captionText : (asset.caption ?? '');
          if (rowOffset != null) {
            replacement =
                '{{TEMPLATE_$templateNum: ${asset.url} | row=$rowOffset$dimSuffix | $resolvedCaption}}';
          } else {
            replacement =
                '{{TEMPLATE_$templateNum: ${asset.url}$dimSuffix | $resolvedCaption}}';
          }
        }
      } else {
        final shortName = match.group(4)?.trim().toLowerCase() ?? '';
        final asset = normalizedAssets[shortName];
        if (asset != null && asset.url.isNotEmpty) {
          replacement = '{{IMAGE: ${asset.url}${asset.dimensionSuffix}}}';
        }
      }

      if (replacement == null) continue;

      buffer.write(source.substring(lastRawPos, match.start));
      final int expStart = buffer.length;
      buffer.write(replacement);
      final int expEnd = buffer.length;
      spans.add((
        expStart: expStart,
        expEnd: expEnd,
        rawStart: match.start,
        rawEnd: match.end,
      ));
      lastRawPos = match.end;
    }

    buffer.write(source.substring(lastRawPos));
    final String expanded = buffer.toString();

    int mapToRaw(int expandedOffset) {
      if (spans.isEmpty) return expandedOffset.clamp(0, source.length);
      int delta = 0;
      for (final s in spans) {
        if (expandedOffset <= s.expStart) break;
        if (expandedOffset < s.expEnd) {
          return s.rawStart.clamp(0, source.length);
        }
        delta += (s.rawEnd - s.rawStart) - (s.expEnd - s.expStart);
      }
      return (expandedOffset + delta).clamp(0, source.length);
    }

    return (expanded: expanded, toRawOffset: mapToRaw);
  }

  /// Expands shorthand asset tags (e.g. `{{img01}}`, `{{1|img01|Caption}}`, `{{1|img01|5|Caption}}`)
  /// in [markdownOverride] (or [rawMarkdown]) using the manuscript's [assets] pool in pure Dart.
  String expandAssetTags([String? markdownOverride]) {
    return expandAssetTagsWithOffsetMap(markdownOverride).expanded;
  }

  static DateTime? _parseDateTime(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw);
    }
    if (raw is Map) {
      final seconds = raw['seconds'] ?? raw['_seconds'];
      if (seconds is num) {
        return DateTime.fromMillisecondsSinceEpoch((seconds * 1000).toInt());
      }
    }
    return null;
  }

  factory FolioManuscript.fromMap(Map<String, dynamic> map) {
    final rawAssets = map['assets'] ?? map['manuscriptImages'];
    final Map<String, FolioManuscriptAsset> parsedAssets = {};
    if (rawAssets is Map) {
      rawAssets.forEach((k, v) {
        final keyStr = k.toString();
        if (v is Map) {
          parsedAssets[keyStr] = FolioManuscriptAsset.fromMap(
            keyStr,
            Map<String, dynamic>.from(v),
          );
        } else if (v is String) {
          parsedAssets[keyStr] = FolioManuscriptAsset(key: keyStr, url: v);
        }
      });
    }

    return FolioManuscript(
      rawMarkdown: (map['rawMarkdown'] ?? map['manuscriptText'] ?? '').toString(),
      assets: parsedAssets,
      templateId: (map['templateId'] ?? 'basic_text').toString(),
      targetMaxPages: map.containsKey('targetMaxPages')
          ? (map['targetMaxPages'] as num?)?.toInt()
          : ((map['targetPageCount'] as num?)?.toInt() ?? 24),
      showRunningHeaders: map['showRunningHeaders'] == true,
      updatedAt: _parseDateTime(map['updatedAt']),
      recycledManuscriptImageIds: List<String>.from(
        map['recycledManuscriptImageIds'] ?? const [],
      ),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'rawMarkdown': rawMarkdown,
      'manuscriptText': rawMarkdown,
      'assets': {
        for (final entry in assets.entries) entry.key: entry.value.toMap(),
      },
      'templateId': templateId,
      if (targetMaxPages != null) 'targetMaxPages': targetMaxPages,
      'showRunningHeaders': showRunningHeaders,
      if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      if (recycledManuscriptImageIds.isNotEmpty)
        'recycledManuscriptImageIds': recycledManuscriptImageIds,
    };
  }

  factory FolioManuscript.fromJson(String source) =>
      FolioManuscript.fromMap(jsonDecode(source) as Map<String, dynamic>);

  String toJson() => jsonEncode(toMap());

  FolioManuscript copyWith({
    String? rawMarkdown,
    Map<String, FolioManuscriptAsset>? assets,
    String? templateId,
    int? targetMaxPages,
    bool? showRunningHeaders,
    DateTime? updatedAt,
    List<String>? recycledManuscriptImageIds,
  }) {
    return FolioManuscript(
      rawMarkdown: rawMarkdown ?? this.rawMarkdown,
      assets: assets ?? this.assets,
      templateId: templateId ?? this.templateId,
      targetMaxPages: targetMaxPages ?? this.targetMaxPages,
      showRunningHeaders: showRunningHeaders ?? this.showRunningHeaders,
      updatedAt: updatedAt ?? this.updatedAt,
      recycledManuscriptImageIds:
          recycledManuscriptImageIds ?? this.recycledManuscriptImageIds,
    );
  }

  @override
  List<Object?> get props => [
    rawMarkdown,
    assets,
    templateId,
    targetMaxPages,
    showRunningHeaders,
    updatedAt,
    recycledManuscriptImageIds,
  ];
}
