import 'package:flutter/material.dart';

import '../db/menu_repository.dart';
import '../db/milk_repository.dart';
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/fm_ui.dart';
import '../widgets/permission_guard.dart';
import 'menu_screen.dart';
import 'milk_khata_screen.dart';
import 'milk_route_screen.dart' show milkItems;

/// Gawala / farm se doodh: subah shaam ki entry. Rate seedha, fat par, ya fat + LR (total solids) par.
class MilkCollectionScreen extends StatelessWidget {
  const MilkCollectionScreen({super.key});
  @override
  Widget build(BuildContext context) => const PermissionGuard(permission: 'milk_collection', child: _Body());
}

class _Body extends StatefulWidget {
  const _Body();
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  DateTime _day = DateTime.now();
  String _shift = MilkShift.now();
  List<MilkSupplier>? _suppliers;
  List<MilkCollection> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final day = _day, shift = _shift;
    try {
      final s = await MilkRepository.instance.suppliers();
      final r = await MilkRepository.instance.collections(day, day, shift: shift);
      if (!mounted || day != _day || shift != _shift) return;
      setState(() {
        _suppliers = s;
        _rows = r;
      });
    } catch (e) {
      if (mounted) fmToast(context, '$e');
    }
  }

  Future<void> _entry(MilkSupplier s) async {
    final ok = await fmSheet<bool>(context, (_) => _EntryForm(supplier: s, day: _day, shift: _shift));
    if (ok == true) await _load();
  }

  Future<void> _form([MilkSupplier? s]) async {
    if (!Session.isAdminOrManager) return fmToast(context, Loc.t('Only Admin / Manager', 'صرف ایڈمن / منیجر'));
    final items = await milkItems();
    if (!mounted) return;
    if (items.isEmpty) {
      fmToast(context, Loc.t('First add milk in the menu', 'پہلے مینو میں دودھ شامل کریں'));
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MenuScreen()));
      return;
    }
    final ok = await fmSheet<bool>(context, (_) => _SupplierForm(items: items, old: s));
    if (ok == true) await _load();
  }

  Future<void> _undo(MilkCollection c) async {
    if (!await fmConfirm(
        context,
        Loc.t('Undo this entry?', 'اندراج واپس کریں؟'),
        Loc.t('${c.supplierName}: ${milkQty(c.qty)}, ${fmRs(c.amount)} will be removed from stock and khata.',
            '${c.supplierName}: ${milkQty(c.qty)}، ${fmRs(c.amount)} اسٹاک اور کھاتے سے نکل جائے گا۔'),
        danger: true)) {
      return;
    }
    try {
      await MilkRepository.instance.undoCollection(c);
      await _load();
    } catch (e) {
      if (mounted) fmToast(context, e is StateError ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _suppliers;
    final qty = _rows.fold<double>(0, (a, r) => a + r.qty);
    final amount = _rows.fold<double>(0, (a, r) => a + r.amount);
    final fatRows = _rows.where((r) => r.fat > 0).toList();
    final fatQty = fatRows.fold<double>(0, (a, r) => a + r.qty);
    final avgFat = fatQty > 0 ? fatRows.fold<double>(0, (a, r) => a + r.fat * r.qty) / fatQty : 0.0;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: fmBar(Loc.t('Milk Purchase', 'دودھ کی خریداری'), actions: [
        IconButton(tooltip: Loc.t('Add gawala', 'گوالا شامل کریں'), onPressed: _form, icon: const Icon(Icons.person_add_alt_1_outlined)),
      ]),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(12), children: [
              DayShiftBar(
                  day: _day,
                  shift: _shift,
                  onChanged: (d, s) {
                    setState(() {
                      _day = d;
                      _shift = s;
                      _rows = const [];
                    });
                    _load();
                  }),
              const SizedBox(height: 10),
              FigureRow([
                (milkQty(qty), Loc.t('Milk received', 'دودھ آیا')),
                (fmRs(amount), Loc.t('Amount', 'رقم')),
                (avgFat > 0 ? avgFat.toStringAsFixed(1) : '–', Loc.t('Average fat', 'اوسط فیٹ')),
              ]),
              const SizedBox(height: 10),
              if (all.isEmpty)
                EmptyHint(
                    icon: Icons.local_shipping_outlined,
                    text: Loc.t('Add the gawala or farm that brings milk.', 'دودھ لانے والا گوالا یا فارم شامل کریں۔'),
                    action: Loc.t('ADD GAWALA', 'گوالا شامل کریں'),
                    onAction: _form)
              else
                for (final s in all.where((s) => s.active || Session.isAdminOrManager)) _card(p, s),
            ]),
    );
  }

  static String modeText(MilkSupplier s) => switch (s.mode) {
        MilkRateMode.fat => '${fmRs(s.rate)} @ ${milkQty(s.base)} fat',
        MilkRateMode.ts => '${fmRs(s.rate)} @ ${milkQty(s.base)} TS',
        _ => fmRs(s.rate),
      };

  Widget _card(AppPalette p, MilkSupplier s) {
    final mine = _rows.where((r) => r.supplierId == s.supplierId).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: fmBox(p, border: mine.isNotEmpty ? p.flatTealFg.withValues(alpha: 0.6) : null),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.name, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: s.active ? p.textDark : p.textMuted)),
              Text(modeText(s), style: TextStyle(fontSize: 12.5, color: p.textMuted)),
            ]),
          ),
          if (Session.isAdminOrManager) ...[
            IconButton(tooltip: Loc.t('Edit rate', 'ریٹ بدلیں'), onPressed: () => _form(s), icon: const Icon(Icons.edit_outlined, size: 20)),
            IconButton(
                tooltip: Loc.t('Khata', 'کھاتہ'),
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MilkKhataScreen(supplier: s)));
                  await _load();
                },
                icon: const Icon(Icons.menu_book_outlined, size: 20)),
          ],
          if (s.active)
            FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 14)),
                onPressed: () => _entry(s),
                child: Text(Loc.t('+ Milk', '+ دودھ'))),
        ]),
        for (final r in mine)
          Row(children: [
            Icon(Icons.check_circle, size: 17, color: p.flatTealFg),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                [
                  milkQty(r.qty),
                  if (r.fat > 0) 'fat ${milkQty(r.fat)}',
                  if (r.lr > 0) 'LR ${milkQty(r.lr)}',
                  '× ${milkQty(r.rate)} = ${fmRs(r.amount)}',
                ].join('  '),
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.textDark),
              ),
            ),
            if (Session.isAdmin)
              IconButton(tooltip: Loc.t('Undo', 'واپس'), onPressed: () => _undo(r), icon: const Icon(Icons.undo, size: 20))
            else
              const SizedBox(height: 36),
          ]),
      ]),
    );
  }
}

