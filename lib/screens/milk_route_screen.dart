import 'package:flutter/material.dart';

import '../db/menu_repository.dart';
import '../db/milk_repository.dart';
import '../db/sale_repository.dart' show SaleCreditLimitException;
import '../services/session.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../widgets/fm_ui.dart';
import 'menu_screen.dart';
import 'milk_khata_screen.dart';

/// Doodh ke items (form ke dropdown ke liye).
Future<List<MenuEntry>> milkItems() async =>
    (await MenuRepository.instance.all()).where((e) => e.byWeight && e.section == MenuSection.milk).toList();

/// Ghar ka doodh: har gahak ka muqarar doodh; "Diya" ya "Naagha" dabao, ya baqi sab ko ek saath.
class MilkRouteScreen extends StatefulWidget {
  const MilkRouteScreen({super.key});
  @override
  State<MilkRouteScreen> createState() => _MilkRouteScreenState();
}

class _MilkRouteScreenState extends State<MilkRouteScreen> {
  DateTime _day = DateTime.now();
  String _shift = MilkShift.now();
  List<MilkCustomer>? _customers;
  Map<int, MilkDelivery> _done = const {};
  final Map<int, double> _qty = {}; // sirf aaj ke liye badli hui miqdaar
  bool _showAll = false;
  bool _busy = false;
  String _progress = '';
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final day = _day, shift = _shift;
    try {
      final c = await MilkRepository.instance.customers();
      final d = await MilkRepository.instance.deliveriesFor(day, shift);
      if (!mounted || day != _day || shift != _shift) return;
      setState(() {
        _customers = c;
        _done = d;
      });
    } catch (e) {
      if (mounted) fmToast(context, '$e');
    }
  }

  double _q(MilkCustomer c) => _qty[c.customerId] ?? c.qtyFor(_shift);

  List<MilkCustomer> get _shown {
    final q = _query.trim().toLowerCase();
    return (_customers ?? const <MilkCustomer>[])
        .where((c) => _showAll || _done.containsKey(c.customerId) || (c.active && c.qtyFor(_shift) > 0))
        .where((c) => q.isEmpty || c.name.toLowerCase().contains(q) || c.address.toLowerCase().contains(q) || c.phone.contains(q))
        .toList();
  }

  List<MilkCustomer> get _pending => (_customers ?? const <MilkCustomer>[])
      .where((c) => c.active && !_done.containsKey(c.customerId) && _q(c) > 0)
      .toList();

  /// [list] ko doodh diya. Credit limit wale alag poochhe jate hain; ek ka masla baqi ko nahi rokta.
  Future<void> _give(List<MilkCustomer> list, {bool override = false}) async {
    if (_busy || list.isEmpty) return;
    setState(() => _busy = true);
    final blocked = <MilkCustomer>[], errors = <String>[];
    var ok = 0;
    for (final c in list) {
      if (mounted && list.length > 1) setState(() => _progress = '${ok + blocked.length + errors.length + 1} / ${list.length}');
      try {
        await MilkRepository.instance.deliver(c, _day, _shift, _q(c), overrideCreditLimit: override);
        _qty.remove(c.customerId);
        ok++;
      } on SaleCreditLimitException {
        blocked.add(c);
      } catch (e) {
        errors.add('${c.name}: ${e is ArgumentError ? e.message : e}');
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = '';
    });
    await _load();
    if (!mounted) return;
    if (errors.isNotEmpty) {
      await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
              title: Text(Loc.t('Some entries were not saved', 'کچھ اندراج محفوظ نہیں ہوئے')),
              content: SingleChildScrollView(child: Text(errors.join('\n'))),
              actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))]));
    } else if (list.length > 1 && ok > 0) {
      fmToast(context, Loc.t('$ok homes saved', '$ok گھر محفوظ'));
    }
    if (blocked.isNotEmpty && mounted) {
      final yes = await fmConfirm(
          context,
          Loc.t('Credit limit crossed', 'ادھار کی حد پار'),
          '${blocked.map((c) => c.name).join(', ')}\n\n${Loc.t('Give milk anyway?', 'پھر بھی دودھ دیں؟')}',
          ok: Loc.t('Give', 'دے دیں'));
      if (yes) await _give(blocked, override: true);
    }
  }

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      await _load();
    } catch (e) {
      if (mounted) fmToast(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }

  Future<void> _undo(MilkCustomer c, MilkDelivery d) async {
    if (d.isGiven &&
        !await fmConfirm(context, Loc.t('Undo this entry?', 'اندراج واپس کریں؟'),
            Loc.t('${c.name}: the bill of ${fmRs(d.amount)} will be deleted.', '${c.name}: ${fmRs(d.amount)} کا بل حذف ہو جائے گا۔'), danger: true)) {
      return;
    }
    await _run(() => MilkRepository.instance.undoDelivery(d));
  }

  Future<void> _editQty(MilkCustomer c) async {
    final t = TextEditingController(text: _q(c) > 0 ? milkQty(_q(c)) : '');
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(c.name),
        content: TextField(
            controller: t,
            autofocus: true,
            keyboardType: fmNumKeyboard,
            inputFormatters: fmNumeric,
            decoration: fmDec(Loc.t('Milk this time only', 'صرف اس وقت کا دودھ'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, fmNum(t)), child: const Text('OK')),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => t.dispose());
    if (v != null && v > 0 && mounted) setState(() => _qty[c.customerId] = v);
  }

  Future<void> _form([MilkCustomer? c]) async {
    if (!Session.isAdminOrManager) {
      return fmToast(context, Loc.t('Only Admin / Manager', 'صرف ایڈمن / منیجر'));
    }
    final items = await milkItems();
    if (!mounted) return;
    if (items.isEmpty) {
      fmToast(context, Loc.t('First add milk in the menu', 'پہلے مینو میں دودھ شامل کریں'));
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MenuScreen()));
      return;
    }
    final ok = await fmSheet<bool>(context, (_) => _CustomerForm(items: items, old: c));
    if (ok == true) await _load();
  }

  Future<void> _reorder() async {
    final list = [...?_customers];
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _ReorderScreen(list: list)));
    if (ok == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final all = _customers;
    final pending = _pending;
    final given = _done.values.where((d) => d.isGiven);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: fmBar(Loc.t('Home Milk', 'گھر کا دودھ'), actions: [
        IconButton(
            tooltip: Loc.t('Add customer', 'گاہک شامل کریں'), onPressed: _form, icon: const Icon(Icons.person_add_alt_1_outlined)),
        PopupMenuButton<int>(
          onSelected: (v) => v == 0 ? setState(() => _showAll = !_showAll) : _reorder(),
          itemBuilder: (_) => [
            CheckedPopupMenuItem(value: 0, checked: _showAll, child: Text(Loc.t('Show all customers', 'سب گاہک دکھائیں'))),
            if (Session.isAdminOrManager) PopupMenuItem(value: 1, child: Text(Loc.t('Route order', 'راستے کی ترتیب'))),
          ],
        ),
      ]),
      bottomNavigationBar: pending.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _busy
                      ? null
                      : () async {
                          final total = pending.fold<double>(0, (a, c) => a + _q(c));
                          if (await fmConfirm(
                              context,
                              Loc.t('Milk given to all remaining?', 'باقی سب کو دودھ دے دیا؟'),
                              Loc.t('${pending.length} homes, ${milkQty(total)} in total. Mark naagha first for anyone who did not take milk.',
                                  '${pending.length} گھر، کل ${milkQty(total)}۔ جس نے نہیں لیا اس کا ناغہ پہلے لگائیں۔'))) {
                            await _give(pending);
                          }
                        },
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.done_all),
                  label: Text(_busy
                      ? _progress
                      : Loc.t('GIVEN TO ALL REMAINING (${pending.length})', 'باقی سب کو دیا (${pending.length})')),
                ),
              ),
            ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(12), children: [
              DayShiftBar(
                  day: _day,
                  shift: _shift,
                  onChanged: (d, s) {
                    if (_busy) return;
                    setState(() {
                      _day = d;
                      _shift = s;
                      _qty.clear();
                      _done = const {};
                    });
                    _load();
                  }),
              const SizedBox(height: 10),
              FigureRow([
                ('${given.length}', Loc.t('Given', 'دیا')),
                ('${pending.length}', Loc.t('Remaining', 'باقی')),
                (milkQty(given.fold<double>(0, (a, d) => a + d.qty)), Loc.t('Milk gone', 'دودھ گیا')),
                (fmRs(given.fold<double>(0, (a, d) => a + d.amount)), Loc.t('Amount', 'رقم')),
              ]),
              const SizedBox(height: 10),
              if (all.isEmpty)
                EmptyHint(
                    icon: Icons.home_outlined,
                    text: Loc.t('Add the homes that take milk daily. Each gets a khata and a month bill by itself.',
                        'روزانہ دودھ لینے والے گھر شامل کریں۔ ہر ایک کا کھاتہ اور مہینے کا بل خود بنے گا۔'),
                    action: Loc.t('ADD CUSTOMER', 'گاہک شامل کریں'),
                    onAction: _form)
              else ...[
                TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: fmDec(Loc.t('Search name or address', 'نام یا پتہ تلاش کریں'))
                        .copyWith(isDense: true, prefixIcon: const Icon(Icons.search))),
                const SizedBox(height: 10),
                for (final c in _shown) _card(p, c),
              ],
            ]),
    );
  }

  Widget _card(AppPalette p, MilkCustomer c) {
    final d = _done[c.customerId];
    final q = _q(c);
    final changed = _qty.containsKey(c.customerId);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: fmBox(p, border: d != null && d.isGiven ? p.flatTealFg.withValues(alpha: 0.6) : null),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MilkKhataScreen(customer: c)));
            await _load();
          },
          onLongPress: () => _form(c),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.active ? p.textDark : p.textMuted)),
                  Text([if (!c.active) Loc.t('Stopped', 'بند'), if (c.address.isNotEmpty) c.address].join(' • '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                ]),
              ),
              if (d == null) ...[
                TextButton(
                  onPressed: _busy ? null : () => _editQty(c),
                  child: Text(q > 0 ? milkQty(q) : '–',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: changed ? p.orange : p.textDark)),
                ),
                OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 9)),
                    onPressed: _busy ? null : () => _run(() => MilkRepository.instance.markNaagha(c.customerId, _day, _shift)),
                    child: Text(Loc.t('Naagha', 'ناغہ'))),
                const SizedBox(width: 6),
                FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 14)),
                    onPressed: _busy || q <= 0 ? null : () => _give([c]),
                    child: Text(Loc.t('Given', 'دیا'))),
              ] else ...[
                Icon(d.isGiven ? Icons.check_circle : Icons.do_not_disturb_on_outlined,
                    size: 20, color: d.isGiven ? p.flatTealFg : p.textMuted),
                const SizedBox(width: 6),
                Text(d.isGiven ? '${milkQty(d.qty)}  •  ${fmRs(d.amount)}' : Loc.t('Naagha', 'ناغہ'),
                    style: TextStyle(fontWeight: FontWeight.w800, color: d.isGiven ? p.textDark : p.textMuted)),
                if (!d.isGiven || Session.isAdmin)
                  IconButton(
                      tooltip: Loc.t('Undo', 'واپس'), onPressed: _busy ? null : () => _undo(c, d), icon: const Icon(Icons.undo, size: 20))
                else
                  const SizedBox(width: 8),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _ReorderScreen extends StatefulWidget {
  const _ReorderScreen({required this.list});
  final List<MilkCustomer> list;
  @override
  State<_ReorderScreen> createState() => _ReorderScreenState();
}

class _ReorderScreenState extends State<_ReorderScreen> {
  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: fmBar(Loc.t('Route order', 'راستے کی ترتیب'), actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () async {
            await MilkRepository.instance.reorderCustomers([for (final c in widget.list) c.customerId]);
            if (context.mounted) Navigator.pop(context, true);
          },
          child: Text(Loc.t('SAVE', 'محفوظ کریں')),
        ),
      ]),
      body: ReorderableListView(
        onReorderItem: (a, b) => setState(() => widget.list.insert(b, widget.list.removeAt(a))),
        children: [
          for (final (i, c) in widget.list.indexed)
            ListTile(
              key: ValueKey(c.customerId),
              leading: Text('${i + 1}', style: TextStyle(color: p.textMuted)),
              title: Text(c.name, style: TextStyle(color: p.textDark, fontWeight: FontWeight.w700)),
              subtitle: c.address.isEmpty ? null : Text(c.address),
            ),
        ],
      ),
    );
  }
}

