// lib/core/api/models/jellyfin_models.dart

/// Résultat d'authentification Jellyfin
class JellyfinAuthResult {
  final String accessToken;
  final JellyfinUser user;
  final String serverId;

  const JellyfinAuthResult({
    required this.accessToken,
    required this.user,
    required this.serverId,
  });

  factory JellyfinAuthResult.fromJson(Map<String, dynamic> json) {
    return JellyfinAuthResult(
      accessToken: json['AccessToken'] as String,
      user: JellyfinUser.fromJson(json['User'] as Map<String, dynamic>),
      serverId: json['ServerId'] as String,
    );
  }
}

/// Utilisateur Jellyfin
class JellyfinUser {
  final String id;
  final String name;

  const JellyfinUser({required this.id, required this.name});

  factory JellyfinUser.fromJson(Map<String, dynamic> json) {
    return JellyfinUser(
      id: json['Id'] as String,
      name: json['Name'] as String? ?? '',
    );
  }
}

/// Médiathèque Jellyfin (ex: "Photos vacances", "Vidéos famille")
class JellyfinLibrary {
  final String id;
  final String name;
  final String collectionType; // "photos", "homevideos", "movies", etc.

  const JellyfinLibrary({
    required this.id,
    required this.name,
    required this.collectionType,
  });

  bool get isPhotoLibrary =>
      collectionType == 'photos' || collectionType == 'homevideos';

  factory JellyfinLibrary.fromJson(Map<String, dynamic> json) {
    return JellyfinLibrary(
      id: json['Id'] as String,
      name: json['Name'] as String? ?? '',
      collectionType: (json['CollectionType'] as String? ?? '').toLowerCase(),
    );
  }
}

/// Type d'un item média
enum JellyfinItemType { photo, video, folder, unknown }

/// Un item média (photo, vidéo, ou dossier)
class JellyfinItem {
  final String id;
  final String name;
  final JellyfinItemType type;
  final DateTime? dateTaken;
  final String? parentId;
  final String? path;
  final int? width;
  final int? height;
  final int? runTimeTicks;
  final String? imageBlurhash;
  final bool hasPrimaryImage;
  final List<dynamic>? mediaStreams;
  final bool isFavorite;      // ← Favoris Jellyfin (côté serveur)
  final double? latitude;     // ← GPS EXIF
  final double? longitude;    // ← GPS EXIF

  const JellyfinItem({
    required this.id,
    required this.name,
    required this.type,
    this.dateTaken,
    this.parentId,
    this.path,
    this.width,
    this.height,
    this.runTimeTicks,
    this.imageBlurhash,
    this.hasPrimaryImage = false,
    this.mediaStreams,
    this.isFavorite = false,
    this.latitude,
    this.longitude,
  });

  bool get isPhoto => type == JellyfinItemType.photo;
  bool get isVideo => type == JellyfinItemType.video;
  bool get isFolder => type == JellyfinItemType.folder;
  bool get hasGps => latitude != null && longitude != null;

  Duration? get duration => runTimeTicks != null
      ? Duration(milliseconds: runTimeTicks! ~/ 10000)
      : null;

  /// Copie avec isFavorite modifié (pour mise à jour optimiste de l'UI)
  JellyfinItem withFavorite(bool fav) => JellyfinItem(
        id: id, name: name, type: type, dateTaken: dateTaken,
        parentId: parentId, path: path, width: width, height: height,
        runTimeTicks: runTimeTicks, imageBlurhash: imageBlurhash,
        hasPrimaryImage: hasPrimaryImage, mediaStreams: mediaStreams,
        isFavorite: fav, latitude: latitude, longitude: longitude,
      );

  factory JellyfinItem.fromJson(Map<String, dynamic> json) {
    // IsFolder est le champ officiel Jellyfin — toujours présent et fiable.
    // On l'utilise en priorité absolue, sans deviner depuis Type/MediaType.
    final isFolder = json['IsFolder'] as bool? ?? false;
    final typeStr = (json['Type'] as String? ?? '').toLowerCase();
    final mediaType = (json['MediaType'] as String? ?? '').toLowerCase();

    JellyfinItemType itemType;
    if (isFolder) {
      itemType = JellyfinItemType.folder;
    } else if (typeStr == 'photo' || mediaType == 'photo') {
      itemType = JellyfinItemType.photo;
    } else if (typeStr == 'video' ||
        typeStr == 'movie' ||
        typeStr == 'episode' ||
        typeStr == 'musicvideo' ||
        mediaType == 'video') {
      itemType = JellyfinItemType.video;
    } else {
      itemType = JellyfinItemType.unknown;
    }

    // Blurhash de la première image disponible
    String? blurhash;
    final imageBlurHashes = json['ImageBlurHashes'] as Map<String, dynamic>?;
    if (imageBlurHashes != null) {
      final primary = imageBlurHashes['Primary'] as Map<String, dynamic>?;
      blurhash = primary?.values.firstOrNull as String?;
    }

    return JellyfinItem(
      id: json['Id'] as String,
      name: json['Name'] as String? ?? '',
      type: itemType,
      dateTaken: json['PremiereDate'] != null
          ? DateTime.tryParse(json['PremiereDate'] as String)
          : json['DateCreated'] != null
              ? DateTime.tryParse(json['DateCreated'] as String)
              : null,
      parentId: json['ParentId'] as String?,
      path: json['Path'] as String?,
      width: json['Width'] as int?,
      height: json['Height'] as int?,
      runTimeTicks: json['RunTimeTicks'] as int?,
      imageBlurhash: blurhash,
      hasPrimaryImage: json['ImageTags'] != null &&
          (json['ImageTags'] as Map).containsKey('Primary'),
      mediaStreams: json['MediaStreams'] as List<dynamic>?,
      isFavorite: (json['UserData'] as Map<String, dynamic>?)?['IsFavorite']
              as bool? ??
          false,
      latitude: (json['Latitude'] as num?)?.toDouble(),
      longitude: (json['Longitude'] as num?)?.toDouble(),
    );
  }
}

/// Réponse paginée de l'API Jellyfin
class JellyfinItemsResult {
  final List<JellyfinItem> items;
  final int totalCount;
  final int startIndex;

  const JellyfinItemsResult({
    required this.items,
    required this.totalCount,
    required this.startIndex,
  });

  bool get hasMore => startIndex + items.length < totalCount;

  factory JellyfinItemsResult.fromJson(Map<String, dynamic> json) {
    final rawItems = json['Items'] as List<dynamic>? ?? [];
    return JellyfinItemsResult(
      items: rawItems
          .map((e) => JellyfinItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      totalCount: json['TotalRecordCount'] as int? ?? 0,
      startIndex: json['StartIndex'] as int? ?? 0,
    );
  }
}

/// Configuration de connexion au serveur
class JellyfinServerConfig {
  final String baseUrl;     // ex: "https://jellyfin.monserveur.fr"
  final String userId;
  final String accessToken;
  final String serverId;
  final String deviceId;    // Identifiant unique de l'appareil

  const JellyfinServerConfig({
    required this.baseUrl,
    required this.userId,
    required this.accessToken,
    required this.serverId,
    required this.deviceId,
  });

  /// Header d'autorisation Jellyfin
  String get authHeader =>
      'MediaBrowser Client="JellyPhoto", Device="Flutter", '
      'DeviceId="$deviceId", Version="1.0.0", Token="$accessToken"';
}
