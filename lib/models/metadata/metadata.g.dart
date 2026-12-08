// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'metadata.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_$SpotubeAudioSourceContainerPresetLossyImpl
    _$$SpotubeAudioSourceContainerPresetLossyImplFromJson(Map json) =>
        _$SpotubeAudioSourceContainerPresetLossyImpl(
          type: $enumDecode(_$SpotubeMediaCompressionTypeEnumMap, json['type']),
          name: json['name'] as String,
          qualities: (json['qualities'] as List<dynamic>)
              .map((e) => SpotubeAudioLossyContainerQuality.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList(),
        );

Map<String, dynamic> _$$SpotubeAudioSourceContainerPresetLossyImplToJson(
        _$SpotubeAudioSourceContainerPresetLossyImpl instance) =>
    <String, dynamic>{
      'type': _$SpotubeMediaCompressionTypeEnumMap[instance.type]!,
      'name': instance.name,
      'qualities': instance.qualities.map((e) => e.toJson()).toList(),
    };

const _$SpotubeMediaCompressionTypeEnumMap = {
  SpotubeMediaCompressionType.lossy: 'lossy',
  SpotubeMediaCompressionType.lossless: 'lossless',
};

_$SpotubeAudioSourceContainerPresetLosslessImpl
    _$$SpotubeAudioSourceContainerPresetLosslessImplFromJson(Map json) =>
        _$SpotubeAudioSourceContainerPresetLosslessImpl(
          type: $enumDecode(_$SpotubeMediaCompressionTypeEnumMap, json['type']),
          name: json['name'] as String,
          qualities: (json['qualities'] as List<dynamic>)
              .map((e) => SpotubeAudioLosslessContainerQuality.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList(),
        );

Map<String, dynamic> _$$SpotubeAudioSourceContainerPresetLosslessImplToJson(
        _$SpotubeAudioSourceContainerPresetLosslessImpl instance) =>
    <String, dynamic>{
      'type': _$SpotubeMediaCompressionTypeEnumMap[instance.type]!,
      'name': instance.name,
      'qualities': instance.qualities.map((e) => e.toJson()).toList(),
    };

_$SpotubeAudioLossyContainerQualityImpl
    _$$SpotubeAudioLossyContainerQualityImplFromJson(Map json) =>
        _$SpotubeAudioLossyContainerQualityImpl(
          bitrate: (json['bitrate'] as num).toInt(),
        );

Map<String, dynamic> _$$SpotubeAudioLossyContainerQualityImplToJson(
        _$SpotubeAudioLossyContainerQualityImpl instance) =>
    <String, dynamic>{
      'bitrate': instance.bitrate,
    };

_$SpotubeAudioLosslessContainerQualityImpl
    _$$SpotubeAudioLosslessContainerQualityImplFromJson(Map json) =>
        _$SpotubeAudioLosslessContainerQualityImpl(
          bitDepth: (json['bitDepth'] as num).toInt(),
          sampleRate: (json['sampleRate'] as num).toInt(),
        );

Map<String, dynamic> _$$SpotubeAudioLosslessContainerQualityImplToJson(
        _$SpotubeAudioLosslessContainerQualityImpl instance) =>
    <String, dynamic>{
      'bitDepth': instance.bitDepth,
      'sampleRate': instance.sampleRate,
    };

_$SpotubeAudioSourceMatchObjectImpl
    _$$SpotubeAudioSourceMatchObjectImplFromJson(Map json) =>
        _$SpotubeAudioSourceMatchObjectImpl(
          id: json['id'] as String,
          title: json['title'] as String,
          artists: (json['artists'] as List<dynamic>)
              .map((e) => e as String)
              .toList(),
          duration: Duration(microseconds: (json['duration'] as num).toInt()),
          thumbnail: json['thumbnail'] as String?,
          externalUri: json['externalUri'] as String,
        );

Map<String, dynamic> _$$SpotubeAudioSourceMatchObjectImplToJson(
        _$SpotubeAudioSourceMatchObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'artists': instance.artists,
      'duration': instance.duration.inMicroseconds,
      'thumbnail': instance.thumbnail,
      'externalUri': instance.externalUri,
    };

_$SpotubeAudioSourceStreamObjectImpl
    _$$SpotubeAudioSourceStreamObjectImplFromJson(Map json) =>
        _$SpotubeAudioSourceStreamObjectImpl(
          url: json['url'] as String,
          container: json['container'] as String,
          type: $enumDecode(_$SpotubeMediaCompressionTypeEnumMap, json['type']),
          codec: json['codec'] as String?,
          bitrate: (json['bitrate'] as num?)?.toDouble(),
          bitDepth: (json['bitDepth'] as num?)?.toInt(),
          sampleRate: (json['sampleRate'] as num?)?.toDouble(),
        );

Map<String, dynamic> _$$SpotubeAudioSourceStreamObjectImplToJson(
        _$SpotubeAudioSourceStreamObjectImpl instance) =>
    <String, dynamic>{
      'url': instance.url,
      'container': instance.container,
      'type': _$SpotubeMediaCompressionTypeEnumMap[instance.type]!,
      'codec': instance.codec,
      'bitrate': instance.bitrate,
      'bitDepth': instance.bitDepth,
      'sampleRate': instance.sampleRate,
    };

_$SpotubeFullAlbumObjectImpl _$$SpotubeFullAlbumObjectImplFromJson(Map json) =>
    _$SpotubeFullAlbumObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      artists: (json['artists'] as List<dynamic>)
          .map((e) => SpotubeSimpleArtistObject.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList(),
      images: (json['images'] as List<dynamic>?)
              ?.map((e) => SpotubeImageObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      releaseDate: json['releaseDate'] as String,
      externalUri: json['externalUri'] as String,
      totalTracks: (json['totalTracks'] as num).toInt(),
      albumType: $enumDecode(_$SpotubeAlbumTypeEnumMap, json['albumType']),
      recordLabel: json['recordLabel'] as String?,
      genres:
          (json['genres'] as List<dynamic>?)?.map((e) => e as String).toList(),
    );

Map<String, dynamic> _$$SpotubeFullAlbumObjectImplToJson(
        _$SpotubeFullAlbumObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'artists': instance.artists.map((e) => e.toJson()).toList(),
      'images': instance.images.map((e) => e.toJson()).toList(),
      'releaseDate': instance.releaseDate,
      'externalUri': instance.externalUri,
      'totalTracks': instance.totalTracks,
      'albumType': _$SpotubeAlbumTypeEnumMap[instance.albumType]!,
      'recordLabel': instance.recordLabel,
      'genres': instance.genres,
    };

const _$SpotubeAlbumTypeEnumMap = {
  SpotubeAlbumType.album: 'album',
  SpotubeAlbumType.single: 'single',
  SpotubeAlbumType.compilation: 'compilation',
};

_$SpotubeSimpleAlbumObjectImpl _$$SpotubeSimpleAlbumObjectImplFromJson(
        Map json) =>
    _$SpotubeSimpleAlbumObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      externalUri: json['externalUri'] as String,
      artists: (json['artists'] as List<dynamic>)
          .map((e) => SpotubeSimpleArtistObject.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList(),
      images: (json['images'] as List<dynamic>?)
              ?.map((e) => SpotubeImageObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      albumType: $enumDecode(_$SpotubeAlbumTypeEnumMap, json['albumType']),
      releaseDate: json['releaseDate'] as String?,
    );

Map<String, dynamic> _$$SpotubeSimpleAlbumObjectImplToJson(
        _$SpotubeSimpleAlbumObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'externalUri': instance.externalUri,
      'artists': instance.artists.map((e) => e.toJson()).toList(),
      'images': instance.images.map((e) => e.toJson()).toList(),
      'albumType': _$SpotubeAlbumTypeEnumMap[instance.albumType]!,
      'releaseDate': instance.releaseDate,
    };

_$SpotubeFullArtistObjectImpl _$$SpotubeFullArtistObjectImplFromJson(
        Map json) =>
    _$SpotubeFullArtistObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      externalUri: json['externalUri'] as String,
      images: (json['images'] as List<dynamic>?)
              ?.map((e) => SpotubeImageObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      genres:
          (json['genres'] as List<dynamic>?)?.map((e) => e as String).toList(),
      followers: (json['followers'] as num?)?.toInt(),
    );

Map<String, dynamic> _$$SpotubeFullArtistObjectImplToJson(
        _$SpotubeFullArtistObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'externalUri': instance.externalUri,
      'images': instance.images.map((e) => e.toJson()).toList(),
      'genres': instance.genres,
      'followers': instance.followers,
    };

_$SpotubeSimpleArtistObjectImpl _$$SpotubeSimpleArtistObjectImplFromJson(
        Map json) =>
    _$SpotubeSimpleArtistObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      externalUri: json['externalUri'] as String,
      images: (json['images'] as List<dynamic>?)
          ?.map((e) =>
              SpotubeImageObject.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );

Map<String, dynamic> _$$SpotubeSimpleArtistObjectImplToJson(
        _$SpotubeSimpleArtistObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'externalUri': instance.externalUri,
      'images': instance.images?.map((e) => e.toJson()).toList(),
    };

_$SpotubeBrowseSectionObjectImpl<T>
    _$$SpotubeBrowseSectionObjectImplFromJson<T>(
  Map json,
  T Function(Object? json) fromJsonT,
) =>
        _$SpotubeBrowseSectionObjectImpl<T>(
          id: json['id'] as String,
          title: json['title'] as String,
          externalUri: json['externalUri'] as String,
          browseMore: json['browseMore'] as bool,
          items: (json['items'] as List<dynamic>).map(fromJsonT).toList(),
        );

Map<String, dynamic> _$$SpotubeBrowseSectionObjectImplToJson<T>(
  _$SpotubeBrowseSectionObjectImpl<T> instance,
  Object? Function(T value) toJsonT,
) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'externalUri': instance.externalUri,
      'browseMore': instance.browseMore,
      'items': instance.items.map(toJsonT).toList(),
    };

_$MetadataFormFieldInputObjectImpl _$$MetadataFormFieldInputObjectImplFromJson(
        Map json) =>
    _$MetadataFormFieldInputObjectImpl(
      objectType: json['objectType'] as String,
      id: json['id'] as String,
      variant:
          $enumDecodeNullable(_$FormFieldVariantEnumMap, json['variant']) ??
              FormFieldVariant.text,
      placeholder: json['placeholder'] as String?,
      defaultValue: json['defaultValue'] as String?,
      required: json['required'] as bool?,
      regex: json['regex'] as String?,
    );

Map<String, dynamic> _$$MetadataFormFieldInputObjectImplToJson(
        _$MetadataFormFieldInputObjectImpl instance) =>
    <String, dynamic>{
      'objectType': instance.objectType,
      'id': instance.id,
      'variant': _$FormFieldVariantEnumMap[instance.variant]!,
      'placeholder': instance.placeholder,
      'defaultValue': instance.defaultValue,
      'required': instance.required,
      'regex': instance.regex,
    };

const _$FormFieldVariantEnumMap = {
  FormFieldVariant.text: 'text',
  FormFieldVariant.password: 'password',
  FormFieldVariant.number: 'number',
};

_$MetadataFormFieldTextObjectImpl _$$MetadataFormFieldTextObjectImplFromJson(
        Map json) =>
    _$MetadataFormFieldTextObjectImpl(
      objectType: json['objectType'] as String,
      text: json['text'] as String,
    );

Map<String, dynamic> _$$MetadataFormFieldTextObjectImplToJson(
        _$MetadataFormFieldTextObjectImpl instance) =>
    <String, dynamic>{
      'objectType': instance.objectType,
      'text': instance.text,
    };

_$SpotubeImageObjectImpl _$$SpotubeImageObjectImplFromJson(Map json) =>
    _$SpotubeImageObjectImpl(
      url: json['url'] as String,
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
    );

Map<String, dynamic> _$$SpotubeImageObjectImplToJson(
        _$SpotubeImageObjectImpl instance) =>
    <String, dynamic>{
      'url': instance.url,
      'width': instance.width,
      'height': instance.height,
    };

_$SpotubePaginationResponseObjectImpl<T>
    _$$SpotubePaginationResponseObjectImplFromJson<T>(
  Map json,
  T Function(Object? json) fromJsonT,
) =>
        _$SpotubePaginationResponseObjectImpl<T>(
          limit: (json['limit'] as num).toInt(),
          nextOffset: (json['nextOffset'] as num?)?.toInt(),
          total: (json['total'] as num).toInt(),
          hasMore: json['hasMore'] as bool,
          items: (json['items'] as List<dynamic>).map(fromJsonT).toList(),
        );

Map<String, dynamic> _$$SpotubePaginationResponseObjectImplToJson<T>(
  _$SpotubePaginationResponseObjectImpl<T> instance,
  Object? Function(T value) toJsonT,
) =>
    <String, dynamic>{
      'limit': instance.limit,
      'nextOffset': instance.nextOffset,
      'total': instance.total,
      'hasMore': instance.hasMore,
      'items': instance.items.map(toJsonT).toList(),
    };

_$SpotubeFullPlaylistObjectImpl _$$SpotubeFullPlaylistObjectImplFromJson(
        Map json) =>
    _$SpotubeFullPlaylistObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String,
      externalUri: json['externalUri'] as String,
      owner: SpotubeUserObject.fromJson(
          Map<String, dynamic>.from(json['owner'] as Map)),
      images: (json['images'] as List<dynamic>?)
              ?.map((e) => SpotubeImageObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      collaborators: (json['collaborators'] as List<dynamic>?)
              ?.map((e) => SpotubeUserObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      collaborative: json['collaborative'] as bool? ?? false,
      public: json['public'] as bool? ?? false,
    );

Map<String, dynamic> _$$SpotubeFullPlaylistObjectImplToJson(
        _$SpotubeFullPlaylistObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'description': instance.description,
      'externalUri': instance.externalUri,
      'owner': instance.owner.toJson(),
      'images': instance.images.map((e) => e.toJson()).toList(),
      'collaborators': instance.collaborators.map((e) => e.toJson()).toList(),
      'collaborative': instance.collaborative,
      'public': instance.public,
    };

_$SpotubeSimplePlaylistObjectImpl _$$SpotubeSimplePlaylistObjectImplFromJson(
        Map json) =>
    _$SpotubeSimplePlaylistObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String,
      externalUri: json['externalUri'] as String,
      owner: SpotubeUserObject.fromJson(
          Map<String, dynamic>.from(json['owner'] as Map)),
      images: (json['images'] as List<dynamic>?)
              ?.map((e) => SpotubeImageObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
    );

Map<String, dynamic> _$$SpotubeSimplePlaylistObjectImplToJson(
        _$SpotubeSimplePlaylistObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'description': instance.description,
      'externalUri': instance.externalUri,
      'owner': instance.owner.toJson(),
      'images': instance.images.map((e) => e.toJson()).toList(),
    };

_$SpotubeSearchResponseObjectImpl _$$SpotubeSearchResponseObjectImplFromJson(
        Map json) =>
    _$SpotubeSearchResponseObjectImpl(
      albums: (json['albums'] as List<dynamic>)
          .map((e) => SpotubeSimpleAlbumObject.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList(),
      artists: (json['artists'] as List<dynamic>)
          .map((e) => SpotubeFullArtistObject.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList(),
      playlists: (json['playlists'] as List<dynamic>)
          .map((e) => SpotubeSimplePlaylistObject.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList(),
      tracks: (json['tracks'] as List<dynamic>)
          .map((e) => SpotubeFullTrackObject.fromJson(
              Map<String, dynamic>.from(e as Map)))
          .toList(),
    );

Map<String, dynamic> _$$SpotubeSearchResponseObjectImplToJson(
        _$SpotubeSearchResponseObjectImpl instance) =>
    <String, dynamic>{
      'albums': instance.albums.map((e) => e.toJson()).toList(),
      'artists': instance.artists.map((e) => e.toJson()).toList(),
      'playlists': instance.playlists.map((e) => e.toJson()).toList(),
      'tracks': instance.tracks.map((e) => e.toJson()).toList(),
    };

_$SpotubeLocalTrackObjectImpl _$$SpotubeLocalTrackObjectImplFromJson(
        Map json) =>
    _$SpotubeLocalTrackObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      externalUri: json['externalUri'] as String,
      artists: (json['artists'] as List<dynamic>?)
              ?.map((e) => SpotubeSimpleArtistObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      album: SpotubeSimpleAlbumObject.fromJson(
          Map<String, dynamic>.from(json['album'] as Map)),
      durationMs: (json['durationMs'] as num).toInt(),
      path: json['path'] as String,
      $type: json['runtimeType'] as String?,
    );

Map<String, dynamic> _$$SpotubeLocalTrackObjectImplToJson(
        _$SpotubeLocalTrackObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'externalUri': instance.externalUri,
      'artists': instance.artists.map((e) => e.toJson()).toList(),
      'album': instance.album.toJson(),
      'durationMs': instance.durationMs,
      'path': instance.path,
      'runtimeType': instance.$type,
    };

_$SpotubeFullTrackObjectImpl _$$SpotubeFullTrackObjectImplFromJson(Map json) =>
    _$SpotubeFullTrackObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      externalUri: json['externalUri'] as String,
      artists: (json['artists'] as List<dynamic>?)
              ?.map((e) => SpotubeSimpleArtistObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      album: SpotubeSimpleAlbumObject.fromJson(
          Map<String, dynamic>.from(json['album'] as Map)),
      durationMs: (json['durationMs'] as num).toInt(),
      isrc: json['isrc'] as String,
      explicit: json['explicit'] as bool,
      $type: json['runtimeType'] as String?,
    );

Map<String, dynamic> _$$SpotubeFullTrackObjectImplToJson(
        _$SpotubeFullTrackObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'externalUri': instance.externalUri,
      'artists': instance.artists.map((e) => e.toJson()).toList(),
      'album': instance.album.toJson(),
      'durationMs': instance.durationMs,
      'isrc': instance.isrc,
      'explicit': instance.explicit,
      'runtimeType': instance.$type,
    };

_$SpotubeUserObjectImpl _$$SpotubeUserObjectImplFromJson(Map json) =>
    _$SpotubeUserObjectImpl(
      id: json['id'] as String,
      name: json['name'] as String,
      images: (json['images'] as List<dynamic>?)
              ?.map((e) => SpotubeImageObject.fromJson(
                  Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
      externalUri: json['externalUri'] as String,
    );

Map<String, dynamic> _$$SpotubeUserObjectImplToJson(
        _$SpotubeUserObjectImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'name': instance.name,
      'images': instance.images.map((e) => e.toJson()).toList(),
      'externalUri': instance.externalUri,
    };

_$PluginConfigurationImpl _$$PluginConfigurationImplFromJson(Map json) =>
    _$PluginConfigurationImpl(
      name: json['name'] as String,
      description: json['description'] as String,
      version: json['version'] as String,
      author: json['author'] as String,
      entryPoint: json['entryPoint'] as String,
      pluginApiVersion: json['pluginApiVersion'] as String,
      apis: (json['apis'] as List<dynamic>?)
              ?.map((e) => $enumDecode(_$PluginApisEnumMap, e))
              .toList() ??
          const [],
      abilities: (json['abilities'] as List<dynamic>?)
              ?.map((e) => $enumDecode(_$PluginAbilitiesEnumMap, e))
              .toList() ??
          const [],
      repository: json['repository'] as String?,
    );

Map<String, dynamic> _$$PluginConfigurationImplToJson(
        _$PluginConfigurationImpl instance) =>
    <String, dynamic>{
      'name': instance.name,
      'description': instance.description,
      'version': instance.version,
      'author': instance.author,
      'entryPoint': instance.entryPoint,
      'pluginApiVersion': instance.pluginApiVersion,
      'apis': instance.apis.map((e) => _$PluginApisEnumMap[e]!).toList(),
      'abilities':
          instance.abilities.map((e) => _$PluginAbilitiesEnumMap[e]!).toList(),
      'repository': instance.repository,
    };

const _$PluginApisEnumMap = {
  PluginApis.webview: 'webview',
  PluginApis.localstorage: 'localstorage',
  PluginApis.timezone: 'timezone',
};

const _$PluginAbilitiesEnumMap = {
  PluginAbilities.authentication: 'authentication',
  PluginAbilities.scrobbling: 'scrobbling',
  PluginAbilities.metadata: 'metadata',
  PluginAbilities.audioSource: 'audio-source',
  PluginAbilities.theme: 'theme',
  PluginAbilities.radio: 'radio',
};

_$PluginUpdateAvailableImpl _$$PluginUpdateAvailableImplFromJson(Map json) =>
    _$PluginUpdateAvailableImpl(
      downloadUrl: json['downloadUrl'] as String,
      version: json['version'] as String,
      changelog: json['changelog'] as String?,
      expectedSha256: json['sha256'] as String?,
    );

Map<String, dynamic> _$$PluginUpdateAvailableImplToJson(
        _$PluginUpdateAvailableImpl instance) =>
    <String, dynamic>{
      'downloadUrl': instance.downloadUrl,
      'version': instance.version,
      'changelog': instance.changelog,
      'sha256': instance.expectedSha256,
    };

_$MetadataPluginRepositoryImpl _$$MetadataPluginRepositoryImplFromJson(
        Map json) =>
    _$MetadataPluginRepositoryImpl(
      name: json['name'] as String,
      owner: json['owner'] as String,
      description: json['description'] as String,
      repoUrl: json['repoUrl'] as String,
      topics:
          (json['topics'] as List<dynamic>).map((e) => e as String).toList(),
    );

Map<String, dynamic> _$$MetadataPluginRepositoryImplToJson(
        _$MetadataPluginRepositoryImpl instance) =>
    <String, dynamic>{
      'name': instance.name,
      'owner': instance.owner,
      'description': instance.description,
      'repoUrl': instance.repoUrl,
      'topics': instance.topics,
    };

_$ThemeDefinitionImpl _$$ThemeDefinitionImplFromJson(Map json) =>
    _$ThemeDefinitionImpl(
      specVersion: (json['specVersion'] as num?)?.toInt() ?? 2,
      uiKit: json['uiKit'] as String? ?? 'shadcn',
      light:
          ThemeColors.fromJson(Map<String, dynamic>.from(json['light'] as Map)),
      dark:
          ThemeColors.fromJson(Map<String, dynamic>.from(json['dark'] as Map)),
      surfaces: json['surfaces'] == null
          ? const ThemeSurfaces()
          : ThemeSurfaces.fromJson(
              Map<String, dynamic>.from(json['surfaces'] as Map)),
      background: json['background'] == null
          ? const ThemeBackground()
          : ThemeBackground.fromJson(
              Map<String, dynamic>.from(json['background'] as Map)),
      radius: json['radius'] == null
          ? const ThemeRadius()
          : ThemeRadius.fromJson(
              Map<String, dynamic>.from(json['radius'] as Map)),
      density: (json['density'] as num?)?.toDouble() ?? 1.0,
      tokens: json['tokens'] == null
          ? const ThemeTokens()
          : ThemeTokens.fromJson(
              Map<String, dynamic>.from(json['tokens'] as Map)),
      layout: json['layout'] == null
          ? const ThemeLayout()
          : ThemeLayout.fromJson(
              Map<String, dynamic>.from(json['layout'] as Map)),
      dynamicTheme: json['dynamic'] == null
          ? null
          : DynamicTheme.fromJson(
              Map<String, dynamic>.from(json['dynamic'] as Map)),
      typography: (json['typography'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      spacing: (json['spacing'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      motion: (json['motion'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      scale: (json['scale'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      icons: (json['icons'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      components: (json['components'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      branding: (json['branding'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      assets: (json['assets'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      ui: _themeUiFromJson(json['ui']),
      capabilities: json['capabilities'] == null
          ? const <String>[]
          : _capabilitiesFromJson(json['capabilities']),
    );

Map<String, dynamic> _$$ThemeDefinitionImplToJson(
        _$ThemeDefinitionImpl instance) =>
    <String, dynamic>{
      'specVersion': instance.specVersion,
      'uiKit': instance.uiKit,
      'light': instance.light.toJson(),
      'dark': instance.dark.toJson(),
      'surfaces': instance.surfaces.toJson(),
      'background': instance.background.toJson(),
      'radius': instance.radius.toJson(),
      'density': instance.density,
      'tokens': instance.tokens.toJson(),
      'layout': instance.layout.toJson(),
      'dynamic': instance.dynamicTheme?.toJson(),
      'typography': instance.typography,
      'spacing': instance.spacing,
      'motion': instance.motion,
      'scale': instance.scale,
      'icons': instance.icons,
      'components': instance.components,
      'branding': instance.branding,
      'assets': instance.assets,
      'ui': instance.ui?.toJson(),
      'capabilities': instance.capabilities,
    };

_$ThemeLayoutImpl _$$ThemeLayoutImplFromJson(Map json) => _$ThemeLayoutImpl(
      chrome: $enumDecodeNullable(_$ThemeChromeEnumMap, json['chrome'],
              unknownValue: ThemeChrome.flat) ??
          ThemeChrome.flat,
      nav: $enumDecodeNullable(_$ThemeNavEnumMap, json['nav'],
              unknownValue: ThemeNav.labels) ??
          ThemeNav.labels,
      progress: $enumDecodeNullable(_$ThemeProgressEnumMap, json['progress'],
              unknownValue: ThemeProgress.inlinePlacement) ??
          ThemeProgress.inlinePlacement,
      sidebar: $enumDecodeNullable(_$ThemeSidebarEnumMap, json['sidebar'],
              unknownValue: ThemeSidebar.host) ??
          ThemeSidebar.host,
      sidebarWidth: (json['sidebarWidth'] as num?)?.toDouble(),
      aside: $enumDecodeNullable(_$ThemeAsideEnumMap, json['aside'],
              unknownValue: ThemeAside.none) ??
          ThemeAside.none,
      asideWidth: (json['asideWidth'] as num?)?.toDouble(),
      shell: _themeShellFromJson(json['shell']),
      pinTargets: json['pinTargets'] == null
          ? const []
          : _themePinTargetsFromJson(json['pinTargets']),
      player: json['player'] == null
          ? const ThemePlayerLayout()
          : ThemePlayerLayout.fromJson(
              Map<String, dynamic>.from(json['player'] as Map)),
      enforce: (json['enforce'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      navItems: (json['navItems'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      navbarItems: (json['navbarItems'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      libraryItems: (json['libraryItems'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      home: (json['home'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      settings: (json['settings'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      titlebar: (json['titlebar'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      splash: (json['splash'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
      responsive: (json['responsive'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e),
          ) ??
          const {},
    );

Map<String, dynamic> _$$ThemeLayoutImplToJson(_$ThemeLayoutImpl instance) =>
    <String, dynamic>{
      'chrome': _$ThemeChromeEnumMap[instance.chrome]!,
      'nav': _$ThemeNavEnumMap[instance.nav]!,
      'progress': _$ThemeProgressEnumMap[instance.progress]!,
      'sidebar': _$ThemeSidebarEnumMap[instance.sidebar]!,
      'sidebarWidth': instance.sidebarWidth,
      'aside': _$ThemeAsideEnumMap[instance.aside]!,
      'asideWidth': instance.asideWidth,
      'shell': _themeShellToJson(instance.shell),
      'pinTargets': instance.pinTargets.map((e) => e.toJson()).toList(),
      'player': instance.player.toJson(),
      'enforce': instance.enforce,
      'navItems': instance.navItems,
      'navbarItems': instance.navbarItems,
      'libraryItems': instance.libraryItems,
      'home': instance.home,
      'settings': instance.settings,
      'titlebar': instance.titlebar,
      'splash': instance.splash,
      'responsive': instance.responsive,
    };

const _$ThemeChromeEnumMap = {
  ThemeChrome.flat: 'flat',
  ThemeChrome.inset: 'inset',
};

const _$ThemeNavEnumMap = {
  ThemeNav.labels: 'labels',
  ThemeNav.rail: 'rail',
};

const _$ThemeProgressEnumMap = {
  ThemeProgress.inlinePlacement: 'inline',
  ThemeProgress.below: 'below',
};

const _$ThemeSidebarEnumMap = {
  ThemeSidebar.host: 'host',
  ThemeSidebar.theme: 'theme',
};

const _$ThemeAsideEnumMap = {
  ThemeAside.none: 'none',
  ThemeAside.theme: 'theme',
};

_$ThemePlayerLayoutImpl _$$ThemePlayerLayoutImplFromJson(Map json) =>
    _$ThemePlayerLayoutImpl(
      dock: $enumDecodeNullable(_$ThemePlayerDockEnumMap, json['dock'],
              unknownValue: ThemePlayerDock.full) ??
          ThemePlayerDock.full,
      showTrackDetails: json['showTrackDetails'] as bool? ?? true,
      showActions: json['showActions'] as bool? ?? true,
      showVolume: json['showVolume'] as bool? ?? true,
      showLyrics: json['showLyrics'] as bool? ?? true,
      showProgress: json['showProgress'] as bool? ?? true,
      showVideo: json['showVideo'] as bool? ?? true,
      videoMaxHeight: (json['videoMaxHeight'] as num?)?.toInt(),
      visualizer: json['visualizer'] == null
          ? const ThemePlayerVisualizer()
          : ThemePlayerVisualizer.fromJson(
              Map<String, dynamic>.from(json['visualizer'] as Map)),
    );

Map<String, dynamic> _$$ThemePlayerLayoutImplToJson(
        _$ThemePlayerLayoutImpl instance) =>
    <String, dynamic>{
      'dock': _$ThemePlayerDockEnumMap[instance.dock]!,
      'showTrackDetails': instance.showTrackDetails,
      'showActions': instance.showActions,
      'showVolume': instance.showVolume,
      'showLyrics': instance.showLyrics,
      'showProgress': instance.showProgress,
      'showVideo': instance.showVideo,
      'videoMaxHeight': instance.videoMaxHeight,
      'visualizer': instance.visualizer.toJson(),
    };

const _$ThemePlayerDockEnumMap = {
  ThemePlayerDock.full: 'full',
  ThemePlayerDock.compact: 'compact',
  ThemePlayerDock.floating: 'floating',
  ThemePlayerDock.stage: 'stage',
};

_$ThemePlayerVisualizerImpl _$$ThemePlayerVisualizerImplFromJson(Map json) =>
    _$ThemePlayerVisualizerImpl(
      style: $enumDecodeNullable(_$VisualizerStyleEnumMap, json['style'],
              unknownValue: VisualizerStyle.bars) ??
          VisualizerStyle.bars,
      color: json['color'] as String?,
      trackColor: json['trackColor'] as String?,
      opacity:
          (json['opacity'] as num?)?.toDouble() ?? kDefaultVisualizerOpacity,
      glow: json['glow'] as bool? ?? true,
      fill: json['fill'] as bool? ?? true,
    );

Map<String, dynamic> _$$ThemePlayerVisualizerImplToJson(
        _$ThemePlayerVisualizerImpl instance) =>
    <String, dynamic>{
      'style': _$VisualizerStyleEnumMap[instance.style]!,
      'color': instance.color,
      'trackColor': instance.trackColor,
      'opacity': instance.opacity,
      'glow': instance.glow,
      'fill': instance.fill,
    };

const _$VisualizerStyleEnumMap = {
  VisualizerStyle.bars: 'bars',
  VisualizerStyle.mirrored: 'mirrored',
  VisualizerStyle.wave: 'wave',
  VisualizerStyle.area: 'area',
  VisualizerStyle.capsules: 'capsules',
  VisualizerStyle.blocks: 'blocks',
  VisualizerStyle.dots: 'dots',
  VisualizerStyle.peakLadder: 'peakLadder',
  VisualizerStyle.ridgelines: 'ridgelines',
  VisualizerStyle.glow: 'glow',
  VisualizerStyle.ribbon: 'ribbon',
  VisualizerStyle.skyline: 'skyline',
  VisualizerStyle.strings: 'strings',
  VisualizerStyle.aurora: 'aurora',
  VisualizerStyle.spectrogram: 'spectrogram',
  VisualizerStyle.meters: 'meters',
  VisualizerStyle.diamonds: 'diamonds',
};

_$ThemeTokensImpl _$$ThemeTokensImplFromJson(Map json) => _$ThemeTokensImpl(
      cardWidth: (json['cardWidth'] as num?)?.toDouble() ?? 150.0,
      cardHeight: (json['cardHeight'] as num?)?.toDouble() ?? 225.0,
      artistCardWidth: (json['artistCardWidth'] as num?)?.toDouble() ?? 180.0,
      artistCardHeight: (json['artistCardHeight'] as num?)?.toDouble() ?? 250.0,
      gutter: (json['gutter'] as num?)?.toDouble() ?? 12.0,
      fontFamily: json['fontFamily'] as String?,
    );

Map<String, dynamic> _$$ThemeTokensImplToJson(_$ThemeTokensImpl instance) =>
    <String, dynamic>{
      'cardWidth': instance.cardWidth,
      'cardHeight': instance.cardHeight,
      'artistCardWidth': instance.artistCardWidth,
      'artistCardHeight': instance.artistCardHeight,
      'gutter': instance.gutter,
      'fontFamily': instance.fontFamily,
    };

_$ThemeColorsImpl _$$ThemeColorsImplFromJson(Map json) => _$ThemeColorsImpl(
      background: json['background'] as String,
      foreground: json['foreground'] as String,
      card: json['card'] as String,
      cardForeground: json['cardForeground'] as String,
      primary: json['primary'] as String,
      primaryForeground: json['primaryForeground'] as String,
      secondary: json['secondary'] as String,
      secondaryForeground: json['secondaryForeground'] as String,
      muted: json['muted'] as String,
      mutedForeground: json['mutedForeground'] as String,
      accent: json['accent'] as String,
      accentForeground: json['accentForeground'] as String,
      destructive: json['destructive'] as String,
      destructiveForeground: json['destructiveForeground'] as String,
      border: json['border'] as String,
      input: json['input'] as String,
      ring: json['ring'] as String,
      popover: json['popover'] as String?,
      popoverForeground: json['popoverForeground'] as String?,
      sidebar: json['sidebar'] as String?,
      sidebarForeground: json['sidebarForeground'] as String?,
      sidebarPrimary: json['sidebarPrimary'] as String?,
      sidebarPrimaryForeground: json['sidebarPrimaryForeground'] as String?,
      sidebarAccent: json['sidebarAccent'] as String?,
      sidebarAccentForeground: json['sidebarAccentForeground'] as String?,
      sidebarBorder: json['sidebarBorder'] as String?,
      sidebarRing: json['sidebarRing'] as String?,
      chart1: json['chart1'] as String?,
      chart2: json['chart2'] as String?,
      chart3: json['chart3'] as String?,
      chart4: json['chart4'] as String?,
      chart5: json['chart5'] as String?,
      chart6: json['chart6'] as String?,
      success: json['success'] as String?,
      successForeground: json['successForeground'] as String?,
      warning: json['warning'] as String?,
      warningForeground: json['warningForeground'] as String?,
      info: json['info'] as String?,
      infoForeground: json['infoForeground'] as String?,
    );

Map<String, dynamic> _$$ThemeColorsImplToJson(_$ThemeColorsImpl instance) =>
    <String, dynamic>{
      'background': instance.background,
      'foreground': instance.foreground,
      'card': instance.card,
      'cardForeground': instance.cardForeground,
      'primary': instance.primary,
      'primaryForeground': instance.primaryForeground,
      'secondary': instance.secondary,
      'secondaryForeground': instance.secondaryForeground,
      'muted': instance.muted,
      'mutedForeground': instance.mutedForeground,
      'accent': instance.accent,
      'accentForeground': instance.accentForeground,
      'destructive': instance.destructive,
      'destructiveForeground': instance.destructiveForeground,
      'border': instance.border,
      'input': instance.input,
      'ring': instance.ring,
      'popover': instance.popover,
      'popoverForeground': instance.popoverForeground,
      'sidebar': instance.sidebar,
      'sidebarForeground': instance.sidebarForeground,
      'sidebarPrimary': instance.sidebarPrimary,
      'sidebarPrimaryForeground': instance.sidebarPrimaryForeground,
      'sidebarAccent': instance.sidebarAccent,
      'sidebarAccentForeground': instance.sidebarAccentForeground,
      'sidebarBorder': instance.sidebarBorder,
      'sidebarRing': instance.sidebarRing,
      'chart1': instance.chart1,
      'chart2': instance.chart2,
      'chart3': instance.chart3,
      'chart4': instance.chart4,
      'chart5': instance.chart5,
      'chart6': instance.chart6,
      'success': instance.success,
      'successForeground': instance.successForeground,
      'warning': instance.warning,
      'warningForeground': instance.warningForeground,
      'info': instance.info,
      'infoForeground': instance.infoForeground,
    };

_$ThemeSemanticColorsImpl _$$ThemeSemanticColorsImplFromJson(Map json) =>
    _$ThemeSemanticColorsImpl(
      success: json['success'] as String? ?? '#16a34a',
      successForeground: json['successForeground'] as String? ?? '#ffffff',
      warning: json['warning'] as String? ?? '#b45309',
      warningForeground: json['warningForeground'] as String? ?? '#ffffff',
      info: json['info'] as String? ?? '#2563eb',
      infoForeground: json['infoForeground'] as String? ?? '#ffffff',
      chart6: json['chart6'] as String? ?? '#8b5cf6',
    );

Map<String, dynamic> _$$ThemeSemanticColorsImplToJson(
        _$ThemeSemanticColorsImpl instance) =>
    <String, dynamic>{
      'success': instance.success,
      'successForeground': instance.successForeground,
      'warning': instance.warning,
      'warningForeground': instance.warningForeground,
      'info': instance.info,
      'infoForeground': instance.infoForeground,
      'chart6': instance.chart6,
    };

_$ThemeSurfacesImpl _$$ThemeSurfacesImplFromJson(Map json) =>
    _$ThemeSurfacesImpl(
      opacity: (json['opacity'] as num?)?.toDouble() ?? 0.8,
      blur: (json['blur'] as num?)?.toDouble() ?? 10.0,
      tint: json['tint'] as String?,
    );

Map<String, dynamic> _$$ThemeSurfacesImplToJson(_$ThemeSurfacesImpl instance) =>
    <String, dynamic>{
      'opacity': instance.opacity,
      'blur': instance.blur,
      'tint': instance.tint,
    };

_$ThemeBackgroundImpl _$$ThemeBackgroundImplFromJson(Map json) =>
    _$ThemeBackgroundImpl(
      source: $enumDecodeNullable(
              _$ThemeBackgroundSourceEnumMap, json['source'],
              unknownValue: ThemeBackgroundSource.none) ??
          ThemeBackgroundSource.none,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 0.0,
      blur: (json['blur'] as num?)?.toDouble() ?? 0.0,
      asset: json['asset'] as String?,
      tile: json['tile'] as bool? ?? false,
      scale: (json['scale'] as num?)?.toInt() ?? 1,
      overlay: json['overlay'] as String?,
      transparent: _transparentFromJson(json['transparent']),
    );

Map<String, dynamic> _$$ThemeBackgroundImplToJson(
        _$ThemeBackgroundImpl instance) =>
    <String, dynamic>{
      'source': _$ThemeBackgroundSourceEnumMap[instance.source]!,
      'opacity': instance.opacity,
      'blur': instance.blur,
      'asset': instance.asset,
      'tile': instance.tile,
      'scale': instance.scale,
      'overlay': instance.overlay,
      'transparent': instance.transparent,
    };

const _$ThemeBackgroundSourceEnumMap = {
  ThemeBackgroundSource.none: 'none',
  ThemeBackgroundSource.albumArt: 'albumArt',
  ThemeBackgroundSource.shell: 'shell',
  ThemeBackgroundSource.asset: 'asset',
};

_$ThemeRadiusImpl _$$ThemeRadiusImplFromJson(Map json) => _$ThemeRadiusImpl(
      small: (json['small'] as num?)?.toDouble() ?? 6.0,
      medium: (json['medium'] as num?)?.toDouble() ?? 10.0,
      large: (json['large'] as num?)?.toDouble() ?? 16.0,
      pill: (json['pill'] as num?)?.toDouble() ?? 999.0,
    );

Map<String, dynamic> _$$ThemeRadiusImplToJson(_$ThemeRadiusImpl instance) =>
    <String, dynamic>{
      'small': instance.small,
      'medium': instance.medium,
      'large': instance.large,
      'pill': instance.pill,
    };

_$DynamicThemeImpl _$$DynamicThemeImplFromJson(Map json) => _$DynamicThemeImpl(
      source: $enumDecode(_$DynamicThemeSourceEnumMap, json['source']),
      algorithm: $enumDecodeNullable(
              _$DynamicThemeAlgorithmEnumMap, json['algorithm']) ??
          DynamicThemeAlgorithm.material,
    );

Map<String, dynamic> _$$DynamicThemeImplToJson(_$DynamicThemeImpl instance) =>
    <String, dynamic>{
      'source': _$DynamicThemeSourceEnumMap[instance.source]!,
      'algorithm': _$DynamicThemeAlgorithmEnumMap[instance.algorithm]!,
    };

const _$DynamicThemeSourceEnumMap = {
  DynamicThemeSource.albumArt: 'albumArt',
  DynamicThemeSource.shell: 'shell',
};

const _$DynamicThemeAlgorithmEnumMap = {
  DynamicThemeAlgorithm.material: 'material',
};

_$ThemeUiDocumentImpl _$$ThemeUiDocumentImplFromJson(Map json) =>
    _$ThemeUiDocumentImpl(
      specVersion: (json['specVersion'] as num?)?.toInt() ?? 1,
      slots: (json['slots'] as Map?)?.map(
            (k, e) => MapEntry(k as String,
                ThemeUiSlot.fromJson(Map<String, dynamic>.from(e as Map))),
          ) ??
          const {},
      screens: (json['screens'] as Map?)?.map(
            (k, e) => MapEntry(k as String,
                ThemeUiScreen.fromJson(Map<String, dynamic>.from(e as Map))),
          ) ??
          const {},
      templates: (json['templates'] as Map?)?.map(
            (k, e) => MapEntry(k as String,
                ThemeUiTemplate.fromJson(Map<String, dynamic>.from(e as Map))),
          ) ??
          const <String, ThemeUiTemplate>{},
      renderPoints: (json['renderPoints'] as Map?)?.map(
            (k, e) => MapEntry(k as String, e as String),
          ) ??
          const <String, String>{},
      pages: (json['pages'] as List<dynamic>?)
              ?.map((e) =>
                  ThemeUiPage.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const <ThemeUiPage>[],
      menus: (json['menus'] as Map?)?.map(
            (k, e) => MapEntry(
                k as String,
                (e as List<dynamic>)
                    .map((e) => Map<String, dynamic>.from(e as Map))
                    .toList()),
          ) ??
          const <String, List<Map<String, dynamic>>>{},
      capabilities: (json['capabilities'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const <String>[],
    );

Map<String, dynamic> _$$ThemeUiDocumentImplToJson(
        _$ThemeUiDocumentImpl instance) =>
    <String, dynamic>{
      'specVersion': instance.specVersion,
      'slots': instance.slots.map((k, e) => MapEntry(k, e.toJson())),
      'screens': instance.screens.map((k, e) => MapEntry(k, e.toJson())),
      'templates': instance.templates.map((k, e) => MapEntry(k, e.toJson())),
      'renderPoints': instance.renderPoints,
      'pages': instance.pages.map((e) => e.toJson()).toList(),
      'menus': instance.menus,
      'capabilities': instance.capabilities,
    };

_$ThemeUiSlotImpl _$$ThemeUiSlotImplFromJson(Map json) => _$ThemeUiSlotImpl(
      children: (json['children'] as List<dynamic>?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          const [],
      refreshSeconds: (json['refreshSeconds'] as num?)?.toDouble(),
    );

Map<String, dynamic> _$$ThemeUiSlotImplToJson(_$ThemeUiSlotImpl instance) =>
    <String, dynamic>{
      'children': instance.children,
      'refreshSeconds': instance.refreshSeconds,
    };

_$ThemeUiScreenImpl _$$ThemeUiScreenImplFromJson(Map json) =>
    _$ThemeUiScreenImpl(
      title: json['title'] as String?,
      showBack: json['showBack'] as bool? ?? false,
      children: (json['children'] as List<dynamic>?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          const [],
    );

Map<String, dynamic> _$$ThemeUiScreenImplToJson(_$ThemeUiScreenImpl instance) =>
    <String, dynamic>{
      'title': instance.title,
      'showBack': instance.showBack,
      'children': instance.children,
    };

_$ThemeUiPageImpl _$$ThemeUiPageImplFromJson(Map json) => _$ThemeUiPageImpl(
      id: json['id'] as String,
      title: json['title'] as String?,
      icon: json['icon'] as String?,
      parent: json['parent'] as String?,
      showBack: json['showBack'] as bool? ?? false,
      visible: json['visible'] as bool? ?? true,
    );

Map<String, dynamic> _$$ThemeUiPageImplToJson(_$ThemeUiPageImpl instance) =>
    <String, dynamic>{
      'id': instance.id,
      'title': instance.title,
      'icon': instance.icon,
      'parent': instance.parent,
      'showBack': instance.showBack,
      'visible': instance.visible,
    };

_$ThemeUiTemplateImpl _$$ThemeUiTemplateImplFromJson(Map json) =>
    _$ThemeUiTemplateImpl(
      params: (json['params'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      children: (json['children'] as List<dynamic>?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          const [],
    );

Map<String, dynamic> _$$ThemeUiTemplateImplToJson(
        _$ThemeUiTemplateImpl instance) =>
    <String, dynamic>{
      'params': instance.params,
      'children': instance.children,
    };
