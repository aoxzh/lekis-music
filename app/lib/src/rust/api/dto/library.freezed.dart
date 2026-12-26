// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'library.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PlayContextDto {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'PlayContextDto()';
}


}

/// @nodoc
class $PlayContextDtoCopyWith<$Res>  {
$PlayContextDtoCopyWith(PlayContextDto _, $Res Function(PlayContextDto) __);
}


/// Adds pattern-matching-related methods to [PlayContextDto].
extension PlayContextDtoPatterns on PlayContextDto {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( PlayContextDto_Library value)?  library_,TResult Function( PlayContextDto_Album value)?  album,TResult Function( PlayContextDto_Artist value)?  artist,TResult Function( PlayContextDto_Genre value)?  genre,TResult Function( PlayContextDto_Playlist value)?  playlist,TResult Function( PlayContextDto_Loved value)?  loved,TResult Function( PlayContextDto_Folder value)?  folder,TResult Function( PlayContextDto_FolderSubtree value)?  folderSubtree,TResult Function( PlayContextDto_SourceLibrary value)?  sourceLibrary,required TResult orElse(),}){
final _that = this;
switch (_that) {
case PlayContextDto_Library() when library_ != null:
return library_(_that);case PlayContextDto_Album() when album != null:
return album(_that);case PlayContextDto_Artist() when artist != null:
return artist(_that);case PlayContextDto_Genre() when genre != null:
return genre(_that);case PlayContextDto_Playlist() when playlist != null:
return playlist(_that);case PlayContextDto_Loved() when loved != null:
return loved(_that);case PlayContextDto_Folder() when folder != null:
return folder(_that);case PlayContextDto_FolderSubtree() when folderSubtree != null:
return folderSubtree(_that);case PlayContextDto_SourceLibrary() when sourceLibrary != null:
return sourceLibrary(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( PlayContextDto_Library value)  library_,required TResult Function( PlayContextDto_Album value)  album,required TResult Function( PlayContextDto_Artist value)  artist,required TResult Function( PlayContextDto_Genre value)  genre,required TResult Function( PlayContextDto_Playlist value)  playlist,required TResult Function( PlayContextDto_Loved value)  loved,required TResult Function( PlayContextDto_Folder value)  folder,required TResult Function( PlayContextDto_FolderSubtree value)  folderSubtree,required TResult Function( PlayContextDto_SourceLibrary value)  sourceLibrary,}){
final _that = this;
switch (_that) {
case PlayContextDto_Library():
return library_(_that);case PlayContextDto_Album():
return album(_that);case PlayContextDto_Artist():
return artist(_that);case PlayContextDto_Genre():
return genre(_that);case PlayContextDto_Playlist():
return playlist(_that);case PlayContextDto_Loved():
return loved(_that);case PlayContextDto_Folder():
return folder(_that);case PlayContextDto_FolderSubtree():
return folderSubtree(_that);case PlayContextDto_SourceLibrary():
return sourceLibrary(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( PlayContextDto_Library value)?  library_,TResult? Function( PlayContextDto_Album value)?  album,TResult? Function( PlayContextDto_Artist value)?  artist,TResult? Function( PlayContextDto_Genre value)?  genre,TResult? Function( PlayContextDto_Playlist value)?  playlist,TResult? Function( PlayContextDto_Loved value)?  loved,TResult? Function( PlayContextDto_Folder value)?  folder,TResult? Function( PlayContextDto_FolderSubtree value)?  folderSubtree,TResult? Function( PlayContextDto_SourceLibrary value)?  sourceLibrary,}){
final _that = this;
switch (_that) {
case PlayContextDto_Library() when library_ != null:
return library_(_that);case PlayContextDto_Album() when album != null:
return album(_that);case PlayContextDto_Artist() when artist != null:
return artist(_that);case PlayContextDto_Genre() when genre != null:
return genre(_that);case PlayContextDto_Playlist() when playlist != null:
return playlist(_that);case PlayContextDto_Loved() when loved != null:
return loved(_that);case PlayContextDto_Folder() when folder != null:
return folder(_that);case PlayContextDto_FolderSubtree() when folderSubtree != null:
return folderSubtree(_that);case PlayContextDto_SourceLibrary() when sourceLibrary != null:
return sourceLibrary(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( TrackSortDto sort)?  library_,TResult Function( PlatformInt64 albumId)?  album,TResult Function( PlatformInt64 artistId)?  artist,TResult Function( String name)?  genre,TResult Function( PlatformInt64 playlistId)?  playlist,TResult Function()?  loved,TResult Function( PlatformInt64 sourceId,  String path)?  folder,TResult Function( PlatformInt64 sourceId,  String path)?  folderSubtree,TResult Function( TrackSourceScopeDto scope,  TrackSortDto sort)?  sourceLibrary,required TResult orElse(),}) {final _that = this;
switch (_that) {
case PlayContextDto_Library() when library_ != null:
return library_(_that.sort);case PlayContextDto_Album() when album != null:
return album(_that.albumId);case PlayContextDto_Artist() when artist != null:
return artist(_that.artistId);case PlayContextDto_Genre() when genre != null:
return genre(_that.name);case PlayContextDto_Playlist() when playlist != null:
return playlist(_that.playlistId);case PlayContextDto_Loved() when loved != null:
return loved();case PlayContextDto_Folder() when folder != null:
return folder(_that.sourceId,_that.path);case PlayContextDto_FolderSubtree() when folderSubtree != null:
return folderSubtree(_that.sourceId,_that.path);case PlayContextDto_SourceLibrary() when sourceLibrary != null:
return sourceLibrary(_that.scope,_that.sort);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( TrackSortDto sort)  library_,required TResult Function( PlatformInt64 albumId)  album,required TResult Function( PlatformInt64 artistId)  artist,required TResult Function( String name)  genre,required TResult Function( PlatformInt64 playlistId)  playlist,required TResult Function()  loved,required TResult Function( PlatformInt64 sourceId,  String path)  folder,required TResult Function( PlatformInt64 sourceId,  String path)  folderSubtree,required TResult Function( TrackSourceScopeDto scope,  TrackSortDto sort)  sourceLibrary,}) {final _that = this;
switch (_that) {
case PlayContextDto_Library():
return library_(_that.sort);case PlayContextDto_Album():
return album(_that.albumId);case PlayContextDto_Artist():
return artist(_that.artistId);case PlayContextDto_Genre():
return genre(_that.name);case PlayContextDto_Playlist():
return playlist(_that.playlistId);case PlayContextDto_Loved():
return loved();case PlayContextDto_Folder():
return folder(_that.sourceId,_that.path);case PlayContextDto_FolderSubtree():
return folderSubtree(_that.sourceId,_that.path);case PlayContextDto_SourceLibrary():
return sourceLibrary(_that.scope,_that.sort);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( TrackSortDto sort)?  library_,TResult? Function( PlatformInt64 albumId)?  album,TResult? Function( PlatformInt64 artistId)?  artist,TResult? Function( String name)?  genre,TResult? Function( PlatformInt64 playlistId)?  playlist,TResult? Function()?  loved,TResult? Function( PlatformInt64 sourceId,  String path)?  folder,TResult? Function( PlatformInt64 sourceId,  String path)?  folderSubtree,TResult? Function( TrackSourceScopeDto scope,  TrackSortDto sort)?  sourceLibrary,}) {final _that = this;
switch (_that) {
case PlayContextDto_Library() when library_ != null:
return library_(_that.sort);case PlayContextDto_Album() when album != null:
return album(_that.albumId);case PlayContextDto_Artist() when artist != null:
return artist(_that.artistId);case PlayContextDto_Genre() when genre != null:
return genre(_that.name);case PlayContextDto_Playlist() when playlist != null:
return playlist(_that.playlistId);case PlayContextDto_Loved() when loved != null:
return loved();case PlayContextDto_Folder() when folder != null:
return folder(_that.sourceId,_that.path);case PlayContextDto_FolderSubtree() when folderSubtree != null:
return folderSubtree(_that.sourceId,_that.path);case PlayContextDto_SourceLibrary() when sourceLibrary != null:
return sourceLibrary(_that.scope,_that.sort);case _:
  return null;

}
}

}

/// @nodoc


class PlayContextDto_Library extends PlayContextDto {
  const PlayContextDto_Library({required this.sort}): super._();
  

 final  TrackSortDto sort;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayContextDto_LibraryCopyWith<PlayContextDto_Library> get copyWith => _$PlayContextDto_LibraryCopyWithImpl<PlayContextDto_Library>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_Library&&(identical(other.sort, sort) || other.sort == sort));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sort);
}

