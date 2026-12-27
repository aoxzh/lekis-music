// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'events.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$CoreEventDto {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'CoreEventDto()';
}


}

/// @nodoc
class $CoreEventDtoCopyWith<$Res>  {
$CoreEventDtoCopyWith(CoreEventDto _, $Res Function(CoreEventDto) __);
}


/// Adds pattern-matching-related methods to [CoreEventDto].
extension CoreEventDtoPatterns on CoreEventDto {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CoreEventDto_PlaybackChanged value)?  playbackChanged,TResult Function( CoreEventDto_PositionTick value)?  positionTick,TResult Function( CoreEventDto_QueueChanged value)?  queueChanged,TResult Function( CoreEventDto_ScanProgress value)?  scanProgress,TResult Function( CoreEventDto_ScanFinished value)?  scanFinished,TResult Function( CoreEventDto_LibraryChanged value)?  libraryChanged,TResult Function( CoreEventDto_EnrichQueueChanged value)?  enrichQueueChanged,TResult Function( CoreEventDto_EnrichProgress value)?  enrichProgress,TResult Function( CoreEventDto_SyncStatus value)?  syncStatus,TResult Function( CoreEventDto_SourceReachability value)?  sourceReachability,TResult Function( CoreEventDto_ScanFailed value)?  scanFailed,TResult Function( CoreEventDto_PlaybackOptionsChanged value)?  playbackOptionsChanged,TResult Function( CoreEventDto_OfflineProgress value)?  offlineProgress,TResult Function( CoreEventDto_OfflineChanged value)?  offlineChanged,TResult Function( CoreEventDto_OfflineRemoved value)?  offlineRemoved,TResult Function( CoreEventDto_TrackSkipped value)?  trackSkipped,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CoreEventDto_PlaybackChanged() when playbackChanged != null:
return playbackChanged(_that);case CoreEventDto_PositionTick() when positionTick != null:
return positionTick(_that);case CoreEventDto_QueueChanged() when queueChanged != null:
return queueChanged(_that);case CoreEventDto_ScanProgress() when scanProgress != null:
return scanProgress(_that);case CoreEventDto_ScanFinished() when scanFinished != null:
return scanFinished(_that);case CoreEventDto_LibraryChanged() when libraryChanged != null:
return libraryChanged(_that);case CoreEventDto_EnrichQueueChanged() when enrichQueueChanged != null:
return enrichQueueChanged(_that);case CoreEventDto_EnrichProgress() when enrichProgress != null:
return enrichProgress(_that);case CoreEventDto_SyncStatus() when syncStatus != null:
return syncStatus(_that);case CoreEventDto_SourceReachability() when sourceReachability != null:
return sourceReachability(_that);case CoreEventDto_ScanFailed() when scanFailed != null:
return scanFailed(_that);case CoreEventDto_PlaybackOptionsChanged() when playbackOptionsChanged != null:
return playbackOptionsChanged(_that);case CoreEventDto_OfflineProgress() when offlineProgress != null:
return offlineProgress(_that);case CoreEventDto_OfflineChanged() when offlineChanged != null:
return offlineChanged(_that);case CoreEventDto_OfflineRemoved() when offlineRemoved != null:
return offlineRemoved(_that);case CoreEventDto_TrackSkipped() when trackSkipped != null:
return trackSkipped(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CoreEventDto_PlaybackChanged value)  playbackChanged,required TResult Function( CoreEventDto_PositionTick value)  positionTick,required TResult Function( CoreEventDto_QueueChanged value)  queueChanged,required TResult Function( CoreEventDto_ScanProgress value)  scanProgress,required TResult Function( CoreEventDto_ScanFinished value)  scanFinished,required TResult Function( CoreEventDto_LibraryChanged value)  libraryChanged,required TResult Function( CoreEventDto_EnrichQueueChanged value)  enrichQueueChanged,required TResult Function( CoreEventDto_EnrichProgress value)  enrichProgress,required TResult Function( CoreEventDto_SyncStatus value)  syncStatus,required TResult Function( CoreEventDto_SourceReachability value)  sourceReachability,required TResult Function( CoreEventDto_ScanFailed value)  scanFailed,required TResult Function( CoreEventDto_PlaybackOptionsChanged value)  playbackOptionsChanged,required TResult Function( CoreEventDto_OfflineProgress value)  offlineProgress,required TResult Function( CoreEventDto_OfflineChanged value)  offlineChanged,required TResult Function( CoreEventDto_OfflineRemoved value)  offlineRemoved,required TResult Function( CoreEventDto_TrackSkipped value)  trackSkipped,}){
final _that = this;
switch (_that) {
case CoreEventDto_PlaybackChanged():
return playbackChanged(_that);case CoreEventDto_PositionTick():
return positionTick(_that);case CoreEventDto_QueueChanged():
return queueChanged(_that);case CoreEventDto_ScanProgress():
return scanProgress(_that);case CoreEventDto_ScanFinished():
return scanFinished(_that);case CoreEventDto_LibraryChanged():
return libraryChanged(_that);case CoreEventDto_EnrichQueueChanged():
return enrichQueueChanged(_that);case CoreEventDto_EnrichProgress():
return enrichProgress(_that);case CoreEventDto_SyncStatus():
return syncStatus(_that);case CoreEventDto_SourceReachability():
return sourceReachability(_that);case CoreEventDto_ScanFailed():
return scanFailed(_that);case CoreEventDto_PlaybackOptionsChanged():
return playbackOptionsChanged(_that);case CoreEventDto_OfflineProgress():
return offlineProgress(_that);case CoreEventDto_OfflineChanged():
return offlineChanged(_that);case CoreEventDto_OfflineRemoved():
return offlineRemoved(_that);case CoreEventDto_TrackSkipped():
return trackSkipped(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CoreEventDto_PlaybackChanged value)?  playbackChanged,TResult? Function( CoreEventDto_PositionTick value)?  positionTick,TResult? Function( CoreEventDto_QueueChanged value)?  queueChanged,TResult? Function( CoreEventDto_ScanProgress value)?  scanProgress,TResult? Function( CoreEventDto_ScanFinished value)?  scanFinished,TResult? Function( CoreEventDto_LibraryChanged value)?  libraryChanged,TResult? Function( CoreEventDto_EnrichQueueChanged value)?  enrichQueueChanged,TResult? Function( CoreEventDto_EnrichProgress value)?  enrichProgress,TResult? Function( CoreEventDto_SyncStatus value)?  syncStatus,TResult? Function( CoreEventDto_SourceReachability value)?  sourceReachability,TResult? Function( CoreEventDto_ScanFailed value)?  scanFailed,TResult? Function( CoreEventDto_PlaybackOptionsChanged value)?  playbackOptionsChanged,TResult? Function( CoreEventDto_OfflineProgress value)?  offlineProgress,TResult? Function( CoreEventDto_OfflineChanged value)?  offlineChanged,TResult? Function( CoreEventDto_OfflineRemoved value)?  offlineRemoved,TResult? Function( CoreEventDto_TrackSkipped value)?  trackSkipped,}){
final _that = this;
switch (_that) {
case CoreEventDto_PlaybackChanged() when playbackChanged != null:
return playbackChanged(_that);case CoreEventDto_PositionTick() when positionTick != null:
return positionTick(_that);case CoreEventDto_QueueChanged() when queueChanged != null:
return queueChanged(_that);case CoreEventDto_ScanProgress() when scanProgress != null:
return scanProgress(_that);case CoreEventDto_ScanFinished() when scanFinished != null:
return scanFinished(_that);case CoreEventDto_LibraryChanged() when libraryChanged != null:
return libraryChanged(_that);case CoreEventDto_EnrichQueueChanged() when enrichQueueChanged != null:
return enrichQueueChanged(_that);case CoreEventDto_EnrichProgress() when enrichProgress != null:
return enrichProgress(_that);case CoreEventDto_SyncStatus() when syncStatus != null:
return syncStatus(_that);case CoreEventDto_SourceReachability() when sourceReachability != null:
return sourceReachability(_that);case CoreEventDto_ScanFailed() when scanFailed != null:
return scanFailed(_that);case CoreEventDto_PlaybackOptionsChanged() when playbackOptionsChanged != null:
return playbackOptionsChanged(_that);case CoreEventDto_OfflineProgress() when offlineProgress != null:
return offlineProgress(_that);case CoreEventDto_OfflineChanged() when offlineChanged != null:
return offlineChanged(_that);case CoreEventDto_OfflineRemoved() when offlineRemoved != null:
return offlineRemoved(_that);case CoreEventDto_TrackSkipped() when trackSkipped != null:
return trackSkipped(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( PlaybackStateDto state,  PlatformInt64? trackId,  BigInt positionMs,  BigInt durationMs)?  playbackChanged,TResult Function( BigInt positionMs,  BigInt bufferedMs)?  positionTick,TResult Function( int length,  int? currentIndex)?  queueChanged,TResult Function( PlatformInt64 sourceId,  ScanPhaseDto phase,  BigInt done,  BigInt? total)?  scanProgress,TResult Function( PlatformInt64 sourceId,  BigInt added,  BigInt updated,  BigInt removed)?  scanFinished,TResult Function( LibraryScopeDto scope)?  libraryChanged,TResult Function( int pending)?  enrichQueueChanged,TResult Function( int completed,  int total,  int autoApplied,  int queued,  String? currentTitle,  bool done,  bool cancelled)?  enrichProgress,TResult Function( SyncStateDto state)?  syncStatus,TResult Function( PlatformInt64 sourceId,  bool reachable)?  sourceReachability,TResult Function( PlatformInt64 sourceId,  ErrorKind kind,  String detail)?  scanFailed,TResult Function( RepeatModeDto repeat,  ShuffleModeDto shuffle,  double volume,  bool gapless)?  playbackOptionsChanged,TResult Function( PlatformInt64 trackId,  BigInt downloaded,  BigInt? total)?  offlineProgress,TResult Function( PlatformInt64 trackId,  OfflineStateDto state,  String? error)?  offlineChanged,TResult Function( PlatformInt64 trackId)?  offlineRemoved,TResult Function( PlatformInt64 trackId,  String title,  String reason)?  trackSkipped,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CoreEventDto_PlaybackChanged() when playbackChanged != null:
return playbackChanged(_that.state,_that.trackId,_that.positionMs,_that.durationMs);case CoreEventDto_PositionTick() when positionTick != null:
return positionTick(_that.positionMs,_that.bufferedMs);case CoreEventDto_QueueChanged() when queueChanged != null:
return queueChanged(_that.length,_that.currentIndex);case CoreEventDto_ScanProgress() when scanProgress != null:
return scanProgress(_that.sourceId,_that.phase,_that.done,_that.total);case CoreEventDto_ScanFinished() when scanFinished != null:
return scanFinished(_that.sourceId,_that.added,_that.updated,_that.removed);case CoreEventDto_LibraryChanged() when libraryChanged != null:
return libraryChanged(_that.scope);case CoreEventDto_EnrichQueueChanged() when enrichQueueChanged != null:
return enrichQueueChanged(_that.pending);case CoreEventDto_EnrichProgress() when enrichProgress != null:
return enrichProgress(_that.completed,_that.total,_that.autoApplied,_that.queued,_that.currentTitle,_that.done,_that.cancelled);case CoreEventDto_SyncStatus() when syncStatus != null:
return syncStatus(_that.state);case CoreEventDto_SourceReachability() when sourceReachability != null:
return sourceReachability(_that.sourceId,_that.reachable);case CoreEventDto_ScanFailed() when scanFailed != null:
return scanFailed(_that.sourceId,_that.kind,_that.detail);case CoreEventDto_PlaybackOptionsChanged() when playbackOptionsChanged != null:
return playbackOptionsChanged(_that.repeat,_that.shuffle,_that.volume,_that.gapless);case CoreEventDto_OfflineProgress() when offlineProgress != null:
return offlineProgress(_that.trackId,_that.downloaded,_that.total);case CoreEventDto_OfflineChanged() when offlineChanged != null:
return offlineChanged(_that.trackId,_that.state,_that.error);case CoreEventDto_OfflineRemoved() when offlineRemoved != null:
return offlineRemoved(_that.trackId);case CoreEventDto_TrackSkipped() when trackSkipped != null:
return trackSkipped(_that.trackId,_that.title,_that.reason);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( PlaybackStateDto state,  PlatformInt64? trackId,  BigInt positionMs,  BigInt durationMs)  playbackChanged,required TResult Function( BigInt positionMs,  BigInt bufferedMs)  positionTick,required TResult Function( int length,  int? currentIndex)  queueChanged,required TResult Function( PlatformInt64 sourceId,  ScanPhaseDto phase,  BigInt done,  BigInt? total)  scanProgress,required TResult Function( PlatformInt64 sourceId,  BigInt added,  BigInt updated,  BigInt removed)  scanFinished,required TResult Function( LibraryScopeDto scope)  libraryChanged,required TResult Function( int pending)  enrichQueueChanged,required TResult Function( int completed,  int total,  int autoApplied,  int queued,  String? currentTitle,  bool done,  bool cancelled)  enrichProgress,required TResult Function( SyncStateDto state)  syncStatus,required TResult Function( PlatformInt64 sourceId,  bool reachable)  sourceReachability,required TResult Function( PlatformInt64 sourceId,  ErrorKind kind,  String detail)  scanFailed,required TResult Function( RepeatModeDto repeat,  ShuffleModeDto shuffle,  double volume,  bool gapless)  playbackOptionsChanged,required TResult Function( PlatformInt64 trackId,  BigInt downloaded,  BigInt? total)  offlineProgress,required TResult Function( PlatformInt64 trackId,  OfflineStateDto state,  String? error)  offlineChanged,required TResult Function( PlatformInt64 trackId)  offlineRemoved,required TResult Function( PlatformInt64 trackId,  String title,  String reason)  trackSkipped,}) {final _that = this;
switch (_that) {
case CoreEventDto_PlaybackChanged():
return playbackChanged(_that.state,_that.trackId,_that.positionMs,_that.durationMs);case CoreEventDto_PositionTick():
return positionTick(_that.positionMs,_that.bufferedMs);case CoreEventDto_QueueChanged():
return queueChanged(_that.length,_that.currentIndex);case CoreEventDto_ScanProgress():
return scanProgress(_that.sourceId,_that.phase,_that.done,_that.total);case CoreEventDto_ScanFinished():
return scanFinished(_that.sourceId,_that.added,_that.updated,_that.removed);case CoreEventDto_LibraryChanged():
return libraryChanged(_that.scope);case CoreEventDto_EnrichQueueChanged():
return enrichQueueChanged(_that.pending);case CoreEventDto_EnrichProgress():
return enrichProgress(_that.completed,_that.total,_that.autoApplied,_that.queued,_that.currentTitle,_that.done,_that.cancelled);case CoreEventDto_SyncStatus():
return syncStatus(_that.state);case CoreEventDto_SourceReachability():
return sourceReachability(_that.sourceId,_that.reachable);case CoreEventDto_ScanFailed():
return scanFailed(_that.sourceId,_that.kind,_that.detail);case CoreEventDto_PlaybackOptionsChanged():
return playbackOptionsChanged(_that.repeat,_that.shuffle,_that.volume,_that.gapless);case CoreEventDto_OfflineProgress():
return offlineProgress(_that.trackId,_that.downloaded,_that.total);case CoreEventDto_OfflineChanged():
return offlineChanged(_that.trackId,_that.state,_that.error);case CoreEventDto_OfflineRemoved():
return offlineRemoved(_that.trackId);case CoreEventDto_TrackSkipped():
return trackSkipped(_that.trackId,_that.title,_that.reason);}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( PlaybackStateDto state,  PlatformInt64? trackId,  BigInt positionMs,  BigInt durationMs)?  playbackChanged,TResult? Function( BigInt positionMs,  BigInt bufferedMs)?  positionTick,TResult? Function( int length,  int? currentIndex)?  queueChanged,TResult? Function( PlatformInt64 sourceId,  ScanPhaseDto phase,  BigInt done,  BigInt? total)?  scanProgress,TResult? Function( PlatformInt64 sourceId,  BigInt added,  BigInt updated,  BigInt removed)?  scanFinished,TResult? Function( LibraryScopeDto scope)?  libraryChanged,TResult? Function( int pending)?  enrichQueueChanged,TResult? Function( int completed,  int total,  int autoApplied,  int queued,  String? currentTitle,  bool done,  bool cancelled)?  enrichProgress,TResult? Function( SyncStateDto state)?  syncStatus,TResult? Function( PlatformInt64 sourceId,  bool reachable)?  sourceReachability,TResult? Function( PlatformInt64 sourceId,  ErrorKind kind,  String detail)?  scanFailed,TResult? Function( RepeatModeDto repeat,  ShuffleModeDto shuffle,  double volume,  bool gapless)?  playbackOptionsChanged,TResult? Function( PlatformInt64 trackId,  BigInt downloaded,  BigInt? total)?  offlineProgress,TResult? Function( PlatformInt64 trackId,  OfflineStateDto state,  String? error)?  offlineChanged,TResult? Function( PlatformInt64 trackId)?  offlineRemoved,TResult? Function( PlatformInt64 trackId,  String title,  String reason)?  trackSkipped,}) {final _that = this;
switch (_that) {
case CoreEventDto_PlaybackChanged() when playbackChanged != null:
return playbackChanged(_that.state,_that.trackId,_that.positionMs,_that.durationMs);case CoreEventDto_PositionTick() when positionTick != null:
return positionTick(_that.positionMs,_that.bufferedMs);case CoreEventDto_QueueChanged() when queueChanged != null:
return queueChanged(_that.length,_that.currentIndex);case CoreEventDto_ScanProgress() when scanProgress != null:
return scanProgress(_that.sourceId,_that.phase,_that.done,_that.total);case CoreEventDto_ScanFinished() when scanFinished != null:
return scanFinished(_that.sourceId,_that.added,_that.updated,_that.removed);case CoreEventDto_LibraryChanged() when libraryChanged != null:
return libraryChanged(_that.scope);case CoreEventDto_EnrichQueueChanged() when enrichQueueChanged != null:
return enrichQueueChanged(_that.pending);case CoreEventDto_EnrichProgress() when enrichProgress != null:
return enrichProgress(_that.completed,_that.total,_that.autoApplied,_that.queued,_that.currentTitle,_that.done,_that.cancelled);case CoreEventDto_SyncStatus() when syncStatus != null:
return syncStatus(_that.state);case CoreEventDto_SourceReachability() when sourceReachability != null:
return sourceReachability(_that.sourceId,_that.reachable);case CoreEventDto_ScanFailed() when scanFailed != null:
return scanFailed(_that.sourceId,_that.kind,_that.detail);case CoreEventDto_PlaybackOptionsChanged() when playbackOptionsChanged != null:
return playbackOptionsChanged(_that.repeat,_that.shuffle,_that.volume,_that.gapless);case CoreEventDto_OfflineProgress() when offlineProgress != null:
return offlineProgress(_that.trackId,_that.downloaded,_that.total);case CoreEventDto_OfflineChanged() when offlineChanged != null:
return offlineChanged(_that.trackId,_that.state,_that.error);case CoreEventDto_OfflineRemoved() when offlineRemoved != null:
return offlineRemoved(_that.trackId);case CoreEventDto_TrackSkipped() when trackSkipped != null:
return trackSkipped(_that.trackId,_that.title,_that.reason);case _:
  return null;

}
}

}

