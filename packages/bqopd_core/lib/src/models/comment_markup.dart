import 'dart:convert';
import 'package:equatable/equatable.dart';

/// Canonical author and provenance metadata for a comment or archival letter
/// referenced via `{{COMMENT: id}} ... {{/COMMENT}}` or
/// `{{REPLY: id | to=parentId}} ... {{/REPLY}}`.
class CommentMarkupMetadata extends Equatable {
  final String commentId;
  final String displayName;
  final String? username;
  final String? authorUid;
  final String? location;
  final String? streetLine;
  final String? cityStateZipLine;
  final String? historicalDate;
  final String? replyToCommentId;
  final String? genesisImageId;
  final List<String> printedImageIds;
  final String? printStatus;
  final String? canonicalText;

  const CommentMarkupMetadata({
    required this.commentId,
    this.displayName = '',
    this.username,
    this.authorUid,
    this.location,
    this.streetLine,
    this.cityStateZipLine,
    this.historicalDate,
    this.replyToCommentId,
    this.genesisImageId,
    this.printedImageIds = const [],
    this.printStatus,
    this.canonicalText,
  });

  /// Normalized handle without a leading `@`, or `null` if blank.
  String? get normalizedUsername {
    final clean = (username ?? '').trim().replaceFirst(RegExp(r'^@+'), '');
    return clean.isEmpty ? null : clean;
  }

  /// Resolves the best mailing/location string for entity wikilinks.
  String get effectiveLocation {
    final loc = (location ?? '').trim();
    if (loc.isNotEmpty) return loc;
    final parts = [
      (streetLine ?? '').trim(),
      (cityStateZipLine ?? '').trim(),
    ].where((p) => p.isNotEmpty).toList();
    return parts.join(', ');
  }

  /// Formats the archival author header Markdown matching the platform's
  /// 5-row lettercol header (`### [[Name|user:uid|address:...]]`, `#### @handle`,
  /// street/location, date, and `---`).
  String toHeaderMarkdown({bool isReply = false}) {
    final cleanDisplay = displayName.trim();
    final cleanHandle = normalizedUsername;
    final cleanUid = (authorUid ?? '').trim();
    final cleanStreet = (streetLine ?? '').trim();
    final cleanCityStateZip = (cityStateZipLine ?? '').trim();
    final cleanLoc = (location ?? '').trim();
    final cleanDate = (historicalDate ?? '').trim();
    final fullAddr = effectiveLocation;

    if (isReply) {
      final parts = <String>[];
      if (cleanDisplay.isNotEmpty) {
        final tagParts = <String>[cleanDisplay];
        if (cleanUid.isNotEmpty) tagParts.add('user:$cleanUid');
        if (fullAddr.isNotEmpty) tagParts.add('address:$fullAddr');
        parts.add('[[${tagParts.join('|')}]]');
      } else if (cleanHandle != null) {
        parts.add('@$cleanHandle');
      }
      if (cleanDate.isNotEmpty) {
        parts.add(cleanDate);
      }
      if (parts.isEmpty) return '';
      return '#### Reply — ${parts.join(' · ')}\n{{NO_GAP}}';
    }

    final buffer = StringBuffer();
    bool emittedHeaderRow = false;

    if (cleanDisplay.isNotEmpty) {
      final tagParts = <String>[cleanDisplay];
      if (cleanUid.isNotEmpty) tagParts.add('user:$cleanUid');
      if (fullAddr.isNotEmpty) tagParts.add('address:$fullAddr');
      buffer.writeln('### [[${tagParts.join('|')}]]');
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    }

    if (cleanHandle != null) {
      buffer.writeln('#### @$cleanHandle');
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    }

    if (cleanStreet.isNotEmpty) {
      buffer.writeln(cleanStreet);
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    }

    if (cleanCityStateZip.isNotEmpty) {
      buffer.writeln(cleanCityStateZip);
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    } else if (cleanStreet.isEmpty && cleanLoc.isNotEmpty) {
      buffer.writeln(cleanLoc);
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    }

    if (cleanDate.isNotEmpty) {
      buffer.writeln('#### $cleanDate');
      buffer.writeln('{{NO_GAP}}');
      emittedHeaderRow = true;
    }

    if (emittedHeaderRow) {
      buffer.writeln('---');
    }

    return buffer.toString().trim();
  }

