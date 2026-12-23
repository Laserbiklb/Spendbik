import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../rates.dart';
import '../files.dart';
import '../photos.dart';
import 'category_picker.dart';
import 'motion.dart';
import 'currency_bar.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Экран проверки и правки чека. Используется и для только что
/// распознанного чека (isNew = true), и для просмотра сохранённого.
class ReceiptEditorPage extends StatefulWidget {
  final Receipt receipt;
  final bool isNew;
  final double? declaredTotal;

  /// Фото/PDF только что распознанного чека — сохранится вместе с ним.
  final Uint8List? photoBytes;
  final String? photoMime;

  const ReceiptEditorPage({
    super.key,
    required this.receipt,
    required this.isNew,
    this.declaredTotal,
    this.photoBytes,
    this.photoMime,
  });

  @override
  State<ReceiptEditorPage> createState() => _ReceiptEditorPageState();
}

class _ReceiptEditorPageState extends State<ReceiptEditorPage> {
  late final TextEditingController _storeCtl;
  late DateTime _date;
  late List<Item> _items;
  bool _dirty = false;
  late String _cur;
  int? _minutes;
  double? _rate;
  bool _rateLoading = false;

  /// Курс примерный (без интернета) — уточнится сам, когда появится сеть.
  bool _rateApprox = false;
  String? _photo;
  bool _keepPhoto = false;
  bool _photoRemoved = false;
  File? _photoFile;

