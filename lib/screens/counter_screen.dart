import 'package:flutter/material.dart';

import '../db/customer_repository.dart';
import '../db/menu_repository.dart';
import '../db/sale_repository.dart';
import '../db/user_repository.dart';
import '../models/product.dart';
import '../services/printer_service.dart';
import '../theme/theme_manager.dart';
import '../utils/bill_doc.dart';
import '../utils/loc.dart';
import '../utils/sale_cart.dart' show qtyFromAmount;
import '../widgets/autocomplete_options.dart';
import '../widgets/fm_ui.dart';
import 'bill_preview_screen.dart';
import 'menu_screen.dart';

/// Counter: button dabao, bill banao. Plate wale item seedha cart mein; tol wale (doodh, dahi) pao / kilo / rupay
/// poochte hain. Food aur milk ek hi bill mein aa sakte hain. Bill aam sale hai ([SaleRepository.saveSale]).
class CounterScreen extends StatefulWidget {
  const CounterScreen({super.key});
  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen> {
  static const autoPrintKey = 'counter_auto_print';

  List<MenuEntry>? _items;
  List<SaleLine> _cart = const [];
  String _section = ''; // '' = sab
  String _query = '';
  bool _busy = false;
  bool _autoPrint = false;

  double get _total => _cart.fold(0.0, (a, l) => a + l.amount);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final a = await MenuRepository.instance.all();
      final ap = await UserRepository.instance.getSetting(autoPrintKey) == '1';
      if (!mounted) return;
      setState(() {
        _items = a
            .where((e) => (e.section == MenuSection.food && ShopMode.food) || (e.section == MenuSection.milk && ShopMode.milk))
            .toList();
        _autoPrint = ap;
      });
    } catch (e) {
      if (mounted) fmToast(context, '$e');
    }
  }

  // ------------------------------------------------------------------ cart

  Future<void> _tap(MenuEntry e, {bool half = false}) async {
    final x = e.product;
    if (e.byWeight) {
      final l = await fmSheet<SaleLine>(context, (_) => _WeightSheet(product: x));
      if (l != null && mounted) setState(() => _cart = addToCart(_cart, l, x));
      return;
    }
    var price = half ? e.halfPrice : x.salePrice;
    if (price <= 0) {
      final v = await _ask(x.name, Loc.t('Rate', 'ریٹ'));
      if (v == null || v <= 0 || !mounted) return;
      price = v;
    }
    setState(() => _cart = addToCart(_cart, counterLine(x, qty: 1, unit: half ? kHalfUnit : x.unit, unitPrice: price), x));
  }

  Future<double?> _ask(String title, String label, [double? initial]) async {
    final c = TextEditingController(text: initial == null ? '' : milkQtyText(initial));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: fmNumKeyboard,
          inputFormatters: fmNumeric,
          decoration: fmDec(label),
          onSubmitted: (_) => Navigator.pop(ctx, fmNum(c)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(Loc.t('Cancel', 'منسوخ'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, fmNum(c)), child: const Text('OK')),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
    return v;
  }

  Product? _productOf(SaleLine l) {
    for (final e in _items ?? const <MenuEntry>[]) {
      if (e.product.barcode == l.barcode) return e.product;
    }
    return null;
  }

  void _setQty(int i, double qty) {
    final l = _cart[i];
    final p = _productOf(l);
    setState(() {
      if (qty <= 0 || p == null) {
        _cart = [..._cart]..removeAt(i);
      } else {
        _cart = [..._cart]..[i] = counterLine(p, qty: qty, unit: l.unit, unitPrice: l.unitPrice);
      }
    });
  }

  // ------------------------------------------------------------------ save

  Future<void> _save({String customer = '', double discount = 0, double? paid, String method = 'Cash', bool override = false}) async {
    if (_cart.isEmpty || _busy) return;
    setState(() => _busy = true);
    final lines = _cart;
    final subtotal = _total;
    final total = (subtotal - discount).clamp(0.0, subtotal).roundToDouble();
    final pay = (paid ?? total).clamp(0.0, total).toDouble();
    final now = DateTime.now();
    try {
      final invoice = await SaleRepository.instance.saveSale(
        lines: lines,
        customerName: customer,
        discountInput: discount,
        paidInput: pay,
        saleType: 'retail',
        saleDateMillis: now.millisecondsSinceEpoch,
        paymentMethod: method,
        overrideCreditLimit: override,
      );
      if (!mounted) return;
      setState(() {
        _cart = const [];
        _busy = false;
      });
      final doc = BillDoc(
        isPurchase: false,
        ref: invoice,
        date: now,
        partyName: customer.trim(),
        items: [for (final l in lines) BillItem(name: l.itemName, qty: l.qty, unit: l.unit, rate: l.unitPrice, amount: l.amount)],
        subtotal: subtotal,
        discount: discount,
        total: total,
        paid: pay,
        paymentMethod: method,
      );
      fmToast(context, Loc.t('Bill saved: ${fmRs(total)}', 'بل محفوظ: ${fmRs(total)}'),
          action: SnackBarAction(
              label: Loc.t('PRINT', 'پرنٹ'),
              onPressed: () {
                if (mounted) BillPreviewScreen.open(context, doc, justSaved: true);
              }));
      if (_autoPrint) await _print(doc);
      await _load(); // stock taaza
    } on SaleCreditLimitException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (await fmConfirm(context, Loc.t('Credit limit', 'ادھار کی حد'), '$e', ok: Loc.t('Save anyway', 'پھر بھی محفوظ کریں'))) {
        await _save(customer: customer, discount: discount, paid: paid, method: method, override: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      fmToast(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }

  Future<void> _print(BillDoc d) async {
    final r = UserRepository.instance;
    final err = await PrinterService.instance.printBill(d.copyWith(
      shopName: await r.getSetting('shop_name') ?? '',
      shopOwner: await r.getSetting('shop_owner') ?? '',
      shopPhone: await r.getSetting('shop_phone') ?? '',
      receiptFooter: await r.getSetting('receipt_footer') ?? '',
    ));
    if (err != null && mounted) fmToast(context, err);
  }

  Future<void> _checkout() async {
    final r = await fmSheet<_Checkout>(context, (_) => _CheckoutSheet(total: _total));
    if (r != null) await _save(customer: r.customer, discount: r.discount, paid: r.paid, method: r.method);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final items = _items;
    final wide = MediaQuery.of(context).size.width >= 860;
    final both = ShopMode.food && ShopMode.milk;
    final q = _query.trim().toLowerCase();
    final shown = (items ?? const <MenuEntry>[])
        .where((e) => (_section.isEmpty || e.section == _section) && (q.isEmpty || e.product.matchesQuery(q)))
        .toList();
    final grid = items == null
        ? const Center(child: CircularProgressIndicator())
        : items.isEmpty
            ? SingleChildScrollView(
                child: EmptyHint(
                    icon: Icons.restaurant_menu,
                    text: Loc.t('Add the menu first.', 'پہلے مینو بنائیں۔'),
                    action: Loc.t('OPEN MENU', 'مینو کھولیں'),
                    onAction: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MenuScreen()));
                      await _load();
                    }))
            : Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        onChanged: (v) => setState(() => _query = v),
                        decoration: fmDec(Loc.t('Search item', 'آئٹم تلاش کریں')).copyWith(isDense: true, prefixIcon: const Icon(Icons.search)),
                      ),
                    ),
                  ]),
                ),
                if (both)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(value: '', label: Text(Loc.t('All', 'سب'))),
                          ButtonSegment(value: MenuSection.food, label: Text(Loc.t('Food', 'فوڈ'))),
                          ButtonSegment(value: MenuSection.milk, label: Text(Loc.t('Milk', 'دودھ'))),
                        ],
                        selected: {_section},
                        onSelectionChanged: (s) => setState(() => _section = s.first),
                      ),
                    ),
                  ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 210,
                        mainAxisExtent: 74 + 50 * MediaQuery.textScalerOf(context).scale(1),
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10),
                    itemCount: shown.length,
                    itemBuilder: (_, i) => _tile(p, shown[i]),
                  ),
                ),
              ]);
    return PopScope(
      canPop: _cart.isEmpty,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (await fmConfirm(context, Loc.t('Leave the bill?', 'بل چھوڑ دیں؟'),
                Loc.t('This bill is not saved yet.', 'یہ بل ابھی محفوظ نہیں ہوا۔'), danger: true) &&
            context.mounted) {
          setState(() => _cart = const []);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).pop();
          });
        }
      },
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: fmBar(Loc.t('Counter', 'کاؤنٹر'), actions: [
          IconButton(
            tooltip: _autoPrint ? Loc.t('Auto print: ON', 'خودکار پرنٹ: آن') : Loc.t('Auto print: OFF', 'خودکار پرنٹ: آف'),
            icon: Icon(_autoPrint ? Icons.print : Icons.print_disabled_outlined),
            onPressed: () async {
              final v = !_autoPrint;
              await UserRepository.instance.setSetting(autoPrintKey, v ? '1' : '0');
              if (!context.mounted) return;
              setState(() => _autoPrint = v);
              fmToast(context,
                  v ? Loc.t('Every bill will print by itself', 'ہر بل خود پرنٹ ہوگا') : Loc.t('Auto print off', 'خودکار پرنٹ بند'));
            },
          ),
        ]),
        body: wide
            ? Row(children: [
                Expanded(child: grid),
                Container(
                  width: 360,
                  decoration: BoxDecoration(color: p.cardWhite, border: Border(left: BorderSide(color: p.border))),
                  child: Column(children: [Expanded(child: _cartList(p)), _payBar(p, wide: true)]),
                ),
              ])
            : grid,
        bottomNavigationBar: wide || _cart.isEmpty ? null : _payBar(p, wide: false),
      ),
    );
  }

  Widget _tile(AppPalette p, MenuEntry e) {
    final x = e.product;
    final n = _cart.where((l) => l.barcode == x.barcode).fold<double>(0, (a, l) => a + l.qty);
    final milk = e.section == MenuSection.milk;
    return Material(
      color: n > 0 ? p.savedHighlightBg : p.cardWhite,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16), side: BorderSide(color: n > 0 ? p.teal : p.border, width: n > 0 ? 1.5 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _tap(e),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(x.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, height: 1.15, fontWeight: FontWeight.w800, color: p.textDark)),
              ),
              Icon(milk ? Icons.water_drop_outlined : Icons.rice_bowl_outlined,
                  size: 18, color: milk ? p.flatBlueFg : p.flatAmberFg),
            ]),
            const Spacer(),
            Row(children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    x.salePrice > 0 ? '${fmRs(x.salePrice)}${e.byWeight ? ' / ${x.unit}' : ''}' : Loc.t('Ask rate', 'ریٹ پوچھے گا'),
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900, color: p.teal),
                  ),
                ),
              ),
              if (e.hasHalf)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: () => _tap(e, half: true),
                  child: Text('½  ${e.halfPrice.round()}', style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _cartList(AppPalette p, {VoidCallback? changed}) {
    if (_cart.isEmpty) {
      return Center(
          child: Text(Loc.t('Tap an item to start a bill', 'بل شروع کرنے کے لیے آئٹم دبائیں'), style: TextStyle(color: p.textMuted)));
    }
    void set(int i, double q) {
      _setQty(i, q);
      changed?.call();
    }

    return ListView.separated(
      shrinkWrap: changed != null,
      padding: const EdgeInsets.all(12),
      itemCount: _cart.length,
      separatorBuilder: (_, __) => Divider(height: 14, color: p.border),
      itemBuilder: (_, i) {
        final l = _cart[i];
        final weight = _productOf(l)?.isFractionalUnit() ?? false;
        return Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${l.itemName}${l.unit == kHalfUnit ? ' (${Loc.t('half', 'آدھی')})' : ''}',
                  style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)),
              Text(fmRs(l.amount), style: TextStyle(color: p.textMuted, fontSize: 12.5)),
            ]),
          ),
          IconButton(
              tooltip: weight ? Loc.t('Remove', 'ہٹائیں') : Loc.t('Less', 'کم'),
              onPressed: () => set(i, weight ? 0 : l.qty - 1),
              icon: Icon(weight || l.qty <= 1 ? Icons.delete_outline : Icons.remove_circle_outline)),
          InkWell(
            onTap: () async {
              final v = await _ask(l.itemName, '${Loc.t('Quantity', 'مقدار')} (${l.unit})', l.qty);
              if (v == null || !mounted) return;
              final prod = _productOf(l);
              if (prod != null && !prod.isValidSmallestQty(v * prod.smallestPerUnitOf(l.unit))) {
                if (mounted) fmToast(context, Loc.t('Enter a whole number', 'پورا عدد لکھیں'));
                return;
              }
              set(i, v);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
              child: Text(weight ? '${_q(l.qty)} ${l.unit}' : _q(l.qty),
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5, color: p.textDark)),
            ),
          ),
          if (!weight)
            IconButton(tooltip: Loc.t('More', 'زیادہ'), onPressed: () => set(i, l.qty + 1), icon: const Icon(Icons.add_circle_outline)),
        ]);
      },
    );
  }

  static String _q(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');

  Widget _payBar(AppPalette p, {required bool wide}) => SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: BoxDecoration(color: p.cardWhite, border: Border(top: BorderSide(color: p.border))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            InkWell(
              onTap: wide
                  ? null
                  : () => fmSheet<void>(
                      context,
                      (_) => StatefulBuilder(
                          builder: (ctx, setS) => _cartList(p, changed: () => _cart.isEmpty ? Navigator.pop(ctx) : setS(() {})))),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Text(Loc.t('${_cart.length} items', '${_cart.length} آئٹم'), style: TextStyle(color: p.textMuted)),
                  if (!wide) Icon(Icons.expand_less, color: p.textMuted),
                  const Spacer(),
                  Text(fmRs(_total), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: p.textDark)),
                ]),
              ),
            ),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _busy || _cart.isEmpty ? null : _checkout,
                  child: FittedBox(child: Text(Loc.t('UDHAAR / OTHER', 'ادھار / دیگر'))),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: _busy || _cart.isEmpty ? null : _save,
                  child: Text(Loc.t('CASH', 'نقد'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                ),
              ),
            ]),
          ]),
        ),
      );
}