  /// Deterministic fingerprint of resolved author/provenance fields so
  /// [PageLayoutSheet.computeSheetHash] invalidates if comment metadata changes.
  String computeFingerprint() {
    return [
      commentId,
      displayName.trim(),
      normalizedUsername ?? '',
      (authorUid ?? '').trim(),
      (streetLine ?? '').trim(),
      (cityStateZipLine ?? '').trim(),
      (location ?? '').trim(),
      (historicalDate ?? '').trim(),
      (replyToCommentId ?? '').trim(),
    ].join('|');
  }

  factory CommentMarkupMetadata.fromMap(
    String commentId,
    Map<String, dynamic> map,
  ) {
    final resolvedId = (map['commentId'] ?? map['_id'] ?? commentId).toString();
    final rawUid = (map['authorUid'] ?? map['userId'] ?? '').toString().trim();
    return CommentMarkupMetadata(
      commentId: resolvedId,
      displayName: (map['displayName'] ?? '').toString(),
      username: map['username']?.toString(),
      authorUid: rawUid.isEmpty ? null : rawUid,
      location: map['location']?.toString(),
      streetLine: map['streetLine']?.toString(),
      cityStateZipLine: map['cityStateZipLine']?.toString(),
      historicalDate: map['historicalDate']?.toString(),
      replyToCommentId: map['replyToCommentId']?.toString(),
      genesisImageId: map['genesisImageId']?.toString(),
      printedImageIds: List<String>.from(
        (map['printedImageIds'] as List?)?.map((e) => e.toString()) ?? const [],
      ),
      printStatus: map['printStatus']?.toString(),
      canonicalText: (map['canonicalText'] ?? map['text'])?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'commentId': commentId,
      'displayName': displayName,
      if (username != null) 'username': username,
      if (authorUid != null) 'authorUid': authorUid,
      if (location != null) 'location': location,
      if (streetLine != null) 'streetLine': streetLine,
      if (cityStateZipLine != null) 'cityStateZipLine': cityStateZipLine,
      if (historicalDate != null) 'historicalDate': historicalDate,
      if (replyToCommentId != null) 'replyToCommentId': replyToCommentId,
      if (genesisImageId != null) 'genesisImageId': genesisImageId,
      if (printedImageIds.isNotEmpty) 'printedImageIds': printedImageIds,
      if (printStatus != null) 'printStatus': printStatus,
      if (canonicalText != null) 'canonicalText': canonicalText,
    };
  }

  factory CommentMarkupMetadata.fromJson(String commentId, String source) =>
      CommentMarkupMetadata.fromMap(
        commentId,
        jsonDecode(source) as Map<String, dynamic>,
      );

  String toJson() => jsonEncode(toMap());

  @override
  List<Object?> get props => [
    commentId,
    displayName,
    username,
    authorUid,
    location,
    streetLine,
    cityStateZipLine,
    historicalDate,
    replyToCommentId,
    genesisImageId,
    printedImageIds,
    printStatus,
    canonicalText,
  ];
}

/// Represents a single parsed `{{COMMENT: id}} ... {{/COMMENT}}` or
/// `{{REPLY: id | to=parentId}} ... {{/REPLY}}` block inside Markdown.
class ParsedCommentBlock extends Equatable {
  final String commentId;
  final bool isReply;
  final String? replyToCommentId;
  final String body;
  final int startOffset;
  final int endOffset;
  final int bodyStartOffset;
  final int bodyEndOffset;

  const ParsedCommentBlock({
    required this.commentId,
    required this.isReply,
    this.replyToCommentId,
    required this.body,
    required this.startOffset,
    required this.endOffset,
    required this.bodyStartOffset,
    required this.bodyEndOffset,
  });

