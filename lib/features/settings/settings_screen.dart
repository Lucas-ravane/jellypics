// lib/features/settings/settings_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/jellyfin_providers.dart';
import '../../core/l10n/app_strings.dart';
import 'excluded_folders_notifier.dart';
import '../upload/sync_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).valueOrNull;
    final config = session?.config;
    final colors = Theme.of(context).colorScheme;
    final excludedCount = ref.watch(excludedCountProvider);
    final s = ref.watch(stringsProvider);
    final currentLang =
        ref.watch(languageProvider).valueOrNull?.languageCode ?? 'fr';

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            title: Text(s.settings,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 22)),
            backgroundColor: colors.surface,
            surfaceTintColor: Colors.transparent,
            actions: [
              IconButton(
                icon: Icon(Icons.headset_mic_outlined,
                    color: colors.onSurface.withOpacity(0.5)),
                tooltip: s.support,
                onPressed: () => context.push('/support'),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Serveur ───────────────────────────────────────────
                _SectionHeader(s.server),
                _InfoTile(
                    icon: Icons.dns_outlined,
                    label: s.url,
                    value: config?.baseUrl ?? '—'),
                _InfoTile(
                    icon: Icons.person_outline,
                    label: s.user,
                    value: config != null
                        ? config.userId.substring(0, 8)
                        : '—'),
                _InfoTile(
                    icon: Icons.fingerprint,
                    label: s.device,
                    value: config != null
                        ? config.deviceId.substring(0, 12)
                        : '—'),

                const SizedBox(height: 8),

                // ── Timeline ──────────────────────────────────────────
                _SectionHeader(s.timeline),

                // Synchronisation
                ListTile(
                  leading: Icon(Icons.sync_rounded,
                      color: colors.onSurface.withOpacity(0.6)),
                  title: Text(s.synchronization,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                  subtitle: Text(s.syncSubtitle,
                      style: TextStyle(fontSize: 13,
                          color: colors.onSurface.withOpacity(0.5))),
                  trailing: Icon(Icons.chevron_right,
                      color: colors.onSurface.withOpacity(0.4)),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const SyncScreen(), fullscreenDialog: true)),
                ),

                // Dossiers exclus
                ListTile(
                  leading: Icon(Icons.folder_off_outlined,
                      color: excludedCount > 0
                          ? colors.error
                          : colors.onSurface.withOpacity(0.6)),
                  title: Text(s.excludedFolders,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w500)),
                  subtitle: Text(
                    excludedCount == 0
                        ? s.allFoldersIncluded
                        : s.excludedCount(excludedCount),
                    style: TextStyle(
                        fontSize: 13,
                        color: excludedCount > 0
                            ? colors.error
                            : colors.onSurface.withOpacity(0.5)),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (excludedCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text('$excludedCount',
                              style: TextStyle(
                                  color: colors.onErrorContainer,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600)),
                        ),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right,
                          color: colors.onSurface.withOpacity(0.4)),
                    ],
                  ),
                  onTap: () => context.push('/settings/folders'),
                ),

                // Réinitialiser les exclusions
                if (excludedCount > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _confirmResetExclusions(context, ref, s),
                      icon: Icon(Icons.refresh_rounded, color: colors.error),
                      label: Text(s.resetExclusions,
                          style: TextStyle(color: colors.error)),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                            color: colors.error.withOpacity(0.4)),
                        minimumSize: const Size(double.infinity, 44),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),

                const SizedBox(height: 8),

                // ── Application ───────────────────────────────────────
                _SectionHeader(s.application),

                // Langue
                ListTile(
                  leading: Icon(Icons.language,
                      color: colors.onSurface.withOpacity(0.6)),
                  title: Text(s.language,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w500)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        currentLang == 'fr' ? '🇫🇷 ${S.french}' : '🇬🇧 ${S.english}',
                        style: TextStyle(
                            color: colors.onSurface.withOpacity(0.5),
                            fontSize: 14),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right,
                          color: colors.onSurface.withOpacity(0.4)),
                    ],
                  ),
                  onTap: () => _showLanguagePicker(context, ref, s),
                ),

                _InfoTile(
                    icon: Icons.info_outline,
                    label: s.version,
                    value: '1.0.0'),

                const SizedBox(height: 8),

                // ── Support ───────────────────────────────────────────
                _SectionHeader(s.support),
                ListTile(
                  leading: Icon(Icons.headset_mic_outlined,
                      color: colors.primary),
                  title: Text(s.contactSupport,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w500)),
                  subtitle: Text(s.openTicket,
                      style: TextStyle(
                          fontSize: 13,
                          color: colors.onSurface.withOpacity(0.5))),
                  trailing: Icon(Icons.chevron_right,
                      color: colors.onSurface.withOpacity(0.4)),
                  onTap: () => context.push('/support'),
                ),

                const SizedBox(height: 8),

                // ── Compte ────────────────────────────────────────────
                _SectionHeader(s.account),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => _confirmLogout(context, ref, s),
                    icon: Icon(Icons.logout, color: colors.error),
                    label: Text(s.logout,
                        style: TextStyle(color: colors.error)),
                    style: OutlinedButton.styleFrom(
                      side:
                          BorderSide(color: colors.error.withOpacity(0.5)),
                      padding: const EdgeInsets.symmetric(
                          vertical: 14, horizontal: 20),
                      minimumSize: const Size(double.infinity, 0),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showLanguagePicker(BuildContext context, WidgetRef ref, S s) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        final currentLang =
            ref.read(languageProvider).valueOrNull?.languageCode ?? 'fr';
        final colors = Theme.of(ctx).colorScheme;

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 36, height: 4,
                decoration: BoxDecoration(
                    color: colors.onSurface.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 16),
              Text(s.language,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ListTile(
                leading: const Text('🇫🇷', style: TextStyle(fontSize: 24)),
                title: const Text(S.french),
                trailing: currentLang == 'fr'
                    ? Icon(Icons.check_rounded, color: colors.primary)
                    : null,
                onTap: () {
                  ref.read(languageProvider.notifier).setLanguage('fr');
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Text('🇬🇧', style: TextStyle(fontSize: 24)),
                title: const Text(S.english),
                trailing: currentLang == 'en'
                    ? Icon(Icons.check_rounded, color: colors.primary)
                    : null,
                onTap: () {
                  ref.read(languageProvider.notifier).setLanguage('en');
                  Navigator.pop(ctx);
                },
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  Future<void> _confirmResetExclusions(
      BuildContext context, WidgetRef ref, S s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.resetExclusionsTitle),
        content: Text(s.resetExclusionsBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.reset),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      // Supprime toutes les exclusions une par une
      final notifier = ref.read(excludedFoldersProvider.notifier);
      final current =
          ref.read(excludedFoldersProvider).valueOrNull?.excluded ?? {};
      for (final id in current.toList()) {
        await notifier.toggle(id, []);
      }
    }
  }

  Future<void> _confirmLogout(
      BuildContext context, WidgetRef ref, S s) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.logoutConfirmTitle),
        content: Text(s.logoutConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.logout),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(sessionProvider.notifier).logout();
    }
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(title.toUpperCase(),
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withOpacity(0.45))),
      );
}

class _InfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _InfoTile(
      {required this.icon, required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon, color: colors.onSurface.withOpacity(0.6)),
      title: Text(label,
          style: TextStyle(
              fontSize: 13, color: colors.onSurface.withOpacity(0.5))),
      subtitle: Text(value,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
    );
  }
}
