import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../store.dart';
import '../theme.dart';
import '../files.dart';
import '../notify.dart';
import '../photos.dart';
import '../models.dart';
import 'bank_page.dart';
import 'key_help.dart';
import 'onboarding_page.dart';
import 'year_review_page.dart';
import 'recurring_page.dart';
import 'widgets.dart';
import 'update_ui.dart';
import '../update.dart';
import '../i18n.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _key;
  late final TextEditingController _model;
  bool _showKey = false;

  @override
  void initState() {
    super.initState();
    _key = TextEditingController(text: store.apiKey);
    _model = TextEditingController(text: store.model);
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, {Widget? suffix, String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffix,
      filled: true,
      fillColor: AppColors.of(context).card2,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    );
  }

  Future<void> _pasteKey() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = (d?.text ?? '').trim();
    if (!mounted) return;
    if (t.isEmpty) {
      toast(context, tr('Буфер обмена пуст. Сначала скопируйте ключ.'));
      return;
    }
    setState(() => _key.text = t);
  }

  void _saveGemini() {
    store.saveSettings(key: _key.text, modelName: _model.text);
    FocusScope.of(context).unfocus();
    toast(context, tr('Сохранено'));
  }

  Future<void> _export() async {
    await Clipboard.setData(ClipboardData(text: store.exportJson()));
    store.markExported();
    if (!mounted) return;
    toast(context,
        tr('Копия скопирована. Вставьте её в заметки, Telegram («Избранное») или письмо себе.'));
  }

  Future<void> _import() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      toast(context, tr('Буфер обмена пуст. Сначала скопируйте текст резервной копии.'));
      return;
    }
    final ok = await confirmDialog(
      context,
      title: tr('Восстановить из буфера?'),
      text: tr('Чеки из копии будут добавлены к текущим. Уже имеющиеся чеки не изменятся и не удалятся.'),
      yes: tr('Восстановить'),
    );
    if (!ok || !mounted) return;
    final n = store.importJson(text);
    if (n == null) {
      toast(context, tr('Текст не похож на резервную копию.'));
    } else if (n == -1) {
      toast(context,
          tr('Эта копия сделана в другой основной валюте. Восстановить её можно только в приложение без трат.'));
    } else if (n == 0) {
      toast(context, tr('Новых чеков в копии нет.'));
    } else {
      toast(context, tr('Добавлено чеков: {0}', [n]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final le = store.lastExport;
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 12, 20, 32),
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: tr('Назад'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Text(
                      tr('Настройки'),
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 12, top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionTitle(tr('Распознавание чеков (Gemini)')),
                      const SizedBox(height: 12),
                      Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _key,
                              obscureText: !_showKey,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: _dec(
                                tr('Ключ API'),
                                suffix: IconButton(
                                  tooltip: _showKey ? tr('Скрыть') : tr('Показать'),
                                  onPressed: () => setState(() => _showKey = !_showKey),
                                  icon: Icon(_showKey
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            // Wrap: на узком экране или с крупным шрифтом вторая
                            // кнопка переносится на новую строку, а не обрезается
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 8,
                              children: [
                                TextButton.icon(
                                  onPressed: _pasteKey,
                                  icon: const Icon(Icons.content_paste, size: 18),
                                  label: Text(tr('Вставить')),
                                ),
                                TextButton.icon(
                                  onPressed: () => showKeyHelp(context),
                                  icon: const Icon(Icons.help_outline, size: 18),
                                  label: Text(tr('Как получить ключ?')),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _model,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: _dec(tr('Модель'), hint: 'gemini-3.1-flash-lite'),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              tr('Ключ хранится только на этом телефоне и не попадает в резервную копию.'),
                              style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                            ),
                            const SizedBox(height: 14),
                            PrimaryButton(label: tr('Сохранить'), onTap: _saveGemini),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      SectionTitle(tr('Регулярные траты')),
                      const SizedBox(height: 12),
                      Panel(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Tap(
                          radius: 16,
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => const RecurringPage())),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                            child: Row(
                              children: [
                                Icon(Icons.repeat, color: c.accent),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    store.recurring.isEmpty
                                        ? tr('Аренда, связь, подписки')
                                        : tr('Настроено: {0}', [store.recurring.length]),
                                    style: const TextStyle(
                                        fontSize: 15, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Icon(Icons.chevron_right, color: c.muted),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      SectionTitle(tr('Банковская выписка')),
                      const SizedBox(height: 12),
                      Panel(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Tap(
                          radius: 16,
                          onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const BankPage())),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                            child: Row(
                              children: [
                                Icon(Icons.account_balance_outlined, color: c.accent),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    store.bankTxs.isEmpty
                                        ? tr('Импорт выписок: Монобанк, Приват, N26, Sparkasse')
                                        : tr('Ждут проверки: {0}', [store.pendingBank.length]),
                                    style: const TextStyle(
                                        fontSize: 15, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Icon(Icons.chevron_right, color: c.muted),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      SectionTitle(tr('Фото чеков')),
                      const SizedBox(height: 12),
                      Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final o in [
                                  ['auto', tr('Автоматически')],
                                  ['1', tr('1 месяц')],
                                  ['3', tr('3 месяца')],
                                  ['12', tr('1 год')],
                                  ['24', tr('2 года')],
                                  ['0', tr('Не хранить')],
                                ])
                                  _smallChip(c, store.photoMode == o[0], o[1], () {
                                    store.updateSettings(() => store.photoMode = o[0]);
                                    cleanupPhotos().then((_) {
                                      if (mounted) setState(() {});
                                    });
                                  }),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              store.photoMode == 'auto'
                                  ? tr('Срок зависит от покупки: продукты и кафе — 1 месяц, одежда и заказы с доставкой — 3 месяца (возврат), счета, учёба, врачи и проезд — 18 месяцев (налоговая декларация), техника и вещи от {0} — 2 года (гарантия).', ['${money(eurApprox(100))} $baseSym'])
                                  : store.photoMode == '0'
                                      ? tr('Фото новых чеков не сохраняются. Уже сохранённые удалятся по прежнему сроку или вручную.')
                                      : tr('Фото удаляются через выбранный срок после даты покупки.'),
                              style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr('Удаляется только фото — трата и позиции остаются. Отдельный чек можно отметить «Хранить фото всегда».'),
                              style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                            ),
                            const SizedBox(height: 12),
                            FutureBuilder<(int, int)>(
                              future: photoUsage(),
                              builder: (context, snap) {
                                final d = snap.data;
                                final mb = d == null ? 0.0 : d.$2 / (1024 * 1024);
                                return Text(
                                  tr('Сейчас сохранено фото: {0}, занято {1} МБ', [
                                    d?.$1 ?? 0,
                                    mb.toStringAsFixed(1).replaceAll('.', ','),
                                  ]),
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                                );
                              },
                            ),
                            const SizedBox(height: 12),
                            PrimaryButton(
                              label: tr('Удалить все фото'),
                              secondary: true,
                              onTap: () async {
                                final ok = await confirmDialog(
                                  context,
                                  title: tr('Удалить все фото чеков?'),
                                  text: tr('Траты и позиции останутся, исчезнут только сами фото и PDF.'),
                                );
                                if (!ok) return;
                                await deleteAllPhotos();
                                if (mounted) setState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                      if (store.receipts.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Panel(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Tap(
                            radius: 16,
                            onTap: () => showYearPicker(context),
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                              child: Row(
                                children: [
                                  Icon(Icons.auto_awesome, color: c.accent),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      tr('Итоги года'),
                                      style: const TextStyle(
                                          fontSize: 15, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  Icon(Icons.chevron_right, color: c.muted),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      SectionTitle(tr('Уведомления')),
                      const SizedBox(height: 12),
                      Panel(
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(tr('Итог недели'),
                                      style: const TextStyle(
                                          fontSize: 15, fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text(
                                    tr('По воскресеньям в 19:00: сколько потрачено и на что больше всего.'),
                                    style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: store.weeklyNotif,
                              activeThumbColor: c.accent,
                              onChanged: (v) {
                                store.updateSettings(() => store.weeklyNotif = v);
                                if (v) requestNotificationPermission();
                                updateNotifications();
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Panel(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        child: Tap(
                          radius: 16,
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => const OnboardingPage(fromSettings: true))),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                            child: Row(
                              children: [
                                Icon(Icons.school_outlined, color: c.accent),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    tr('Показать знакомство с приложением'),
                                    style: const TextStyle(
                                        fontSize: 15, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Icon(Icons.chevron_right, color: c.muted),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      SectionTitle(tr('Тема')),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _themeChip(c, 'system', tr('Как в системе')),
                          const SizedBox(width: 8),
                          _themeChip(c, 'dark', tr('Тёмная')),
                          const SizedBox(width: 8),
                          _themeChip(c, 'light', tr('Светлая')),
                        ],
                      ),
                      const SizedBox(height: 24),
                      SectionTitle(tr('Язык')),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _langChip(c, 'system', tr('Как в системе')),
                          const SizedBox(width: 8),
                          _langChip(c, 'uk', 'Українська'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _langChip(c, 'ru', 'Русский'),
                          const SizedBox(width: 8),
                          _langChip(c, 'en', 'English'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _langChip(c, 'de', 'Deutsch'),
                          const SizedBox(width: 8),
                          _langChip(c, 'fr', 'Français'),
                        ],
                      ),
                      const SizedBox(height: 24),
                      SectionTitle(tr('Основная валюта')),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          for (final code in kBaseCurrencies) ...[
                            if (code != kBaseCurrencies.first) const SizedBox(width: 8),
                            _chip(
                              c,
                              baseCur == code,
                              '${curSymbol(code)}  ${currencyOf(code).name}',
                              store.canChangeBase ? () => store.setBaseCur(code) : () {},
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        store.canChangeBase
                            ? tr('В ней считается вся статистика. Чеки в других валютах переводятся по курсу на дату покупки.')
                            : tr('Основную валюту можно сменить, только пока нет ни одной траты.'),
                        style: TextStyle(fontSize: 13, color: c.muted),
                      ),
                      const SizedBox(height: 24),
                      SectionTitle(tr('Обновления')),
                      const SizedBox(height: 12),
                      Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Версия {0}', [kAppVersion]),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tr('Spendbik сам проверяет новые версии на GitHub раз в 12 часов.'),
                              style: TextStyle(fontSize: 13, color: c.muted),
                            ),
                            const SizedBox(height: 12),
                            PrimaryButton(
                              secondary: true,
                              icon: Icons.system_update,
                              label: tr('Проверить обновления'),
                              onTap: () => checkForUpdates(context, manual: true),
                            ),
                            const SizedBox(height: 8),
                            PrimaryButton(
                              secondary: true,
                              icon: Icons.auto_awesome,
                              label: tr('Что нового'),
                              onTap: () => showWhatsNew(context, kChangelog),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      SectionTitle(tr('Данные')),
                      const SizedBox(height: 12),
                      Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Чеков и трат: {0}', [store.receipts.length]),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              le == null
                                  ? tr('Резервная копия ещё не делалась.')
                                  : tr('Последняя копия: {0}', [dateStr(le)]),
                              style: TextStyle(fontSize: 13, color: c.muted),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              tr('Данные хранятся только на этом телефоне. Приложение само держит запасную копию файла на случай повреждения. От потери телефона или удаления приложения спасает только своя резервная копия: нажмите кнопку ниже и вставьте текст в заметки или в чат «Избранное» в Telegram.'),
                              style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                            ),
                            const SizedBox(height: 14),
                            PrimaryButton(
                              label: tr('Скопировать резервную копию'),
                              icon: Icons.copy_all_outlined,
                              onTap: _export,
                            ),
                            const SizedBox(height: 10),
                            PrimaryButton(
                              label: tr('Восстановить из буфера обмена'),
                              icon: Icons.restore,
                              secondary: true,
                              onTap: _import,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _langChip(AppColors c, String l, String label) =>
      _chip(c, store.lang == l, label, () => store.setLang(l));

  Widget _themeChip(AppColors c, String mode, String label) =>
      _chip(c, store.themeMode == mode, label, () => store.setTheme(mode));

  Widget _smallChip(AppColors c, bool selected, String label, VoidCallback onTap) {
    return Material(
      color: selected ? c.accent : c.card2,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? c.onAccent : c.text,
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(AppColors c, bool selected, String label, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: selected ? c.accent : c.card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? c.onAccent : c.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