@override
String toString() {
    return 'PlayContextDto.library_(sort: $sort)';
}


}

/// @nodoc
abstract mixin class $PlayContextDto_LibraryCopyWith<$Res> implements $PlayContextDtoCopyWith<$Res> {
  factory $PlayContextDto_LibraryCopyWith(PlayContextDto_Library value, $Res Function(PlayContextDto_Library) _then) = _$PlayContextDto_LibraryCopyWithImpl;
@useResult
$Res call({
 TrackSortDto sort
});




}
/// @nodoc
class _$PlayContextDto_LibraryCopyWithImpl<$Res>
    implements $PlayContextDto_LibraryCopyWith<$Res> {
  _$PlayContextDto_LibraryCopyWithImpl(this._self, this._then);

  final PlayContextDto_Library _self;
  final $Res Function(PlayContextDto_Library) _then;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sort = null,}) {
  return _then(PlayContextDto_Library(
sort: null == sort ? _self.sort : sort // ignore: cast_nullable_to_non_nullable
as TrackSortDto,
  ));
}


}

/// @nodoc


class PlayContextDto_Album extends PlayContextDto {
  const PlayContextDto_Album({required this.albumId}): super._();
  

 final  PlatformInt64 albumId;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayContextDto_AlbumCopyWith<PlayContextDto_Album> get copyWith => _$PlayContextDto_AlbumCopyWithImpl<PlayContextDto_Album>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_Album&&(identical(other.albumId, albumId) || other.albumId == albumId));
}