class _EntryForm extends StatefulWidget {
  const _EntryForm({required this.supplier, required this.day, required this.shift});
  final MilkSupplier supplier;
  final DateTime day;
  final String shift;
  @override
  State<_EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<_EntryForm> {
  final _qty = TextEditingController(), _fat = TextEditingController(), _lr = TextEditingController();
  String? _error;
  bool _busy = false;
  MilkSupplier get s => widget.supplier;

  @override
  void dispose() {
    _qty.dispose();
    _fat.dispose();
    _lr.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await MilkRepository.instance
          .collect(s, widget.day, widget.shift, qty: fmNum(_qty), fat: fmNum(_fat), lr: fmNum(_lr));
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
    final rate = milkEffectiveRate(mode: s.mode, rate: s.rate, base: s.base, fat: fmNum(_fat), lr: fmNum(_lr));
    final total = (fmNum(_qty) * rate).roundToDouble();
    Widget f(TextEditingController c, String l, {bool focus = false}) => TextField(
        controller: c,
        autofocus: focus,
        keyboardType: fmNumKeyboard,
        inputFormatters: fmNumeric,
        onChanged: (_) => setState(() => _error = null),
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        decoration: fmDec(l));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.name, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark)),
      Text('${widget.shift == MilkShift.am ? Loc.t('Morning', 'صبح') : Loc.t('Evening', 'شام')}  •  ${_BodyState.modeText(s)}',
          style: TextStyle(color: p.textMuted)),
      const SizedBox(height: 14),
      f(_qty, Loc.t('Milk quantity', 'دودھ کی مقدار'), focus: true),
      if (s.mode != MilkRateMode.flat) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: f(_fat, 'Fat %')),
          if (s.mode == MilkRateMode.ts) ...[const SizedBox(width: 10), Expanded(child: f(_lr, 'LR'))],
        ]),
      ],
      const SizedBox(height: 14),
      FigureRow([
        (rate > 0 ? 'Rs ${milkQty(rate)}' : '–', Loc.t('Rate made', 'بنا ہوا ریٹ')),
        if (s.mode == MilkRateMode.ts && fmNum(_lr) > 0 && fmNum(_fat) > 0)
          (milkSnf(fmNum(_lr), fmNum(_fat)).toStringAsFixed(2), 'SNF'),
        (total > 0 ? fmRs(total) : '–', Loc.t('Amount', 'رقم')),
      ]),
      if (_error != null)
        Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: p.red, fontWeight: FontWeight.w700))),
      const SizedBox(height: 16),
      FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: _busy ? null : _save,
          child: Text(Loc.t('SAVE', 'محفوظ کریں'))),
    ]);
  }
}

