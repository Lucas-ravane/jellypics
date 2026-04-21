// lib/features/upload/upload_service.dart

import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/api/jellyfin_providers.dart';

// ---------------------------------------------------------------------------
// Modèle
// ---------------------------------------------------------------------------

class UploadTask {
  final String assetId;
  final String fileName;
  bool isDone;
  bool isError;
  String? errorMessage;
  double progress;

  UploadTask({
    required this.assetId,
    required this.fileName,
    this.isDone = false,
    this.isError = false,
    this.errorMessage,
    this.progress = 0,
  });
}

class UploadState {
  final List<UploadTask> tasks;
  final bool isRunning;
  final int done;
  final int total;

  const UploadState({
    this.tasks = const [],
    this.isRunning = false,
    this.done = 0,
    this.total = 0,
  });

  bool get isComplete => !isRunning && total > 0;

  double get overallProgress {
    if (total == 0) return 0;
    if (tasks.isEmpty) return 0;
    final sum = tasks.fold<double>(0, (acc, t) => acc + t.progress);
    return sum / tasks.length;
  }
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class UploadNotifier extends Notifier<UploadState> {
  @override
  UploadState build() => const UploadState();

  UploadState _updatedState(List<UploadTask> tasks, int done) => UploadState(
        tasks: List.unmodifiable(tasks),
        isRunning: true,
        done: done,
        total: tasks.length,
      );

  /// Upload une liste d'assets vers Jellyfin via le plugin MediaUploader.
  /// Préserve la date originale du fichier via les métadonnées du formulaire.
  Future<void> uploadAssets(
    List<AssetEntity> assets, {
    List<String> windowsPaths = const [],
    String? targetFolderId,
  }) async {
    final allCount = assets.length + windowsPaths.length;
    if (allCount == 0) return;

    final api = ref.read(jellyfinApiServiceProvider);
    final baseUrl = api.config.baseUrl;
    final apiKey = api.config.accessToken;

    final tasks = [
      ...assets.map((a) => UploadTask(
            assetId: a.id,
            fileName: a.title ?? '${a.id}.jpg',
          )),
      ...windowsPaths.map((p) => UploadTask(
            assetId: p,
            fileName: p.split('\\').last.split('/').last,
          )),
    ];

    state = UploadState(tasks: tasks, isRunning: true, total: allCount);

    // Upload Android assets
    for (int i = 0; i < assets.length; i++) {
      final asset = assets[i];
      final task = tasks[i];

      try {
        final file = await asset.originFile;
        if (file == null) {
          task.isError = true;
          task.errorMessage = 'Fichier inaccessible';
          state = _updatedState(tasks, i + 1);
          continue;
        }

        final ext = file.path.split('.').last.toLowerCase();
        final fileName = asset.title ?? '${asset.id}.$ext';

        // Date originale du fichier (EXIF ou création)
        final originalDate = asset.createDateTime;
        final dateStr = originalDate.toIso8601String();

        // On tente de modifier la date de modification du fichier temp
        // pour que le serveur l'indexe correctement
        try {
          await file.setLastModified(originalDate);
        } catch (_) {}

        final formData = FormData.fromMap({
          'file': await MultipartFile.fromFile(
            file.path,
            filename: fileName,
          ),
          // Envoi de la date originale comme champ additionnel
          // (interprété par MediaUploader si supporté)
          'originalDate': dateStr,
          if (targetFolderId != null) 'targetPath': targetFolderId,
        });

        final dio = Dio();
        // Construit la date originale ISO 8601
        final originalDateStr = originalDate.toUtc().toIso8601String();

        final response = await dio.post(
          '$baseUrl/Plugins/JellyPics/Upload',
          data: formData,
          options: Options(
            validateStatus: (s) => s != null,
            headers: {
              'X-Emby-Authorization': 'MediaBrowser Token="$apiKey"',
              // Envoie la date originale au plugin pour conservation des métadonnées
              'X-Original-Date': originalDateStr,
            },
          ),
          onSendProgress: (sent, total) {
            if (total > 0) {
              task.progress = sent / total;
              state = _updatedState(tasks, state.done);
            }
          },
        );

        if (response.statusCode != null &&
            response.statusCode! >= 200 &&
            response.statusCode! < 300) {
          task.isDone = true;
          task.progress = 1.0;

          // Tente de mettre à jour la date via l'API Jellyfin après upload
          // en recherchant le fichier nouvellement créé par son nom
          _tryFixDateAfterUpload(
            baseUrl: baseUrl,
            apiKey: apiKey,
            fileName: fileName,
            originalDate: originalDate,
          );
        } else if (response.statusCode == 405 || response.statusCode == 404) {
          task.isError = true;
          task.errorMessage =
              'Plugin JellyPics non installé.\n'
              'Ajoute le dépôt dans Dashboard → Plugins → Repositories\n'
              'URL: github.com/VOTRE_USERNAME/jellypics-plugin\n\n'
              'Besoin d\'aide ? discord.gg/qNjScArZb';
        } else if (response.statusCode == 500) {
          task.isError = true;
          task.errorMessage =
              'Erreur serveur (500). Dossier de destination non configuré ?\n'
              'Dashboard Jellyfin → Plugins → Media Uploader → Target Upload Path\n\n'
              'Besoin d\'aide ? discord.gg/qNjScArZb';
        } else {
          task.isError = true;
          task.errorMessage = 'Erreur HTTP ${response.statusCode}\n'
              'Besoin d\'aide ? discord.gg/qNjScArZb';
        }
      } catch (e) {
        task.isError = true;
        task.errorMessage = e.toString();
      }

      state = _updatedState(tasks, state.done + (task.isDone ? 1 : 0));
    }

    // Upload fichiers Windows (chemins filesystem directs)
    for (int i = 0; i < windowsPaths.length; i++) {
      final path = windowsPaths[i];
      final taskIdx = assets.length + i;
      final task = tasks[taskIdx];
      try {
        final file = File(path);
        if (!file.existsSync()) {
          task.isError = true;
          task.errorMessage = 'Fichier introuvable';
          state = _updatedState(tasks, taskIdx + 1);
          continue;
        }

        final fileName = path.split(Platform.isWindows ? r'\' : '/').last;
        DateTime originalDate;
        try { originalDate = file.statSync().modified; }
        catch (_) { originalDate = DateTime.now(); }

        final formData = FormData.fromMap({
          'file': await MultipartFile.fromFile(path, filename: fileName),
          if (targetFolderId != null) 'targetPath': targetFolderId,
        });

        final response = await Dio().post(
          '$baseUrl/Plugins/JellyPics/Upload',
          data: formData,
          options: Options(
            validateStatus: (s) => s != null,
            headers: {
              'X-Emby-Authorization': 'MediaBrowser Token="$apiKey"',
              'X-Original-Date': originalDate.toUtc().toIso8601String(),
            },
          ),
          onSendProgress: (sent, total) {
            if (total > 0) {
              task.progress = sent / total;
              state = _updatedState(tasks, state.done);
            }
          },
        );

        if (response.statusCode != null &&
            response.statusCode! >= 200 &&
            response.statusCode! < 300) {
          task.isDone = true;
          task.progress = 1.0;
        } else {
          task.isError = true;
          task.errorMessage = 'Erreur serveur (${response.statusCode})';
        }
      } catch (e) {
        task.isError = true;
        task.errorMessage = e.toString();
      }
      state = _updatedState(tasks, state.done + (task.isDone ? 1 : 0));
    }

    state = UploadState(
      tasks: tasks,
      isRunning: false,
      done: tasks.where((t) => t.isDone).length,
      total: tasks.length,
    );
  }

  /// Tente de corriger la date PremiereDate/DateCreated via l'API Jellyfin
  /// après l'upload. On cherche le fichier par son nom puis on met à jour.
  Future<void> _tryFixDateAfterUpload({
    required String baseUrl,
    required String apiKey,
    required String fileName,
    required DateTime originalDate,
  }) async {
    try {
      final dio = Dio();
      final headers = {'X-Emby-Authorization': 'MediaBrowser Token="$apiKey"'};

      // Cherche l'item récemment ajouté par son nom de fichier
      final search = await dio.get(
        '$baseUrl/Items',
        queryParameters: {
          'searchTerm': fileName.replaceAll(RegExp(r'\.[^.]+$'), ''),
          'IncludeItemTypes': 'Photo,Video',
          'Recursive': true,
          'Limit': 5,
          'SortBy': 'DateCreated',
          'SortOrder': 'Descending',
          'Fields': 'DateCreated,PremiereDate',
        },
        options: Options(
          validateStatus: (s) => s != null,
          headers: headers,
        ),
      );

      if (search.statusCode != 200) return;
      final items = (search.data['Items'] as List?) ?? [];
      if (items.isEmpty) return;

      final itemId = items.first['Id'] as String?;
      if (itemId == null) return;

      // Met à jour les métadonnées de date
      await dio.post(
        '$baseUrl/Items/$itemId',
        data: {
          'Id': itemId,
          'PremiereDate': originalDate.toUtc().toIso8601String(),
          'DateCreated': originalDate.toUtc().toIso8601String(),
        },
        options: Options(
          validateStatus: (s) => s != null,
          headers: headers,
        ),
      );
    } catch (_) {
      // Silencieux — la correction de date est best-effort
    }
  }

  void reset() => state = const UploadState();
}

final uploadProvider =
    NotifierProvider<UploadNotifier, UploadState>(UploadNotifier.new);