@override
int get hashCode {
    return Object.hash(runtimeType,albumId);
}

@override
String toString() {
    return 'PlayContextDto.album(albumId: $albumId)';
}


}

/// @nodoc
abstract mixin class $PlayContextDto_AlbumCopyWith<$Res> implements $PlayContextDtoCopyWith<$Res> {
  factory $PlayContextDto_AlbumCopyWith(PlayContextDto_Album value, $Res Function(PlayContextDto_Album) _then) = _$PlayContextDto_AlbumCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 albumId
});




}
/// @nodoc
class _$PlayContextDto_AlbumCopyWithImpl<$Res>
    implements $PlayContextDto_AlbumCopyWith<$Res> {
  _$PlayContextDto_AlbumCopyWithImpl(this._self, this._then);

  final PlayContextDto_Album _self;
  final $Res Function(PlayContextDto_Album) _then;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? albumId = null,}) {
  return _then(PlayContextDto_Album(
albumId: null == albumId ? _self.albumId : albumId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class PlayContextDto_Artist extends PlayContextDto {
  const PlayContextDto_Artist({required this.artistId}): super._();
  

 final  PlatformInt64 artistId;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayContextDto_ArtistCopyWith<PlayContextDto_Artist> get copyWith => _$PlayContextDto_ArtistCopyWithImpl<PlayContextDto_Artist>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_Artist&&(identical(other.artistId, artistId) || other.artistId == artistId));
}


@override
int get hashCode {
    return Object.hash(runtimeType,artistId);
}

@override
String toString() {
    return 'PlayContextDto.artist(artistId: $artistId)';
}


}

/// @nodoc
abstract mixin class $PlayContextDto_ArtistCopyWith<$Res> implements $PlayContextDtoCopyWith<$Res> {
  factory $PlayContextDto_ArtistCopyWith(PlayContextDto_Artist value, $Res Function(PlayContextDto_Artist) _then) = _$PlayContextDto_ArtistCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 artistId
});




}
/// @nodoc
class _$PlayContextDto_ArtistCopyWithImpl<$Res>
    implements $PlayContextDto_ArtistCopyWith<$Res> {
  _$PlayContextDto_ArtistCopyWithImpl(this._self, this._then);

  final PlayContextDto_Artist _self;
  final $Res Function(PlayContextDto_Artist) _then;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? artistId = null,}) {
  return _then(PlayContextDto_Artist(
artistId: null == artistId ? _self.artistId : artistId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class PlayContextDto_Genre extends PlayContextDto {
  const PlayContextDto_Genre({required this.name}): super._();
  

 final  String name;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayContextDto_GenreCopyWith<PlayContextDto_Genre> get copyWith => _$PlayContextDto_GenreCopyWithImpl<PlayContextDto_Genre>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_Genre&&(identical(other.name, name) || other.name == name));
}


@override
int get hashCode {
    return Object.hash(runtimeType,name);
}

@override
String toString() {
    return 'PlayContextDto.genre(name: $name)';
}


}

/// @nodoc
abstract mixin class $PlayContextDto_GenreCopyWith<$Res> implements $PlayContextDtoCopyWith<$Res> {
  factory $PlayContextDto_GenreCopyWith(PlayContextDto_Genre value, $Res Function(PlayContextDto_Genre) _then) = _$PlayContextDto_GenreCopyWithImpl;
@useResult
$Res call({
 String name
});




}
/// @nodoc
class _$PlayContextDto_GenreCopyWithImpl<$Res>
    implements $PlayContextDto_GenreCopyWith<$Res> {
  _$PlayContextDto_GenreCopyWithImpl(this._self, this._then);

  final PlayContextDto_Genre _self;
  final $Res Function(PlayContextDto_Genre) _then;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? name = null,}) {
  return _then(PlayContextDto_Genre(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class PlayContextDto_Playlist extends PlayContextDto {
  const PlayContextDto_Playlist({required this.playlistId}): super._();
  

 final  PlatformInt64 playlistId;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayContextDto_PlaylistCopyWith<PlayContextDto_Playlist> get copyWith => _$PlayContextDto_PlaylistCopyWithImpl<PlayContextDto_Playlist>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_Playlist&&(identical(other.playlistId, playlistId) || other.playlistId == playlistId));
}


@override
int get hashCode {
    return Object.hash(runtimeType,playlistId);
}

@override
String toString() {
    return 'PlayContextDto.playlist(playlistId: $playlistId)';
}


}

/// @nodoc
abstract mixin class $PlayContextDto_PlaylistCopyWith<$Res> implements $PlayContextDtoCopyWith<$Res> {
  factory $PlayContextDto_PlaylistCopyWith(PlayContextDto_Playlist value, $Res Function(PlayContextDto_Playlist) _then) = _$PlayContextDto_PlaylistCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 playlistId
});




}
/// @nodoc
class _$PlayContextDto_PlaylistCopyWithImpl<$Res>
    implements $PlayContextDto_PlaylistCopyWith<$Res> {
  _$PlayContextDto_PlaylistCopyWithImpl(this._self, this._then);

  final PlayContextDto_Playlist _self;
  final $Res Function(PlayContextDto_Playlist) _then;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? playlistId = null,}) {
  return _then(PlayContextDto_Playlist(
playlistId: null == playlistId ? _self.playlistId : playlistId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,
  ));
}


}

