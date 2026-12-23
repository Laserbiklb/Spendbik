import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import 'key_help.dart';
import 'widgets.dart';

/// Знакомство с приложением: язык, как сканировать, статистика, ключ Gemini, данные.
/// Показывается при первом запуске; повторно — из настроек.
class OnboardingPage extends StatefulWidget {
  /// true — открыто из настроек (по кнопке «Готово» просто закрываем).
  final bool fromSettings;
  const OnboardingPage({super.key, this.fromSettings = false});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final PageController _pc = PageController();
  late final TextEditingController _key;
  int _page = 0;
  static const int _count = 5;

  @override
  void initState() {
    super.initState();
    _key = TextEditingController(text: store.apiKey);
  }

  @override
  void dispose() {
    _pc.dispose();
    _key.dispose();
    super.dispose();
  }

  void _finish() {
    final k = _key.text.trim();
    if (k.isNotEmpty && k != store.apiKey) {
      store.saveSettings(key: k, modelName: store.model);
    }
    if (widget.fromSettings) {
      Navigator.of(context).pop();
    } else {
      store.updateSettings(() => store.onboarded = true);
    }
  }

  void _next() {
    if (_page >= _count - 1) {
      _finish();
    } else {
      _pc.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
    }
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = (d?.text ?? '').trim();
    if (!mounted) return;
    if (t.isEmpty) {
      toast(context, tr('Буфер обмена пуст. Сначала скопируйте ключ.'));
      return;
    }
    setState(() => _key.text = t);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                  child: Row(
                    children: [
                      for (var i = 0; i < _count; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: i == _page ? 22 : 8,
                          height: 8,
                          margin: const EdgeInsets.only(right: 6),
                          decoration: BoxDecoration(
                            color: i == _page ? c.accent : c.card2,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      const Spacer(),
                      if (_page < _count - 1)
                        TextButton(onPressed: _finish, child: Text(tr('Пропустить'))),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pc,
                    onPageChanged: (i) => setState(() => _page = i),
                    children: [
                      _welcome(c),
                      _slide(
                        c,
                        Icons.photo_camera_outlined,
                        tr('Сфотографируйте чек'),
                        [
                          tr('Нажмите «+» внизу и сфотографируйте чек. Подойдут и PDF, скриншоты, заказы из интернет-магазинов.'),
                          tr('Gemini сам распознает магазин, дату, каждую позицию, цену и категорию.'),
                          tr('Проверьте результат и нажмите «Сохранить чек». Без чека трату можно добавить вручную.'),
                        ],
                      ),
                      _slide(
                        c,
                        Icons.pie_chart_outline,
                        tr('Смотрите, куда уходят деньги'),
                        [
                          tr('«Статистика» — траты по группам и подкатегориям: например, «Еда вне дома → Пиццерия».'),
                          tr('Сравнение с прошлым месяцем, дни недели, магазины и подсказки, где можно сэкономить.'),
                          tr('«Все и поиск» на главной — любой товар или магазин и история его цен.'),
                        ],
                      ),
                      _keySlide(c),
                      _slide(
                        c,
                        Icons.lock_outline,
                        tr('Ваши данные — только у вас'),
                        [
                          tr('Все траты хранятся только на этом телефоне, без аккаунтов и рекламы.'),
                          tr('В Gemini уходят только фото чеков, выписки и описания оплат — для распознавания.'),
                          tr('Иногда делайте резервную копию в «Настройках» — так данные переживут смену телефона.'),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: PrimaryButton(
                    label: _page == _count - 1 ? tr('Начать') : tr('Дальше'),
                    onTap: _next,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _welcome(AppColors c) {
    const langs = [
      ['uk', 'Українська'],
      ['ru', 'Русский'],
      ['en', 'English'],
      ['de', 'Deutsch'],
      ['fr', 'Français'],
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      children: [
        Center(
          child: Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(
                colors: [Color(0xFF7C5CFF), Color(0xFF4C2BE0)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Icon(Icons.donut_large, color: Colors.white, size: 54),
          ),
        ),
        const SizedBox(height: 24),
        const Center(
          child: Text('Spendbik',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            tr('Учёт трат по фото чека'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: c.muted),
          ),
        ),
        const SizedBox(height: 36),
        Text(tr('Язык'), style: TextStyle(fontSize: 13, color: c.muted)),
        const SizedBox(height: 10),
        for (final l in langs)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: appLang == l[0] ? c.accent : c.card,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => store.setLang(l[0]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l[1],
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: appLang == l[0] ? c.onAccent : c.text,
                          ),
                        ),
                      ),
                      if (appLang == l[0]) Icon(Icons.check, color: c.onAccent),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (store.canChangeBase) ...[
          const SizedBox(height: 20),
          Text(tr('В какой валюте считать траты?'), style: TextStyle(fontSize: 13, color: c.muted)),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final code in kBaseCurrencies)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: code == kBaseCurrencies.last ? 0 : 8),
                    child: Material(
                      color: baseCur == code ? c.accent : c.card,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => store.setBaseCur(code),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          child: Text(
                            '${curSymbol(code)}  ${currencyOf(code).name}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: baseCur == code ? c.onAccent : c.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            tr('В ней считается вся статистика. Чеки в других валютах переводятся по курсу на дату покупки.'),
            style: TextStyle(fontSize: 13, color: c.muted),
          ),
        ],
      ],
    );
  }

  Widget _slide(AppColors c, IconData icon, String title, List<String> points) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: withA(c.accent, 0.15),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Icon(icon, color: c.accent, size: 38),
        ),
        const SizedBox(height: 24),
        Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.2)),
        const SizedBox(height: 20),
        for (final p in points)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Dot(c.accent, size: 8),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(p, style: const TextStyle(fontSize: 16, height: 1.45)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _keySlide(AppColors c) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 40, 24, 24),
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: withA(c.accent, 0.15),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Icon(Icons.key_outlined, color: c.accent, size: 38),
        ),
        const SizedBox(height: 24),
        Text(tr('Ключ Gemini'),
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        Text(
          tr('Чтобы распознавать чеки, нужен бесплатный ключ Google Gemini. Его получение занимает пару минут, банковская карта не нужна.'),
          style: const TextStyle(fontSize: 16, height: 1.45),
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          label: tr('Как получить ключ?'),
          secondary: true,
          icon: Icons.help_outline,
          onTap: () => showKeyHelp(context),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _key,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: tr('Ключ API'),
            filled: true,
            fillColor: c.card,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            suffixIcon: IconButton(
              tooltip: tr('Вставить'),
              onPressed: _paste,
              icon: const Icon(Icons.content_paste),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          tr('Можно пропустить и добавить ключ позже в «Настройках».'),
          style: TextStyle(fontSize: 13, color: c.muted),
        ),
      ],
    );
  }
}
