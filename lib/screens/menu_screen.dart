import 'package:flutter/material.dart';

import '../db/menu_repository.dart';
import '../models/product.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/fm_ui.dart';

String sectionName(String s) => switch (s) {
      MenuSection.milk => Loc.t('Milk shop', 'ملک شاپ'),
      MenuSection.raw => Loc.t('Raw material', 'کچا مال'),
      _ => Loc.t('Food point', 'فوڈ پوائنٹ'),
    };

/// Menu aur rate: counter par bikne wale items, aadhi plate, aur kacha maal. Nayi dukaan ka tayyar menu bhi yahin.
class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});
  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  List<MenuEntry>? _all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final a = await MenuRepository.instance.all();
      if (mounted) setState(() => _all = a);
    } catch (e) {
      if (mounted) fmToast(context, '$e');
    }
  }

  Future<void> _edit([MenuEntry? e]) async {
    if (!Session.isAdmin) return fmToast(context, Loc.t('Only Admin can change the menu', 'مینو صرف ایڈمن بدل سکتا ہے'));
    final ok = await fmSheet<bool>(context, (_) => MenuItemForm(entry: e));
    if (ok == true) await _load();
  }

  Future<void> _starter() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const StarterMenuScreen()));
    if (ok == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _all;
    final shown = [
      if (ShopMode.food) MenuSection.food,
      if (ShopMode.milk) MenuSection.milk,
      MenuSection.raw,
    ];
    return Scaffold(
      backgroundColor: p.bg,
      appBar: fmBar(Loc.t('Menu & Rates', 'مینو اور ریٹ'), actions: [
        if (Session.isAdmin && (all?.isNotEmpty ?? false))
          IconButton(tooltip: Loc.t('Ready-made menu', 'تیار مینو'), onPressed: _starter, icon: const Icon(Icons.playlist_add)),
      ]),
      floatingActionButton: Session.isAdmin
          ? FloatingActionButton.extended(onPressed: _edit, icon: const Icon(Icons.add), label: Text(Loc.t('Item', 'آئٹم')))
          : null,
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
              ? EmptyHint(
                  icon: Icons.restaurant_menu,
                  text: Loc.t('No items yet. Start with the ready-made menu and write your own rates.',
                      'ابھی کوئی آئٹم نہیں۔ تیار مینو سے شروع کریں اور اپنے ریٹ لکھیں۔'),
                  action: Session.isAdmin ? Loc.t('OPEN READY-MADE MENU', 'تیار مینو کھولیں') : null,
                  onAction: _starter)
              : ListView(padding: const EdgeInsets.fromLTRB(14, 6, 14, 100), children: [
                  for (final s in shown) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                      child: Text(sectionName(s), style: TextStyle(fontWeight: FontWeight.w900, color: p.navyInk)),
                    ),
                    if (!all.any((e) => e.section == s))
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(Loc.t('No items', 'کوئی آئٹم نہیں'), style: TextStyle(color: p.textMuted))),
                    for (final e in all.where((e) => e.section == s)) _row(p, e),
                  ],
                ]),
    );
  }

  Widget _row(AppPalette p, MenuEntry e) {
    final x = e.product;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: p.cardWhite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
        child: ListTile(
          onTap: () => _edit(e),
          title: Text(x.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
          subtitle: Text('${Loc.t('Stock', 'اسٹاک')}: ${x.formatStockBreakdown()}',
              style: TextStyle(color: x.stock < 0 ? p.red : p.textMuted, fontSize: 12.5)),
          trailing: e.section == MenuSection.raw
              ? null
              : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(x.salePrice > 0 ? '${fmRs(x.salePrice)} / ${x.unit}' : Loc.t('No rate', 'ریٹ نہیں'),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: x.salePrice > 0 ? p.textDark : p.red)),
                  if (e.hasHalf)
                    Text('${Loc.t('Half', 'آدھی')} ${fmRs(e.halfPrice)}', style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                ]),
        ),
      ),
    );
  }
}

class MenuItemForm extends StatefulWidget {
  const MenuItemForm({super.key, this.entry});
  final MenuEntry? entry;
  @override
  State<MenuItemForm> createState() => _MenuItemFormState();
}

class _MenuItemFormState extends State<MenuItemForm> {
  static const _units = {
    MenuSection.food: ['plate', 'pcs', 'Kg', 'cup', 'glass'],
    MenuSection.milk: ['Kg', 'Litre', 'glass', 'pcs'],
    MenuSection.raw: ['Kg', 'Litre', 'pcs', 'packet'],
  };
  late final Product? _old = widget.entry?.product;
  late final _name = TextEditingController(text: _old?.name ?? '');
  late final _price = TextEditingController(text: _v(_old?.salePrice));
  late final _half = TextEditingController(text: _v(widget.entry?.halfPrice));
  late final _cost = TextEditingController(text: _v(_old?.cost));
  final _stock = TextEditingController();
  late String _section = widget.entry?.section ?? (ShopMode.food ? MenuSection.food : MenuSection.milk);
  late String _unit = _old?.unit ?? _units[_section]!.first;
  String? _error;
  bool _busy = false;

  static String _v(double? d) => d == null || d <= 0 ? '' : milkQtyText(d);

