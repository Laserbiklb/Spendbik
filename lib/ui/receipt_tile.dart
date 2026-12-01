import 'package:flutter/material.dart';

import '../format.dart';
import '../models.dart';
import '../theme.dart';
import 'receipt_editor.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Строка чека в списке: значок магазина, название, дата, сумма.
class ReceiptTile extends StatelessWidget {
  final Receipt receipt;
  final bool last;

  /// Доп. строка под датой (например, найденные товары).
  final String? note;

  const ReceiptTile({super.key, required this.receipt, this.last = false, this.note});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final r = receipt;
    return Tap(
      radius: 16,
      onTap: () {
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ReceiptEditorPage(receipt: r.copy(), isNew: false),
        ));
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          border: last ? null : Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _storeColor(r.store),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _initial(r.store),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: Color(0xFF0E0F13),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.store.isEmpty ? tr('Без названия') : r.store,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('{0}{1} · {2} поз.', [dateShort(r.date), r.minutes != null ? ' ${timeStr(r.minutes!)}' : '', r.items.length]),
                    style: TextStyle(fontSize: 13, color: c.muted),
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      note!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.accent),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${money(r.total)} ${curSymbol(r.cur)}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                if (!r.isBase)
                  Text(
                    '≈ ${money(r.totalBase)} $baseSym',
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _initial(String s) {
  final t = s.trim();
  if (t.isEmpty) return '?';
  return String.fromCharCode(t.runes.first).toUpperCase();
}

Color _storeColor(String s) {
  var h = 0;
  for (final r in normName(s).runes) {
    h = (h * 31 + r) & 0x7fffffff;
  }
  return kGroups[h % (kGroups.length - 1)].color;
}
