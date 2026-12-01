import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../theme.dart';
import 'widgets.dart';

const String kKeyUrl = 'https://aistudio.google.com/apikey';

/// Пошаговая инструкция: как получить бесплатный ключ Gemini.
Future<void> showKeyHelp(BuildContext context) {
  final c = AppColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => const _KeyHelp(),
  );
}

class _KeyHelp extends StatelessWidget {
  const _KeyHelp();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final steps = [
      tr('Откройте в браузере сайт Google AI Studio (кнопка ниже копирует ссылку) и войдите в свой Google-аккаунт.'),
      tr('Если сайт попросит, примите условия использования.'),
      tr('Нажмите «Create API key» («Создать ключ API»). Если спросят про проект, выберите любой или создайте новый.'),
      tr('Появится ключ — длинная строка из букв и цифр. Нажмите рядом значок копирования.'),
      tr('Вернитесь в Spendbik: Настройки → поле «Ключ API» → кнопка «Вставить» → «Сохранить».'),
    ];
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          children: [
            Text(
              tr('Как получить ключ Gemini'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              tr('Ключ бесплатный, банковская карта не нужна. Это займёт пару минут.'),
              style: TextStyle(fontSize: 14, height: 1.4, color: c.muted),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: c.onAccent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(steps[i],
                            style: const TextStyle(fontSize: 15, height: 1.4)),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Panel(
              color: c.card2,
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      kKeyUrl,
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600, color: c.accent),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: tr('Скопировать ссылку'),
              icon: Icons.link,
              onTap: () async {
                await Clipboard.setData(const ClipboardData(text: kKeyUrl));
                if (context.mounted) {
                  toast(context, tr('Ссылка скопирована. Вставьте её в адресную строку браузера.'));
                }
              },
            ),
            const SizedBox(height: 20),
            Panel(
              color: withA(c.warn, 0.14),
              child: Text(
                tr('Никому не показывайте свой ключ: с ним можно пользоваться вашим лимитом Gemini. Если ключ попал в чужие руки, удалите его на той же странице и создайте новый.'),
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              tr('Бесплатного лимита обычно хватает для личного учёта. Если появится ошибка о лимите, подождите минуту и повторите.'),
              style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
            ),
          ],
        ),
      ),
    );
  }
}