/// @nodoc


class CoreEventDto_PlaybackChanged extends CoreEventDto {
  const CoreEventDto_PlaybackChanged({required this.state, this.trackId, required this.positionMs, required this.durationMs}): super._();
  

 final  PlaybackStateDto state;
 final  PlatformInt64? trackId;
 final  BigInt positionMs;
 final  BigInt durationMs;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_PlaybackChangedCopyWith<CoreEventDto_PlaybackChanged> get copyWith => _$CoreEventDto_PlaybackChangedCopyWithImpl<CoreEventDto_PlaybackChanged>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_PlaybackChanged&&(identical(other.state, state) || other.state == state)&&(identical(other.trackId, trackId) || other.trackId == trackId)&&(identical(other.positionMs, positionMs) || other.positionMs == positionMs)&&(identical(other.durationMs, durationMs) || other.durationMs == durationMs));
}


@override
int get hashCode {
    return Object.hash(runtimeType,state,trackId,positionMs,durationMs);
}

@override
String toString() {
    return 'CoreEventDto.playbackChanged(state: $state, trackId: $trackId, positionMs: $positionMs, durationMs: $durationMs)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_PlaybackChangedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_PlaybackChangedCopyWith(CoreEventDto_PlaybackChanged value, $Res Function(CoreEventDto_PlaybackChanged) _then) = _$CoreEventDto_PlaybackChangedCopyWithImpl;
@useResult
$Res call({
 PlaybackStateDto state, PlatformInt64? trackId, BigInt positionMs, BigInt durationMs
});




}
/// @nodoc
class _$CoreEventDto_PlaybackChangedCopyWithImpl<$Res>
    implements $CoreEventDto_PlaybackChangedCopyWith<$Res> {
  _$CoreEventDto_PlaybackChangedCopyWithImpl(this._self, this._then);

  final CoreEventDto_PlaybackChanged _self;
  final $Res Function(CoreEventDto_PlaybackChanged) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? state = null,Object? trackId = freezed,Object? positionMs = null,Object? durationMs = null,}) {
  return _then(CoreEventDto_PlaybackChanged(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as PlaybackStateDto,trackId: freezed == trackId ? _self.trackId : trackId // ignore: cast_nullable_to_non_nullable
as PlatformInt64?,positionMs: null == positionMs ? _self.positionMs : positionMs // ignore: cast_nullable_to_non_nullable
as BigInt,durationMs: null == durationMs ? _self.durationMs : durationMs // ignore: cast_nullable_to_non_nullable
as BigInt,
  ));
}


}

