import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import 'widgets.dart';
import '../i18n.dart';

/// Выбор категории в два шага: группа → подкатегория.
class CategoryPicker extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;

  /// Фон невыбранных чипов (на карточке — card2, на фоне экрана — card).
  final bool onCard;

  const CategoryPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.onCard = true,
  });

  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<CategoryPicker> {
  late String _group;

  @override
  void initState() {
    super.initState();
    _group = catById(widget.value).groupId;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final current = catById(widget.value);
    final idle = widget.onCard ? c.card2 : c.card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final g in kGroups)
              _Chip(
                label: g.name,
                color: g.color,
                selected: _group == g.id,
                idle: idle,
                onTap: () {
                  setState(() => _group = g.id);
                  if (current.groupId != g.id) {
                    // Пока подкатегория не выбрана — «прочее» этой группы.
                    widget.onChanged(catsOf(g.id).last.id);
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          tr('Подкатегория: {0}', [groupById(_group).name]),
          style: TextStyle(fontSize: 13, color: c.muted),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final cat in catsOf(_group))
              _Chip(
                label: cat.name,
                color: null,
                selected: widget.value == cat.id,
                idle: idle,
                small: true,
                onTap: () => widget.onChanged(cat.id),
              ),
          ],
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final Color? color;
  final bool selected;
  final Color idle;
  final bool small;
  final VoidCallback onTap;

  const _Chip({
    required this.label,
    required this.color,
    required this.selected,
    required this.idle,
    required this.onTap,
    this.small = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Material(
      color: selected ? c.accent : idle,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: small ? 9 : 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (color != null) ...[
                Dot(color!),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: small ? 13 : 14,
                  fontWeight: FontWeight.w600,
                  color: selected ? c.onAccent : c.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