/// @nodoc


class PlayContextDto_Loved extends PlayContextDto {
  const PlayContextDto_Loved(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_Loved);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'PlayContextDto.loved()';
}


}




/// @nodoc


class PlayContextDto_Folder extends PlayContextDto {
  const PlayContextDto_Folder({required this.sourceId, required this.path}): super._();
  

 final  PlatformInt64 sourceId;
 final  String path;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayContextDto_FolderCopyWith<PlayContextDto_Folder> get copyWith => _$PlayContextDto_FolderCopyWithImpl<PlayContextDto_Folder>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_Folder&&(identical(other.sourceId, sourceId) || other.sourceId == sourceId)&&(identical(other.path, path) || other.path == path));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sourceId,path);
}

@override
String toString() {
    return 'PlayContextDto.folder(sourceId: $sourceId, path: $path)';
}


}

/// @nodoc
abstract mixin class $PlayContextDto_FolderCopyWith<$Res> implements $PlayContextDtoCopyWith<$Res> {
  factory $PlayContextDto_FolderCopyWith(PlayContextDto_Folder value, $Res Function(PlayContextDto_Folder) _then) = _$PlayContextDto_FolderCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 sourceId, String path
});




}
/// @nodoc
class _$PlayContextDto_FolderCopyWithImpl<$Res>
    implements $PlayContextDto_FolderCopyWith<$Res> {
  _$PlayContextDto_FolderCopyWithImpl(this._self, this._then);

  final PlayContextDto_Folder _self;
  final $Res Function(PlayContextDto_Folder) _then;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sourceId = null,Object? path = null,}) {
  return _then(PlayContextDto_Folder(
sourceId: null == sourceId ? _self.sourceId : sourceId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,path: null == path ? _self.path : path // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class PlayContextDto_FolderSubtree extends PlayContextDto {
  const PlayContextDto_FolderSubtree({required this.sourceId, required this.path}): super._();
  

 final  PlatformInt64 sourceId;
 final  String path;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayContextDto_FolderSubtreeCopyWith<PlayContextDto_FolderSubtree> get copyWith => _$PlayContextDto_FolderSubtreeCopyWithImpl<PlayContextDto_FolderSubtree>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_FolderSubtree&&(identical(other.sourceId, sourceId) || other.sourceId == sourceId)&&(identical(other.path, path) || other.path == path));
}


@override
int get hashCode {
    return Object.hash(runtimeType,sourceId,path);
}

@override
String toString() {
    return 'PlayContextDto.folderSubtree(sourceId: $sourceId, path: $path)';
}


}

