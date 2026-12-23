import 'package:flutter/material.dart';

import '../analysis.dart';
import '../format.dart';
import '../i18n.dart';
import '../models.dart';
import '../theme.dart';
import 'items_page.dart';
import 'receipt_tile.dart';
import 'receipts_page.dart';
import 'store_summary_page.dart';
import 'widgets.dart';

/// Общие блоки для страниц-сводок.

void openPage(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

/// Шапка страницы со стрелкой «Назад».
class SummaryHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  const SummaryHeader({super.key, required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 12, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Назад'),
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                if (subtitle != null)
                  Text(subtitle!, style: TextStyle(fontSize: 13, color: c.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Каркас страницы-сводки.
class SummaryScaffold extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  const SummaryScaffold({super.key, required this.title, this.subtitle, required this.children});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            SummaryHeader(title: title, subtitle: subtitle),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Строка «+12 % к прошлой неделе» (зелёная, если трат меньше).
Widget deltaLine(AppColors c, double cur, double prev, String vsWhat) {
  final p = pctChange(cur, prev);
  if (p == null) {
    return Text(tr('{0}: трат не было', [vsWhat]), style: TextStyle(fontSize: 13, color: c.muted));
  }
  final up = p > 0;
  final color = p.abs() < 3 ? c.muted : (up ? c.warn : c.good);
  return Row(
    children: [
      Icon(up ? Icons.trending_up : Icons.trending_down, size: 16, color: color),
      const SizedBox(width: 6),
      Expanded(
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
              text: p.abs() < 0.5 ? '0 %' : '${up ? '+' : '−'}${p.abs().round()} %',
              style: TextStyle(fontWeight: FontWeight.w700, color: color),
            ),
            TextSpan(text: '  ${tr('{0}: {1}', [vsWhat, '${money(prev)} $baseSym'])}'),
          ]),
          style: TextStyle(fontSize: 13, color: c.muted),
        ),
      ),
    ],
  );
}

/// Большая карточка итога со строками сравнения.
Widget heroPanel(AppColors c, String label, double total, List<Widget> lines) {
  return Panel(
    radius: 24,
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: c.muted)),
        const SizedBox(height: 4),
        Text('${money(total)} $baseSym', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700)),
        for (final l in lines) ...[const SizedBox(height: 6), l],
      ],
    ),
  );
}

List<Widget> section(String title, Widget body, {String? hint, AppColors? c}) => [
      const SizedBox(height: 20),
      SectionTitle(title),
      if (hint != null && c != null) ...[
        const SizedBox(height: 4),
        Text(hint, style: TextStyle(fontSize: 13, color: c.muted, height: 1.35)),
      ],
      const SizedBox(height: 12),
      body,
    ];

/// Плитки с цифрами (2 в ряд).
Widget factsGrid(AppColors c, List<(String, String)> facts) {
  final rows = <Widget>[];
  for (var i = 0; i < facts.length; i += 2) {
    rows.add(Row(
      children: [
        Expanded(child: _fact(c, facts[i])),
        const SizedBox(width: 10),
        Expanded(child: i + 1 < facts.length ? _fact(c, facts[i + 1]) : const SizedBox()),
      ],
    ));
    if (i + 2 < facts.length) rows.add(const SizedBox(height: 10));
  }
  return Column(children: rows);
}

Widget _fact(AppColors c, (String, String) f) => Panel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(f.$2, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(f.$1, style: TextStyle(fontSize: 12, color: c.muted, height: 1.3)),
        ],
      ),
    );

/// Строка списка: название, подпись, сумма справа, полоска доли.
Widget amountRow(
  BuildContext context,
  AppColors c, {
  required String title,
  String? subtitle,
  required String value,
  String? valueNote,
  Color? valueNoteColor,
  double? fraction,
  Color? color,
  VoidCallback? onTap,
  bool last = false,
}) {
  return Tap(
    radius: 14,
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: c.line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (color != null) ...[
                Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle, style: TextStyle(fontSize: 12, color: c.muted)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  if (valueNote != null)
                    Text(valueNote,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: valueNoteColor ?? c.muted)),
                ],
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 18, color: c.muted),
              ],
            ],
          ),
          if (fraction != null) ...[
            const SizedBox(height: 8),
            ShareBar(fraction: fraction, color: color ?? c.accent, height: 6),
          ],
        ],
      ),
    ),
  );
}

Widget listPanel(List<Widget> rows) =>
    Panel(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4), child: Column(children: rows));

String deltaStr(double cur, double prev) {
  final d = cur - prev;
  if (d.abs() < 0.5) return '±0';
  return '${d > 0 ? '+' : '−'}${money(d.abs())} $baseSym';
}

/// Группы трат с долей и изменением к прошлому периоду.
Widget groupsBlock(BuildContext context, AppColors c, Slice cur, Slice? prev, {DateTime? month}) {
  final gs = cur.groupsSorted;
  final maxV = gs.isEmpty ? 0.0 : gs.first.value;
  return listPanel([
    for (var i = 0; i < gs.length; i++)
      amountRow(
        context,
        c,
        title: groupById(gs[i].key).name,
        subtitle: '${(gs[i].value / (cur.total > 0 ? cur.total : 1) * 100).round()} %',
        value: '${money(gs[i].value)} $baseSym',
        valueNote: prev == null ? null : deltaStr(gs[i].value, prev.groups[gs[i].key] ?? 0),
        valueNoteColor: prev == null
            ? null
            : ((gs[i].value - (prev.groups[gs[i].key] ?? 0)) > 0.5 ? c.warn : c.good),
        fraction: maxV > 0 ? gs[i].value / maxV : 0,
        color: groupById(gs[i].key).color,
        onTap: () => openPage(context, ItemsPage.group(groupById(gs[i].key), month: month)),
        last: i == gs.length - 1,
      ),
  ]);
}

