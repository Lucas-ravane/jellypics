// lib/features/timeline/timeline_notifier.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:collection/collection.dart';
import '../../core/api/jellyfin_models.dart';
import '../../core/api/jellyfin_providers.dart';
import '../settings/excluded_folders_notifier.dart';

class TimelineGroup {
  final DateTime month;
  final List<JellyfinItem> items;
  const TimelineGroup({required this.month, required this.items});
}

class TimelineState {
  final List<TimelineGroup> groups;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final int totalCount;
  final int serverOffset;
  final String? error;

  const TimelineState({
    this.groups = const [],
    this.isLoading = false,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.totalCount = 0,
    this.serverOffset = 0,
    this.error,
  });

  int get loadedCount => groups.fold(0, (s, g) => s + g.items.length);

  TimelineState copyWith({
    List<TimelineGroup>? groups,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    int? totalCount,
    int? serverOffset,
    String? error,
  }) =>
      TimelineState(
        groups: groups ?? this.groups,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        hasMore: hasMore ?? this.hasMore,
        totalCount: totalCount ?? this.totalCount,
        serverOffset: serverOffset ?? this.serverOffset,
        error: error,
      );

  DateTime? get oldestServerDate {
    DateTime? oldest;
    for (final g in groups) {
      for (final item in g.items) {
        final d = item.dateTaken;
        if (d != null && (oldest == null || d.isBefore(oldest))) oldest = d;
      }
    }
    return oldest;
  }
}

class TimelineNotifier extends Notifier<TimelineState> {
  static const _pageSize = 100;
  bool _loading = false;

  @override
  TimelineState build() {
    _loading = false;

    // Login → charge
    ref.listen(sessionProvider, (prev, next) {
      final wasAuth = prev?.valueOrNull?.isAuthenticated ?? false;
      final isAuth = next.valueOrNull?.isAuthenticated ?? false;
      if (!wasAuth && isAuth && !_loading) Future.microtask(loadInitial);
      if (wasAuth && !isAuth) {
        _loading = false;
        state = const TimelineState();
      }
    });

    // Exclusions de base changées → recharge
    ref.listen<Set<String>>(excludedIdsProvider, (prev, next) {
      if (!const SetEquality().equals(prev ?? {}, next) && !_loading) {
        Future.microtask(loadInitial);
      }
    });

    // Expansion terminée → recharge.
    // Retire la condition hasExclusions : doit aussi recharger quand on
    // SUPPRIME toutes les exclusions (expanded devient {}).
    ref.listen(expandedExclusionProvider, (prev, next) {
      final wasLoading = prev == null || prev.isLoading;
      final nowDone = next.hasValue && !next.isLoading;
      if (wasLoading && nowDone && !_loading) {
        Future.microtask(loadInitial);
      }
    });

    Future.microtask(loadInitial);
    return const TimelineState(isLoading: true);
  }