/// @nodoc
abstract mixin class $PlayContextDto_FolderSubtreeCopyWith<$Res> implements $PlayContextDtoCopyWith<$Res> {
  factory $PlayContextDto_FolderSubtreeCopyWith(PlayContextDto_FolderSubtree value, $Res Function(PlayContextDto_FolderSubtree) _then) = _$PlayContextDto_FolderSubtreeCopyWithImpl;
@useResult
$Res call({
 PlatformInt64 sourceId, String path
});




}
/// @nodoc
class _$PlayContextDto_FolderSubtreeCopyWithImpl<$Res>
    implements $PlayContextDto_FolderSubtreeCopyWith<$Res> {
  _$PlayContextDto_FolderSubtreeCopyWithImpl(this._self, this._then);

  final PlayContextDto_FolderSubtree _self;
  final $Res Function(PlayContextDto_FolderSubtree) _then;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? sourceId = null,Object? path = null,}) {
  return _then(PlayContextDto_FolderSubtree(
sourceId: null == sourceId ? _self.sourceId : sourceId // ignore: cast_nullable_to_non_nullable
as PlatformInt64,path: null == path ? _self.path : path // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class PlayContextDto_SourceLibrary extends PlayContextDto {
  const PlayContextDto_SourceLibrary({required this.scope, required this.sort}): super._();
  

 final  TrackSourceScopeDto scope;
 final  TrackSortDto sort;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PlayContextDto_SourceLibraryCopyWith<PlayContextDto_SourceLibrary> get copyWith => _$PlayContextDto_SourceLibraryCopyWithImpl<PlayContextDto_SourceLibrary>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is PlayContextDto_SourceLibrary&&(identical(other.scope, scope) || other.scope == scope)&&(identical(other.sort, sort) || other.sort == sort));
}


@override
int get hashCode {
    return Object.hash(runtimeType,scope,sort);
}

@override
String toString() {
    return 'PlayContextDto.sourceLibrary(scope: $scope, sort: $sort)';
}


}

