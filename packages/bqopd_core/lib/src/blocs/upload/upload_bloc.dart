import 'dart:typed_data';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:image/image.dart' as img;

// Use interface instead of concrete repository
import '../../interfaces/upload_repository_interface.dart';
import '../../utils/image_upload_validator.dart';

abstract class UploadEvent extends Equatable {
  @override
  List<Object?> get props => [];
}

class ImagePicked extends UploadEvent {
  final Uint8List bytes;
  final String fileName;
  ImagePicked(this.bytes, this.fileName);
}

class AddCreatorRequested extends UploadEvent {
  final String handle;
  final String role;
  AddCreatorRequested(this.handle, this.role);
}

class RemoveCreatorRequested extends UploadEvent {
  final int index;
  RemoveCreatorRequested(this.index);
}

class SubmitUploadRequested extends UploadEvent {
  final String userId;
  final String title;
  final String caption;
  final String indicia;
  final List<Map<String, dynamic>> creators;
  final String status;

  SubmitUploadRequested({
    required this.userId,
    required this.title,
    required this.caption,
    required this.indicia,
    required this.creators,
    this.status = 'published',
  });

  @override
  List<Object?> get props => [userId, title, caption, indicia, creators, status];
}

enum UploadStatus { initial, ready, submitting, success, failure }

class UploadState extends Equatable {
  final UploadStatus status;
  final Uint8List? imageBytes;
  final String? fileName;
  final List<Map<String, dynamic>> creators;
  final String? errorMessage;

  const UploadState({
    this.status = UploadStatus.initial,
    this.imageBytes,
    this.fileName,
    this.creators = const [],
    this.errorMessage,
  });

  UploadState copyWith({
    UploadStatus? status,
    Uint8List? imageBytes,
    String? fileName,
    List<Map<String, dynamic>>? creators,
    String? errorMessage,
  }) {
    return UploadState(
      status: status ?? this.status,
      imageBytes: imageBytes ?? this.imageBytes,
      fileName: fileName ?? this.fileName,
      creators: creators ?? this.creators,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [status, imageBytes, fileName, creators, errorMessage];
}

class UploadBloc extends Bloc<UploadEvent, UploadState> {
  final IUploadRepository _repository; // FIXED: Using Interface

  UploadBloc({required IUploadRepository repository})
      : _repository = repository,
        super(const UploadState()) {
    on<ImagePicked>((event, emit) => emit(state.copyWith(
      status: UploadStatus.ready,
      imageBytes: event.bytes,
      fileName: event.fileName,
    )));

    on<AddCreatorRequested>(_onAddCreator);
    on<RemoveCreatorRequested>((event, emit) {
      final newList = List<Map<String, dynamic>>.from(state.creators)..removeAt(event.index);
      emit(state.copyWith(creators: newList));
    });

    on<SubmitUploadRequested>(_onSubmitUpload);
  }

  Future<void> _onAddCreator(AddCreatorRequested event, Emitter<UploadState> emit) async {
    final result = await _repository.lookupUserByHandle(event.handle);
    final String name = result != null ? result['name'] : event.handle;
    final String? uid = result?['uid'];

    final newList = List<Map<String, dynamic>>.from(state.creators)
      ..add({'uid': uid, 'name': name, 'role': event.role});
    emit(state.copyWith(creators: newList));
  }

  Future<void> _onSubmitUpload(SubmitUploadRequested event, Emitter<UploadState> emit) async {
    if (state.imageBytes == null) return;
    emit(state.copyWith(status: UploadStatus.submitting));

    try {
      final String resolvedMime = ImageUploadValidator.resolveMimeType(
        fileName: state.fileName ?? '',
      );
      final String uploadMime =
          resolvedMime.isNotEmpty ? resolvedMime : 'image/jpeg';
      final String path =
          'uploads/${event.userId}/${DateTime.now().millisecondsSinceEpoch}_${state.fileName}';
      final url = await _repository.uploadBytes(
        state.imageBytes!,
        path,
        uploadMime,
      );

      final decodedImage = img.decodeImage(state.imageBytes!);
      final int width = decodedImage?.width ?? 0;
      final int height = decodedImage?.height ?? 0;
      final double ratio = (width > 0 && height > 0) ? width / height : 0.625;
      final bool is5x8 = (ratio >= 0.58 && ratio <= 0.67);

      await _repository.saveImageMetadata({
        'uid': event.userId,
        'uploaderId': event.userId,
        'fileUrl': url,
        'fileName': state.fileName,
        'title': event.title,
        'description': event.caption,
        'status': event.status,
        'tags': {},
        'indicia': event.indicia,
        'creators': event.creators,
        'width': width,
        'height': height,
        'aspectRatio': ratio,
        'is5x8': is5x8,
      });

      emit(state.copyWith(status: UploadStatus.success));
    } catch (e) {
      emit(state.copyWith(status: UploadStatus.failure, errorMessage: e.toString()));
    }
  }
}