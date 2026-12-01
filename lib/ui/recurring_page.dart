import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import 'category_picker.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Регулярные траты: аренда, связь, подписки. Добавляются сами каждый месяц.
class RecurringPage extends StatelessWidget {
  const RecurringPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final c = AppColors.of(context);
        final list = List<Recurring>.from(store.recurring)
          ..sort((a, b) => a.day.compareTo(b.day));
        var monthly = 0.0;
        for (final r in list) {
          monthly += r.sum;
        }
        return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: c.accent,
            foregroundColor: c.onAccent,
            onPressed: () => showRecurringSheet(context, null),
            icon: const Icon(Icons.add),
            label: Text(tr('Добавить')),
          ),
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
                        tr('Регулярные траты'),
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
                    children: [
                      Text(
                        tr('Аренда, связь, подписки. В нужный день месяца трата сама попадает в статистику.'),
                        style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
                      ),
                      const SizedBox(height: 16),
                      if (list.isEmpty)
                        Panel(
                          child: Text(
                            tr('Пока ничего нет. Нажмите «Добавить».'),
                            style: TextStyle(color: c.muted),
                          ),
                        )
                      else ...[
                        Panel(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Column(
                            children: [
                              for (var i = 0; i < list.length; i++)
                                Tap(
                                  radius: 16,
                                  onTap: () => showRecurringSheet(context, list[i]),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 12),
                                    decoration: BoxDecoration(
                                      border: i == list.length - 1
                                          ? null
                                          : Border(bottom: BorderSide(color: c.line)),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                list[i].name,
                                                style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600),
                                              ),
                                              const SizedBox(height: 4),
                                              Row(
                                                children: [
                                                  Dot(catById(list[i].cat).color, size: 8),
                                                  const SizedBox(width: 6),
                                                  Flexible(
                                                    child: Text(
                                                      tr('{0} · {1}-го числа', [catById(list[i].cat).name, list[i].day]),
                                                      style: TextStyle(
                                                          fontSize: 13, color: c.muted),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          '${money(list[i].sum)} $baseSym',
                                          style: const TextStyle(
                                              fontSize: 15, fontWeight: FontWeight.w600),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          tr('Всего в месяц: {0} €', [money(monthly)]),
                          style: TextStyle(fontSize: 14, color: c.muted),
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
}

Future<void> showRecurringSheet(BuildContext context, Recurring? r) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => _RecurringSheet(item: r),
  );
}

class _RecurringSheet extends StatefulWidget {
  final Recurring? item;
  const _RecurringSheet({required this.item});

  @override
  State<_RecurringSheet> createState() => _RecurringSheetState();
}

class _RecurringSheetState extends State<_RecurringSheet> {
  late final TextEditingController _name;
  late final TextEditingController _sum;
  late int _day;
  late String _cat;
  String? _error;

  @override
  void initState() {
    super.initState();
    final r = widget.item;
    _name = TextEditingController(text: r?.name ?? '');
    _sum = TextEditingController(text: r == null ? '' : money(r.sum).replaceAll(' ', ''));
    _day = r?.day ?? DateTime.now().day;
    _cat = r?.cat ?? 'hs_rent';
  }

  @override
  void dispose() {
    _name.dispose();
    _sum.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, {String? error}) => InputDecoration(
        labelText: label,
        errorText: error,
        filled: true,
        fillColor: AppColors.of(context).card2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      );

  void _save() {
    final name = _name.text.trim();
    final sum = parseMoney(_sum.text);
    if (name.isEmpty) {
      setState(() => _error = tr('Введите название'));
      return;
    }
    if (sum == null || sum <= 0) {
      setState(() => _error = tr('Введите сумму, например 10,99'));
      return;
    }
    final now = DateTime.now();
    final old = widget.item;
    store.saveRecurring(Recurring(
      id: old?.id ?? newId(),
      name: name,
      sum: sum,
      cat: _cat,
      day: _day,
      start: old?.start ?? DateTime(now.year, now.month),
      last: old?.last,
    ));
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: tr('Удалить регулярную трату?'),
      text: tr('Она больше не будет добавляться. Уже добавленные траты останутся в статистике.'),
    );
    if (!ok || !mounted) return;
    store.deleteRecurring(widget.item!.id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isNew = widget.item == null;
    final today = DateTime.now().day;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isNew ? tr('Новая регулярная трата') : tr('Регулярная трата'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: _dec(tr('Название, например Spotify')),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sum,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec(tr('Сумма в месяц, €'), error: _error),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(tr('День месяца'), style: TextStyle(fontSize: 15, color: c.text)),
                ),
                IconButton(
                  onPressed: _day > 1 ? () => setState(() => _day--) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    '$_day',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: _day < 31 ? () => setState(() => _day++) : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            if (isNew)
              Text(
                _day <= today
                    ? tr('За этот месяц трата добавится сразу после сохранения.')
                    : tr('Первый раз добавится {0}-го числа этого месяца.', [_day]),
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
            const SizedBox(height: 16),
            Text(tr('Категория'), style: TextStyle(fontSize: 13, color: c.muted)),
            const SizedBox(height: 8),
            CategoryPicker(
              value: _cat,
              onChanged: (v) => setState(() => _cat = v),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                if (!isNew) ...[
                  SizedBox(
                    width: 120,
                    child: PrimaryButton(label: tr('Удалить'), secondary: true, onTap: _delete),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(child: PrimaryButton(label: tr('Сохранить'), onTap: _save)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