class _SupplierForm extends StatefulWidget {
  const _SupplierForm({required this.items, this.old});
  final List<MenuEntry> items;
  final MilkSupplier? old;
  @override
  State<_SupplierForm> createState() => _SupplierFormState();
}

class _SupplierFormState extends State<_SupplierForm> {
  late final o = widget.old;
  late final _name = TextEditingController(text: o?.name);
  late final _phone = TextEditingController(text: o?.phone);
  late final _rate = TextEditingController(text: o == null ? '' : milkQty(o!.rate));
  late final _base = TextEditingController(text: o == null || o!.base <= 0 ? '' : milkQty(o!.base));
  final _opening = TextEditingController();
  late String _mode = o?.mode ?? MilkRateMode.flat;
  late String _code = widget.items.any((e) => e.product.barcode == o?.barcode) ? o!.barcode : widget.items.first.product.barcode;
  late bool _active = o?.active ?? true;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _rate, _base, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await MilkRepository.instance.saveSupplier(
          supplierId: o?.supplierId,
          name: _name.text,
          phone: _phone.text,
          barcode: _code,
          mode: _mode,
          rate: fmNum(_rate),
          base: _base.text.trim().isEmpty ? null : fmNum(_base),
          active: _active,
          openingBalance: fmNum(_opening));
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
    final unit = widget.items.firstWhere((e) => e.product.barcode == _code).product.unit;
    Widget num(TextEditingController c, String l, {String? hint, String? helper}) => TextField(
        controller: c, keyboardType: fmNumKeyboard, inputFormatters: fmNumeric, decoration: fmDec(l, hint: hint, helper: helper));
    final help = switch (_mode) {
      MilkRateMode.fat => Loc.t('Rate is for the base fat. 6 fat at Rs 200: milk of 5.4 fat gives Rs 180.',
          'ریٹ بیس فیٹ کا ہے۔ 6 فیٹ پر 200 ہو تو 5.4 فیٹ کا ریٹ 180 بنے گا۔'),
      MilkRateMode.ts => Loc.t('Rate is for 13 total solids (fat + SNF). SNF is made from LR and fat.',
          'ریٹ 13 ٹوٹل سالڈز (فیٹ + SNF) کا ہے۔ SNF، LR اور فیٹ سے خود بنتا ہے۔'),
      _ => Loc.t('Same rate for every $unit.', 'ہر $unit کا ایک ہی ریٹ۔'),
    };
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(o?.name ?? Loc.t('New gawala / farm', 'نیا گوالا / فارم'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark)),
      const SizedBox(height: 14),
      if (o == null) ...[
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fmDec(Loc.t('Name *', 'نام *'))),
        const SizedBox(height: 10),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: fmDec(Loc.t('Phone', 'فون'))),
        const SizedBox(height: 10),
      ],
      DropdownButtonFormField<String>(
        initialValue: _code,
        isExpanded: true,
        decoration: fmDec(Loc.t('Which milk', 'کون سا دودھ')),
        items: [for (final e in widget.items) DropdownMenuItem(value: e.product.barcode, child: Text(e.product.name))],
        onChanged: (v) => setState(() => _code = v!),
      ),
      const SizedBox(height: 12),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: MilkRateMode.flat, label: Text(Loc.t('Simple', 'سیدھا'))),
          ButtonSegment(value: MilkRateMode.fat, label: Text(Loc.t('On fat', 'فیٹ پر'))),
          ButtonSegment(value: MilkRateMode.ts, label: Text(Loc.t('Fat + LR', 'فیٹ + LR'))),
        ],
        selected: {_mode},
        onSelectionChanged: (s) => setState(() {
          _mode = s.first;
          _base.clear();
        }),
      ),
      const SizedBox(height: 8),
      Text(help, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: num(_rate, 'Rs / $unit')),
        if (_mode != MilkRateMode.flat) ...[
          const SizedBox(width: 10),
          Expanded(
              child: num(_base, _mode == MilkRateMode.fat ? Loc.t('Base fat', 'بیس فیٹ') : Loc.t('Base TS', 'بیس TS'),
                  hint: milkQty(MilkRateMode.defaultBase(_mode)))),
        ],
      ]),
      if (o == null) ...[
        const SizedBox(height: 10),
        num(_opening, Loc.t('Old amount you owe (new khata)', 'پرانی رقم جو آپ نے دینی ہے (نیا کھاتہ)')),
      ] else
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _active,
            onChanged: (v) => setState(() => _active = v),
            title: Text(Loc.t('Brings milk', 'دودھ لاتا ہے'))),
      if (_error != null)
        Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: p.red, fontWeight: FontWeight.w700))),
      const SizedBox(height: 16),
      FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: _busy ? null : _save,
          child: Text(Loc.t('SAVE', 'محفوظ کریں'))),
    ]);
  }
}
