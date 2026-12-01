import 'dart:io';

import 'package:flutter/material.dart';

import '../format.dart';
import '../i18n.dart';
import '../photos.dart';
import '../queue.dart';
import '../store.dart';
import '../theme.dart';
import 'receipt_tile.dart';
import 'widgets.dart';

/// Очередь распознавания: чеки, которые ждут Gemini, и распознанные в фоне,
/// которые нужно проверить.
class QueuePage extends StatefulWidget {
  const QueuePage({super.key});

  @override
  State<QueuePage> createState() => _QueuePageState();
}

class _QueuePageState extends State<QueuePage> {
  bool _busy = false;

  Future<void> _retryAll() async {
    setState(() => _busy = true);
    await processQueue(includeFailed: true);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final waiting = store.pendingScans;
        final review = store.toReview;
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 12, 4),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: tr('Назад'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      Text(
                        tr('Очередь чеков'),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    children: [
                      if (review.isNotEmpty) ...[
                        SectionTitle(tr('Распознаны — проверьте ({0})', [review.length])),
                        const SizedBox(height: 6),
                        Text(
                          tr('Эти чеки уже в статистике. Откройте каждый, проверьте и нажмите «Сохранить изменения».'),
                          style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                        ),
                        const SizedBox(height: 12),
                        Panel(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Column(
                            children: [
                              for (var i = 0; i < review.length; i++)
                                ReceiptTile(receipt: review[i], last: i == review.length - 1),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                      SectionTitle(tr('Ждут распознавания ({0})', [waiting.length])),
                      const SizedBox(height: 12),
                      if (waiting.isEmpty)
                        Panel(
                          child: Text(tr('Очередь пуста.'), style: TextStyle(color: c.muted)),
                        )
                      else ...[
                        Text(
                          tr('Пока приложение открыто, очередь проверяется каждые 3 минуты и при каждом запуске.'),
                          style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                        ),
                        const SizedBox(height: 12),
                        PrimaryButton(
                          label: _busy ? tr('Распознаю…') : tr('Попробовать сейчас'),
                          icon: Icons.refresh,
                          onTap: _busy ? null : _retryAll,
                        ),
                        const SizedBox(height: 12),
                        for (final p in waiting) ...[
                          _item(c, p),
                          const SizedBox(height: 10),
                        ],
                      ],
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

  Widget _item(AppColors c, PendingScan p) {
    final isPdf = p.mime == 'application/pdf';
    return Panel(
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 52,
              height: 52,
              color: c.card2,
              alignment: Alignment.center,
              child: isPdf
                  ? Icon(Icons.picture_as_pdf_outlined, color: c.accent)
                  : FutureBuilder<Directory>(
                      future: photoDir(),
                      builder: (context, snap) => snap.data == null
                          ? const SizedBox()
                          : Image.file(
                              File('${snap.data!.path}/${p.file}'),
                              width: 52,
                              height: 52,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const SizedBox(),
                            ),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Добавлен {0}', ['${dateStr(p.added)} ${timeStr(p.added.hour * 60 + p.added.minute)}']),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  p.failed
                      ? (p.lastError == 'empty'
                          ? tr('Gemini не нашёл на фото позиций. Удалите или введите вручную.')
                          : tr('Не получилось: {0}', [p.lastError ?? '']))
                      : p.attempts == 0
                          ? tr('Ждёт интернета')
                          : tr('Попыток: {0}. Последняя ошибка: {1}', [p.attempts, p.lastError ?? '']),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, height: 1.35, color: p.failed ? c.warn : c.muted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Удалить'),
            onPressed: () async {
              final ok = await confirmDialog(
                context,
                title: tr('Удалить из очереди?'),
                text: tr('Фото чека будет удалено, трата не добавится.'),
              );
              if (ok) store.removePending(p.id);
            },
            icon: Icon(Icons.delete_outline, color: c.muted),
          ),
        ],
      ),
    );
  }
}
