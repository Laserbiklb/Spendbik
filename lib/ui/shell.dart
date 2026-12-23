import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../files.dart';
import '../notify.dart';
import '../queue.dart';
import '../store.dart';
import '../theme.dart';
import 'bank_page.dart';
import 'home_page.dart';
import 'manual_page.dart';
import 'scan_page.dart';
import 'settings_page.dart';
import 'stats_page.dart';
import 'motion.dart';
import 'widgets.dart';
import 'update_ui.dart';
import '../i18n.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Приложение могло висеть в памяти несколько дней — досчитываем регулярные траты.
    if (state == AppLifecycleState.resumed) {
      store.applyRecurring();
      processQueue();
    }
    // Свернули приложение — остаток очереди распознает Android в фоне.
    // Пока окно открыто, этим занимается само приложение (иначе чек уйдёт дважды).
    if (state == AppLifecycleState.paused && store.pendingScans.any((p) => !p.failed)) {
      scheduleBackgroundScan();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(updateNotificationsSoon);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    onSharedFile(_checkShared);
    store.addListener(updateNotificationsSoon);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!store.notifAsked) {
        store.updateSettings(() => store.notifAsked = true);
        await requestNotificationPermission();
      }
      updateNotifications();
      startQueueTimer();
      if (mounted) await startupUpdateFlow(context);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkShared());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final err = store.loadError;
      if (err != null && mounted) toast(context, err);
    });
  }

  void _openSettings() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage()));
  }

  void _openAddSheet() {
    final c = AppColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.card,
      // крупный шрифт или маленький экран: меню прокручивается, а не обрезается
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Добавить трату'),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              _option(
                c: c,
                primary: true,
                icon: Icons.photo_camera_outlined,
                title: tr('Сфотографировать чек'),
                subtitle: tr('Позиции и цены распознаются сами'),
                onTap: () {
                  Navigator.pop(ctx);
                  _scan(ImageSource.camera);
                },
              ),
              const SizedBox(height: 10),
              _option(
                c: c,
                icon: Icons.photo_library_outlined,
                title: tr('Выбрать фото из галереи'),
                onTap: () {
                  Navigator.pop(ctx);
                  _scan(ImageSource.gallery);
                },
              ),
              const SizedBox(height: 10),
              _option(
                c: c,
                icon: Icons.picture_as_pdf_outlined,
                title: tr('Выбрать PDF или файл'),
                subtitle: tr('Электронный чек, заказ, счёт или скриншот'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickFile();
                },
              ),
              const SizedBox(height: 10),
              _option(
                c: c,
                icon: Icons.edit_outlined,
                title: tr('Добавить вручную'),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ManualPage()),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _option({
    required AppColors c,
    required IconData icon,
    required String title,
    String? subtitle,
    bool primary = false,
    required VoidCallback onTap,
  }) {
    final bg = primary ? c.accent : c.card2;
    final fg = primary ? c.onAccent : c.text;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Row(
            children: [
              Icon(icon, color: fg, size: 24),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
                        color: fg,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 13, color: withA(fg, 0.8)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _needKey() async {
    final c = AppColors.of(context);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.card,
        title: Text(tr('Нужен ключ Gemini')),
        content: Text(
          tr('Чтобы распознавать чеки, нужен бесплатный ключ Gemini. В настройках есть пошаговая инструкция, как его получить.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Позже')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Открыть настройки')),
          ),
        ],
      ),
    );
    if (go == true && mounted) _openSettings();
  }

  /// Выбор PDF/картинки через системный проводник.
  Future<void> _pickFile() async {
    if (store.apiKey.trim().isEmpty) {
      await _needKey();
      return;
    }
    ReceiptFile? f;
    try {
      f = await pickReceiptFile();
    } catch (e) {
      if (mounted) toast(context, tr('Не удалось открыть файл: {0}', [e]));
      return;
    }
    if (f == null || !mounted) return;
    _openFile(f);
  }

  /// Файл пришёл через «Поделиться → Spendbik».
  Future<void> _checkShared() async {
    final f = await takeSharedFile();
    if (f == null || !mounted) return;
    if (looksLikeCsv(f)) {
      _openFile(f);
      return;
    }
    if (store.apiKey.trim().isEmpty) {
      await _needKey();
      return;
    }
    _openFile(f);
  }

  /// PDF может быть и чеком, и выпиской из банка — спрашиваем.
  Future<String?> _askPdfKind() {
    final c = AppColors.of(context);
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Что это за PDF?'),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 16),
              _option(
                c: c,
                primary: true,
                icon: Icons.receipt_long_outlined,
                title: tr('Чек, заказ или счёт'),
                subtitle: tr('Одна покупка: распознаются позиции'),
                onTap: () => Navigator.pop(ctx, 'receipt'),
              ),
              const SizedBox(height: 10),
              _option(
                c: c,
                icon: Icons.account_balance_outlined,
                title: tr('Выписка из банка'),
                subtitle: tr('Kontoauszug: все оплаты за период'),
                onTap: () => Navigator.pop(ctx, 'statement'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFile(ReceiptFile f) async {
    if (f.isPdf) {
      final kind = await _askPdfKind();
      if (kind == null || !mounted) return;
      if (kind == 'statement') {
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => BankPage(importBytes: f.bytes, importMime: 'application/pdf')));
        return;
      }
    }
    if (looksLikeCsv(f)) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BankPage(importBytes: f.bytes)),
      );
      return;
    }
    if (!kSupportedMimes.contains(f.mime)) {
      toast(context, tr('Этот формат не поддерживается. Подойдут PDF, JPG, PNG или WEBP.'));
      return;
    }
    if (f.bytes.length > kMaxFileBytes) {
      toast(context, tr('Файл слишком большой (больше 14 МБ).'));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ScanPage(bytes: f.bytes, mime: f.mime)),
    );
  }

  Future<void> _scan(ImageSource src) async {
    if (store.apiKey.trim().isEmpty) {
      await _needKey();
      return;
    }
    XFile? f;
    try {
      f = await ImagePicker().pickImage(
        source: src,
        maxWidth: 1800,
        maxHeight: 2800,
        imageQuality: 85,
      );
    } catch (e) {
      if (mounted) toast(context, tr('Не удалось открыть камеру или галерею: {0}', [e]));
      return;
    }
    if (f == null || !mounted) return;
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ScanPage(bytes: bytes)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Слушаем store, чтобы подписи внизу сменились сразу при смене языка.
    return ListenableBuilder(listenable: store, builder: (context, _) => _build(context));
  }

  Widget _build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      body: AnimatedSwitcher(
        duration: motionDur(context, 260),
        switchInCurve: kEase,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a),
            child: child,
          ),
        ),
        child: _tab == 0
            ? HomePage(
                key: const ValueKey('home'),
                onOpenSettings: _openSettings,
                onOpenStats: () => setState(() => _tab = 1),
              )
            : const StatsPage(key: ValueKey('stats')),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: c.card,
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 76,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _navItem(c, Icons.home_outlined, tr('Главная'), 0),
                Tooltip(
                  message: tr('Добавить трату'),
                  child: Material(
                    color: c.accent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _openAddSheet,
                      child: SizedBox(
                        width: 60,
                        height: 60,
                        child: Icon(Icons.add, size: 30, color: c.onAccent),
                      ),
                    ),
                  ),
                ),
                _navItem(c, Icons.bar_chart_rounded, tr('Статистика'), 1),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItem(AppColors c, IconData icon, String label, int index) {
    final active = _tab == index;
    final color = active ? c.text : c.muted;
    return Tap(
      radius: 16,
      onTap: () {
        if (_tab != index) Haptics.tap();
        setState(() => _tab = index);
      },
      child: SizedBox(
        width: 100,
        height: 56,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 24, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
