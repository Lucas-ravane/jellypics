// lib/features/albums/pinned_folders_notifier.dart

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kPinnedKey = 'pinned_folder_ids';

// ---------------------------------------------------------------------------
// Modèle
// ---------------------------------------------------------------------------

class PinnedFolder {
  final String id;
  final String name;
  const PinnedFolder({required this.id, required this.name});

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  factory PinnedFolder.fromJson(Map<String, dynamic> j) =>
      PinnedFolder(id: j['id'] as String, name: j['name'] as String);
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class PinnedFoldersNotifier extends AsyncNotifier<List<PinnedFolder>> {
  @override
  Future<List<PinnedFolder>> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kPinnedKey);
    if (raw == null) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => PinnedFolder.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  bool isPinned(String folderId) =>
      state.valueOrNull?.any((f) => f.id == folderId) ?? false;

  Future<void> toggle(String folderId, String folderName) async {
    final current = List<PinnedFolder>.from(state.valueOrNull ?? []);
    final idx = current.indexWhere((f) => f.id == folderId);
    if (idx >= 0) {
      current.removeAt(idx);
    } else {
      current.add(PinnedFolder(id: folderId, name: folderName));
    }
    await _persist(current);
    state = AsyncData(current);
  }

  Future<void> _persist(List<PinnedFolder> folders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _kPinnedKey, jsonEncode(folders.map((f) => f.toJson()).toList()));
  }
}

final pinnedFoldersProvider =
    AsyncNotifierProvider<PinnedFoldersNotifier, List<PinnedFolder>>(
        PinnedFoldersNotifier.new);