// ====================================================================== tol wala item

class _WeightSheet extends StatefulWidget {
  const _WeightSheet({required this.product});
  final Product product;
  @override
  State<_WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<_WeightSheet> {
  final _ctrl = TextEditingController();
  late final _rate = TextEditingController(text: widget.product.salePrice > 0 ? milkQtyText(widget.product.salePrice) : '');
  bool _rupees = false;

  @override
  void dispose() {
    _ctrl.dispose();
    _rate.dispose();
    super.dispose();
  }

  void _add(double v, {required bool rupees}) {
    final rate = fmNum(_rate);
    if (rate <= 0) return fmToast(context, Loc.t('Enter the rate', 'ریٹ لکھیں'));
    final qty = rupees ? qtyFromAmount(v, rate) : v;
    if (qty == null || qty <= 0) return fmToast(context, Loc.t('Enter quantity or amount', 'مقدار یا رقم لکھیں'));
    Navigator.pop(context, counterLine(widget.product, qty: qty, unit: widget.product.unit, unitPrice: rate, amount: rupees ? v : null));
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final u = widget.product.unit;
    final kg = u.toLowerCase() == 'kg';
    final quick = <(String, double)>[
      (kg ? Loc.t('1 Pao', '1 پاؤ') : '¼ $u', 0.25),
      ('½ $u', 0.5),
      ('1 $u', 1),
      ('1½ $u', 1.5),
      ('2 $u', 2),
      ('5 $u', 5),
    ];
    Widget chip(String t, VoidCallback f) => OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: const Size(86, 46)),
        onPressed: f,
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)));
    final v = fmNum(_ctrl), rate = fmNum(_rate);
    final hint = v <= 0 || rate <= 0
        ? ' '
        : _rupees
            ? '= ${_CounterScreenState._q(qtyFromAmount(v, rate) ?? 0)} $u'
            : '= ${fmRs(v * rate)}';
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(widget.product.name, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: p.textDark))),
        SizedBox(
          width: 116,
          child: TextField(
              controller: _rate,
              keyboardType: fmNumKeyboard,
              inputFormatters: fmNumeric,
              onChanged: (_) => setState(() {}),
              decoration: fmDec('Rs / $u').copyWith(isDense: true)),
        ),
      ]),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final q in quick) chip(q.$1, () => _add(q.$2, rupees: false))]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in const [50.0, 100.0, 200.0, 500.0]) chip('Rs ${r.round()}', () => _add(r, rupees: true)),
      ]),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _ctrl,
            keyboardType: fmNumKeyboard,
            inputFormatters: fmNumeric,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _add(fmNum(_ctrl), rupees: _rupees),
            decoration: fmDec(_rupees ? Loc.t('Amount (Rs)', 'رقم (روپے)') : '${Loc.t('Quantity', 'مقدار')} ($u)', helper: hint),
          ),
        ),
        const SizedBox(width: 10),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [ButtonSegment(value: false, label: Text(u)), const ButtonSegment(value: true, label: Text('Rs'))],
          selected: {_rupees},
          onSelectionChanged: (s) => setState(() => _rupees = s.first),
        ),
      ]),
      const SizedBox(height: 10),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        onPressed: () => _add(fmNum(_ctrl), rupees: _rupees),
        child: Text(Loc.t('ADD TO BILL', 'بل میں ڈالیں')),
      ),
    ]);
  }
}

