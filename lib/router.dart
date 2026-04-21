// lib/router.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'core/api/jellyfin_providers.dart';
import 'core/l10n/app_strings.dart';
import 'features/auth/login_screen.dart';
import 'features/main_shell.dart';
import 'features/onboarding/language_screen.dart';
import 'features/timeline/timeline_screen.dart';
import 'features/albums/albums_screen.dart';
import 'features/albums/album_detail_screen.dart';
import 'features/viewer/viewer_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/settings/folder_exclusion_screen.dart';
import 'features/support/support_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/timeline',
    redirect: (context, state) {
      final langState = ref.read(languageProvider);
      final sessionState = ref.read(sessionProvider);

      // Attendre que TOUS les deux soient prêts avant toute redirection.
      // Si on redirige vers /login pendant que la session charge encore
      // (valueOrNull == null car AsyncLoading), on crée un aller-retour
      // /timeline → /login → /timeline inutile qui désynchronise la timeline.
      if (langState.isLoading || sessionState.isLoading) return null;

      final locale = langState.valueOrNull;
      // Langue jamais choisie → écran onboarding
      if (locale == null || locale.languageCode == '__unset__') {
        if (state.matchedLocation == '/language') return null;
        return '/language';
      }

      final isLoggedIn = sessionState.valueOrNull?.isAuthenticated ?? false;
      final loc = state.matchedLocation;

      if (!isLoggedIn && loc != '/login' && loc != '/language') return '/login';
      if (isLoggedIn && loc == '/login') return '/timeline';
      return null;
    },
    refreshListenable: _CompositeListenable(ref),
    routes: [
      GoRoute(path: '/language', builder: (_, __) => const LanguageScreen()),
      GoRoute(path: '/login',    builder: (_, __) => const LoginScreen()),
      ShellRoute(
        builder: (context, state, child) => MainShell(child: child),
        routes: [
          GoRoute(path: '/timeline', builder: (_, __) => const TimelineScreen()),
          GoRoute(path: '/albums',   builder: (_, __) => const AlbumsScreen()),
          GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen(), routes: [
            GoRoute(path: 'folders',
                builder: (_, __) => const FolderExclusionScreen()),
          ]),
        ],
      ),
      GoRoute(path: '/albums/:id',
          builder: (context, state) => AlbumDetailScreen(
              folderId: state.pathParameters['id']!,
              folderName: state.uri.queryParameters['name'] ?? '')),
      GoRoute(path: '/viewer',
          builder: (context, state) => ViewerScreen(args: state.extra as ViewerArgs)),
      GoRoute(path: '/support', builder: (_, __) => const SupportScreen()),
    ],
  );
});

class _CompositeListenable extends ChangeNotifier {
  _CompositeListenable(Ref ref) {
    ref.listen(languageProvider, (_, __) => notifyListeners());
    ref.listen(sessionProvider,  (_, __) => notifyListeners());
  }
}