class _CustomerForm extends StatefulWidget {
  const _CustomerForm({required this.items, this.old});
  final List<MenuEntry> items;
  final MilkCustomer? old;
  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  late final o = widget.old;
  late final _name = TextEditingController(text: o?.name);
  late final _phone = TextEditingController(text: o?.phone);
  late final _address = TextEditingController(text: o?.address);
  late final _am = TextEditingController(text: _v(o?.morningQty));
  late final _pm = TextEditingController(text: _v(o?.eveningQty));
  late final _rate = TextEditingController(text: _v(o?.rate));
  final _opening = TextEditingController();
  late String _code = widget.items.any((e) => e.product.barcode == o?.barcode) ? o!.barcode : widget.items.first.product.barcode;
  late bool _active = o?.active ?? true;
  String? _error;
  bool _busy = false;

  static String _v(double? d) => d == null || d <= 0 ? '' : milkQty(d);

  @override
  void dispose() {
    for (final c in [_name, _phone, _address, _am, _pm, _rate, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await MilkRepository.instance.saveCustomer(
          customerId: o?.customerId,
          name: _name.text,
          phone: _phone.text,
          barcode: _code,
          morningQty: fmNum(_am),
          eveningQty: fmNum(_pm),
          rate: fmNum(_rate),
          address: _address.text,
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
    final item = widget.items.firstWhere((e) => e.product.barcode == _code).product;
    Widget num(TextEditingController c, String l, {String? hint}) =>
        TextField(controller: c, keyboardType: fmNumKeyboard, inputFormatters: fmNumeric, decoration: fmDec(l, hint: hint));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(o == null ? Loc.t('New home customer', 'نیا گاہک') : o!.name,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: p.textDark)),
      const SizedBox(height: 14),
      if (o == null) ...[
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: fmDec(Loc.t('Name *', 'نام *'))),
        const SizedBox(height: 10),
        TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: fmDec(Loc.t('WhatsApp number', 'واٹس ایپ نمبر'))),
        const SizedBox(height: 10),
      ],
      TextField(controller: _address, decoration: fmDec(Loc.t('Street / house', 'گلی / مکان'))),
      const SizedBox(height: 10),
      DropdownButtonFormField<String>(
        initialValue: _code,
        isExpanded: true,
        decoration: fmDec(Loc.t('Which milk', 'کون سا دودھ')),
        items: [
          for (final e in widget.items)
            DropdownMenuItem(value: e.product.barcode, child: Text('${e.product.name}  (${fmRs(e.product.salePrice)} / ${e.product.unit})'))
        ],
        onChanged: (v) => setState(() => _code = v!),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: num(_am, '${Loc.t('Morning', 'صبح')} (${item.unit})')),
        const SizedBox(width: 10),
        Expanded(child: num(_pm, '${Loc.t('Evening', 'شام')} (${item.unit})')),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: num(_rate, Loc.t('Own rate', 'اپنا ریٹ'), hint: Loc.t('blank = ${fmRs(item.salePrice)}', 'خالی = ${fmRs(item.salePrice)}'))),
        if (o == null) ...[
          const SizedBox(width: 10),
          Expanded(child: num(_opening, Loc.t('Old balance (new khata)', 'پرانا بقایا (نیا کھاتہ)'))),
        ],
      ]),
      if (o != null)
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _active,
            onChanged: (v) => setState(() => _active = v),
            title: Text(Loc.t('Takes milk daily', 'روزانہ دودھ لیتا ہے')),
            subtitle: Text(Loc.t('Off = hidden from the route, khata stays', 'بند = فہرست سے غائب، کھاتہ رہے گا'))),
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
