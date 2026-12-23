import 'dart:io';

import 'package:flutter/material.dart';

import '../i18n.dart';
import '../store.dart';
import '../theme.dart';
import '../update.dart';
import 'widgets.dart';

/// При запуске: «Что нового» после обновления, затем (не чаще раза в 12 часов)
/// тихая проверка новой версии на GitHub.
Future<void> startupUpdateFlow(BuildContext context) async {
  if (store.seenVersion != kAppVersion) {
    // Новый пользователь ещё ничего не видел — ему «Что нового» не нужно.
    final isNewUser = store.seenVersion.isEmpty && store.receipts.isEmpty;
    final seen = store.seenVersion.isEmpty ? '1.0.0' : store.seenVersion;
    final changes = isNewUser ? const <(String, List<String>)>[] : changesSince(seen);
    store.updateSettings(() => store.seenVersion = kAppVersion);
    cleanupUpdates();
    if (changes.isNotEmpty && context.mounted) {
      await showWhatsNew(context, changes);
    }
  }
  final last = store.lastUpdateCheck;
  if (last != null && DateTime.now().difference(last).inHours < 12) return;
  if (!context.mounted) return;
  await checkForUpdates(context, manual: false);
}

/// Проверить обновления. [manual] — нажали кнопку в настройках: тогда сообщаем
/// и «обновлений нет», и ошибки.
Future<void> checkForUpdates(BuildContext context, {required bool manual}) async {
  UpdateInfo? u;
  try {
    u = await fetchUpdate();
    store.updateSettings(() => store.lastUpdateCheck = DateTime.now());
  } catch (_) {
    if (manual && context.mounted) toast(context, tr('Не удалось проверить обновления. Нет интернета?'));
    return;
  }
  if (!context.mounted) return;
  if (u == null) {
    if (manual) toast(context, tr('У вас последняя версия: {0}', [kAppVersion]));
    return;
  }
  await showUpdateSheet(context, u);
}

Future<void> showWhatsNew(BuildContext context, List<(String, List<String>)> changes) {
  final c = AppColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, color: c.accent),
                const SizedBox(width: 10),
                Text(tr('Что нового'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              ],
            ),
            for (final (v, lines) in changes) ...[
              const SizedBox(height: 18),
              Text(tr('Версия {0}', [v]),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.muted)),
              const SizedBox(height: 8),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 7, right: 10),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                        ),
                      ),
                      Expanded(child: Text(tr(l), style: const TextStyle(fontSize: 15, height: 1.35))),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 16),
            PrimaryButton(label: tr('Понятно'), onTap: () => Navigator.pop(ctx)),
          ],
        ),
      ),
    ),
  );
}

Future<void> showUpdateSheet(BuildContext context, UpdateInfo u) {
  final c = AppColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isDismissible: true,
    backgroundColor: c.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => _UpdateSheet(u),
  );
}

class _UpdateSheet extends StatefulWidget {
  final UpdateInfo u;
  const _UpdateSheet(this.u);

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  double? _progress; // null — ещё не качаем
  File? _file;
  String? _msg;

  /// Идёт запуск загрузки — второе нажатие «Установить» игнорируем.
  bool _busy = false;

  /// Основной путь: системная загрузка в фоне — можно сразу свернуть приложение.
  Future<void> _background() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _startBackground();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startBackground() async {
    final r = await startUpdateDownload(
      widget.u,
      title: tr('Spendbik {0} — скачивается', [widget.u.version]),
      doneTitle: tr('Обновление Spendbik скачано'),
      doneText: tr('Нажмите, чтобы установить версию {0}.', [widget.u.version]),
      failText: tr('Не удалось скачать обновление. Проверьте интернет и попробуйте ещё раз.'),
    );
    if (!mounted) return;
    if (r == 'ok' || r == 'ok-silent') {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        duration: Duration(seconds: r == 'ok' ? 6 : 10),
        content: Text(r == 'ok'
            ? tr('Обновление скачивается. Приложение можно свернуть — установка откроется сама.')
            : tr('Обновление скачивается. Уведомления Spendbik выключены, поэтому, если свернёте приложение, вернитесь в него — установка откроется сама.')),
      ));
    } else if (r == 'permission') {
      setState(() => _msg =
          tr('Разрешите Spendbik устанавливать приложения, вернитесь сюда и нажмите «Установить» ещё раз.'));
    } else {
      await _go(); // запасной путь: скачать внутри приложения
    }
  }

  Future<void> _go() async {
    if (_busy && _progress != null) return;
    setState(() {
      _msg = null;
      _progress ??= 0;
    });
    try {
      _file ??= await downloadUpdate(widget.u, (p) {
        if (mounted) setState(() => _progress = p);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _progress = null;
        _msg = tr('Не удалось скачать обновление. Проверьте интернет и попробуйте ещё раз.');
      });
      return;
    }
    final r = await installApk(_file!);
    if (!mounted) return;
    setState(() {
      _progress = 1;
      _msg = switch (r) {
        'ok' => null,
        'permission' => tr('Разрешите Spendbik устанавливать приложения, вернитесь сюда и нажмите «Установить» ещё раз.'),
        _ => tr('Не удалось открыть установщик.'),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final mb = widget.u.size > 0 ? (widget.u.size / 1024 / 1024).toStringAsFixed(0) : null;
    final downloading = _progress != null && _file == null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.system_update, color: c.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(tr('Вышла новая версия {0}', [widget.u.version]),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              [
                tr('Сейчас установлена {0}.', [kAppVersion]),
                if (mb != null) tr('Размер: {0} МБ.', [mb]),
                tr('Все траты останутся на месте.'),
                tr('Во время загрузки приложение можно свернуть.'),
              ].join(' '),
              style: TextStyle(fontSize: 14, color: c.muted, height: 1.35),
            ),
            if (downloading) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: _progress! < 0 ? null : _progress,
                  minHeight: 8,
                  color: c.accent,
                  backgroundColor: c.card2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _progress! < 0 ? tr('Скачиваю…') : tr('Скачиваю… {0}%', [(_progress! * 100).round()]),
                style: TextStyle(fontSize: 13, color: c.muted),
              ),
            ],
            if (_msg != null) ...[
              const SizedBox(height: 12),
              Text(_msg!, style: TextStyle(fontSize: 14, color: c.warn, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 18),
            PrimaryButton(
              icon: Icons.download,
              label: tr('Установить'),
              onTap: downloading || _busy ? null : (_file == null ? _background : _go),
            ),
            const SizedBox(height: 8),
            PrimaryButton(
              secondary: true,
              label: tr('Позже'),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