  @override
  List<Object?> get props => [
    commentId,
    isReply,
    replyToCommentId,
    body,
    startOffset,
    endOffset,
    bodyStartOffset,
    bodyEndOffset,
  ];
}

/// Line-oriented scanner & formatter for paired `{{COMMENT: id}} ... {{/COMMENT}}`
/// and `{{REPLY: id | to=parentId}} ... {{/REPLY}}` blocks.
class CommentMarkupParser {
  static final RegExp openCommentRegex = RegExp(
    r'^\{\{\s*COMMENT\s*:\s*([A-Za-z0-9_-]+)\s*\}\}$',
    caseSensitive: false,
  );

  static final RegExp openReplyRegex = RegExp(
    r'^\{\{\s*REPLY\s*:\s*([A-Za-z0-9_-]+)(?:\s*\|\s*to\s*=\s*([A-Za-z0-9_-]+))?\s*\}\}$',
    caseSensitive: false,
  );

  static final RegExp closeCommentRegex = RegExp(
    r'^\{\{\s*/\s*COMMENT\s*\}\}$',
    caseSensitive: false,
  );

  static final RegExp closeReplyRegex = RegExp(
    r'^\{\{\s*/\s*REPLY\s*\}\}$',
    caseSensitive: false,
  );

  /// Attempts to match an opening `{{COMMENT: id}}` or `{{REPLY: id | to=parentId}}` line.
  static ({String commentId, bool isReply, String? replyToCommentId})?
      matchOpeningTag(String trimmedLine) {
    final mComment = openCommentRegex.firstMatch(trimmedLine);
    if (mComment != null) {
      return (
        commentId: mComment.group(1)!,
        isReply: false,
        replyToCommentId: null,
      );
    }

    final mReply = openReplyRegex.firstMatch(trimmedLine);
    if (mReply != null) {
      return (
        commentId: mReply.group(1)!,
        isReply: true,
        replyToCommentId: mReply.group(2),
      );
    }

    return null;
  }

  /// Returns true if [trimmedLine] closes a `{{COMMENT}}` or `{{REPLY}}` block.
  static bool isClosingTag(String trimmedLine, {bool? expectReply}) {
    if (expectReply == true) {
      return closeReplyRegex.hasMatch(trimmedLine);
    }
    if (expectReply == false) {
      return closeCommentRegex.hasMatch(trimmedLine);
    }
    return closeCommentRegex.hasMatch(trimmedLine) ||
        closeReplyRegex.hasMatch(trimmedLine);
  }

