// lib/core/api/jellyfin_providers.dart
//
// Riverpod providers qui exposent le JellyfinApiService et la session.
// À placer dans lib/core/api/

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:dio_cache_interceptor_hive_store/dio_cache_interceptor_hive_store.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import 'jellyfin_api_service.dart';
import 'jellyfin_models.dart';

// ---------------------------------------------------------------------------
// Stockage sécurisé des credentials
// ---------------------------------------------------------------------------

const _storage = FlutterSecureStorage();
const _keyConfig = 'jellyfin_config';

Future<void> saveServerConfig(JellyfinServerConfig config) async {
  await _storage.write(
    key: _keyConfig,
    value: jsonEncode({
      'baseUrl': config.baseUrl,
      'userId': config.userId,
      'accessToken': config.accessToken,
      'serverId': config.serverId,
      'deviceId': config.deviceId,
    }),
  );
}

Future<JellyfinServerConfig?> loadServerConfig() async {
  final raw = await _storage.read(key: _keyConfig);
  if (raw == null) return null;
  final map = jsonDecode(raw) as Map<String, dynamic>;
  return JellyfinServerConfig(
    baseUrl: map['baseUrl'] as String,
    userId: map['userId'] as String,
    accessToken: map['accessToken'] as String,
    serverId: map['serverId'] as String,
    deviceId: map['deviceId'] as String,
  );
}

Future<void> clearServerConfig() => _storage.delete(key: _keyConfig);

// ---------------------------------------------------------------------------
// Provider : cache store (Hive sur disque)
// ---------------------------------------------------------------------------

final cacheStoreProvider = FutureProvider<CacheStore>((ref) async {
  final dir = await getApplicationCacheDirectory();
  return HiveCacheStore('${dir.path}/jellyfin_api_cache');
});

// ---------------------------------------------------------------------------
// Provider : JellyfinApiService (singleton)
// ---------------------------------------------------------------------------

final jellyfinApiServiceProvider = Provider<JellyfinApiService>((ref) {
  // On utilise `read` (pas `watch`) pour éviter que le service soit recréé
  // quand le cacheStore finit de charger — ce qui effacerait la config d'auth.
  final cacheStore = ref.read(cacheStoreProvider).valueOrNull;
  return JellyfinApiService(cacheStore: cacheStore);
});

// ---------------------------------------------------------------------------
// Notifier : session (auth + config serveur)
// ---------------------------------------------------------------------------

class SessionState {
  final JellyfinServerConfig? config;
  final bool isLoading;
  final String? error;

  const SessionState({this.config, this.isLoading = false, this.error});

  bool get isAuthenticated => config != null;

  SessionState copyWith({
    JellyfinServerConfig? config,
    bool? isLoading,
    String? error,
  }) =>
      SessionState(
        config: config ?? this.config,
        isLoading: isLoading ?? this.isLoading,
        error: error ?? this.error,
      );
}

class SessionNotifier extends AsyncNotifier<SessionState> {
  @override
  Future<SessionState> build() async {
    // Restaure la session sauvegardée au démarrage
    final saved = await loadServerConfig();
    if (saved != null) {
      ref.read(jellyfinApiServiceProvider).configure(saved);
      return SessionState(config: saved);
    }
    return const SessionState();
  }

  /// Authentifie l'utilisateur et persiste la config.
  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
    required String deviceId,
  }) async {
    state = AsyncData(state.valueOrNull?.copyWith(isLoading: true) ??
        const SessionState(isLoading: true));
    try {
      await ref.read(jellyfinApiServiceProvider).authenticate(
            serverUrl: serverUrl.trimRight().replaceAll(RegExp(r'/$'), ''),
            username: username,
            password: password,
            deviceId: deviceId,
          );
      final config = ref.read(jellyfinApiServiceProvider).config;
      await saveServerConfig(config);
      state = AsyncData(SessionState(config: config));
    } catch (e, st) {
      state = AsyncData(SessionState(error: _parseError(e)));
      // On laisse aussi Riverpod tracer l'erreur
      Error.throwWithStackTrace(e, st);
    }
  }

  /// Déconnexion et nettoyage de la session.
  Future<void> logout() async {
    await clearServerConfig();
    state = const AsyncData(SessionState());
  }

  String _parseError(Object e) {
    if (e is DioException) {
      switch (e.response?.statusCode) {
        case 401:
          return 'Identifiants incorrects';
        case 404:
          return 'Serveur introuvable à cette adresse';
        default:
          return 'Erreur réseau : ${e.message}';
      }
    }
    return e.toString();
  }
}

final sessionProvider =
    AsyncNotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);

// ---------------------------------------------------------------------------
// Providers de données (utilisés par les écrans)
// ---------------------------------------------------------------------------

/// Médiathèques photo/vidéo disponibles
final librariesProvider = FutureProvider<List<JellyfinLibrary>>((ref) async {
  ref.watch(sessionProvider); // Re-fetch si la session change
  return ref.read(jellyfinApiServiceProvider).getLibraries();
});

/// Première page de la timeline
final timelineFirstPageProvider =
    FutureProvider.family<JellyfinItemsResult, List<String>?>((ref, libraryIds) {
  return ref
      .read(jellyfinApiServiceProvider)
      .getTimeline(libraryIds: libraryIds);
});

/// Enfants d'un dossier (pour la vue Albums)
final folderChildrenProvider =
    FutureProvider.family<JellyfinItemsResult, String>((ref, folderId) {
  return ref
      .read(jellyfinApiServiceProvider)
      .getFolderChildren(parentId: folderId);
});
