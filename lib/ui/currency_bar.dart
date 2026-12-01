import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../rates.dart';
import '../theme.dart';
import '../i18n.dart';

/// Выбор валюты чека и строка с курсом к основной валюте.
class CurrencyBar extends StatelessWidget {
  final String cur;
  final double? rate;
  final bool loading;

  /// Сумма в валюте чека — чтобы показать «≈ … €».
  final double amount;
  final ValueChanged<String> onCur;
  final VoidCallback onEditRate;
  final bool onCard;

  const CurrencyBar({
    super.key,
    required this.cur,
    required this.rate,
    required this.loading,
    required this.amount,
    required this.onCur,
    required this.onEditRate,
    this.onCard = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final idle = onCard ? c.card2 : c.card;
    final sym = curSymbol(cur);
    Widget? info;
    if (cur != baseCur) {
      if (loading) {
        info = Text(tr('Загружаю курс…'), style: TextStyle(fontSize: 13, color: c.muted));
      } else if (rate == null) {
        info = Text(
          tr('Курс не найден (нет интернета?). Нажмите, чтобы ввести вручную'),
          style: TextStyle(fontSize: 13, color: c.warn, fontWeight: FontWeight.w600),
        );
      } else {
        info = Text.rich(
          TextSpan(children: [
            TextSpan(
              text: '≈ ${money(amount * rate!)} $baseSym',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text),
            ),
            TextSpan(text: tr('   {0} · изменить', [rateText(sym, rate!)])),
          ]),
          style: TextStyle(fontSize: 13, color: c.muted),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final cu in kCurrencies)
              Material(
                color: cu.code == cur ? c.accent : idle,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => onCur(cu.code),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: Text(
                      '${cu.symbol}  ${cu.name}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: cu.code == cur ? c.onAccent : c.text,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (info != null)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: loading ? null : onEditRate,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: info,
            ),
          ),
      ],
    );
  }
}

/// Диалог ручного ввода курса: сколько основной валюты стоит 1 единица валюты.
Future<double?> askRate(BuildContext context, String cur, double? current) {
  final sym = curSymbol(cur);
  final ctl = TextEditingController(
    text: current == null ? '' : current.toStringAsFixed(4).replaceAll('.', ','),
  );
  return showDialog<double>(
    context: context,
    builder: (ctx) {
      String? err;
      return StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('Курс: 1 {0} = ? €', [sym])),
          content: TextField(
            controller: ctl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              hintText: tr('например {0}', [rateHint(cur)]),
              suffixText: baseSym,
              errorText: err,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Отмена')),
            ),
            TextButton(
              onPressed: () {
                final v = parseMoney(ctl.text);
                if (v == null || v <= 0) {
                  setD(() => err = tr('Введите число больше нуля'));
                  return;
                }
                Navigator.pop(ctx, v);
              },
              child: Text(tr('Готово')),
            ),
          ],
        ),
      );
    },
  );
}
