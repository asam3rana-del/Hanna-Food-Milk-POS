import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/milk_repository.dart';
import '../db/payment_repository.dart';
import '../services/permissions.dart';
import '../services/payment_info.dart';
import '../services/printer_service.dart';
import '../services/session.dart';
import '../services/whatsapp_sender.dart';
import '../theme/theme_manager.dart';
import '../utils/loc.dart';
import '../utils/receipt_lines.dart';
import '../widgets/fm_ui.dart';
import 'party_transaction_screen.dart';

/// Mahine (ya chuni hui tareekhon) ka doodh: din ba din subah / shaam, raqam, payment aur kul baqaya.
/// Ghar ka gahak ([customer]) ya gawala ([supplier]) — dono ka ek hi parda.
class MilkKhataScreen extends StatefulWidget {
  const MilkKhataScreen({super.key, this.customer, this.supplier}) : assert((customer == null) != (supplier == null));
  final MilkCustomer? customer;
  final MilkSupplier? supplier;
  @override
  State<MilkKhataScreen> createState() => _MilkKhataScreenState();
}

class _MilkKhataScreenState extends State<MilkKhataScreen> {
  late DateTime _from = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _to = DateTime(DateTime.now().year, DateTime.now().month + 1, 0);
  MilkStatement? _s;
  bool _busy = false;