/// @nodoc


class CoreEventDto_PositionTick extends CoreEventDto {
  const CoreEventDto_PositionTick({required this.positionMs, required this.bufferedMs}): super._();
  

 final  BigInt positionMs;
 final  BigInt bufferedMs;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_PositionTickCopyWith<CoreEventDto_PositionTick> get copyWith => _$CoreEventDto_PositionTickCopyWithImpl<CoreEventDto_PositionTick>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_PositionTick&&(identical(other.positionMs, positionMs) || other.positionMs == positionMs)&&(identical(other.bufferedMs, bufferedMs) || other.bufferedMs == bufferedMs));
}


@override
int get hashCode {
    return Object.hash(runtimeType,positionMs,bufferedMs);
}

@override
String toString() {
    return 'CoreEventDto.positionTick(positionMs: $positionMs, bufferedMs: $bufferedMs)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_PositionTickCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_PositionTickCopyWith(CoreEventDto_PositionTick value, $Res Function(CoreEventDto_PositionTick) _then) = _$CoreEventDto_PositionTickCopyWithImpl;
@useResult
$Res call({
 BigInt positionMs, BigInt bufferedMs
});




}
/// @nodoc
class _$CoreEventDto_PositionTickCopyWithImpl<$Res>
    implements $CoreEventDto_PositionTickCopyWith<$Res> {
  _$CoreEventDto_PositionTickCopyWithImpl(this._self, this._then);

  final CoreEventDto_PositionTick _self;
  final $Res Function(CoreEventDto_PositionTick) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? positionMs = null,Object? bufferedMs = null,}) {
  return _then(CoreEventDto_PositionTick(
positionMs: null == positionMs ? _self.positionMs : positionMs // ignore: cast_nullable_to_non_nullable
as BigInt,bufferedMs: null == bufferedMs ? _self.bufferedMs : bufferedMs // ignore: cast_nullable_to_non_nullable
as BigInt,
  ));
}


}

