// lib/core/api/jellyfin_api_service.dart

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter/foundation.dart';
import 'jellyfin_models.dart';

/// Tri des items
enum JellyfinSortBy {
  dateTaken('PremiereDate,DateCreated'),
  name('SortName'),
  size('CommunityRating');

  final String value;
  const JellyfinSortBy(this.value);
}

enum JellyfinSortOrder { ascending, descending }

/// Type d'image pour les thumbnails
enum JellyfinImageType { primary, backdrop, thumb }

// ---------------------------------------------------------------------------
// Service principal
// ---------------------------------------------------------------------------

class JellyfinApiService {
  final Dio _dio;
  JellyfinServerConfig? _config;

  static const int _defaultPageSize = 50;

  JellyfinApiService({CacheStore? cacheStore})
      : _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 60),
          headers: {'Accept': 'application/json'},
        )) {
    // Intercepteur de cache (métadonnées uniquement, pas les streams)
    if (cacheStore != null) {
      _dio.interceptors.add(
        DioCacheInterceptor(
          options: CacheOptions(
            store: cacheStore,
            // refreshForceCache : toujours faire une requête réseau fraîche,
            // mais servir le cache si le réseau est inaccessible (mode hors-ligne).
            // Remplace forceCache qui servait indéfiniment des données périmées
            // et empêchait les nouvelles photos d'apparaître.
            policy: CachePolicy.refreshForceCache,
            maxStale: const Duration(hours: 24),
            priority: CachePriority.normal,
            keyBuilder: CacheOptions.defaultCacheKeyBuilder,
            allowPostMethod: false,
          ),
        ),
      );
    }

    // Logs en mode debug
    _dio.interceptors.add(LogInterceptor(
      requestBody: false,
      responseBody: false,
      logPrint: (o) => debugPrint('[Jellyfin] $o'),
    ));
  }

  // -------------------------------------------------------------------------
  // Configuration
  // -------------------------------------------------------------------------

  bool get isConfigured => _config != null;

  void configure(JellyfinServerConfig config) {
    _config = config;
    _dio.options.baseUrl = config.baseUrl;
    _dio.options.headers['X-Emby-Authorization'] = config.authHeader;
  }

  JellyfinServerConfig get config {
    if (_config == null) throw StateError('JellyfinApiService not configured');
    return _config!;
  }

  // -------------------------------------------------------------------------
  // Authentification
  // -------------------------------------------------------------------------

  /// Authentifie l'utilisateur et retourne un [JellyfinAuthResult].
  /// Configure automatiquement le service si succès.
  Future<JellyfinAuthResult> authenticate({
    required String serverUrl,
    required String username,
    required String password,
    required String deviceId,
  }) async {
    // Temporairement on configure l'URL de base pour l'auth
    _dio.options.baseUrl = serverUrl;
    _dio.options.headers['X-Emby-Authorization'] =
        'MediaBrowser Client="JellyPhoto", Device="Flutter", '
        'DeviceId="$deviceId", Version="1.0.0"';

    final response = await _dio.post(
      '/Users/AuthenticateByName',
      data: {'Username': username, 'Pw': password},
      options: Options(
        // Ne pas cacher la requête d'auth
        extra: CacheOptions(store: MemCacheStore(), policy: CachePolicy.noCache).toExtra(),
      ),
    );

    final result = JellyfinAuthResult.fromJson(
      response.data as Map<String, dynamic>,
    );

    // Configuration automatique post-auth
    configure(JellyfinServerConfig(
      baseUrl: serverUrl,
      userId: result.user.id,
      accessToken: result.accessToken,
      serverId: result.serverId,
      deviceId: deviceId,
    ));

    return result;
  }

  /// Vérifie que le serveur est joignable et retourne son nom.
  Future<String> pingServer(String serverUrl) async {
    final response = await Dio().get(
      '$serverUrl/System/Info/Public',
      options: Options(sendTimeout: const Duration(seconds: 5)),
    );
    return (response.data as Map<String, dynamic>)['ServerName'] as String? ??
        serverUrl;
  }

  // -------------------------------------------------------------------------
  // Médiathèques
  // -------------------------------------------------------------------------

  /// Retourne les médiathèques accessibles à l'utilisateur.
  Future<List<JellyfinLibrary>> getLibraries() async {
    final response = await _dio.get(
      '/Users/${config.userId}/Views',
    );
    final items = (response.data as Map<String, dynamic>)['Items'] as List;
    return items
        .map((e) => JellyfinLibrary.fromJson(e as Map<String, dynamic>))
        .where((lib) => lib.isPhotoLibrary)
        .toList();
  }

  // -------------------------------------------------------------------------
  // Timeline (tous les items chronologiques, paginés)
  // -------------------------------------------------------------------------

  /// Récupère les photos et vidéos de façon chronologique (toutes médiathèques).
  /// Supporte la pagination via [startIndex].
  /// [includedFolderIds] : si renseigné, seuls les items descendants de ces dossiers sont retournés.
  Future<JellyfinItemsResult> getTimeline({
    int startIndex = 0,
    int limit = _defaultPageSize,
    JellyfinSortOrder sortOrder = JellyfinSortOrder.descending,
    List<String>? libraryIds,
    List<String>? includedFolderIds, // ← nouveau : filtre par ancêtres
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final params = <String, dynamic>{
      'IncludeItemTypes': 'Photo,Video',
      'Recursive': true,
      'SortBy': JellyfinSortBy.dateTaken.value,
      'SortOrder': sortOrder == JellyfinSortOrder.descending
          ? 'Descending'
          : 'Ascending',
      'StartIndex': startIndex,
      'Limit': limit,
      'Fields': _itemFields,
      'ImageTypeLimit': 1,
      'EnableImageTypes': 'Primary',
      'EnableImages': true,
      'EnableTotalRecordCount': true,
    };

    if (libraryIds != null && libraryIds.isNotEmpty) {
      params['ParentId'] = libraryIds.join(',');
    }
    // AncestorIds = filtre sur les descendants des dossiers inclus
    if (includedFolderIds != null && includedFolderIds.isNotEmpty) {
      params['AncestorIds'] = includedFolderIds.join(',');
    }
    if (startDate != null) {
      params['MinPremiereDate'] = startDate.toUtc().toIso8601String();
    }
    if (endDate != null) {
      params['MaxPremiereDate'] = endDate.toUtc().toIso8601String();
    }

    final response = await _dio.get(
      '/Users/${config.userId}/Items',
      queryParameters: params,
    );
    return JellyfinItemsResult.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  // -------------------------------------------------------------------------
  // Albums / Dossiers
  // -------------------------------------------------------------------------

  /// Retourne TOUT le contenu direct d'un dossier avec pagination automatique.
  /// Évite la limite de 500 qui faisait disparaître des dossiers.
  Future<JellyfinItemsResult> getFolderChildren({
    required String parentId,
    int startIndex = 0,
    int limit = 500,
  }) async {
    final response = await _dio.get(
      '/Users/${config.userId}/Items',
      queryParameters: {
        'ParentId': parentId,
        'SortBy': 'SortName',
        'SortOrder': 'Ascending',
        'StartIndex': startIndex,
        'Limit': limit,
        'Fields': _itemFields,
        'ImageTypeLimit': 1,
        'EnableImageTypes': 'Primary',
        'EnableImages': true,
        'EnableTotalRecordCount': true,
      },
    );
    return JellyfinItemsResult.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  /// Retourne TOUS les éléments directs d'un dossier en paginant automatiquement.
  /// Contourne la limite de 500 — ne rate aucun dossier même dans les grandes arborescences.
  Future<List<JellyfinItem>> getAllFolderChildren({
    required String parentId,
  }) async {
    const pageSize = 500;
    final all = <JellyfinItem>[];
    int offset = 0;

    while (true) {
      final result = await getFolderChildren(
        parentId: parentId,
        startIndex: offset,
        limit: pageSize,
      );
      all.addAll(result.items);
      if (all.length >= result.totalCount || result.items.isEmpty) break;
      offset += result.items.length;
    }
    return all;
  }

  /// Retourne TOUS les sous-dossiers d'un dossier, récursivement,
  /// en une seule requête Jellyfin (Recursive=true, IsFolder=true).
  /// Beaucoup plus fiable que la traversée manuelle : Jellyfin gère
  /// lui-même tous les niveaux de profondeur, sans risque d'oublier
  /// des dossiers mal classifiés localement.
  Future<List<String>> getAllDescendantFolderIds({
    required String parentId,
  }) async {
    final response = await _dio.get(
      '/Users/${config.userId}/Items',
      queryParameters: {
        'ParentId': parentId,
        'Recursive': true,
        'IsFolder': true,          // Uniquement les dossiers
        'Fields': 'Id',            // On a juste besoin des IDs
        'EnableImages': false,
        'EnableTotalRecordCount': false,
        'Limit': 10000,            // Plafond très haut — on veut tout
      },
    );
    final result = JellyfinItemsResult.fromJson(
      response.data as Map<String, dynamic>,
    );
    return result.items.map((i) => i.id).toList();
  }

  /// Retourne les items photo/vidéo d'un dossier (album).
  /// [recursive] : si true, inclut les sous-dossiers récursivement.
  Future<JellyfinItemsResult> getAlbumItems({
    required String folderId,
    int startIndex = 0,
    int limit = _defaultPageSize,
    JellyfinSortOrder sortOrder = JellyfinSortOrder.descending,
    bool recursive = true,
  }) async {
    final response = await _dio.get(
      '/Users/${config.userId}/Items',
      queryParameters: {
        'ParentId': folderId,
        'IncludeItemTypes': 'Photo,Video',
        'Recursive': recursive,
        'SortBy': JellyfinSortBy.dateTaken.value,
        'SortOrder': sortOrder == JellyfinSortOrder.descending
            ? 'Descending'
            : 'Ascending',
        'StartIndex': startIndex,
        'Limit': limit,
        'Fields': _itemFields,
        'ImageTypeLimit': 1,
        'EnableImageTypes': 'Primary',
        'EnableImages': true,
        'EnableTotalRecordCount': true,
      },
    );
    return JellyfinItemsResult.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  // -------------------------------------------------------------------------
  // Recherche
  // -------------------------------------------------------------------------

  /// Recherche des photos et vidéos par nom.
  Future<JellyfinItemsResult> searchItems({
    required String query,
    int limit = 100,
  }) async {
    final response = await _dio.get(
      '/Users/${config.userId}/Items',
      queryParameters: {
        'SearchTerm': query,
        'IncludeItemTypes': 'Photo,Video',
        'Recursive': true,
        'Limit': limit,
        'Fields': _itemFields,
        'ImageTypeLimit': 1,
        'EnableImageTypes': 'Primary',
        'EnableImages': true,
        'EnableTotalRecordCount': true,
      },
    );
    return JellyfinItemsResult.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  // -------------------------------------------------------------------------
  // Favoris (stockage côté serveur Jellyfin)
  // -------------------------------------------------------------------------

  /// Récupère tous les items favoris de l'utilisateur.
  Future<JellyfinItemsResult> getFavorites({
    int startIndex = 0,
    int limit = 100,
  }) async {
    final response = await _dio.get(
      '/Users/${config.userId}/Items',
      queryParameters: {
        'Filters': 'IsFavorite',
        'IncludeItemTypes': 'Photo,Video',
        'Recursive': true,
        'SortBy': 'PremiereDate,DateCreated',
        'SortOrder': 'Descending',
        'StartIndex': startIndex,
        'Limit': limit,
        'Fields': _itemFields,
        'ImageTypeLimit': 1,
        'EnableImageTypes': 'Primary',
        'EnableImages': true,
        'EnableTotalRecordCount': true,
      },
    );
    return JellyfinItemsResult.fromJson(
        response.data as Map<String, dynamic>);
  }

  /// Marque ou démarque un item comme favori.
  /// Retourne l'état mis à jour de IsFavorite.
  Future<bool> toggleFavorite({
    required String itemId,
    required bool markAsFavorite,
  }) async {
    if (markAsFavorite) {
      await _dio.post(
          '/Users/${config.userId}/FavoriteItems/$itemId');
    } else {
      await _dio.delete(
          '/Users/${config.userId}/FavoriteItems/$itemId');
    }
    return markAsFavorite;
  }

  // -------------------------------------------------------------------------
  // Carte — items avec coordonnées GPS
  // -------------------------------------------------------------------------

  /// Récupère tous les items photo ayant des coordonnées GPS.
  /// Jellyfin expose Latitude/Longitude depuis les métadonnées EXIF.
  Future<JellyfinItemsResult> getGeolocatedItems({
    int limit = 2000,
  }) async {
    final response = await _dio.get(
      '/Users/${config.userId}/Items',
      queryParameters: {
        'IncludeItemTypes': 'Photo,Video',
        'Recursive': true,
        'HasTmdbId': false, // Photos seulement (pas les films)
        'Limit': limit,
        'Fields': '$_itemFields,Latitude,Longitude',
        'ImageTypeLimit': 1,
        'EnableImageTypes': 'Primary',
        'EnableImages': true,
        'EnableTotalRecordCount': false,
      },
    );
    final result = JellyfinItemsResult.fromJson(
        response.data as Map<String, dynamic>);
    // Filtre côté client : garde seulement les items avec GPS
    return JellyfinItemsResult(
      items: result.items.where((i) => i.hasGps).toList(),
      totalCount: result.totalCount,
      startIndex: result.startIndex,
    );
  }

  // -------------------------------------------------------------------------
  // URLs d'images et de streaming (synchrones — pas d'appel réseau)
  // -------------------------------------------------------------------------

  /// URL du thumbnail d'un item.
  /// [maxWidth] et [maxHeight] : Jellyfin redimensionne côté serveur.
  String getThumbnailUrl({
    required String itemId,
    JellyfinImageType imageType = JellyfinImageType.primary,
    int? maxWidth,
    int? maxHeight,
    int quality = 90,
    String? tag, // ImageTag pour le cache-busting
  }) {
    final type = imageType.name.capitalize();
    final params = <String, String>{
      'quality': quality.toString(),
      if (maxWidth != null) 'maxWidth': maxWidth.toString(),
      if (maxHeight != null) 'maxHeight': maxHeight.toString(),
      if (tag != null) 'tag': tag,
    };
    final query = params.entries
        .map((e) => '${e.key}=${Uri.encodeComponent(e.value)}')
        .join('&');
    return '${config.baseUrl}/Items/$itemId/Images/$type?$query';
  }

  /// URL de streaming d'une vidéo (direct stream).
  /// Pour la lecture HLS, utiliser [getHlsStreamUrl].
  String getVideoStreamUrl(String itemId) {
    return '${config.baseUrl}/Videos/$itemId/stream'
        '?static=true'
        '&api_key=${config.accessToken}';
  }

  /// URL de streaming HLS adaptatif (recommandé pour les longues vidéos).
  String getHlsStreamUrl(String itemId) {
    return '${config.baseUrl}/Videos/$itemId/master.m3u8'
        '?api_key=${config.accessToken}'
        '&PlaySessionId=${_generatePlaySessionId()}'
        '&VideoCodec=h264'
        '&AudioCodec=aac'
        '&VideoBitrate=8000000'
        '&AudioBitrate=384000';
  }

  /// URL de téléchargement original (pour le partage).
  String getDownloadUrl(String itemId) {
    return '${config.baseUrl}/Items/$itemId/Download'
        '?api_key=${config.accessToken}';
  }

  // -------------------------------------------------------------------------
  // Téléchargement (pour le partage)
  // -------------------------------------------------------------------------

  /// Télécharge un fichier et retourne ses bytes.
  /// [onProgress] : progression de 0.0 à 1.0.
  Future<List<int>> downloadItem({
    required String itemId,
    void Function(double progress)? onProgress,
  }) async {
    final response = await _dio.get<List<int>>(
      '/Items/$itemId/Download',
      options: Options(
        responseType: ResponseType.bytes,
        // Bypass du cache pour les téléchargements
        extra: CacheOptions(store: MemCacheStore(), policy: CachePolicy.noCache).toExtra(),
      ),
      onReceiveProgress: onProgress != null
          ? (received, total) {
              if (total > 0) onProgress(received / total);
            }
          : null,
    );
    return response.data ?? [];
  }

  // -------------------------------------------------------------------------
  // Utilitaires privés
  // -------------------------------------------------------------------------

  /// Champs demandés dans chaque requête Items.
  static const String _itemFields =
      'DateCreated,PremiereDate,Path,Width,Height,'
      'RunTimeTicks,MediaStreams,ImageBlurHashes,ParentId,IsFolder,'
      'UserData,Latitude,Longitude';

  String _generatePlaySessionId() =>
      DateTime.now().millisecondsSinceEpoch.toRadixString(16);
}

// ---------------------------------------------------------------------------
// Extension helper
// ---------------------------------------------------------------------------

extension _StringCapitalize on String {
  String capitalize() =>
      isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
}
