import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../bank.dart';
import '../files.dart';
import '../format.dart';
import '../gemini.dart';
import '../i18n.dart';
import '../models.dart';
import '../rates.dart';
import '../store.dart';
import '../theme.dart';
import 'category_picker.dart';
import 'widgets.dart';

/// Банковская выписка: импорт CSV, оплаты без чека, найденные подписки.
class BankPage extends StatefulWidget {
  /// Если открыли через «Поделиться» — сразу импортируем этот файл.
  final Uint8List? importBytes;

  /// Тип файла: CSV или application/pdf.
  final String importMime;
  const BankPage({super.key, this.importBytes, this.importMime = 'text/csv'});

  @override
  State<BankPage> createState() => _BankPageState();
}

class _BankPageState extends State<BankPage> {
  /// Подсказки категорий от Gemini: id операции → категория.
  final Map<String, String> _suggested = {};
  bool _busy = false;
  bool _showHelp = false;

  @override
  void initState() {
    super.initState();
    final b = widget.importBytes;
    if (b != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (widget.importMime == 'application/pdf') {
          _importPdf(b);
        } else {
          _import(b);
        }
      });
    }
  }

  String _cat(BankTx t) => _suggested[t.id] ?? store.suggestCat(t);

  Future<void> _pick() async {
    ReceiptFile? f;
    try {
      f = await pickCsvFile();
    } catch (e) {
      if (mounted) toast(context, tr('Не удалось открыть файл: {0}', [e]));
      return;
    }
    if (f == null || !mounted) return;
    if (f.isPdf) {
      _importPdf(f.bytes);
    } else {
      _import(f.bytes);
    }
  }

  /// PDF-выписка: читаем её через Gemini.
  Future<void> _importPdf(Uint8List bytes) async {
    if (store.apiKey.trim().isEmpty) {
      toast(context, tr('Нужен ключ Gemini'));
      return;
    }
    if (bytes.length > kMaxFileBytes) {
      toast(context, tr('Файл слишком большой (больше 14 МБ).'));
      return;
    }
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.of(ctx).card,
        content: Row(
          children: [
            CircularProgressIndicator(color: AppColors.of(ctx).accent),
            const SizedBox(width: 20),
            Expanded(child: Text(tr('Читаю выписку… Это может занять до минуты.'))),
          ],
        ),
      ),
    );
    try {
      final lines = await readStatementPdf(
        apiKey: store.apiKey,
        model: store.model,
        bytes: bytes,
      );
      final txs = await convertTxs(
        txsFromStatement([for (final l in lines) (l.date, l.amount, l.partner, l.purpose, l.currency)]),
        _rate,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      _showImportResult(txs, 'PDF');
    } on GeminiException catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      toast(context, e.message);
    }
  }

  /// Курс с запасным вариантом из уже сохранённых чеков.
  Future<double?> _rate(String cur, DateTime date) async =>
      await fetchRate(cur, date) ?? lastKnownRate(cur);

  Future<void> _import(Uint8List bytes) async {
    if (isOldXls(bytes)) {
      toast(context, tr('Не удалось прочитать Excel-файл.') + ' ' +
          tr('Файл не похож на выписку банка. Выгрузите выписку в формате CSV или Excel (для Sparkasse — «CSV-CAMT V2») или PDF и попробуйте ещё раз.'));
      return;
    }
    final res = isXlsx(bytes) ? parseBankXlsx(bytes) : parseBankCsv(decodeCsv(bytes));
    if (res.error == 'xlsx') {
      toast(context, tr('Не удалось прочитать Excel-файл.'));
      return;
    }
    if (res.error != null) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.of(ctx).card,
          title: Text(tr('Не получилось прочитать выписку')),
          content: Text(res.error == 'format' || res.error == 'empty'
              ? tr('Файл не похож на выписку банка. Выгрузите выписку в формате CSV или Excel (для Sparkasse — «CSV-CAMT V2») или PDF и попробуйте ещё раз.')
              : tr('В выписке нет списаний.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Готово'))),
          ],
        ),
      );
      return;
    }
    var txs = res.txs;
    if (txs.any((t) => t.cur != baseCur)) {
      setState(() => _busy = true);
      txs = await convertTxs(txs, _rate);
      if (!mounted) return;
      setState(() => _busy = false);
    }
    _showImportResult(txs, res.bank);
  }

  void _showImportResult(List<BankTx> txs, String bankName) {
    if (txs.isEmpty) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.of(ctx).card,
          title: Text(tr('Не получилось прочитать выписку')),
          content: Text(tr('В выписке нет списаний.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Готово'))),
          ],
        ),
      );
      return;
    }
    final (added, dup, matched) = store.importBank(txs);
    final pending = added - matched;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.of(ctx).card,
        title: Text(tr('Выписка загружена')),
        content: Text([
          if (bankName.isNotEmpty) tr('Банк: {0}', [bankName]),
          tr('Новых списаний: {0}', [added]),
          tr('Уже есть чек: {0}', [matched]),
          tr('Ждут проверки: {0}', [pending < 0 ? 0 : pending]),
          if (dup > 0) tr('Уже загружались раньше: {0}', [dup]),
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Готово'))),
        ],
      ),
    );
  }

  Future<void> _askGemini(List<BankTx> list) async {
    if (store.apiKey.trim().isEmpty) {
      toast(context, tr('Нужен ключ Gemini'));
      return;
    }
    setState(() => _busy = true);
    try {
      final part = list.take(80).toList();
      final res = await categorizePayments(
        apiKey: store.apiKey,
        model: store.model,
        lines: [
          for (final t in part)
            '${t.partner.isEmpty ? '-' : t.partner} | ${t.purpose.isEmpty ? '-' : t.purpose} | ${money(t.amount)}',
        ],
      );
      if (!mounted) return;
      setState(() {
        res.forEach((i, cat) => _suggested[part[i].id] = cat);
      });
      toast(context, tr('Категории подобраны. Проверьте и добавьте.'));
    } on GeminiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addAll(List<BankTx> list) async {
    final ok = await confirmDialog(
      context,
      title: tr('Добавить все {0}?', [list.length]),
      text: tr('Все оплаты из списка станут тратами с подсказанными категориями. Потом любую можно поправить или удалить.'),
      yes: tr('Добавить'),
    );
    if (!ok) return;
    for (final t in list) {
      store.addBankTx(t, t.title, _cat(t));
    }
  }

  Future<void> _edit(BankTx t) async {
    final nameCtl = TextEditingController(text: t.title);
    var cat = _cat(t);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final c = AppColors.of(ctx);
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${money(t.amount)} $baseSym · ${dateStr(t.date)}',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  if (t.purpose.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(t.purpose, style: TextStyle(fontSize: 13, color: c.muted)),
                  ],
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtl,
                    decoration: InputDecoration(
                      labelText: tr('Название'),
                      filled: true,
                      fillColor: c.card2,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  CategoryPicker(value: cat, onChanged: (v) => setS(() => cat = v)),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      SizedBox(
                        width: 130,
                        child: PrimaryButton(
                          label: tr('Пропустить'),
                          secondary: true,
                          onTap: () {
                            store.ignoreBankTx(t);
                            Navigator.pop(ctx);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: PrimaryButton(
                          label: tr('Добавить'),
                          onTap: () {
                            store.addBankTx(t, nameCtl.text, cat);
                            Navigator.pop(ctx);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final pending = store.pendingBank;
        final subs = store.subscriptionHints;
        final total = store.bankTxs.length;
        final matched = store.bankTxs.where((t) => t.status == 'matched').length;
        final added = store.bankTxs.where((t) => t.status == 'added').length;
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
                        tr('Банковская выписка'),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                    children: [
                      Text(
                        tr('Загрузите выписку из банка (Монобанк, ПриватБанк, N26, Sparkasse) — Spendbik найдёт оплаты картой и переводы, для которых нет чека.'),
                        style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
                      ),
                      const SizedBox(height: 12),
                      PrimaryButton(
                        label: tr('Загрузить выписку (CSV, Excel или PDF)'),
                        icon: Icons.upload_file,
                        onTap: _pick,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tr('PDF-выписку (Монобанк, Приват, Sparkasse) тоже можно загрузить этой кнопкой — её прочитает Gemini.'),
                        style: TextStyle(fontSize: 12, height: 1.4, color: c.muted),
                      ),
                      TextButton.icon(
                        onPressed: () => setState(() => _showHelp = !_showHelp),
                        icon: Icon(_showHelp ? Icons.expand_less : Icons.help_outline, size: 18),
                        label: Text(tr('Как получить выписку?')),
                      ),
                      if (_showHelp)
                        Panel(
                          child: Text(
                            tr('Монобанк: в приложении нажмите на карту → «Выписка» → выберите период и формат CSV или Excel.\n\nПриватБанк: Приват24 → карта → «Выписка» → период → скачать в Excel или CSV.\n\nN26: откройте app.n26.com в браузере → «Выписки» (Downloads / Kontoauszüge) → «CSV-экспорт» за нужный период.\n\nSparkasse: интернет-банк → «Umsätze» → выберите период → «Export» → формат «CSV-CAMT V2».\n\nВыписку в PDF тоже можно загрузить — её прочитает Gemini. Скачанный файл откройте кнопкой выше или нажмите на нём «Поделиться → Spendbik». Одну и ту же выписку можно загружать повторно — дубли не появятся.'),
                            style: const TextStyle(fontSize: 13, height: 1.45),
                          ),
                        ),
                      if (total > 0) ...[
                        const SizedBox(height: 8),
                        Text(
                          tr('Всего списаний: {0} · с чеком: {1} · добавлено: {2}', [total, matched, added]),
                          style: TextStyle(fontSize: 12, color: c.muted),
                        ),
                      ],
                      if (subs.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        SectionTitle(tr('Похоже на подписки')),
                        const SizedBox(height: 12),
                        for (final h in subs) ...[
                          SubscriptionCard(hint: h),
                          const SizedBox(height: 10),
                        ],
                      ],
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: SectionTitle(tr('Не записано ({0})', [pending.length])),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (pending.isEmpty)
                        Panel(
                          child: Text(
                            total == 0
                                ? tr('Выписка ещё не загружена.')
                                : tr('Все оплаты из выписки уже записаны. 👍'),
                            style: TextStyle(color: c.muted),
                          ),
                        )
                      else ...[
                        Row(
                          children: [
                            Expanded(
                              child: PrimaryButton(
                                label: _busy ? tr('Подбираю…') : tr('Категории с Gemini'),
                                secondary: true,
                                icon: Icons.auto_awesome,
                                onTap: _busy ? null : () => _askGemini(pending),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: PrimaryButton(
                                label: tr('Добавить все'),
                                onTap: () => _addAll(pending),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Panel(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Column(
                            children: [
                              for (var i = 0; i < pending.length; i++)
                                _row(c, pending[i], i == pending.length - 1),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr('Нажмите на оплату, чтобы выбрать категорию, добавить её или пропустить.'),
                          style: TextStyle(fontSize: 12, color: c.muted),
                        ),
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

  Widget _row(AppColors c, BankTx t, bool last) {
    final cat = catById(_cat(t));
    return Tap(
      radius: 16,
      onTap: () => _edit(t),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Dot(cat.color, size: 8),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${dateShort(t.date)} · ${cat.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${money(t.amount)} $baseSym',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

/// Карточка «Похоже на подписку» с кнопками «Добавить» и «Не подписка».
class SubscriptionCard extends StatelessWidget {
  final SubscriptionHint hint;
  const SubscriptionCard({super.key, required this.hint});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Panel(
      color: withA(c.accent, 0.12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.repeat, color: c.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Похоже на подписку: {0}', [hint.name]),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tr('{0} € каждый месяц, около {1}-го числа · уже {2} мес. подряд · {3} € в год',
                [money(hint.amount), hint.day, hint.months, money(hint.amount * 12)]),
            style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PrimaryButton(
                  label: tr('Это не подписка'),
                  secondary: true,
                  onTap: () => store.dismissSubscription(hint.key),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PrimaryButton(
                  label: tr('В регулярные'),
                  onTap: () {
                    store.acceptSubscription(hint);
                    toast(context, tr('Добавлено в регулярные траты'));
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