/// @nodoc


class CoreEventDto_QueueChanged extends CoreEventDto {
  const CoreEventDto_QueueChanged({required this.length, this.currentIndex}): super._();
  

 final  int length;
 final  int? currentIndex;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_QueueChangedCopyWith<CoreEventDto_QueueChanged> get copyWith => _$CoreEventDto_QueueChangedCopyWithImpl<CoreEventDto_QueueChanged>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_QueueChanged&&(identical(other.length, length) || other.length == length)&&(identical(other.currentIndex, currentIndex) || other.currentIndex == currentIndex));
}


@override
int get hashCode {
    return Object.hash(runtimeType,length,currentIndex);
}

@override
String toString() {
    return 'CoreEventDto.queueChanged(length: $length, currentIndex: $currentIndex)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_QueueChangedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_QueueChangedCopyWith(CoreEventDto_QueueChanged value, $Res Function(CoreEventDto_QueueChanged) _then) = _$CoreEventDto_QueueChangedCopyWithImpl;
@useResult
$Res call({
 int length, int? currentIndex
});




}
/// @nodoc
class _$CoreEventDto_QueueChangedCopyWithImpl<$Res>
    implements $CoreEventDto_QueueChangedCopyWith<$Res> {
  _$CoreEventDto_QueueChangedCopyWithImpl(this._self, this._then);

  final CoreEventDto_QueueChanged _self;
  final $Res Function(CoreEventDto_QueueChanged) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? length = null,Object? currentIndex = freezed,}) {
  return _then(CoreEventDto_QueueChanged(
length: null == length ? _self.length : length // ignore: cast_nullable_to_non_nullable
as int,currentIndex: freezed == currentIndex ? _self.currentIndex : currentIndex // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

/// @nodoc


class CoreEventDto_ScanProgress extends CoreEventDto {
  const CoreEventDto_ScanProgress({required this.sourceId, required this.phase, required this.done, this.total}): super._();
  

 final  PlatformInt64 sourceId;
 final  ScanPhaseDto phase;
 final  BigInt done;
 final  BigInt? total;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_ScanProgressCopyWith<CoreEventDto_ScanProgress> get copyWith => _$CoreEventDto_ScanProgressCopyWithImpl<CoreEventDto_ScanProgress>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_ScanProgress&&(identical(other.sourceId, sourceId) || other.sourceId == sourceId)&&(identical(other.phase, phase) || other.phase == phase)&&(identical(other.done, done) || other.done == done)&&(identical(other.total, total) || other.total == total));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sourceId,phase,done,total);
}

@override
String toString() {
    return 'CoreEventDto.scanProgress(sourceId: $sourceId, phase: $phase, done: $done, total: $total)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_ScanProgressCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_ScanProgressCopyWith(CoreEventDto_ScanProgress value, $Res Function(CoreEventDto_ScanProgress) _then) = _$CoreEventDto_ScanProgressCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 sourceId, ScanPhaseDto phase, BigInt done, BigInt? total
});




}
/// @nodoc
class _$CoreEventDto_ScanProgressCopyWithImpl<$Res>
    implements $CoreEventDto_ScanProgressCopyWith<$Res> {
  _$CoreEventDto_ScanProgressCopyWithImpl(this._self, this._then);

  final CoreEventDto_ScanProgress _self;
  final $Res Function(CoreEventDto_ScanProgress) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sourceId = null,Object? phase = null,Object? done = null,Object? total = freezed,}) {
  return _then(CoreEventDto_ScanProgress(
sourceId: null == sourceId ? _self.sourceId : sourceId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,phase: null == phase ? _self.phase : phase // ignore: cast_nullable_to_non_nullable
as ScanPhaseDto,done: null == done ? _self.done : done // ignore: cast_nullable_to_non_nullable
as BigInt,total: freezed == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as BigInt?,
  ));
}


}