  @override
  void initState() {
    super.initState();
    _photo = widget.receipt.photo;
    _keepPhoto = widget.receipt.keepPhoto;
    if (_photo != null) {
      photoFile(_photo).then((f) {
        if (!mounted) return;
        setState(() {
          _photoFile = f;
          if (f == null) _photo = null; // файл уже удалён
        });
      });
    }
    _storeCtl = TextEditingController(text: widget.receipt.store);
    _date = widget.receipt.date;
    _items = widget.receipt.items.map((e) => e.copy()).toList();
    _dirty = widget.isNew;
    _cur = widget.receipt.cur;
    _minutes = widget.receipt.minutes;
    _rate = widget.receipt.isBase
        ? 1
        : (widget.receipt.rate > 0 ? widget.receipt.rate : null);
    _rateApprox = !widget.receipt.isBase && widget.receipt.rateApprox;
    // курс был примерный — пробуем получить точный
    if (_cur != baseCur && (_rate == null || _rateApprox)) {
      _rateLoading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadRate());
    }
  }

  String get _sym => curSymbol(_cur);

  Future<void> _loadRate() async {
    final cur = _cur;
    final date = _date;
    setState(() => _rateLoading = true);
    final (r, approx) = await rateOrApprox(cur, date);
    if (!mounted || cur != _cur || date != _date) return;
    setState(() {
      // был примерный и точный снова не получили — оставляем прежний
      if (!(approx && _rateApprox && _rate != null)) {
        _rate = r;
        _rateApprox = approx;
      }
      _rateLoading = false;
    });
  }

  void _setCur(String code) {
    if (code == _cur) return;
    setState(() {
      _cur = code;
      _dirty = true;
      _rate = code == baseCur ? 1 : null;
      _rateLoading = false;
    });
    if (code != baseCur) _loadRate();
  }

  Future<void> _editRate() async {
    final v = await askRate(context, _cur, _rate);
    if (v == null || !mounted) return;
    setState(() {
      _rate = v;
      _rateApprox = false; // курс ввёл человек
      _dirty = true;
    });
  }

  @override
  void dispose() {
    _storeCtl.dispose();
    super.dispose();
  }

  double get _total {
    var t = 0.0;
    for (final i in _items) {
      t += i.sum;
    }
    return t;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final last = now.add(const Duration(days: 1));
    var initial = _date;
    if (initial.isAfter(last)) initial = now;
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2015),
      lastDate: last,
    );
    if (d != null) {
      setState(() {
        _date = DateTime(d.year, d.month, d.day);
        _dirty = true;
      });
      if (_cur != baseCur) _loadRate();
    }
  }

  Future<void> _pickTime() async {
    final m = _minutes;
    final t = await showTimePicker(
      context: context,
      initialTime: m == null
          ? TimeOfDay.now()
          : TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (t != null) {
      setState(() {
        _minutes = t.hour * 60 + t.minute;
        _dirty = true;
      });
    }
  }

  Future<void> _editItem(int index) async {
    final res = await showItemSheet(context, index < 0 ? null : _items[index], _sym);
    if (res == null || !mounted) return;
    setState(() {
      _dirty = true;
      if (res.delete) {
        if (index >= 0) _items.removeAt(index);
      } else if (res.item != null) {
        if (index < 0) {
          _items.add(res.item!);
        } else {
          _items[index] = res.item!;
        }
      }
    });
  }

  bool get _hasPhoto =>
      !_photoRemoved && (_photoFile != null || widget.photoBytes != null);

  bool get _photoIsPdf => _photoFile != null
      ? _photoFile!.path.toLowerCase().endsWith('.pdf')
      : widget.photoMime == 'application/pdf';

  void _openPhoto() {
    final f = _photoFile;
    if (_photoIsPdf) {
      if (f == null) {
        toast(context, tr('PDF откроется после сохранения чека.'));
        return;
      }
      openFileExternal(f.path, 'application/pdf').then((ok) {
        if (!ok && mounted) toast(context, tr('Не нашлось приложения, чтобы открыть PDF.'));
      });
      return;
    }
    final img = f != null
        ? Image.file(f, fit: BoxFit.contain)
        : Image.memory(widget.photoBytes!, fit: BoxFit.contain);
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(tr('Фото чека')),
        ),
        body: InteractiveViewer(maxScale: 6, child: Center(child: img)),
      ),
    ));
  }

  Widget _photoPanel(AppColors c) {
    final temp = Receipt(
      id: widget.receipt.id,
      store: '',
      date: _date,
      items: _items,
      cur: _cur,
      rate: _rate ?? 1,
      keepPhoto: _keepPhoto,
    );
    final exp = photoExpires(temp);
    Widget thumb;
    if (_photoIsPdf) {
      thumb = Icon(Icons.picture_as_pdf_outlined, size: 32, color: c.accent);
    } else if (_photoFile != null) {
      thumb = Image.file(_photoFile!, width: 56, height: 56, fit: BoxFit.cover);
    } else {
      thumb = Image.memory(widget.photoBytes!, width: 56, height: 56, fit: BoxFit.cover);
    }
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tap(
                radius: 12,
                onTap: _openPhoto,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 56,
                    height: 56,
                    color: c.card2,
                    alignment: Alignment.center,
                    child: thumb,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _photoIsPdf ? tr('PDF чека') : tr('Фото чека'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      store.photoMode == '0' && widget.isNew
                          ? tr('Не сохранится: в настройках выбрано «Не хранить».')
                          : exp == null
                              ? tr('Хранится всегда')
                              : tr('Удалится автоматически {0}', [dateStr(exp)]),
                      style: TextStyle(fontSize: 12, color: c.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Удалить фото'),
                onPressed: () => setState(() {
                  _photoRemoved = true;
                  _dirty = true;
                }),
                icon: Icon(Icons.delete_outline, color: c.muted),
              ),
            ],
          ),
          if (store.photoMode != '0' || !widget.isNew)
            Row(
              children: [
                Expanded(
                  child: Text(tr('Хранить фото всегда'),
                      style: const TextStyle(fontSize: 14)),
                ),
                Switch(
                  value: _keepPhoto,
                  activeThumbColor: c.accent,
                  onChanged: (v) => setState(() {
                    _keepPhoto = v;
                    _dirty = true;
                  }),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (_items.isEmpty) {
      toast(context, tr('Добавьте хотя бы одну позицию.'));
      return;
    }
    if (_cur != baseCur && _rate == null) {
      toast(context, _rateLoading
          ? tr('Подождите, загружается курс.')
          : tr('Укажите курс валюты: нажмите на строку с курсом.'));
      return;
    }
    final name = _storeCtl.text.trim();
    final r = Receipt(
      id: widget.receipt.id,
      store: name.isEmpty ? tr('Без названия') : name,
      date: _date,
      items: _items,
      source: widget.receipt.source,
      cur: _cur,
      rate: _cur == baseCur ? 1 : _rate!,
      minutes: _minutes,
      keepPhoto: _keepPhoto,
      declared: widget.declaredTotal ?? widget.receipt.declared,
      rateApprox: _cur != baseCur && _rateApprox,
      // дату человек видел и сохранил — авто-починка года её не трогает
      yearChecked: true,
    );
    if (widget.isNew) {
      final dup = store.findDuplicate(r);
      if (dup != null) {
        final go = await confirmDialog(
          context,
          title: tr('Похоже, этот чек уже есть'),
          text: tr('{0}, {1}, {2} — такой чек уже сохранён. Всё равно сохранить ещё раз?',
              [dup.store, dateStr(dup.date), '${money(dup.total)} ${curSymbol(dup.cur)}']),
          yes: tr('Сохранить ещё раз'),
        );
        if (!go || !mounted) return;
      }
    }
    // Фото чека
    if (_photoRemoved) {
      deletePhotoFile(_photo);
      r.photo = null;
    } else if (widget.isNew && widget.photoBytes != null) {
      r.photo = await savePhoto(r.id, widget.photoBytes!, widget.photoMime ?? 'image/jpeg');
      if (!mounted) return;
    } else {
      r.photo = _photo;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (widget.isNew) {
      Haptics.success();
      store.addReceipt(r);
    } else {
      store.updateReceipt(r);
    }
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Сохранено и добавлено в статистику'))));
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: tr('Удалить чек?'),
      text: tr('Чек и все его позиции исчезнут из статистики. Это нельзя отменить.'),
    );
    if (!ok || !mounted) return;
    Haptics.warning();
    store.deleteReceipt(widget.receipt.id);
    Navigator.of(context).pop();
  }

  Future<void> _onBack() async {
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    final ok = await confirmDialog(
      context,
      title: tr('Выйти без сохранения?'),
      text: widget.isNew
          ? tr('Распознанный чек не будет сохранён.')
          : tr('Изменения в чеке будут потеряны.'),
      yes: tr('Выйти'),
    );
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final declaredRaw = widget.declaredTotal ?? widget.receipt.declared;
    final declared = declaredRaw ?? 0.0;
    final mismatch = declaredRaw != null && (declared - _total).abs() > 0.05;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: tr('Назад'),
                      onPressed: _onBack,
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Expanded(
                      child: Text(
                        widget.isNew || widget.receipt.review ? tr('Проверьте чек') : tr('Чек'),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (!widget.isNew)
                      IconButton(
                        tooltip: tr('Удалить чек'),
                        onPressed: _delete,
                        icon: const Icon(Icons.delete_outline),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  children: [
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Магазин'), style: TextStyle(fontSize: 13, color: c.muted)),
                          TextField(
                            controller: _storeCtl,
                            onChanged: (_) => _dirty = true,
                            textCapitalization: TextCapitalization.words,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: tr('Название магазина'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                // Wrap: время уходит на вторую строку, если не влезает
                                child: Wrap(
                                  spacing: 10,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Tap(
                                      onTap: _pickDate,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 8, horizontal: 2),
                                        child: Row(
                                          children: [
                                            Icon(Icons.calendar_today_outlined,
                                                size: 18, color: c.muted),
                                            const SizedBox(width: 8),
                                            Text(
                                              dateStr(_date),
                                              style: const TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Tap(
                                      onTap: _pickTime,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 8, horizontal: 2),
                                        child: Row(
                                          children: [
                                            Icon(Icons.schedule,
                                                size: 18, color: c.muted),
                                            const SizedBox(width: 6),
                                            Text(
                                              _minutes == null
                                                  ? tr('время')
                                                  : timeStr(_minutes!),
                                              style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                  color: _minutes == null
                                                      ? c.muted
                                                      : c.text),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    '${money(_total)} $_sym',
                                    maxLines: 1,
                                    style: const TextStyle(
                                        fontSize: 22, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          CurrencyBar(
                            cur: _cur,
                            rate: _rate,
                            loading: _rateLoading,
                            amount: _total,
                            onCur: _setCur,
                            onEditRate: _editRate,
                          ),
                          if (_rateApprox && !_rateLoading && _cur != baseCur) ...[
                            const SizedBox(height: 6),
                            Text(
                              tr('Курс примерный: нет интернета. Он уточнится сам, когда появится сеть, или нажмите на курс, чтобы ввести точный.'),
                              style: TextStyle(fontSize: 12, color: c.warn),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (mismatch) ...[
                      const SizedBox(height: 12),
                      Panel(
                        color: withA(c.warn, 0.16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.warning_amber_rounded, color: c.warn),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                tr('Сумма позиций ({0} {1}) не совпадает с итогом на чеке ({2} {3}). Возможно, какая-то позиция распознана неверно или пропущена.', [money(_total), _sym, money(declared), _sym]),
                                style: const TextStyle(fontSize: 13, height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_hasPhoto) ...[
                      const SizedBox(height: 12),
                      _photoPanel(c),
                    ],
                    if (widget.isNew || widget.receipt.review) ...[
                      const SizedBox(height: 12),
                      Text(
                        tr('Распознано автоматически. Нажмите на позицию, чтобы поправить цену или категорию.'),
                        style: TextStyle(fontSize: 13, color: c.muted),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Panel(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                      child: Column(
                        children: [
                          for (var i = 0; i < _items.length; i++) _itemRow(c, i),
                          Tap(
                            radius: 16,
                            onTap: () => _editItem(-1),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                              child: Row(
                                children: [
                                  Icon(Icons.add, color: c.accent),
                                  const SizedBox(width: 8),
                                  Text(
                                    tr('Добавить позицию'),
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: c.accent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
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
                child: PrimaryButton(
                  label: widget.isNew ? tr('Сохранить чек') : tr('Сохранить изменения'),
                  onTap: _save,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemRow(AppColors c, int i) {
    final it = _items[i];
    final cat = catById(it.cat);
    return Tap(
      radius: 16,
      onTap: () => _editItem(i),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    it.name,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Dot(cat.color, size: 8),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          it.qty == 1 ? cat.name : '${cat.name} · ×${qtyStr(it.qty)}',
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
              '${money(it.sum)} $_sym',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Окно правки одной позиции
// ---------------------------------------------------------------------------

class ItemResult {
  final Item? item;
  final bool delete;
  ItemResult({this.item, this.delete = false});
}

Future<ItemResult?> showItemSheet(BuildContext context, Item? item,
    [String? symbol]) {
  final sym = symbol ?? baseSym;
  return showModalBottomSheet<ItemResult>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => _ItemSheet(item: item, symbol: sym),
  );
}

class _ItemSheet extends StatefulWidget {
  final Item? item;
  final String symbol;
  const _ItemSheet({required this.item, required this.symbol});

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late final TextEditingController _name;
  late final TextEditingController _qty;
  late final TextEditingController _sum;
  late String _cat;
  String? _error;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _name = TextEditingController(text: it?.name ?? '');
    _qty = TextEditingController(text: it == null ? '1' : qtyStr(it.qty));
    _sum = TextEditingController(
      text: it == null ? '' : money(it.sum).replaceAll(' ', ''),
    );
    _cat = it?.cat ?? 'food_other';
  }

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _sum.dispose();
    super.dispose();
  }

  void _ok() {
    final sum = parseMoney(_sum.text);
    if (sum == null) {
      setState(() => _error = tr('Введите сумму, например 2,49'));
      return;
    }
    var qty = parseMoney(_qty.text) ?? 1;
    if (qty <= 0) qty = 1;
    final name = _name.text.trim();
    // Вес/объём от Gemini сохраняем, пока название то же; при новом количестве — пересчитываем.
    final old = widget.item;
    double? amount;
    if (old != null && old.amount != null && old.name == name && old.qty > 0) {
      amount = old.amount! * qty / old.qty;
    }
    Navigator.pop(
      context,
      ItemResult(
        item: Item(
          name: name.isEmpty ? tr('Без названия') : name,
          qty: qty,
          sum: sum,
          cat: _cat,
          amount: amount,
          amountUnit: amount == null ? null : old!.amountUnit,
        ),
      ),
    );
  }

  InputDecoration _dec(String label, {String? error}) {
    return InputDecoration(
      labelText: label,
      errorText: error,
      filled: true,
      fillColor: AppColors.of(context).card2,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final kb = TextInputType.numberWithOptions(decimal: true, signed: true);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.item == null ? tr('Новая позиция') : tr('Позиция'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: _dec(tr('Название')),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _sum,
                    keyboardType: kb,
                    decoration: _dec(tr('Сумма за позицию, {0}', [widget.symbol]), error: _error),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 120,
                  child: TextField(
                    controller: _qty,
                    keyboardType: kb,
                    decoration: _dec(tr('Кол-во')),
                  ),
                ),
              ],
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
                if (widget.item != null) ...[
                  SizedBox(
                    width: 120,
                    child: PrimaryButton(
                      label: tr('Удалить'),
                      secondary: true,
                      onTap: () => Navigator.pop(context, ItemResult(delete: true)),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(child: PrimaryButton(label: tr('Готово'), onTap: _ok)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
