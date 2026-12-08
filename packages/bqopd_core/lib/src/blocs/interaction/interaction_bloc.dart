import 'dart:async';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';

import '../../interfaces/engagement_repository_interface.dart';

abstract class InteractionEvent extends Equatable {
  @override
  List<Object?> get props => [];
}

class ToggleImageLikeRequested extends InteractionEvent {
  final String imageId;
  final String? fanzineId;
  final bool isCurrentlyLiked;
  ToggleImageLikeRequested({required this.imageId, this.fanzineId, required this.isCurrentlyLiked});
}

class LoadCommentsRequested extends InteractionEvent {
  final String imageId;
  LoadCommentsRequested(this.imageId);
}

class _CommentsUpdated extends InteractionEvent {
  final List<Map<String, dynamic>> comments;
  _CommentsUpdated(this.comments);
}

class AddCommentRequested extends InteractionEvent {
  final String imageId;
  final String text;
  final String? fanzineId;
  final String? fanzineTitle;
  final String? fanzineShortCode;
  final String? displayName;
  final String? username;
  final String? replyToCommentId;
  AddCommentRequested({required this.imageId, required this.text, this.fanzineId, this.fanzineTitle, this.fanzineShortCode, this.displayName, this.username, this.replyToCommentId});
}

class DeleteCommentRequested extends InteractionEvent {
  final String commentId;
  final String imageId;
  DeleteCommentRequested(this.commentId, this.imageId);
}

class ToggleCommentLikeRequested extends InteractionEvent {
  final String commentId;
  final bool isCurrentlyLiked;
  ToggleCommentLikeRequested(this.commentId, this.isCurrentlyLiked);
}

class InteractionState extends Equatable {
  final List<Map<String, dynamic>> comments;
  final bool isLoadingComments;
  final String? errorMessage;

  const InteractionState({
    this.comments = const [],
    this.isLoadingComments = false,
    this.errorMessage,
  });

  InteractionState copyWith({
    List<Map<String, dynamic>>? comments,
    bool? isLoadingComments,
    String? errorMessage,
  }) {
    return InteractionState(
      comments: comments ?? this.comments,
      isLoadingComments: isLoadingComments ?? this.isLoadingComments,
      errorMessage: errorMessage,
    );
  }

  @override
  List<Object?> get props => [comments, isLoadingComments, errorMessage];
}

class InteractionBloc extends Bloc<InteractionEvent, InteractionState> {
  final IEngagementRepository _repository;
  StreamSubscription? _commentsSub;

  InteractionBloc({required IEngagementRepository repository})
      : _repository = repository,
        super(const InteractionState()) {
    on<ToggleImageLikeRequested>(_onToggleImageLike);
    on<LoadCommentsRequested>(_onLoadComments);
    on<_CommentsUpdated>(_onCommentsUpdated);
    on<AddCommentRequested>(_onAddComment);
    on<DeleteCommentRequested>(_onDeleteComment);
    on<ToggleCommentLikeRequested>(_onToggleCommentLike);
  }

  Future<void> _onToggleImageLike(ToggleImageLikeRequested event, Emitter<InteractionState> emit) async {
    try {
      await _repository.toggleImageLike(
        imageId: event.imageId,
        fanzineId: event.fanzineId,
        isCurrentlyLiked: event.isCurrentlyLiked,
      );
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onLoadComments(LoadCommentsRequested event, Emitter<InteractionState> emit) async {
    emit(state.copyWith(isLoadingComments: true));
    await _commentsSub?.cancel();
    _commentsSub = _repository.watchImageComments(event.imageId).listen((list) {
      add(_CommentsUpdated(list));
    });
  }

  void _onCommentsUpdated(_CommentsUpdated event, Emitter<InteractionState> emit) {
    emit(state.copyWith(comments: event.comments, isLoadingComments: false));
  }

  Future<void> _onAddComment(AddCommentRequested event, Emitter<InteractionState> emit) async {
    try {
      await _repository.addComment(
        imageId: event.imageId,
        text: event.text,
        fanzineId: event.fanzineId,
        fanzineTitle: event.fanzineTitle,
        fanzineShortCode: event.fanzineShortCode,
        displayName: event.displayName,
        username: event.username,
        replyToCommentId: event.replyToCommentId,
      );
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onDeleteComment(DeleteCommentRequested event, Emitter<InteractionState> emit) async {
    try {
      await _repository.deleteComment(event.commentId, event.imageId);
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> _onToggleCommentLike(ToggleCommentLikeRequested event, Emitter<InteractionState> emit) async {
    try {
      await _repository.toggleCommentLike(event.commentId, event.isCurrentlyLiked);
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  @override
  Future<void> close() {
    _commentsSub?.cancel();
    return super.close();
  }
}