/// @nodoc


class CoreEventDto_ScanFinished extends CoreEventDto {
  const CoreEventDto_ScanFinished({required this.sourceId, required this.added, required this.updated, required this.removed}): super._();
  

 final  PlatformInt64 sourceId;
 final  BigInt added;
 final  BigInt updated;
 final  BigInt removed;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_ScanFinishedCopyWith<CoreEventDto_ScanFinished> get copyWith => _$CoreEventDto_ScanFinishedCopyWithImpl<CoreEventDto_ScanFinished>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_ScanFinished&&(identical(other.sourceId, sourceId) || other.sourceId == sourceId)&&(identical(other.added, added) || other.added == added)&&(identical(other.updated, updated) || other.updated == updated)&&(identical(other.removed, removed) || other.removed == removed));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sourceId,added,updated,removed);
}

@override
String toString() {
    return 'CoreEventDto.scanFinished(sourceId: $sourceId, added: $added, updated: $updated, removed: $removed)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_ScanFinishedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_ScanFinishedCopyWith(CoreEventDto_ScanFinished value, $Res Function(CoreEventDto_ScanFinished) _then) = _$CoreEventDto_ScanFinishedCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 sourceId, BigInt added, BigInt updated, BigInt removed
});




}
/// @nodoc
class _$CoreEventDto_ScanFinishedCopyWithImpl<$Res>
    implements $CoreEventDto_ScanFinishedCopyWith<$Res> {
  _$CoreEventDto_ScanFinishedCopyWithImpl(this._self, this._then);

  final CoreEventDto_ScanFinished _self;
  final $Res Function(CoreEventDto_ScanFinished) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sourceId = null,Object? added = null,Object? updated = null,Object? removed = null,}) {
  return _then(CoreEventDto_ScanFinished(
sourceId: null == sourceId ? _self.sourceId : sourceId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,added: null == added ? _self.added : added // ignore: cast_nullable_to_non_nullable
as BigInt,updated: null == updated ? _self.updated : updated // ignore: cast_nullable_to_non_nullable
as BigInt,removed: null == removed ? _self.removed : removed // ignore: cast_nullable_to_non_nullable
as BigInt,
  ));
}


}

/// @nodoc


class CoreEventDto_LibraryChanged extends CoreEventDto {
  const CoreEventDto_LibraryChanged({required this.scope}): super._();
  

 final  LibraryScopeDto scope;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_LibraryChangedCopyWith<CoreEventDto_LibraryChanged> get copyWith => _$CoreEventDto_LibraryChangedCopyWithImpl<CoreEventDto_LibraryChanged>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_LibraryChanged&&(identical(other.scope, scope) || other.scope == scope));
}


@override
int get hashCode {
    return Object.hash(runtimeType,scope);
}

@override
String toString() {
    return 'CoreEventDto.libraryChanged(scope: $scope)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_LibraryChangedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_LibraryChangedCopyWith(CoreEventDto_LibraryChanged value, $Res Function(CoreEventDto_LibraryChanged) _then) = _$CoreEventDto_LibraryChangedCopyWithImpl;
@useResult
$Res call({
 LibraryScopeDto scope
});




}
/// @nodoc
class _$CoreEventDto_LibraryChangedCopyWithImpl<$Res>
    implements $CoreEventDto_LibraryChangedCopyWith<$Res> {
  _$CoreEventDto_LibraryChangedCopyWithImpl(this._self, this._then);

  final CoreEventDto_LibraryChanged _self;
  final $Res Function(CoreEventDto_LibraryChanged) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? scope = null,}) {
  return _then(CoreEventDto_LibraryChanged(
scope: null == scope ? _self.scope : scope // ignore: cast_nullable_to_non_nullable
as LibraryScopeDto,
  ));
}


}

/// @nodoc


class CoreEventDto_EnrichQueueChanged extends CoreEventDto {
  const CoreEventDto_EnrichQueueChanged({required this.pending}): super._();
  