  Future<void> loadInitial() async {
    if (_loading) return;
    _loading = true;
    try {
      state = const TimelineState(isLoading: true);

      // 1. Attend la session (SecureStorage, ~100ms)
      final session = await ref.read(sessionProvider.future);
      if (!session.isAuthenticated) {
        state = const TimelineState();
        return;
      }

      // 2. Attend les exclusions de base (SharedPreferences, ~10ms)
      await ref.read(excludedFoldersProvider.future);

      // 3. Si l'expansion est en cours de calcul, on attend jusqu'à 15s.
      //    Snapshot l'état AVANT le fetch pour détecter un changement survenu
      //    pendant le chargement (ex : l'utilisateur exclut un dossier en cours).
      if (ref.read(expandedExclusionProvider).isLoading) {
        try {
          await ref
              .read(expandedExclusionProvider.future)
              .timeout(const Duration(seconds: 15));
        } catch (_) {
          // Timeout → continue avec exclusions partielles (IDs racines)
        }
      }
      final expansionBefore = ref.read(expandedExclusionProvider).valueOrNull;

      // 4. Charge la timeline
      final result = await fetchTimelinePage(
          ref: ref, startIndex: 0, pageSize: _pageSize);

      // 4b. Pré-charge plusieurs pages supplémentaires directement ici,
      //     sans passer par _loading, pour remplir l'écran d'emblée.
      //     Arrête si hasMore=false ou si on a assez d'items (3 × pageSize).
      var allItems = result.items;
      var currentOffset = result.serverOffset;
      var hasMore = result.hasMore;
      var totalCount = result.totalCount;
      const preloadPages = 2; // 2 pages supplémentaires = 3 pages au total
      for (var i = 0; i < preloadPages && hasMore; i++) {
        final more = await fetchTimelinePage(
            ref: ref, startIndex: currentOffset, pageSize: _pageSize);
        allItems = [...allItems, ...more.items];
        currentOffset += more.serverOffset;
        hasMore = more.hasMore;
        totalCount = more.totalCount;
      }

      state = TimelineState(
        groups: _groupByMonth(allItems),
        hasMore: hasMore,
        totalCount: totalCount,
        serverOffset: currentOffset,
      );

      // 5. Si l'expansion a changé PENDANT le fetch (ex : exclusion ajoutée
      //    ou supprimée en cours de chargement), on relance pour appliquer
      //    le bon filtre. La comparaison SetEquality évite les rechargements
      //    inutiles si la valeur est identique.
      final expansionNow = ref.read(expandedExclusionProvider).valueOrNull;
      if (!const SetEquality().equals(expansionBefore, expansionNow)) {
        _loading = false;
        Future.microtask(loadInitial);
        return;
      }
    } catch (e, st) {
      // ignore: avoid_print
      print('[Timeline] ERROR: $e\n$st');
      state = TimelineState(error: e.toString());
    } finally {
      _loading = false;
    }
  }

  void loadInitialIfNeeded() {
    // Détecte l'état incohérent : isLoading=true mais _loading=false
    // (peut arriver si le notifier a été reconstruit de façon inattendue).
    if (state.isLoading && !_loading) {
      Future.microtask(loadInitial);
      return;
    }
    if (!_loading && state.groups.isEmpty && state.error == null) {
      Future.microtask(loadInitial);
    }
  }

  Future<void> refresh() async {
    _loading = false;
    await loadInitial();
  }

  Future<void> loadMore() async {
    if (state.isLoadingMore || !state.hasMore) return;
    state = state.copyWith(isLoadingMore: true);
    try {
      final result = await fetchTimelinePage(
          ref: ref, startIndex: state.serverOffset, pageSize: _pageSize);
      final allItems = [
        ...state.groups.expand((g) => g.items),
        ...result.items,
      ];
      state = state.copyWith(
        groups: _groupByMonth(allItems),
        isLoadingMore: false,
        hasMore: result.hasMore,
        serverOffset: state.serverOffset + result.serverOffset,
      );
    } catch (e) {
      state = state.copyWith(isLoadingMore: false, error: e.toString());
    }
  }

  List<TimelineGroup> _groupByMonth(List<JellyfinItem> items) {
    final grouped = groupBy(items, (item) {
      final date = item.dateTaken ?? DateTime(1970);
      return DateTime(date.year, date.month);
    });
    return grouped.entries
        .map((e) => TimelineGroup(month: e.key, items: e.value))
        .toList()
      ..sort((a, b) => b.month.compareTo(a.month));
  }
}

final timelineProvider =
    NotifierProvider<TimelineNotifier, TimelineState>(TimelineNotifier.new);

const _monthsFr = [
  'Janvier', 'Février', 'Mars', 'Avril', 'Mai', 'Juin',
  'Juillet', 'Août', 'Septembre', 'Octobre', 'Novembre', 'Décembre',
];
const _monthsEn = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

String monthLabel(DateTime date, String langCode) {
  final months = langCode == 'en' ? _monthsEn : _monthsFr;
  final now = DateTime.now();
  if (date.year == now.year) return months[date.month - 1];
  return '${months[date.month - 1]} ${date.year}';
}
