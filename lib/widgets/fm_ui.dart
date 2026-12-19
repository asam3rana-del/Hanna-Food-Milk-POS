import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/milk.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';

/// Food Milk screens ke chhote mushtarka hisse.

String fmRs(double v) => 'Rs ${NumberFormat('#,##0').format(v.round())}';

final List<TextInputFormatter> fmNumeric = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
const fmNumKeyboard = TextInputType.numberWithOptions(decimal: true);

double fmNum(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

void fmToast(BuildContext context, String m, {SnackBarAction? action}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m), action: action, persist: false));

BoxDecoration fmBox(AppPalette p, {Color? border}) => BoxDecoration(
    color: p.cardWhite, borderRadius: BorderRadius.circular(16), border: Border.all(color: border ?? p.border));

InputDecoration fmDec(String label, {String? hint, String? suffix, String? helper}) => InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      helperText: helper,
      helperMaxLines: 3,
      filled: true,
      fillColor: ThemeManager.palette.fieldFill,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );

AppBar fmBar(String title, {List<Widget>? actions, PreferredSizeWidget? bottom}) => AppBar(
    backgroundColor: ThemeManager.palette.navy, foregroundColor: Colors.white, title: Text(title), actions: actions, bottom: bottom);

Future<bool> fmConfirm(BuildContext context, String title, String body, {String? ok, bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(Loc.t('Back', 'واپس'))),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: ThemeManager.palette.red) : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(ok ?? Loc.t('Yes', 'جی ہاں')),
          ),
        ],
      ),
    ) ??
    false;

/// Neeche se khulne wala form: lamba ho to scroll, keyboard ke upar.
Future<T?> fmSheet<T>(BuildContext context, Widget Function(BuildContext) builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ThemeManager.palette.cardWhite,
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => Padding(
        padding: EdgeInsets.fromLTRB(18, 18, 18, 18 + MediaQuery.of(c).viewInsets.bottom),
        child: SingleChildScrollView(child: builder(c)),
      ),
    );

/// Tareekh aage peeche + Subah / Shaam.
class DayShiftBar extends StatelessWidget {
  const DayShiftBar({super.key, required this.day, required this.shift, required this.onChanged});
  final DateTime day;
  final String shift;
  final void Function(DateTime day, String shift) onChanged;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final now = DateTime.now();
    final isToday = milkDay(day) == milkDay(now);
    final label = isToday ? Loc.t('Today', 'آج') : DateFormat('EEE, d MMM').format(day);
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
      decoration: fmBox(p),
      child: Column(children: [
        Row(children: [
          IconButton(
              tooltip: Loc.t('Previous day', 'پچھلا دن'),
              onPressed: () => onChanged(DateTime(day.year, day.month, day.day - 1), shift),
              icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: TextButton.icon(
              onPressed: () async {
                final d = await showDatePicker(
                    context: context, initialDate: day, firstDate: DateTime(now.year - 2), lastDate: now);
                if (d != null) onChanged(d, shift);
              },
              icon: const Icon(Icons.event, size: 18),
              label: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
          IconButton(
              tooltip: Loc.t('Next day', 'اگلا دن'),
              onPressed: isToday ? null : () => onChanged(DateTime(day.year, day.month, day.day + 1), shift),
              icon: const Icon(Icons.chevron_right)),
        ]),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: MilkShift.am, icon: const Icon(Icons.wb_sunny_outlined), label: Text(Loc.t('Morning', 'صبح'))),
            ButtonSegment(value: MilkShift.pm, icon: const Icon(Icons.nightlight_outlined), label: Text(Loc.t('Evening', 'شام'))),
          ],
          selected: {shift},
          onSelectionChanged: (s) => onChanged(day, s.first),
        ),
      ]),
    );
  }
}

/// Ek qatar mein 2-3 bare number.
class FigureRow extends StatelessWidget {
  const FigureRow(this.items, {super.key});
  final List<(String, String)> items; // (value, label)

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: fmBox(p),
      child: Row(children: [
        for (final i in items)
          Expanded(
            child: Column(children: [
              FittedBox(child: Text(i.$1, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark))),
              const SizedBox(height: 2),
              Text(i.$2, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
            ]),
          ),
      ]),
    );
  }
}

class EmptyHint extends StatelessWidget {
  const EmptyHint({super.key, required this.icon, required this.text, this.action, this.onAction});
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
      child: Column(children: [
        Icon(icon, size: 48, color: p.teal),
        const SizedBox(height: 12),
        Text(text, textAlign: TextAlign.center, style: TextStyle(color: p.textMuted, fontSize: 14, height: 1.4)),
        if (action != null && onAction != null) ...[
          const SizedBox(height: 16),
          FilledButton(onPressed: onAction, child: Text(action!)),
        ],
      ]),
    );
  }
}
