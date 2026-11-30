import 'package:equatable/equatable.dart';

/// Canonical data model for the Fanzine Page subcollection document.
///
/// Represents an individual folio sheet, carrying asset storage paths,
/// display URLs, template parameters, and pre-rendered static HTML markup.
class FanzinePage extends Equatable {
  final String id;
  final int pageNumber;
  final String? imageId;
  final String? imageUrl;
  final String? gridUrl;
  final String? listUrl;
  final String? storagePath;
  final String status;
  final String? templateId;
  final String? spreadPosition;
  final String sidePreference;
  final int? width;
  final int? height;
  final bool? is5x8;

  /// Raw markdown or transcription text content for search indexing or OCR editing.
  final String? text;

  /// Pre-rendered, frozen static HTML markup ready for instant zero-latency rendering.
  final String? textHtml;

  /// Origin of page flow: `'manuscript'` for pages managed by the Folio's continuous
  /// manuscript compiler; `null` or `'standalone'` for traditional UGC uploads, scans,
  /// covers, or standalone single-page text plates.
  final String? flowSource;

  /// Deterministic hash of the compiled [PageLayoutSheet] commands and resolved asset URLs
  /// for this page. Used to skip redundant server rasterization when unchanged.
  final String? sheetHash;

  /// 0-based index among the compiled manuscript sheets when [flowSource] is `'manuscript'`.
  final int? manuscriptSheetIndex;

  /// Returns true if this page is managed by the Folio's continuous manuscript flow.
  bool get isManuscriptPage => flowSource == 'manuscript';

  const FanzinePage({
    required this.id,
    required this.pageNumber,
    this.imageId,
    this.imageUrl,
    this.gridUrl,
    this.listUrl,
    this.storagePath,
    required this.status,
    this.templateId,
    this.spreadPosition,
    this.sidePreference = 'either',
    this.width,
    this.height,
    this.is5x8,
    this.text,
    this.textHtml,
    this.flowSource,
    this.sheetHash,
    this.manuscriptSheetIndex,
  });

  factory FanzinePage.fromMap(String id, Map<String, dynamic> data) {
    return FanzinePage(
      id: id,
      pageNumber: (data['pageNumber'] as num?)?.toInt() ?? 0,
      imageId: data['imageId'] as String?,
      imageUrl: data['imageUrl'] as String?,
      gridUrl: data['gridUrl'] as String?,
      listUrl: data['listUrl'] as String?,
      storagePath: data['storagePath'] as String?,
      status: (data['status'] ?? 'ready') as String,
      templateId: data['templateId'] as String?,
      spreadPosition: data['spreadPosition'] as String?,
      sidePreference: (data['sidePreference'] ?? 'either') as String,
      width: (data['width'] as num?)?.toInt(),
      height: (data['height'] as num?)?.toInt(),
      is5x8: data['is5x8'] as bool?,
      text: data['text'] as String?,
      textHtml: (data['text_html'] ?? data['textHtml']) as String?,
      flowSource: data['flowSource'] as String?,
      sheetHash: data['sheetHash'] as String?,
      manuscriptSheetIndex: (data['manuscriptSheetIndex'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'pageNumber': pageNumber,
      if (imageId != null) 'imageId': imageId,
      if (imageUrl != null) 'imageUrl': imageUrl,
      if (gridUrl != null) 'gridUrl': gridUrl,
      if (listUrl != null) 'listUrl': listUrl,
      if (storagePath != null) 'storagePath': storagePath,
      'status': status,
      if (templateId != null) 'templateId': templateId,
      if (spreadPosition != null) 'spreadPosition': spreadPosition,
      'sidePreference': sidePreference,
      if (width != null) 'width': width,
      if (height != null) 'height': height,
      if (is5x8 != null) 'is5x8': is5x8,
      if (text != null) 'text': text,
      if (textHtml != null) 'text_html': textHtml,
      if (flowSource != null) 'flowSource': flowSource,
      if (sheetHash != null) 'sheetHash': sheetHash,
      if (manuscriptSheetIndex != null)
        'manuscriptSheetIndex': manuscriptSheetIndex,
    };
  }

  FanzinePage copyWith({
    String? id,
    int? pageNumber,
    String? imageId,
    String? imageUrl,
    String? gridUrl,
    String? listUrl,
    String? storagePath,
    String? status,
    String? templateId,
    String? spreadPosition,
    String? sidePreference,
    int? width,
    int? height,
    bool? is5x8,
    String? text,
    String? textHtml,
    String? flowSource,
    String? sheetHash,
    int? manuscriptSheetIndex,
    bool clearFlowSource = false,
    bool clearSheetHash = false,
    bool clearManuscriptSheetIndex = false,
  }) {
    return FanzinePage(
      id: id ?? this.id,
      pageNumber: pageNumber ?? this.pageNumber,
      imageId: imageId ?? this.imageId,
      imageUrl: imageUrl ?? this.imageUrl,
      gridUrl: gridUrl ?? this.gridUrl,
      listUrl: listUrl ?? this.listUrl,
      storagePath: storagePath ?? this.storagePath,
      status: status ?? this.status,
      templateId: templateId ?? this.templateId,
      spreadPosition: spreadPosition ?? this.spreadPosition,
      sidePreference: sidePreference ?? this.sidePreference,
      width: width ?? this.width,
      height: height ?? this.height,
      is5x8: is5x8 ?? this.is5x8,
      text: text ?? this.text,
      textHtml: textHtml ?? this.textHtml,
      flowSource: clearFlowSource ? null : (flowSource ?? this.flowSource),
      sheetHash: clearSheetHash ? null : (sheetHash ?? this.sheetHash),
      manuscriptSheetIndex: clearManuscriptSheetIndex
          ? null
          : (manuscriptSheetIndex ?? this.manuscriptSheetIndex),
    );
  }

  @override
  List<Object?> get props => [
    id,
    pageNumber,
    imageId,
    imageUrl,
    gridUrl,
    listUrl,
    storagePath,
    status,
    templateId,
    spreadPosition,
    sidePreference,
    width,
    height,
    is5x8,
    text,
    textHtml,
    flowSource,
    sheetHash,
    manuscriptSheetIndex,
  ];
}