  bool get _isCustomer => widget.customer != null;
  int get _id => widget.customer?.customerId ?? widget.supplier!.supplierId;
  String get _name => widget.customer?.name ?? widget.supplier!.name;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final from = _from, to = _to;
    try {
      final s = _isCustomer
          ? await MilkRepository.instance.customerStatement(widget.customer!, from, to)
          : await MilkRepository.instance.supplierStatement(widget.supplier!, from, to);
      if (mounted && from == _from && to == _to) setState(() => _s = s);
    } catch (e) {
      if (mounted) fmToast(context, '$e');
    }
  }

  void _month(int d) {
    setState(() {
      _from = DateTime(_from.year, _from.month + d);
      _to = DateTime(_from.year, _from.month + 1, 0);
      _s = null;
    });
    _load();
  }

  Future<void> _range() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 2),
        lastDate: DateTime(now.year, now.month + 1, 0),
        initialDateRange: DateTimeRange(start: _from, end: _to));
    if (r == null || !mounted) return;
    setState(() {
      _from = r.start;
      _to = r.end;
      _s = null;
    });
    await _load();
  }

  Future<void> _whatsapp(MilkStatement s) async {
    final h = await loadShopHeader();
    var text = milkStatementText(s, shopName: h.name, shopPhone: h.phone, supplier: !_isCustomer);
    if (_isCustomer && s.balance > 0) {
      final pay = PaymentInfo.block(await PaymentInfo.load());
      if (pay.isNotEmpty) text = '$text\n\n$pay';
    }
    if (mounted) await sendOnWhatsApp(context, phone: s.phone, text: text);
  }

  Future<void> _print(MilkStatement s) async {
    setState(() => _busy = true);
    final h = await loadShopHeader();
    final f = DateFormat('dd/MM/yyyy');
    final err = await PrinterService.instance.printLines([
      RlCenter(h.name.isEmpty ? 'Hanna Food Milk' : h.name, bold: true),
      if (h.phone.isNotEmpty) RlCenter(h.phone),
      RlCenter(_isCustomer ? 'DOODH KA BILL' : 'DOODH KI KHAREED', bold: true),
      const RlDivider(),
      RlLeft('Naam: ${s.name}'),
      RlLeft('${f.format(s.from)} - ${f.format(s.to)}'),
      const RlDivider(),
      const RlItemRow('DIN', 'SUBAH', 'SHAAM', 'RAQAM', header: true),
      for (final l in s.lines)
        RlItemRow(l.day.substring(8), _cell(l.am, l.amNaagha), _cell(l.pm, l.pmNaagha), '${l.amount.round()}'),
      const RlDivider(),
      RlTwoCol('Kul doodh', '${milkQty(s.qty)} ${s.unit}'),
      RlTwoCol('Doodh ki raqam', '${s.amount.round()}', bold: true),
      if (s.paid > 0) RlTwoCol(_isCustomer ? 'Wusool' : 'Ada ki', '${s.paid.round()}'),
      RlTwoCol(s.balance < 0 ? 'ADVANCE' : 'KUL BAQAYA', '${s.balance.abs().round()}', bold: true),
      const RlDivider(),
      const RlCenter('Shukriya!'),
    ]);
    if (!mounted) return;
    setState(() => _busy = false);
    fmToast(context, err ?? Loc.t('Printed', 'پرنٹ ہو گیا'));
  }

  static String _cell(double q, bool naagha) => q > 0 ? milkQty(q) : (naagha ? 'x' : '-');

  Future<void> _pay(MilkStatement s) async {
    final amount = TextEditingController(text: s.balance > 0 ? '${s.balance.round()}' : '');
    var method = 'cash';
    final v = await fmSheet<double>(
      context,
      (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${_isCustomer ? Loc.t('Receive from', 'رقم وصول') : Loc.t('Pay to', 'رقم ادا')}: $_name',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: ThemeManager.palette.textDark)),
          const SizedBox(height: 14),
          TextField(
              controller: amount,
              autofocus: true,
              keyboardType: fmNumKeyboard,
              inputFormatters: fmNumeric,
              decoration: fmDec(Loc.t('Amount (Rs)', 'رقم (روپے)'), helper: '${Loc.t('Balance', 'بقایا')}: ${fmRs(s.balance)}')),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'cash', label: Text(Loc.t('Cash', 'نقد'))),
              ButtonSegment(value: 'bank', label: Text(Loc.t('Bank / Online', 'بینک / آن لائن'))),
            ],
            selected: {method},
            onSelectionChanged: (x) => setS(() => method = x.first),
          ),
          const SizedBox(height: 16),
          FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: () => Navigator.pop(ctx, fmNum(amount)),
              child: Text(Loc.t('SAVE', 'محفوظ کریں'))),
        ]),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => amount.dispose());
    if (v == null || !mounted) return;
    if (v <= 0) return fmToast(context, Loc.t('Enter the amount', 'رقم لکھیں'));
    try {
      await PaymentRepository.instance.save(
          isCustomer: _isCustomer, partyId: _id, partyName: _name, amount: v, method: method, note: 'Doodh',
          dateMillis: DateTime.now().millisecondsSinceEpoch);
      if (mounted) fmToast(context, Loc.t('Payment saved', 'رقم محفوظ ہو گئی'));
      await _load();
    } catch (e) {
      if (mounted) fmToast(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ThemeManager.palette;
    final s = _s;
    final wholeMonth = _from.day == 1 && _to == DateTime(_from.year, _from.month + 1, 0);
    final label = wholeMonth
        ? DateFormat('MMMM yyyy').format(_from)
        : '${DateFormat('d MMM').format(_from)} – ${DateFormat('d MMM').format(_to)}';
    final mayPay = _isCustomer || Session.isAdminOrManager;
    final head = TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.textMuted);
    Widget line(String a, String b, String c, String d, {TextStyle? st}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            SizedBox(width: 62, child: Text(a, style: st)),
            Expanded(child: Text(b, textAlign: TextAlign.center, style: st)),
            Expanded(child: Text(c, textAlign: TextAlign.center, style: st)),
            SizedBox(width: 84, child: Text(d, textAlign: TextAlign.end, style: st)),
          ]),
        );
    final body = TextStyle(fontSize: 14, color: p.textDark, fontWeight: FontWeight.w600);
    return Scaffold(
      backgroundColor: p.bg,
      appBar: fmBar(_name, actions: [
        IconButton(
          tooltip: Loc.t('Full khata', 'پورا کھاتہ'),
          icon: const Icon(Icons.menu_book_outlined),
          onPressed: !mayPay
              ? null
              : () async {
                  await Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => PartyTransactionScreen(partyId: _id, partyName: _name, isCustomer: _isCustomer)));
                  await _load();
                },
        ),
      ]),
      bottomNavigationBar: s == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                child: Row(children: [
                  IconButton.outlined(
                      tooltip: 'WhatsApp', onPressed: () => _whatsapp(s), icon: const Icon(Icons.send_outlined)),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                      tooltip: Loc.t('Print', 'پرنٹ'), onPressed: _busy ? null : () => _print(s), icon: const Icon(Icons.print_outlined)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      onPressed: mayPay ? () => _pay(s) : null,
                      child: Text(_isCustomer ? Loc.t('RECEIVE MONEY', 'رقم وصول کریں') : Loc.t('PAY MONEY', 'رقم ادا کریں')),
                    ),
                  ),
                ]),
              ),
            ),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Container(
          decoration: fmBox(p),
          child: Row(children: [
            IconButton(tooltip: Loc.t('Previous month', 'پچھلا مہینہ'), onPressed: () => _month(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(
                child: TextButton.icon(
                    onPressed: _range,
                    icon: const Icon(Icons.date_range, size: 18),
                    label: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)))),
            IconButton(tooltip: Loc.t('Next month', 'اگلا مہینہ'), onPressed: () => _month(1), icon: const Icon(Icons.chevron_right)),
          ]),
        ),
        const SizedBox(height: 12),
        if (s == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else ...[
          FigureRow([
            ('${milkQty(s.qty)} ${s.unit}', Loc.t('Milk', 'دودھ')),
            (fmRs(s.amount), Loc.t('Milk amount', 'دودھ کی رقم')),
            (fmRs(s.paid), _isCustomer ? Loc.t('Received', 'وصول') : Loc.t('Paid', 'ادا')),
          ]),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: fmBox(p, border: p.teal),
            child: Row(children: [
              Expanded(
                child: Text(
                    s.balance < -0.5
                        ? Loc.t('Advance (till today)', 'ایڈوانس (آج تک)')
                        : _isCustomer
                            ? Loc.t('Total due (till today, full khata)', 'کل بقایا (آج تک، پورا کھاتہ)')
                            : Loc.t('You have to pay (till today)', 'آپ نے دینے ہیں (آج تک)'),
                    style: TextStyle(color: p.textMuted)),
              ),
              Text(fmRs(s.balance.abs()), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: p.textDark)),
            ]),
          ),
          const SizedBox(height: 12),
          if (s.lines.isEmpty)
            EmptyHint(icon: Icons.water_drop_outlined, text: Loc.t('No milk in these days', 'ان دنوں میں کوئی دودھ نہیں'))
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: fmBox(p),
              child: Column(children: [
                line(Loc.t('Date', 'تاریخ'), Loc.t('Morning', 'صبح'), Loc.t('Evening', 'شام'), 'Rs', st: head),
                Divider(height: 4, color: p.border),
                for (final l in s.lines)
                  line(DateFormat('d MMM').format(DateTime.parse(l.day)), _shown(l.am, l.amNaagha), _shown(l.pm, l.pmNaagha),
                      NumberFormat('#,##0').format(l.amount.round()),
                      st: body),
              ]),
            ),
        ],
      ]),
    );
  }

  String _shown(double q, bool n) => q > 0 ? milkQty(q) : (n ? Loc.t('naagha', 'ناغہ') : '–');
}

/// Gawala ki screens kaun khol sakta hai (Manage Users > Access se cashier ko bhi di ja sakti hai).
bool get mayCollectMilk => Permissions.can('milk_collection');