 final  int pending;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_EnrichQueueChangedCopyWith<CoreEventDto_EnrichQueueChanged> get copyWith => _$CoreEventDto_EnrichQueueChangedCopyWithImpl<CoreEventDto_EnrichQueueChanged>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_EnrichQueueChanged&&(identical(other.pending, pending) || other.pending == pending));
}


@override
int get hashCode {
    return Object.hash(runtimeType,pending);
}

@override
String toString() {
    return 'CoreEventDto.enrichQueueChanged(pending: $pending)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_EnrichQueueChangedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_EnrichQueueChangedCopyWith(CoreEventDto_EnrichQueueChanged value, $Res Function(CoreEventDto_EnrichQueueChanged) _then) = _$CoreEventDto_EnrichQueueChangedCopyWithImpl;
@useResult
$Res call({
 int pending
});




}
/// @nodoc
class _$CoreEventDto_EnrichQueueChangedCopyWithImpl<$Res>
    implements $CoreEventDto_EnrichQueueChangedCopyWith<$Res> {
  _$CoreEventDto_EnrichQueueChangedCopyWithImpl(this._self, this._then);

  final CoreEventDto_EnrichQueueChanged _self;
  final $Res Function(CoreEventDto_EnrichQueueChanged) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? pending = null,}) {
  return _then(CoreEventDto_EnrichQueueChanged(
pending: null == pending ? _self.pending : pending // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc


class CoreEventDto_EnrichProgress extends CoreEventDto {
  const CoreEventDto_EnrichProgress({required this.completed, required this.total, required this.autoApplied, required this.queued, this.currentTitle, required this.done, required this.cancelled}): super._();
  

 final  int completed;
 final  int total;
 final  int autoApplied;
 final  int queued;
 final  String? currentTitle;
 final  bool done;
 final  bool cancelled;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_EnrichProgressCopyWith<CoreEventDto_EnrichProgress> get copyWith => _$CoreEventDto_EnrichProgressCopyWithImpl<CoreEventDto_EnrichProgress>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_EnrichProgress&&(identical(other.completed, completed) || other.completed == completed)&&(identical(other.total, total) || other.total == total)&&(identical(other.autoApplied, autoApplied) || other.autoApplied == autoApplied)&&(identical(other.queued, queued) || other.queued == queued)&&(identical(other.currentTitle, currentTitle) || other.currentTitle == currentTitle)&&(identical(other.done, done) || other.done == done)&&(identical(other.cancelled, cancelled) || other.cancelled == cancelled));
}


@override
int get hashCode {
    return Object.hash(runtimeType,completed,total,autoApplied,queued,currentTitle,done,cancelled);
}

@override
String toString() {
    return 'CoreEventDto.enrichProgress(completed: $completed, total: $total, autoApplied: $autoApplied, queued: $queued, currentTitle: $currentTitle, done: $done, cancelled: $cancelled)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_EnrichProgressCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_EnrichProgressCopyWith(CoreEventDto_EnrichProgress value, $Res Function(CoreEventDto_EnrichProgress) _then) = _$CoreEventDto_EnrichProgressCopyWithImpl;
@useResult
$Res call({
 int completed, int total, int autoApplied, int queued, String? currentTitle, bool done, bool cancelled
});




}
/// @nodoc
class _$CoreEventDto_EnrichProgressCopyWithImpl<$Res>
    implements $CoreEventDto_EnrichProgressCopyWith<$Res> {
  _$CoreEventDto_EnrichProgressCopyWithImpl(this._self, this._then);

  final CoreEventDto_EnrichProgress _self;
  final $Res Function(CoreEventDto_EnrichProgress) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? completed = null,Object? total = null,Object? autoApplied = null,Object? queued = null,Object? currentTitle = freezed,Object? done = null,Object? cancelled = null,}) {
  return _then(CoreEventDto_EnrichProgress(
completed: null == completed ? _self.completed : completed // ignore: cast_nullable_to_non_nullable
as int,total: null == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as int,autoApplied: null == autoApplied ? _self.autoApplied : autoApplied // ignore: cast_nullable_to_non_nullable
as int,queued: null == queued ? _self.queued : queued // ignore: cast_nullable_to_non_nullable
as int,currentTitle: freezed == currentTitle ? _self.currentTitle : currentTitle // ignore: cast_nullable_to_non_nullable
as String?,done: null == done ? _self.done : done // ignore: cast_nullable_to_non_nullable
as bool,cancelled: null == cancelled ? _self.cancelled : cancelled // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class CoreEventDto_SyncStatus extends CoreEventDto {
  const CoreEventDto_SyncStatus({required this.state}): super._();
  

 final  SyncStateDto state;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_SyncStatusCopyWith<CoreEventDto_SyncStatus> get copyWith => _$CoreEventDto_SyncStatusCopyWithImpl<CoreEventDto_SyncStatus>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_SyncStatus&&(identical(other.state, state) || other.state == state));
}


@override
int get hashCode {
    return Object.hash(runtimeType,state);
}

@override
String toString() {
    return 'CoreEventDto.syncStatus(state: $state)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_SyncStatusCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_SyncStatusCopyWith(CoreEventDto_SyncStatus value, $Res Function(CoreEventDto_SyncStatus) _then) = _$CoreEventDto_SyncStatusCopyWithImpl;
@useResult
$Res call({
 SyncStateDto state
});




}
/// @nodoc
class _$CoreEventDto_SyncStatusCopyWithImpl<$Res>
    implements $CoreEventDto_SyncStatusCopyWith<$Res> {
  _$CoreEventDto_SyncStatusCopyWithImpl(this._self, this._then);

  final CoreEventDto_SyncStatus _self;
  final $Res Function(CoreEventDto_SyncStatus) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? state = null,}) {
  return _then(CoreEventDto_SyncStatus(
state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as SyncStateDto,
  ));
}


}

/// @nodoc


class CoreEventDto_SourceReachability extends CoreEventDto {
  const CoreEventDto_SourceReachability({required this.sourceId, required this.reachable}): super._();
  

 final  PlatformInt64 sourceId;
 final  bool reachable;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_SourceReachabilityCopyWith<CoreEventDto_SourceReachability> get copyWith => _$CoreEventDto_SourceReachabilityCopyWithImpl<CoreEventDto_SourceReachability>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_SourceReachability&&(identical(other.sourceId, sourceId) || other.sourceId == sourceId)&&(identical(other.reachable, reachable) || other.reachable == reachable));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sourceId,reachable);
}

