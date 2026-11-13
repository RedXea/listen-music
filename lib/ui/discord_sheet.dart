import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'player_controller.dart';
import 'theme.dart';

const Color _discordBlurple = Color(0xFF5865F2);

/// Лист «Discord»: включение статуса и Application ID.
Future<void> showDiscordSheet(
  BuildContext context,
  PlayerController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: SpColor.bg,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _DiscordSheet(controller: controller),
  );
}

class _DiscordSheet extends StatefulWidget {
  const _DiscordSheet({required this.controller});

  final PlayerController controller;

  @override
  State<_DiscordSheet> createState() => _DiscordSheetState();
}

class _DiscordSheetState extends State<_DiscordSheet> {
  late final TextEditingController _id = TextEditingController(
    text: widget.controller.discordAppId,
  );

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  void _save() {
    final digits = _id.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits != _id.text) _id.text = digits;
    widget.controller.setDiscordSettings(appId: digits);
    setState(() {});
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Application ID сохранён'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final enabled = controller.discordEnabled;
        final idMissing = enabled && controller.discordAppId.isEmpty;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: _discordBlurple,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.forum_rounded,
                        color: Colors.white,
                        size: 23,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Discord',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.4,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Статус «слушает …» в вашем профиле',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: SpColor.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: enabled,
                  onChanged: (value) =>
                      controller.setDiscordSettings(enabled: value),
                  activeThumbColor: Colors.white,
                  activeTrackColor: _discordBlurple,
                  secondary: const Icon(
                    Icons.visibility_outlined,
                    size: 22,
                    color: SpColor.textSecondary,
                  ),
                  title: const Text(
                    'Показывать трек в Discord',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Название, исполнитель, обложка и прогресс',
                    style: TextStyle(fontSize: 11.5, color: SpColor.textMuted),
                  ),
                ),
                if (idMissing)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Добавьте Application ID ниже — без него Discord не '
                      'покажет статус.',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: Color(0xFFFFB74D),
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                const Text(
                  'APPLICATION ID',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: SpColor.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _id,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        style: const TextStyle(
                          fontSize: 14,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        decoration: InputDecoration(
                          hintText: 'Например, 1234567890123456789',
                          hintStyle: const TextStyle(
                            fontSize: 13,
                            color: SpColor.textMuted,
                          ),
                          filled: true,
                          fillColor: SpColor.card,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (_) => _save(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: _discordBlurple,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 15,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Сохранить',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const Divider(height: 1, color: SpColor.divider),
                const SizedBox(height: 16),
                const Text(
                  'Как получить ID',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                const _Step(
                  number: '1',
                  text:
                      'Откройте Discord Developer Portal и создайте '
                      'приложение — это бесплатно.',
                ),
                const _Step(
                  number: '2',
                  text:
                      'Название приложения будет видно в статусе рядом '
                      'с треком.',
                ),
                const _Step(
                  number: '3',
                  text:
                      'Скопируйте Application ID со страницы General '
                      'Information и вставьте выше.',
                ),
                const _Step(
                  number: '4',
                  text:
                      'Discord должен быть запущен на этом ПК. Статус '
                      'появится при следующем треке.',
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => unawaited(
                      launchUrl(
                        Uri.parse(
                          'https://discord.com/developers/applications',
                        ),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Открыть Developer Portal'),
                    style: TextButton.styleFrom(
                      foregroundColor: _discordBlurple,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  Platform.isWindows
                      ? 'Статус обновляется вместе с плеером и исчезает, '
                            'когда приложение закрыто.'
                      : 'Статус Discord доступен только в Windows-версии.',
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: SpColor.textMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            margin: const EdgeInsets.only(top: 1),
            decoration: const BoxDecoration(
              color: SpColor.chip,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                number,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: SpColor.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: SpColor.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