// ====================================================================== udhaar / discount / bank

class _Checkout {
  final String customer;
  final double discount;
  final double paid;
  final String method;
  const _Checkout(this.customer, this.discount, this.paid, this.method);
}

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({required this.total});
  final double total;
  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  final _customer = TextEditingController();
  final _focus = FocusNode();
  final _discount = TextEditingController();
  final _got = TextEditingController();
  List<String> _names = const [];
  String _mode = 'udhaar'; // udhaar | cash | bank
  String? _error;

  @override
  void initState() {
    super.initState();
    CustomerRepository.instance.listAll().then((l) {
      if (mounted) setState(() => _names = [for (final c in l) c.name]);
    });
  }

  @override
  void dispose() {
    for (final c in [_customer, _discount, _got]) {
      c.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  double get _net => (widget.total - fmNum(_discount)).clamp(0.0, widget.total).roundToDouble();

  void _done() {
    final credit = _mode == 'udhaar';
    if (credit && _customer.text.trim().isEmpty) {
      return setState(() => _error = Loc.t('Write the customer name for udhaar', 'ادھار کے لیے گاہک کا نام لکھیں'));
    }
    final got = fmNum(_got);
    if (!credit && _got.text.trim().isNotEmpty && got < _net) {
      return setState(() => _error = Loc.t('Money received is less than the bill. For part payment choose Udhaar.',
          'وصول رقم بل سے کم ہے۔ کچھ ادھار ہو تو ادھار چنیں۔'));
    }
    Navigator.pop(context,
        _Checkout(_customer.text.trim(), fmNum(_discount), credit ? got.clamp(0.0, _net).toDouble() : _net, _mode == 'bank' ? 'Bank' : 'Cash'));
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final credit = _mode == 'udhaar';
    final diff = fmNum(_got) - _net;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(fmRs(_net), textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: p.textDark)),
      const SizedBox(height: 12),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: 'udhaar', label: Text(Loc.t('Udhaar', 'ادھار'))),
          ButtonSegment(value: 'cash', label: Text(Loc.t('Cash', 'نقد'))),
          ButtonSegment(value: 'bank', label: Text(Loc.t('Bank / Online', 'بینک / آن لائن'))),
        ],
        selected: {_mode},
        onSelectionChanged: (s) => setState(() {
          _mode = s.first;
          _error = null;
        }),
      ),
      const SizedBox(height: 14),
      RawAutocomplete<String>(
        textEditingController: _customer,
        focusNode: _focus,
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          return q.isEmpty ? const Iterable<String>.empty() : _names.where((n) => n.toLowerCase().contains(q)).take(30);
        },
        fieldViewBuilder: (_, c, f, __) => TextField(
            controller: c,
            focusNode: f,
            textCapitalization: TextCapitalization.words,
            decoration: fmDec(credit ? Loc.t('Customer name *', 'گاہک کا نام *') : Loc.t('Customer name (optional)', 'گاہک کا نام (اختیاری)'),
                helper: credit ? Loc.t('A new name opens a new khata', 'نیا نام لکھیں تو نیا کھاتہ بنے گا') : null)),
        optionsViewBuilder: (c, sel, opts) => autocompleteOptionsView<String>(c, sel, opts, (o) => o),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: TextField(
              controller: _discount,
              keyboardType: fmNumKeyboard,
              inputFormatters: fmNumeric,
              onChanged: (_) => setState(() {}),
              decoration: fmDec(Loc.t('Discount (Rs)', 'رعایت (روپے)'))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
              controller: _got,
              keyboardType: fmNumKeyboard,
              inputFormatters: fmNumeric,
              onChanged: (_) => setState(() {}),
              decoration: fmDec(credit ? Loc.t('Paid now (Rs)', 'ابھی دیے (روپے)') : Loc.t('Money received', 'وصول رقم'))),
        ),
      ]),
      if (_got.text.trim().isNotEmpty && (credit ? diff < 0 : diff > 0))
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(credit ? Loc.t('Udhaar: ${fmRs(-diff)}', 'ادھار: ${fmRs(-diff)}') : Loc.t('Give back: ${fmRs(diff)}', 'واپس دیں: ${fmRs(diff)}'),
              textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: p.teal)),
        ),
      if (_error != null)
        Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: p.red, fontWeight: FontWeight.w700))),
      const SizedBox(height: 16),
      FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: _done,
          child: Text(Loc.t('SAVE BILL', 'بل محفوظ کریں'))),
    ]);
  }
}
