// lib/features/onboarding/language_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/l10n/app_strings.dart';

class LanguageScreen extends ConsumerWidget {
  const LanguageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/app_icon.png', width: 80, height: 80),
                const SizedBox(height: 8),
                const Text('JellyPics',
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5)),
                const SizedBox(height: 40),

                Text(
                  'Choisir la langue / Choose language',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Tu pourras la modifier dans les paramètres.\nYou can change it later in settings.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.onSurface.withOpacity(0.5),
                  ),
                ),
                const SizedBox(height: 40),

                // Français
                _LanguageCard(
                  flag: '🇫🇷',
                  label: S.french,
                  subtitle: 'Français',
                  onTap: () async {
                    await ref
                        .read(languageProvider.notifier)
                        .setLanguage('fr');
                    if (context.mounted) context.go('/login');
                  },
                  colors: colors,
                ),
                const SizedBox(height: 16),

                // English
                _LanguageCard(
                  flag: '🇬🇧',
                  label: S.english,
                  subtitle: 'English',
                  onTap: () async {
                    await ref
                        .read(languageProvider.notifier)
                        .setLanguage('en');
                    if (context.mounted) context.go('/login');
                  },
                  colors: colors,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LanguageCard extends StatelessWidget {
  final String flag;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  final ColorScheme colors;

  const _LanguageCard({
    required this.flag,
    required this.label,
    required this.subtitle,
    required this.onTap,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          child: Row(
            children: [
              Text(flag, style: const TextStyle(fontSize: 32)),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w600)),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 13,
                          color: colors.onSurface.withOpacity(0.5))),
                ],
              ),
              const Spacer(),
              Icon(Icons.arrow_forward_ios_rounded,
                  size: 16, color: colors.onSurface.withOpacity(0.3)),
            ],
          ),
        ),
      ),
    );
  }
}
