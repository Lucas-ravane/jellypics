// lib/features/support/support_screen.dart

import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/l10n/app_strings.dart';

const _kDiscordWebhook = String.fromEnvironment(
  'DISCORD_WEBHOOK_URL',
  defaultValue: '',
);

const _kDiscordInvite = 'https://discord.gg/qNjScArZb';

enum TicketCategory { bug, question, suggestion, other }

extension TicketCategoryExt on TicketCategory {
  String label(S s) => switch (this) {
        TicketCategory.bug => s.ticketBug,
        TicketCategory.question => s.ticketQuestion,
        TicketCategory.suggestion => s.ticketSuggestion,
        TicketCategory.other => s.ticketOther,
      };

  int get discordColor => switch (this) {
        TicketCategory.bug => 0xED4245,
        TicketCategory.question => 0x5865F2,
        TicketCategory.suggestion => 0x57F287,
        TicketCategory.other => 0x9B59B6,
      };

  String get emoji => switch (this) {
        TicketCategory.bug => '🐛',
        TicketCategory.question => '❓',
        TicketCategory.suggestion => '💡',
        TicketCategory.other => '📝',
      };
}

Future<void> _sendToDiscord({
  required TicketCategory category,
  required String pseudo,
  required String message,
  required S s,
}) async {
  if (_kDiscordWebhook.isEmpty) throw Exception('Webhook non configuré');

  final body = {
    'embeds': [
      {
        'title': '${category.emoji} ${category.label(s)} — JellyPics',
        'color': category.discordColor,
        'fields': [
          {'name': '👤 Pseudo', 'value': pseudo.isEmpty ? '—' : pseudo, 'inline': true},
          {'name': '📂 Catégorie', 'value': category.label(s), 'inline': true},
          {'name': '💬 Message', 'value': message, 'inline': false},
        ],
        'footer': {'text': 'JellyPics Support'},
        'timestamp': DateTime.now().toUtc().toIso8601String(),
      }
    ]
  };

  await Dio().post(
    _kDiscordWebhook,
    data: jsonEncode(body),
    options: Options(headers: {'Content-Type': 'application/json'}),
  );
}

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  final _formKey = GlobalKey<FormState>();
  final _pseudoCtrl = TextEditingController();
  final _messageCtrl = TextEditingController();
  TicketCategory _category = TicketCategory.bug;
  bool _isSubmitting = false;
  bool _submitted = false;

  @override
  void dispose() {
    _pseudoCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);
    final s = ref.read(stringsProvider);
    try {
      await _sendToDiscord(
        category: _category,
        pseudo: _pseudoCtrl.text.trim(),
        message: _messageCtrl.text.trim(),
        s: s,
      );
      if (mounted) setState(() { _submitted = true; _isSubmitting = false; });
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(s.supportError),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true, snap: true,
            backgroundColor: colors.surface,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(s.support,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 22)),
          ),
          SliverToBoxAdapter(
            child: _submitted
                ? _SuccessView(s: s, onClose: () => Navigator.of(context).pop())
                : _FormContent(
                    formKey: _formKey,
                    pseudoCtrl: _pseudoCtrl,
                    messageCtrl: _messageCtrl,
                    category: _category,
                    isSubmitting: _isSubmitting,
                    s: s, colors: colors,
                    onCategoryChanged: (c) => setState(() => _category = c),
                    onSubmit: _submit,
                  ),
          ),
        ],
      ),
    );
  }
}

class _FormContent extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController pseudoCtrl, messageCtrl;
  final TicketCategory category;
  final bool isSubmitting;
  final S s;
  final ColorScheme colors;
  final ValueChanged<TicketCategory> onCategoryChanged;
  final VoidCallback onSubmit;

  const _FormContent({
    required this.formKey, required this.pseudoCtrl, required this.messageCtrl,
    required this.category, required this.isSubmitting, required this.s,
    required this.colors, required this.onCategoryChanged, required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Bandeau Discord
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF5865F2).withOpacity(0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF5865F2).withOpacity(0.3)),
              ),
              child: Row(children: [
                const Text('💬', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(s.supportSubtitle,
                      style: TextStyle(fontSize: 13,
                          color: colors.onSurface.withOpacity(0.7))),
                ),
              ]),
            ),
            const SizedBox(height: 24),

            // Catégorie
            Text(s.ticketCategory.toUpperCase(),
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                    letterSpacing: 0.8, color: colors.onSurface.withOpacity(0.45))),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8, runSpacing: 8,
              children: TicketCategory.values.map((c) {
                final sel = c == category;
                return GestureDetector(
                  onTap: () => onCategoryChanged(c),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: sel ? colors.primary : colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('${c.emoji} ${c.label(s)}',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500,
                            color: sel ? colors.onPrimary : colors.onSurface)),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            // Pseudo (optionnel)
            TextFormField(
              controller: pseudoCtrl,
              decoration: InputDecoration(
                labelText: s.pseudo,
                hintText: s.pseudoHint,
                prefixIcon: const Icon(Icons.person_outline, size: 20),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                filled: true, fillColor: colors.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 14),

            // Message
            TextFormField(
              controller: messageCtrl,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: s.ticketDescription,
                hintText: s.messageHint,
                alignLabelWithHint: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                filled: true, fillColor: colors.surfaceContainerHighest,
              ),
              validator: (v) =>
                  (v?.trim().isEmpty ?? true) ? s.fieldRequired : null,
            ),
            const SizedBox(height: 8),
            Text(s.supportAnonymousNote,
                style: TextStyle(fontSize: 12,
                    color: colors.onSurface.withOpacity(0.4))),
            const SizedBox(height: 24),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isSubmitting ? null : onSubmit,
                icon: isSubmitting
                    ? SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: colors.onPrimary))
                    : const Icon(Icons.send_outlined),
                label: Text(isSubmitting ? s.sending : s.sendTicket),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Lien Discord direct
            Center(
              child: TextButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(_kDiscordInvite),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Text('💬', style: TextStyle(fontSize: 15)),
                label: Text(s.joinDiscord,
                    style: const TextStyle(
                        color: Color(0xFF5865F2),
                        fontWeight: FontWeight.w500)),
              ),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

class _SuccessView extends StatelessWidget {
  final S s;
  final VoidCallback onClose;
  const _SuccessView({required this.s, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(children: [
        const SizedBox(height: 40),
        const Text('💬', style: TextStyle(fontSize: 64)),
        const SizedBox(height: 24),
        Text(s.ticketSent,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Text(s.ticketSentSubtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14,
                color: colors.onSurface.withOpacity(0.55))),
        const SizedBox(height: 24),
        // Bouton rejoindre Discord
        OutlinedButton.icon(
          onPressed: () => launchUrl(
            Uri.parse(_kDiscordInvite),
            mode: LaunchMode.externalApplication,
          ),
          icon: const Text('💬', style: TextStyle(fontSize: 16)),
          label: Text(s.joinDiscord),
          style: OutlinedButton.styleFrom(
            side: BorderSide(
                color: const Color(0xFF5865F2).withOpacity(0.6)),
            foregroundColor: const Color(0xFF5865F2),
            padding: const EdgeInsets.symmetric(
                horizontal: 20, vertical: 12),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: onClose, child: Text(s.close)),
      ]),
    );
  }
}