@override
String toString() {
    return 'CoreEventDto.sourceReachability(sourceId: $sourceId, reachable: $reachable)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_SourceReachabilityCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_SourceReachabilityCopyWith(CoreEventDto_SourceReachability value, $Res Function(CoreEventDto_SourceReachability) _then) = _$CoreEventDto_SourceReachabilityCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 sourceId, bool reachable
});




}
/// @nodoc
class _$CoreEventDto_SourceReachabilityCopyWithImpl<$Res>
    implements $CoreEventDto_SourceReachabilityCopyWith<$Res> {
  _$CoreEventDto_SourceReachabilityCopyWithImpl(this._self, this._then);

  final CoreEventDto_SourceReachability _self;
  final $Res Function(CoreEventDto_SourceReachability) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sourceId = null,Object? reachable = null,}) {
  return _then(CoreEventDto_SourceReachability(
sourceId: null == sourceId ? _self.sourceId : sourceId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,reachable: null == reachable ? _self.reachable : reachable // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class CoreEventDto_ScanFailed extends CoreEventDto {
  const CoreEventDto_ScanFailed({required this.sourceId, required this.kind, required this.detail}): super._();
  

 final  PlatformInt64 sourceId;
/// 错误类别（UI 据此显示本地化提示）。
 final  ErrorKind kind;
/// 给开发者看的详情（不直接展示给用户）。
 final  String detail;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_ScanFailedCopyWith<CoreEventDto_ScanFailed> get copyWith => _$CoreEventDto_ScanFailedCopyWithImpl<CoreEventDto_ScanFailed>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_ScanFailed&&(identical(other.sourceId, sourceId) || other.sourceId == sourceId)&&(identical(other.kind, kind) || other.kind == kind)&&(identical(other.detail, detail) || other.detail == detail));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sourceId,kind,detail);
}

@override
String toString() {
    return 'CoreEventDto.scanFailed(sourceId: $sourceId, kind: $kind, detail: $detail)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_ScanFailedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_ScanFailedCopyWith(CoreEventDto_ScanFailed value, $Res Function(CoreEventDto_ScanFailed) _then) = _$CoreEventDto_ScanFailedCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 sourceId, ErrorKind kind, String detail
});




}
/// @nodoc
class _$CoreEventDto_ScanFailedCopyWithImpl<$Res>
    implements $CoreEventDto_ScanFailedCopyWith<$Res> {
  _$CoreEventDto_ScanFailedCopyWithImpl(this._self, this._then);

  final CoreEventDto_ScanFailed _self;
  final $Res Function(CoreEventDto_ScanFailed) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sourceId = null,Object? kind = null,Object? detail = null,}) {
  return _then(CoreEventDto_ScanFailed(
sourceId: null == sourceId ? _self.sourceId : sourceId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as ErrorKind,detail: null == detail ? _self.detail : detail // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class CoreEventDto_PlaybackOptionsChanged extends CoreEventDto {
  const CoreEventDto_PlaybackOptionsChanged({required this.repeat, required this.shuffle, required this.volume, required this.gapless}): super._();
  

 final  RepeatModeDto repeat;
 final  ShuffleModeDto shuffle;
 final  double volume;
 final  bool gapless;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_PlaybackOptionsChangedCopyWith<CoreEventDto_PlaybackOptionsChanged> get copyWith => _$CoreEventDto_PlaybackOptionsChangedCopyWithImpl<CoreEventDto_PlaybackOptionsChanged>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_PlaybackOptionsChanged&&(identical(other.repeat, repeat) || other.repeat == repeat)&&(identical(other.shuffle, shuffle) || other.shuffle == shuffle)&&(identical(other.volume, volume) || other.volume == volume)&&(identical(other.gapless, gapless) || other.gapless == gapless));
}


@override
int get hashCode {
    return Object.hash(runtimeType,repeat,shuffle,volume,gapless);
}

@override
String toString() {
    return 'CoreEventDto.playbackOptionsChanged(repeat: $repeat, shuffle: $shuffle, volume: $volume, gapless: $gapless)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_PlaybackOptionsChangedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_PlaybackOptionsChangedCopyWith(CoreEventDto_PlaybackOptionsChanged value, $Res Function(CoreEventDto_PlaybackOptionsChanged) _then) = _$CoreEventDto_PlaybackOptionsChangedCopyWithImpl;
@useResult
$Res call({
 RepeatModeDto repeat, ShuffleModeDto shuffle, double volume, bool gapless
});




}
/// @nodoc
class _$CoreEventDto_PlaybackOptionsChangedCopyWithImpl<$Res>
    implements $CoreEventDto_PlaybackOptionsChangedCopyWith<$Res> {
  _$CoreEventDto_PlaybackOptionsChangedCopyWithImpl(this._self, this._then);

  final CoreEventDto_PlaybackOptionsChanged _self;
  final $Res Function(CoreEventDto_PlaybackOptionsChanged) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? repeat = null,Object? shuffle = null,Object? volume = null,Object? gapless = null,}) {
  return _then(CoreEventDto_PlaybackOptionsChanged(
repeat: null == repeat ? _self.repeat : repeat // ignore: cast_nullable_to_non_nullable
as RepeatModeDto,shuffle: null == shuffle ? _self.shuffle : shuffle // ignore: cast_nullable_to_non_nullable
as ShuffleModeDto,volume: null == volume ? _self.volume : volume // ignore: cast_nullable_to_non_nullable
as double,gapless: null == gapless ? _self.gapless : gapless // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class CoreEventDto_OfflineProgress extends CoreEventDto {
  const CoreEventDto_OfflineProgress({required this.trackId, required this.downloaded, this.total}): super._();
  

 final  PlatformInt64 trackId;
 final  BigInt downloaded;
 final  BigInt? total;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_OfflineProgressCopyWith<CoreEventDto_OfflineProgress> get copyWith => _$CoreEventDto_OfflineProgressCopyWithImpl<CoreEventDto_OfflineProgress>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_OfflineProgress&&(identical(other.trackId, trackId) || other.trackId == trackId)&&(identical(other.downloaded, downloaded) || other.downloaded == downloaded)&&(identical(other.total, total) || other.total == total));
}


@override
int get hashCode {
    return Object.hash(runtimeType,trackId,downloaded,total);
}

@override
String toString() {
    return 'CoreEventDto.offlineProgress(trackId: $trackId, downloaded: $downloaded, total: $total)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_OfflineProgressCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_OfflineProgressCopyWith(CoreEventDto_OfflineProgress value, $Res Function(CoreEventDto_OfflineProgress) _then) = _$CoreEventDto_OfflineProgressCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 trackId, BigInt downloaded, BigInt? total
});




}
/// @nodoc
class _$CoreEventDto_OfflineProgressCopyWithImpl<$Res>
    implements $CoreEventDto_OfflineProgressCopyWith<$Res> {
  _$CoreEventDto_OfflineProgressCopyWithImpl(this._self, this._then);

  final CoreEventDto_OfflineProgress _self;
  final $Res Function(CoreEventDto_OfflineProgress) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? trackId = null,Object? downloaded = null,Object? total = freezed,}) {
  return _then(CoreEventDto_OfflineProgress(
trackId: null == trackId ? _self.trackId : trackId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,downloaded: null == downloaded ? _self.downloaded : downloaded // ignore: cast_nullable_to_non_nullable
as BigInt,total: freezed == total ? _self.total : total // ignore: cast_nullable_to_non_nullable
as BigInt?,
  ));
}


}