/// Подкатегории с суммами.
Widget catsBlock(BuildContext context, AppColors c, Slice cur, {Slice? prev, int max = 8, DateTime? month}) {
  final cs = cur.catsSorted.take(max).toList();
  final maxV = cs.isEmpty ? 0.0 : cs.first.value;
  return listPanel([
    for (var i = 0; i < cs.length; i++)
      amountRow(
        context,
        c,
        title: catById(cs[i].key).name,
        subtitle: catById(cs[i].key).group.name,
        value: '${money(cs[i].value)} $baseSym',
        valueNote: prev == null ? null : deltaStr(cs[i].value, prev.cats[cs[i].key] ?? 0),
        valueNoteColor: prev == null ? null : ((cs[i].value - (prev.cats[cs[i].key] ?? 0)) > 0.5 ? c.warn : c.good),
        fraction: maxV > 0 ? cs[i].value / maxV : 0,
        color: catById(cs[i].key).color,
        onTap: () => openPage(context, ItemsPage.category(catById(cs[i].key), month: month)),
        last: i == cs.length - 1,
      ),
  ]);
}

/// Товары: по сумме или по числу покупок.
Widget itemsBlock(BuildContext context, AppColors c, List<ItemAgg> items,
    {int max = 7, bool byCount = false, DateTime? month}) {
  final list = items.take(max).toList();
  return listPanel([
    for (var i = 0; i < list.length; i++)
      amountRow(
        context,
        c,
        title: list[i].name,
        subtitle: list[i].count > 1
            ? tr('покупок: {0} · ≈ {1} за шт.', [list[i].count, '${money(list[i].unit)} $baseSym'])
            : (list[i].qty != 1 ? '×${qtyStr(list[i].qty)}' : null),
        value: byCount ? '×${list[i].count}' : '${money(list[i].sum)} $baseSym',
        valueNote: byCount ? '${money(list[i].sum)} $baseSym' : null,
        onTap: () => openPage(context, ItemsPage.product(list[i].key, list[i].name, month: month)),
        last: i == list.length - 1,
      ),
  ]);
}

/// Магазины: сумма и число походов.
Widget storesBlock(BuildContext context, AppColors c, Slice cur, {int max = 6, DateTime? month}) {
  final ss = cur.storesSorted.take(max).toList();
  final maxV = ss.isEmpty ? 0.0 : ss.first.sum;
  return listPanel([
    for (var i = 0; i < ss.length; i++)
      amountRow(
        context,
        c,
        title: ss[i].name,
        subtitle: tr('походов: {0} · средний чек {1}', [ss[i].visits, '${money(ss[i].sum / ss[i].visits)} $baseSym']),
        value: '${money(ss[i].sum)} $baseSym',
        fraction: maxV > 0 ? ss[i].sum / maxV : 0,
        onTap: () => openPage(context, StoreSummaryPage(name: ss[i].name, month: month)),
        last: i == ss.length - 1,
      ),
  ]);
}

/// Что изменилось: группы с самым большим ростом и падением.
Widget changesBlock(BuildContext context, AppColors c, Slice cur, Slice prev, {DateTime? month}) {
  final ch = groupChanges(cur, prev).take(5).toList();
  if (ch.isEmpty) return Panel(child: Text(tr('Почти ничего не изменилось.'), style: TextStyle(color: c.muted)));
  return listPanel([
    for (var i = 0; i < ch.length; i++)
      amountRow(
        context,
        c,
        title: groupById(ch[i].$1).name,
        subtitle: '${money(ch[i].$3)} → ${money(ch[i].$2)} $baseSym',
        value: deltaStr(ch[i].$2, ch[i].$3),
        color: groupById(ch[i].$1).color,
        onTap: () => openPage(context, ItemsPage.group(groupById(ch[i].$1), month: month)),
        last: i == ch.length - 1,
      ),
  ]);
}

/// Самый дорогой чек — открывается в редакторе.
Widget biggestReceipt(BuildContext context, AppColors c, Slice s) {
  final r = s.biggest;
  if (r == null) return const SizedBox();
  return Panel(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    child: ReceiptTile(receipt: r, last: true),
  );
}

/// Последние чеки и кнопка «все чеки».
List<Widget> receiptsBlock(BuildContext context, AppColors c, Slice s, ReceiptsPage all, {int max = 5}) {
  if (s.receipts.isEmpty) return [];
  final shown = s.receipts.take(max).toList();
  return section(
    tr('Чеки ({0})', [s.receipts.length]),
    Column(
      children: [
        listPanel([
          for (var i = 0; i < shown.length; i++) ReceiptTile(receipt: shown[i], last: i == shown.length - 1),
        ]),
        if (s.receipts.length > shown.length) ...[
          const SizedBox(height: 10),
          PrimaryButton(secondary: true, label: tr('Все чеки'), onTap: () => openPage(context, all)),
        ],
      ],
    ),
  );
}
