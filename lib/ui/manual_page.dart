import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../rates.dart';
import 'category_picker.dart';
import 'motion.dart';
import 'currency_bar.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Ручное добавление траты без чека (например, наличные).
class ManualPage extends StatefulWidget {
  const ManualPage({super.key});

  @override
  State<ManualPage> createState() => _ManualPageState();
}

class _ManualPageState extends State<ManualPage> {
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _note = TextEditingController();
  String _cat = 'food_other';
  DateTime _date = DateTime.now();
  String? _error;
  String _cur = baseCur;
  double? _rate = 1;
  bool _rateLoading = false;

  bool get _isToday {
    final n = DateTime.now();
    return _date.year == n.year && _date.month == n.month && _date.day == n.day;
  }

  Future<void> _loadRate() async {
    final cur = _cur;
    final date = _date;
    setState(() => _rateLoading = true);
    final r = await fetchRate(cur, date) ?? lastKnownRate(cur);
    if (!mounted || cur != _cur || date != _date) return;
    setState(() {
      _rate = r;
      _rateLoading = false;
    });
  }

  void _setCur(String code) {
    if (code == _cur) return;
    setState(() {
      _cur = code;
      _rate = code == baseCur ? 1 : null;
      _rateLoading = false;
    });
    if (code != baseCur) _loadRate();
  }

  Future<void> _editRate() async {
    final v = await askRate(context, _cur, _rate);
    if (v == null || !mounted) return;
    setState(() => _rate = v);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2015),
      lastDate: now.add(const Duration(days: 1)),
    );
    if (d != null) {
      setState(() => _date = DateTime(d.year, d.month, d.day));
      if (_cur != baseCur) _loadRate();
    }
  }

  void _save() {
    final sum = parseMoney(_amount.text);
    if (sum == null || sum == 0) {
      setState(() => _error = tr('Введите сумму, например 12,50'));
      return;
    }
    if (_cur != baseCur && _rate == null) {
      setState(() => _error = _rateLoading
          ? tr('Подождите, загружается курс')
          : tr('Укажите курс: нажмите на строку с курсом'));
      return;
    }
    final note = _note.text.trim();
    final r = Receipt(
      id: newId(),
      store: tr('Вручную'),
      date: DateTime(_date.year, _date.month, _date.day),
      source: 'manual',
      cur: _cur,
      rate: _cur == baseCur ? 1 : _rate!,
      minutes: _isToday ? DateTime.now().hour * 60 + DateTime.now().minute : null,
      items: [
        Item(
          name: note.isEmpty ? catById(_cat).name : note,
          qty: 1,
          sum: sum,
          cat: _cat,
        ),
      ],
    );
    final messenger = ScaffoldMessenger.of(context);
    Haptics.success();
    store.addReceipt(r);
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Сохранено и добавлено в статистику'))));
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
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
                    tr('Новая трата'),
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                children: [
                  Panel(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('Сумма, {0}', [curSymbol(_cur)]), style: TextStyle(fontSize: 13, color: c.muted)),
                        TextField(
                          controller: _amount,
                          autofocus: true,
                          keyboardType: TextInputType.numberWithOptions(decimal: true),
                          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w700),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: '0,00',
                            errorText: _error,
                          ),
                          onChanged: (_) {
                            setState(() => _error = null);
                          },
                        ),
                        const SizedBox(height: 6),
                        CurrencyBar(
                          cur: _cur,
                          rate: _rate,
                          loading: _rateLoading,
                          amount: parseMoney(_amount.text) ?? 0,
                          onCur: _setCur,
                          onEditRate: _editRate,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(tr('Категория'), style: TextStyle(fontSize: 13, color: c.muted)),
                  const SizedBox(height: 10),
                  CategoryPicker(
                    value: _cat,
                    onCard: false,
                    onChanged: (v) => setState(() => _cat = v),
                  ),
                  const SizedBox(height: 20),
                  Panel(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('Заметка'), style: TextStyle(fontSize: 13, color: c.muted)),
                        TextField(
                          controller: _note,
                          textCapitalization: TextCapitalization.sentences,
                          style: const TextStyle(fontSize: 16),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: tr('Например, наличные на рынке'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Tap(
                      radius: 16,
                      onTap: _pickDate,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        child: Row(
                          children: [
                            Icon(Icons.calendar_today_outlined, size: 18, color: c.muted),
                            const SizedBox(width: 10),
                            Text(
                              dateStr(_date),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              decoration: BoxDecoration(
                color: c.card,
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: PrimaryButton(label: tr('Сохранить'), onTap: _save),
            ),
          ],
        ),
      ),
    );
  }
}