/// @nodoc


class CoreEventDto_OfflineChanged extends CoreEventDto {
  const CoreEventDto_OfflineChanged({required this.trackId, required this.state, this.error}): super._();
  

 final  PlatformInt64 trackId;
 final  OfflineStateDto state;
 final  String? error;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_OfflineChangedCopyWith<CoreEventDto_OfflineChanged> get copyWith => _$CoreEventDto_OfflineChangedCopyWithImpl<CoreEventDto_OfflineChanged>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_OfflineChanged&&(identical(other.trackId, trackId) || other.trackId == trackId)&&(identical(other.state, state) || other.state == state)&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode {
    return Object.hash(runtimeType,trackId,state,error);
}

@override
String toString() {
    return 'CoreEventDto.offlineChanged(trackId: $trackId, state: $state, error: $error)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_OfflineChangedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_OfflineChangedCopyWith(CoreEventDto_OfflineChanged value, $Res Function(CoreEventDto_OfflineChanged) _then) = _$CoreEventDto_OfflineChangedCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 trackId, OfflineStateDto state, String? error
});




}
/// @nodoc
class _$CoreEventDto_OfflineChangedCopyWithImpl<$Res>
    implements $CoreEventDto_OfflineChangedCopyWith<$Res> {
  _$CoreEventDto_OfflineChangedCopyWithImpl(this._self, this._then);

  final CoreEventDto_OfflineChanged _self;
  final $Res Function(CoreEventDto_OfflineChanged) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? trackId = null,Object? state = null,Object? error = freezed,}) {
  return _then(CoreEventDto_OfflineChanged(
trackId: null == trackId ? _self.trackId : trackId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as OfflineStateDto,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class CoreEventDto_OfflineRemoved extends CoreEventDto {
  const CoreEventDto_OfflineRemoved({required this.trackId}): super._();
  

 final  PlatformInt64 trackId;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_OfflineRemovedCopyWith<CoreEventDto_OfflineRemoved> get copyWith => _$CoreEventDto_OfflineRemovedCopyWithImpl<CoreEventDto_OfflineRemoved>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_OfflineRemoved&&(identical(other.trackId, trackId) || other.trackId == trackId));
}


@override
int get hashCode {
    return Object.hash(runtimeType,trackId);
}

@override
String toString() {
    return 'CoreEventDto.offlineRemoved(trackId: $trackId)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_OfflineRemovedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_OfflineRemovedCopyWith(CoreEventDto_OfflineRemoved value, $Res Function(CoreEventDto_OfflineRemoved) _then) = _$CoreEventDto_OfflineRemovedCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 trackId
});




}
/// @nodoc
class _$CoreEventDto_OfflineRemovedCopyWithImpl<$Res>
    implements $CoreEventDto_OfflineRemovedCopyWith<$Res> {
  _$CoreEventDto_OfflineRemovedCopyWithImpl(this._self, this._then);

  final CoreEventDto_OfflineRemoved _self;
  final $Res Function(CoreEventDto_OfflineRemoved) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? trackId = null,}) {
  return _then(CoreEventDto_OfflineRemoved(
trackId: null == trackId ? _self.trackId : trackId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class CoreEventDto_TrackSkipped extends CoreEventDto {
  const CoreEventDto_TrackSkipped({required this.trackId, required this.title, required this.reason}): super._();
  

 final  PlatformInt64 trackId;
 final  String title;
 final  String reason;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CoreEventDto_TrackSkippedCopyWith<CoreEventDto_TrackSkipped> get copyWith => _$CoreEventDto_TrackSkippedCopyWithImpl<CoreEventDto_TrackSkipped>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is CoreEventDto_TrackSkipped&&(identical(other.trackId, trackId) || other.trackId == trackId)&&(identical(other.title, title) || other.title == title)&&(identical(other.reason, reason) || other.reason == reason));
}


@override
int get hashCode {
    return Object.hash(runtimeType,trackId,title,reason);
}

@override
String toString() {
    return 'CoreEventDto.trackSkipped(trackId: $trackId, title: $title, reason: $reason)';
}


}

/// @nodoc
abstract mixin class $CoreEventDto_TrackSkippedCopyWith<$Res> implements $CoreEventDtoCopyWith<$Res> {
  factory $CoreEventDto_TrackSkippedCopyWith(CoreEventDto_TrackSkipped value, $Res Function(CoreEventDto_TrackSkipped) _then) = _$CoreEventDto_TrackSkippedCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 trackId, String title, String reason
});




}
/// @nodoc
class _$CoreEventDto_TrackSkippedCopyWithImpl<$Res>
    implements $CoreEventDto_TrackSkippedCopyWith<$Res> {
  _$CoreEventDto_TrackSkippedCopyWithImpl(this._self, this._then);

  final CoreEventDto_TrackSkipped _self;
  final $Res Function(CoreEventDto_TrackSkipped) _then;

/// Create a copy of CoreEventDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? trackId = null,Object? title = null,Object? reason = null,}) {
  return _then(CoreEventDto_TrackSkipped(
trackId: null == trackId ? _self.trackId : trackId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,reason: null == reason ? _self.reason : reason // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