  /// Parses all `{{COMMENT: id}} ... {{/COMMENT}}` and `{{REPLY: id | to=parentId}} ... {{/REPLY}}`
  /// blocks in [markdown], preserving exact character offsets.
  static List<ParsedCommentBlock> parseBlocks(String markdown) {
    if (markdown.isEmpty) return const [];

    final List<ParsedCommentBlock> blocks = [];
    final lines = markdown.split('\n');

    String? activeId;
    bool activeIsReply = false;
    String? activeReplyTo;
    int? blockStartOffset;
    int? bodyStartOffset;
    final List<String> bodyLines = [];
    int cursor = 0;

    void flushUnclosed(int endOffset) {
      if (activeId == null) return;
      final body = bodyLines.join('\n').trim();
      blocks.add(ParsedCommentBlock(
        commentId: activeId!,
        isReply: activeIsReply,
        replyToCommentId: activeReplyTo,
        body: body,
        startOffset: blockStartOffset!,
        endOffset: endOffset,
        bodyStartOffset: bodyStartOffset!,
        bodyEndOffset: endOffset,
      ));
      activeId = null;
      activeIsReply = false;
      activeReplyTo = null;
      blockStartOffset = null;
      bodyStartOffset = null;
      bodyLines.clear();
    }

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final int lineStart = cursor;
      final int lineEnd = lineStart + line.length;
      final int nextLineStart =
          i < lines.length - 1 ? lineEnd + 1 : lineEnd;
      cursor = nextLineStart;

      final trimmed = line.trim();

      if (activeId == null) {
        final open = matchOpeningTag(trimmed);
        if (open != null) {
          activeId = open.commentId;
          activeIsReply = open.isReply;
          activeReplyTo = open.replyToCommentId;
          blockStartOffset = lineStart;
          bodyStartOffset = nextLineStart;
          bodyLines.clear();
        }
        continue;
      }

      if (isClosingTag(trimmed, expectReply: activeIsReply) ||
          isClosingTag(trimmed)) {
        final body = bodyLines.join('\n').trim();
        blocks.add(ParsedCommentBlock(
          commentId: activeId!,
          isReply: activeIsReply,
          replyToCommentId: activeReplyTo,
          body: body,
          startOffset: blockStartOffset!,
          endOffset: lineEnd,
          bodyStartOffset: bodyStartOffset!,
          bodyEndOffset: lineStart > bodyStartOffset! ? lineStart - 1 : lineStart,
        ));
        activeId = null;
        activeIsReply = false;
        activeReplyTo = null;
        blockStartOffset = null;
        bodyStartOffset = null;
        bodyLines.clear();
        continue;
      }

      // Guard against unclosed block followed immediately by another opening tag
      final nestedOpen = matchOpeningTag(trimmed);
      if (nestedOpen != null) {
        flushUnclosed(lineStart > 0 ? lineStart - 1 : 0);
        activeId = nestedOpen.commentId;
        activeIsReply = nestedOpen.isReply;
        activeReplyTo = nestedOpen.replyToCommentId;
        blockStartOffset = lineStart;
        bodyStartOffset = nextLineStart;
        bodyLines.clear();
        continue;
      }

      bodyLines.add(line);
    }

    if (activeId != null) {
      flushUnclosed(markdown.length);
    }

    return blocks;
  }

  /// Extracts unique `commentId`s referenced by `{{COMMENT}}` and `{{REPLY}}`
  /// blocks in [markdown], preserving order of first appearance.
  static List<String> extractReferencedCommentIds(String markdown) {
    final blocks = parseBlocks(markdown);
    if (blocks.isEmpty) return const [];
    final seen = <String>{};
    final ordered = <String>[];
    for (final b in blocks) {
      if (seen.add(b.commentId)) {
        ordered.add(b.commentId);
      }
    }
    return ordered;
  }

  /// Formats a paired `{{COMMENT: id}} ... {{/COMMENT}}` or
  /// `{{REPLY: id | to=parentId}} ... {{/REPLY}}` block cleanly.
  static String formatBlock({
    required String commentId,
    required String body,
    bool isReply = false,
    String? replyToCommentId,
  }) {
    final cleanId = commentId.trim();
    final cleanBody = body.trim();
    final cleanParent = (replyToCommentId ?? '').trim();

    final String openTag;
    final String closeTag;
    if (isReply) {
      openTag = cleanParent.isNotEmpty
          ? '{{REPLY: $cleanId | to=$cleanParent}}'
          : '{{REPLY: $cleanId}}';
      closeTag = '{{/REPLY}}';
    } else {
      openTag = '{{COMMENT: $cleanId}}';
      closeTag = '{{/COMMENT}}';
    }

    if (cleanBody.isEmpty) {
      return '$openTag\n$closeTag';
    }
    return '$openTag\n$cleanBody\n$closeTag';
  }

  /// Replaces the body of the first block matching [commentId] in [markdown],
  /// returning the updated Markdown string (or [markdown] unchanged if not found).
  static String replaceBlockBody(
    String markdown,
    String commentId,
    String newBody,
  ) {
    final blocks = parseBlocks(markdown);
    for (final block in blocks) {
      if (block.commentId == commentId) {
        final replacement = formatBlock(
          commentId: block.commentId,
          body: newBody,
          isReply: block.isReply,
          replyToCommentId: block.replyToCommentId,
        );
        return markdown.replaceRange(
          block.startOffset,
          block.endOffset,
          replacement,
        );
      }
    }
    return markdown;
  }
}