  @override
  void dispose() {
    for (final c in [_name, _price, _half, _cost, _stock]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await MenuRepository.instance.save(
        existing: _old,
        name: _name.text,
        section: _section,
        unit: _unit,
        price: _section == MenuSection.raw ? (_old?.salePrice ?? 0) : fmNum(_price),
        halfPrice: _unit == 'plate' && _section != MenuSection.raw ? fmNum(_half) : 0,
        cost: _cost.text.trim().isEmpty ? null : fmNum(_cost),
        openingStock: fmNum(_stock),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final units = {..._units[_section]!, _unit}.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(_old == null ? Loc.t('New item', 'نیا آئٹم') : Loc.t('Edit item', 'آئٹم بدلیں'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark)),
      const SizedBox(height: 14),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [for (final s in MenuSection.all) ButtonSegment(value: s, label: FittedBox(child: Text(sectionName(s))))],
        selected: {_section},
        onSelectionChanged: (s) => setState(() {
          _section = s.first;
          if (_old == null) _unit = _units[_section]!.first;
        }),
      ),
      const SizedBox(height: 12),
      TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fmDec(Loc.t('Item name', 'آئٹم کا نام'))),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final u in units)
          ChoiceChip(
            label: Text(u),
            selected: _unit == u,
            // Bante hue item ki unit badalne se purana stock / bill ghalat ho jate hain.
            onSelected: _old == null ? (_) => setState(() => _unit = u) : null,
          ),
      ]),
      const SizedBox(height: 12),
      if (_section != MenuSection.raw)
        Row(children: [
          Expanded(
            child: TextField(
                controller: _price,
                keyboardType: fmNumKeyboard,
                inputFormatters: fmNumeric,
                decoration: fmDec(Loc.t('Rate per $_unit', 'ریٹ فی $_unit'))),
          ),
          if (_unit == 'plate') ...[
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                  controller: _half,
                  keyboardType: fmNumKeyboard,
                  inputFormatters: fmNumeric,
                  decoration: fmDec(Loc.t('Half plate rate', 'آدھی پلیٹ کا ریٹ'), hint: Loc.t('blank = no half', 'خالی = آدھی نہیں'))),
            ),
          ],
        ]),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
              controller: _cost,
              keyboardType: fmNumKeyboard,
              inputFormatters: fmNumeric,
              decoration: fmDec(Loc.t('Cost per $_unit', 'لاگت فی $_unit'),
                  helper: Loc.t('For profit. Updates itself from purchase / production.', 'منافع کے لیے۔ خریداری / تیاری سے خود بدلتی ہے۔'))),
        ),
        if (_old == null) ...[
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
                controller: _stock,
                keyboardType: fmNumKeyboard,
                inputFormatters: fmNumeric,
                decoration: fmDec(Loc.t('Stock now', 'موجودہ اسٹاک'), suffix: _unit)),
          ),
        ],
      ]),
      if (_error != null)
        Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: p.red, fontWeight: FontWeight.w700))),
      const SizedBox(height: 16),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        onPressed: _busy ? null : _save,
        child: Text(Loc.t('SAVE', 'محفوظ کریں')),
      ),
    ]);
  }
}

String milkQtyText(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);

/// Tayyar menu: tick + apna rate likho, ek dabane par sab ban jaye.
class StarterMenuScreen extends StatefulWidget {
  const StarterMenuScreen({super.key});
  @override
  State<StarterMenuScreen> createState() => _StarterMenuScreenState();
}

class _StarterMenuScreenState extends State<StarterMenuScreen> {
  late final _items = kStarterMenu
      .where((s) => s.section == MenuSection.food ? ShopMode.food : ShopMode.milk)
      .toList();
  late final Set<String> _on = {for (final i in _items) i.name};
  late final Map<String, (TextEditingController, TextEditingController)> _c = {
    for (final i in _items) i.name: (TextEditingController(), TextEditingController())
  };
  bool _busy = false;

  @override
  void dispose() {
    for (final (a, b) in _c.values) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final n = await MenuRepository.instance.addStarter(_items.where((i) => _on.contains(i.name)),
          {for (final e in _c.entries) e.key: (fmNum(e.value.$1), fmNum(e.value.$2))});
      if (!mounted) return;
      fmToast(context, Loc.t('$n items added', '$n آئٹم شامل ہو گئے'));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        fmToast(context, '$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    Widget field(TextEditingController c, String label) => SizedBox(
          width: 92,
          child: TextField(
            controller: c,
            keyboardType: fmNumKeyboard,
            inputFormatters: fmNumeric,
            decoration: fmDec(label).copyWith(isDense: true),
          ),
        );
    return Scaffold(
      backgroundColor: p.bg,
      appBar: fmBar(Loc.t('Ready-made menu', 'تیار مینو')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _busy || _on.isEmpty ? null : _save,
            child: Text(Loc.t('ADD ${_on.length} ITEMS', '${_on.length} آئٹم شامل کریں')),
          ),
        ),
      ),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Text(Loc.t('Write your own rates. A rate left blank is asked at the counter.', 'اپنے ریٹ لکھیں۔ جو ریٹ خالی رہے وہ کاؤنٹر پر پوچھا جائے گا۔'),
            style: TextStyle(color: p.textMuted)),
        const SizedBox(height: 10),
        for (final i in _items)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(2, 6, 10, 6),
            decoration: fmBox(p),
            child: Row(children: [
              Checkbox(value: _on.contains(i.name), onChanged: (v) => setState(() => v! ? _on.add(i.name) : _on.remove(i.name))),
              Expanded(child: Text(i.name, style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark))),
              field(_c[i.name]!.$1, i.half ? Loc.t('Full', 'پوری') : '/ ${i.unit}'),
              if (i.half) ...[const SizedBox(width: 6), field(_c[i.name]!.$2, Loc.t('Half', 'آدھی'))],
            ]),
          ),
      ]),
    );
  }
}