/// @nodoc
abstract mixin class $PlayContextDto_SourceLibraryCopyWith<$Res> implements $PlayContextDtoCopyWith<$Res> {
  factory $PlayContextDto_SourceLibraryCopyWith(PlayContextDto_SourceLibrary value, $Res Function(PlayContextDto_SourceLibrary) _then) = _$PlayContextDto_SourceLibraryCopyWithImpl;
@useResult
$Res call({
 TrackSourceScopeDto scope, TrackSortDto sort
});


$TrackSourceScopeDtoCopyWith<$Res> get scope;

}
/// @nodoc
class _$PlayContextDto_SourceLibraryCopyWithImpl<$Res>
    implements $PlayContextDto_SourceLibraryCopyWith<$Res> {
  _$PlayContextDto_SourceLibraryCopyWithImpl(this._self, this._then);

  final PlayContextDto_SourceLibrary _self;
  final $Res Function(PlayContextDto_SourceLibrary) _then;

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? scope = null,Object? sort = null,}) {
  return _then(PlayContextDto_SourceLibrary(
scope: null == scope ? _self.scope : scope // ignore: cast_nullable_to_non_nullable
as TrackSourceScopeDto,sort: null == sort ? _self.sort : sort // ignore: cast_nullable_to_non_nullable
as TrackSortDto,
  ));
}

/// Create a copy of PlayContextDto
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TrackSourceScopeDtoCopyWith<$Res> get scope {
  
  return $TrackSourceScopeDtoCopyWith<$Res>(_self.scope, (value) {
    return _then(_self.copyWith(scope: value));
  });
}
}

/// @nodoc
mixin _$TrackSourceScopeDto {





@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TrackSourceScopeDto);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'TrackSourceScopeDto()';
}


}

/// @nodoc
class $TrackSourceScopeDtoCopyWith<$Res>  {
$TrackSourceScopeDtoCopyWith(TrackSourceScopeDto _, $Res Function(TrackSourceScopeDto) __);
}


