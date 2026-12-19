import 'package:flutter/material.dart';

import '../db/production_repository.dart';
import '../models/product.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import 'fm_ui.dart';
import 'product_picker.dart';

class _Row {
  _Row(this.product, this.unit);
  final Product product;
  final String unit;
  final qty = TextEditingController();
  double get smallest => product.toSmallestUnits(fmNum(qty), unit);
}

/// "Aaj banaya": doodh 40 Kg laga → dahi 30 Kg + makkhan 1 Kg bana. Ya biryani 80 plate, kul kharcha Rs 14,400.
/// Recipe ki zaroorat nahi; stock aur laagat khud.
class MadeTodayTab extends StatefulWidget {
  const MadeTodayTab({super.key, required this.products, required this.onSaved});
  final List<Product> products;
  final Future<void> Function() onSaved;
  @override
  State<MadeTodayTab> createState() => _MadeTodayTabState();
}

class _MadeTodayTabState extends State<MadeTodayTab> with AutomaticKeepAliveClientMixin {
  final List<_Row> _made = [], _used = [];
  final _extra = TextEditingController();
  bool _busy = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    for (final r in [..._made, ..._used]) {
      r.qty.dispose();
    }
    _extra.dispose();
    super.dispose();
  }

  Future<void> _add(List<_Row> to) async {
    final taken = {..._made, ..._used}.map((r) => r.product.barcode).toSet();
    final x = await pickProduct(context, widget.products.where((p) => !taken.contains(p.barcode)).toList(),
        title: identical(to, _made) ? Loc.t('What was made?', 'کیا بنایا؟') : Loc.t('What was used?', 'کیا لگا؟'));
    if (x != null && mounted) setState(() => to.add(_Row(x, x.unit)));
  }

  Future<void> _save({bool allowShort = false}) async {
    setState(() => _busy = true);
    try {
      final cost = await ProductionRepository.instance.convert(
        used: [for (final r in _used) RecipeItem(r.product.barcode, r.smallest)],
        made: [for (final r in _made) RecipeItem(r.product.barcode, r.smallest)],
        extraCost: fmNum(_extra),
        allowShort: allowShort,
      );
      if (!mounted) return;
      final old = [..._made, ..._used];
      setState(() {
        _made.clear();
        _used.clear();
        _extra.clear();
        _busy = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final r in old) {
          r.qty.dispose();
        }
      });
      fmToast(context, Loc.t('Added to stock. Cost: ${fmRs(cost)}', 'اسٹاک میں شامل۔ لاگت: ${fmRs(cost)}'));
      await widget.onSaved();
    } on ProductionShortException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (await fmConfirm(context, Loc.t('Stock is short', 'اسٹاک کم ہے'),
          '${e.items.join(', ')}\n\n${Loc.t('Save anyway? Stock will go minus.', 'پھر بھی محفوظ کریں؟ اسٹاک مائنس میں جائے گا۔')}')) {
        await _save(allowShort: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      fmToast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = ThemeManager.palette;
    Widget part(String title, String hint, List<_Row> rows) => Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
          decoration: fmBox(p),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: p.textDark)),
            Text(hint, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.product.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
                      Text('${Loc.t('Stock', 'اسٹاک')}: ${r.product.formatStockBreakdown()}',
                          style: TextStyle(fontSize: 12, color: p.textMuted)),
                    ]),
                  ),
                  SizedBox(
                    width: 128,
                    child: TextField(
                        controller: r.qty,
                        keyboardType: fmNumKeyboard,
                        inputFormatters: fmNumeric,
                        decoration: fmDec(r.unit).copyWith(isDense: true)),
                  ),
                  IconButton(
                      tooltip: Loc.t('Remove', 'ہٹائیں'),
                      onPressed: () {
                        setState(() => rows.remove(r));
                        WidgetsBinding.instance.addPostFrameCallback((_) => r.qty.dispose());
                      },
                      icon: const Icon(Icons.close)),
                ]),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: () => _add(rows), icon: const Icon(Icons.add), label: Text(Loc.t('Item', 'آئٹم'))),
          ]),
        );
    return ListView(padding: const EdgeInsets.all(14), children: [
      part(Loc.t('1. What was made', '1۔ کیا بنا'), Loc.t('Dahi, khoya, ghee, biryani, samosa...', 'دہی، کھویا، گھی، بریانی، سموسے...'), _made),
      part(Loc.t('2. What was used (optional)', '2۔ کیا لگا (اختیاری)'),
          Loc.t('Milk and other stock. It goes down from stock.', 'دودھ اور دوسرا مال۔ اسٹاک سے کم ہوگا۔'), _used),
      TextField(
          controller: _extra,
          keyboardType: fmNumKeyboard,
          inputFormatters: fmNumeric,
          decoration: fmDec(Loc.t('Other cost (Rs)', 'باقی خرچہ (روپے)'),
              helper: Loc.t('Gas, spices etc. Used only for cost per item, cash does not change. If you write this money in Expense, leave it blank here.',
                  'گیس، مصالحہ وغیرہ۔ صرف فی آئٹم لاگت کے لیے، کیش نہیں بدلتا۔ یہ رقم اخراجات میں لکھتے ہیں تو یہاں خالی چھوڑیں۔'))),
      const SizedBox(height: 18),
      FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _busy || _made.isEmpty ? null : _save,
          child: Text(Loc.t('SAVE', 'محفوظ کریں'))),
    ]);
  }
}
