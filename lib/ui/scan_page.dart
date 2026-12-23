import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../gemini.dart';
import '../queue.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import 'manual_page.dart';
import 'receipt_editor.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Экран ожидания: фото уходит в Gemini, затем открывается проверка чека.
class ScanPage extends StatefulWidget {
  final Uint8List bytes;
  final String mime;
  const ScanPage({super.key, required this.bytes, this.mime = 'image/jpeg'});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  String? _error;
  bool _canQueue = false;

  /// Чек отправлен в фоновое распознавание — ответ текущего запроса не нужен.
  bool _sentToBackground = false;

  /// Запрос к Gemini, который сейчас идёт (null — не идёт).
  Future<ScanResult>? _req;
  String _status = tr('Обычно это занимает 5–20 секунд');

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _error = null;
      _status = tr('Обычно это занимает 5–20 секунд');
    });
    try {
      final req = scanReceipt(
        apiKey: store.apiKey,
        model: store.model,
        bytes: widget.bytes,
        mimeType: widget.mime,
        onStatus: (t) {
          if (mounted && !_sentToBackground) setState(() => _status = t);
        },
      );
      _req = req;
      final ScanResult res;
      try {
        res = await req;
      } finally {
        if (identical(_req, req)) _req = null;
      }
      if (!mounted || _sentToBackground) return;
      if (res.items.isEmpty) {
        setState(() {
          _error =
              tr('На фото не удалось найти позиции. Сфотографируйте чек ровнее, при хорошем свете, чтобы он целиком был в кадре.');
        });
        return;
      }
      final receipt = Receipt(
        id: newId(),
        store: res.store,
        date: res.date ?? DateTime.now(),
        items: res.items,
        cur: res.currency,
        minutes: res.minutes,
        rate: res.currency == baseCur ? 1 : 0, // 0 — курс подтянет экран проверки
      );
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ReceiptEditorPage(
          receipt: receipt,
          isNew: true,
          declaredTotal: res.total,
          photoBytes: widget.bytes,
          photoMime: widget.mime,
        ),
      ));
    } on GeminiException catch (e) {
      if (!mounted || _sentToBackground) return;
      setState(() {
        _error = e.message;
        _canQueue = e.retry;
      });
    } catch (e) {
      if (!mounted || _sentToBackground) return;
      setState(() => _error = tr('Неожиданная ошибка: {0}', [e]));
    }
  }

  Future<void> _queue({bool background = false}) async {
    if (_sentToBackground) return;
    _sentToBackground = true;
    // Если запрос к Gemini ещё идёт — дожидаемся его ответа в очереди,
    // а не отправляем фото второй раз.
    final running = background ? _req : null;
    final p = await enqueueScan(widget.bytes, widget.mime, running: running);
    if (!mounted) return;
    if (p == null) {
      _sentToBackground = false;
      setState(() => _error = tr('Не удалось сохранить фото.'));
      return;
    }
    // в фоне сразу пробуем распознать, не дожидаясь таймера очереди
    if (background && running == null) processQueue();
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(
      content: Text(background
          ? tr('Чек распознаётся в фоне. Когда будет готов, он появится в «Распознаны — проверьте».')
          : tr('Чек в очереди. Он распознается сам, когда появится интернет.')),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final error = _error;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: 0.25,
            child: widget.mime == 'application/pdf'
                ? const SizedBox()
                : Image.memory(
                    widget.bytes,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(),
                  ),
          ),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: error == null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: c.accent),
                          const SizedBox(height: 20),
                          Text(
                            tr('Читаю чек…'),
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _status,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, color: c.muted),
                          ),
                          const SizedBox(height: 28),
                          PrimaryButton(
                            label: tr('Распознать в фоне'),
                            icon: Icons.schedule_send,
                            secondary: true,
                            onTap: () => _queue(background: true),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tr('Не ждать: можно сразу сфотографировать следующий чек.'),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                        ],
                      )
                    : Panel(
                        radius: 24,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Не получилось'),
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 8),
                            Text(error, style: const TextStyle(fontSize: 14, height: 1.45)),
                            const SizedBox(height: 20),
                            if (_canQueue) ...[
                              PrimaryButton(
                                label: tr('Распознать позже'),
                                icon: Icons.schedule,
                                onTap: _queue,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                tr('Чек сохранится и распознается сам, когда появится интернет и Gemini снова будет доступен.'),
                                style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                              ),
                              const SizedBox(height: 14),
                            ],
                            PrimaryButton(
                                label: tr('Повторить'),
                                secondary: _canQueue,
                                onTap: _run),
                            const SizedBox(height: 10),
                            PrimaryButton(
                              label: tr('Ввести вручную'),
                              secondary: true,
                              onTap: () {
                                Navigator.of(context).pushReplacement(MaterialPageRoute(
                                  builder: (_) => const ManualPage(),
                                ));
                              },
                            ),
                            const SizedBox(height: 10),
                            PrimaryButton(
                              label: tr('Назад'),
                              secondary: true,
                              onTap: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