/// Adds pattern-matching-related methods to [TrackSourceScopeDto].
extension TrackSourceScopeDtoPatterns on TrackSourceScopeDto {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( TrackSourceScopeDto_Local value)?  local,TResult Function( TrackSourceScopeDto_Nas value)?  nas,TResult Function( TrackSourceScopeDto_Plugin value)?  plugin,required TResult orElse(),}){
final _that = this;
switch (_that) {
case TrackSourceScopeDto_Local() when local != null:
return local(_that);case TrackSourceScopeDto_Nas() when nas != null:
return nas(_that);case TrackSourceScopeDto_Plugin() when plugin != null:
return plugin(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( TrackSourceScopeDto_Local value)  local,required TResult Function( TrackSourceScopeDto_Nas value)  nas,required TResult Function( TrackSourceScopeDto_Plugin value)  plugin,}){
final _that = this;
switch (_that) {
case TrackSourceScopeDto_Local():
return local(_that);case TrackSourceScopeDto_Nas():
return nas(_that);case TrackSourceScopeDto_Plugin():
return plugin(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( TrackSourceScopeDto_Local value)?  local,TResult? Function( TrackSourceScopeDto_Nas value)?  nas,TResult? Function( TrackSourceScopeDto_Plugin value)?  plugin,}){
final _that = this;
switch (_that) {
case TrackSourceScopeDto_Local() when local != null:
return local(_that);case TrackSourceScopeDto_Nas() when nas != null:
return nas(_that);case TrackSourceScopeDto_Plugin() when plugin != null:
return plugin(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  local,TResult Function()?  nas,TResult Function( String pluginId)?  plugin,required TResult orElse(),}) {final _that = this;
switch (_that) {
case TrackSourceScopeDto_Local() when local != null:
return local();case TrackSourceScopeDto_Nas() when nas != null:
return nas();case TrackSourceScopeDto_Plugin() when plugin != null:
return plugin(_that.pluginId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  local,required TResult Function()  nas,required TResult Function( String pluginId)  plugin,}) {final _that = this;
switch (_that) {
case TrackSourceScopeDto_Local():
return local();case TrackSourceScopeDto_Nas():
return nas();case TrackSourceScopeDto_Plugin():
return plugin(_that.pluginId);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  local,TResult? Function()?  nas,TResult? Function( String pluginId)?  plugin,}) {final _that = this;
switch (_that) {
case TrackSourceScopeDto_Local() when local != null:
return local();case TrackSourceScopeDto_Nas() when nas != null:
return nas();case TrackSourceScopeDto_Plugin() when plugin != null:
return plugin(_that.pluginId);case _:
  return null;

}
}

}

/// @nodoc


class TrackSourceScopeDto_Local extends TrackSourceScopeDto {
  const TrackSourceScopeDto_Local(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TrackSourceScopeDto_Local);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'TrackSourceScopeDto.local()';
}


}




/// @nodoc


class TrackSourceScopeDto_Nas extends TrackSourceScopeDto {
  const TrackSourceScopeDto_Nas(): super._();
  






@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TrackSourceScopeDto_Nas);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
    return 'TrackSourceScopeDto.nas()';
}


}




/// @nodoc


class TrackSourceScopeDto_Plugin extends TrackSourceScopeDto {
  const TrackSourceScopeDto_Plugin({required this.pluginId}): super._();
  

 final  String pluginId;

/// Create a copy of TrackSourceScopeDto
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TrackSourceScopeDto_PluginCopyWith<TrackSourceScopeDto_Plugin> get copyWith => _$TrackSourceScopeDto_PluginCopyWithImpl<TrackSourceScopeDto_Plugin>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is TrackSourceScopeDto_Plugin&&(identical(other.pluginId, pluginId) || other.pluginId == pluginId));
}


@override
int get hashCode {
    return Object.hash(runtimeType,pluginId);
}

@override
String toString() {
    return 'TrackSourceScopeDto.plugin(pluginId: $pluginId)';
}


}

/// @nodoc
abstract mixin class $TrackSourceScopeDto_PluginCopyWith<$Res> implements $TrackSourceScopeDtoCopyWith<$Res> {
  factory $TrackSourceScopeDto_PluginCopyWith(TrackSourceScopeDto_Plugin value, $Res Function(TrackSourceScopeDto_Plugin) _then) = _$TrackSourceScopeDto_PluginCopyWithImpl;
@useResult
$Res call({
 String pluginId
});




}
/// @nodoc
class _$TrackSourceScopeDto_PluginCopyWithImpl<$Res>
    implements $TrackSourceScopeDto_PluginCopyWith<$Res> {
  _$TrackSourceScopeDto_PluginCopyWithImpl(this._self, this._then);

  final TrackSourceScopeDto_Plugin _self;
  final $Res Function(TrackSourceScopeDto_Plugin) _then;

/// Create a copy of TrackSourceScopeDto
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? pluginId = null,}) {
  return _then(TrackSourceScopeDto_Plugin(
pluginId: null == pluginId ? _self.pluginId : pluginId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
