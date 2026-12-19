/// Doodh ka hisaab: waqt (subah / shaam), gawala ka rate, ghar ka mahana khata. Sab PURE (DB / UI nahi).
library;

class MilkShift {
  MilkShift._();
  static const am = 'am'; // subah
  static const pm = 'pm'; // shaam
  static const all = <String>[am, pm];

  /// Dopahar 12 se pehle subah, baad mein shaam.
  static String now([DateTime? t]) => (t ?? DateTime.now()).hour < 12 ? am : pm;
}

/// `2026-12-19` — doodh ki tables mein din isi shakal mein.
String milkDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Entry ki tareekh: aaj = abhi; purana din = us din subah 8 / shaam 6 (Day Book sahi din par rahe).
DateTime milkEntryTime(DateTime day, String shift, [DateTime? nowArg]) {
  final now = nowArg ?? DateTime.now();
  if (milkDay(day) == milkDay(now)) return now;
  return DateTime(day.year, day.month, day.day, shift == MilkShift.am ? 8 : 18);
}

/// Gawala ko paisa kis hisaab se.
class MilkRateMode {
  MilkRateMode._();

  /// Seedha: miqdaar x rate.
  static const flat = 'flat';

  /// Fat par: miqdaar x rate x fat / base fat (base aam taur par bhains 6.0, gaye 3.5).
  static const fat = 'fat';

  /// Total Solids: miqdaar x rate x (fat + SNF) / base TS (aam taur par 13).
  static const ts = 'ts';

  static const all = <String>[flat, fat, ts];
  static double defaultBase(String mode) => mode == fat ? 6.0 : (mode == ts ? 13.0 : 0);
}

/// SNF % = LR / 4 + 0.22 x Fat + 0.72 (Richmond formula; LR = theek kiya hua lactometer).
double milkSnf(double lr, double fat) => lr / 4 + 0.22 * fat + 0.72;

/// Is doodh ka asal rate (fi kilo / liter), 2 decimal. Ghalat / adhuri values par 0.
double milkEffectiveRate({required String mode, required double rate, required double base, double fat = 0, double lr = 0}) {
  if (!rate.isFinite || rate <= 0) return 0;
  double r;
  switch (mode) {
    case MilkRateMode.fat:
      if (fat <= 0 || base <= 0) return 0;
      r = rate * fat / base;
    case MilkRateMode.ts:
      if (fat <= 0 || lr <= 0 || base <= 0) return 0;
      r = rate * (fat + milkSnf(lr, fat)) / base;
    default:
      r = rate;
  }
  return r.isFinite ? (r * 100).roundToDouble() / 100 : 0;
}

/// Entry ki galti (null = theek). Fat 1-12 aur LR 15-40 se bahar = likhne ki ghalti.
String? validateCollection({required String mode, required double? qty, required double rate, double fat = 0, double lr = 0}) {
  if (qty == null || !qty.isFinite || qty <= 0) return 'Doodh ki miqdaar likhen';
  if (rate <= 0) return 'Gawala ka rate likhen';
  if (mode != MilkRateMode.flat && (fat < 1 || fat > 12)) return 'Fat 1 se 12 ke darmiyan likhen';
  if (mode == MilkRateMode.ts && (lr < 15 || lr > 40)) return 'LR 15 se 40 ke darmiyan likhen';
  return null;
}

/// Ghar wala gahak + us ka muqarar doodh.
class MilkCustomer {
  final int customerId;
  final String name;
  final String phone;
  final String barcode;
  final double morningQty;
  final double eveningQty;

  /// 0 = item ka apna sale rate.
  final double rate;
  final String address;
  final int sortNo;
  final bool active;
  const MilkCustomer({
    required this.customerId,
    required this.name,
    this.phone = '',
    required this.barcode,
    this.morningQty = 0,
    this.eveningQty = 0,
    this.rate = 0,
    this.address = '',
    this.sortNo = 0,
    this.active = true,
  });

  double qtyFor(String shift) => shift == MilkShift.am ? morningQty : eveningQty;

  factory MilkCustomer.fromMap(Map<String, Object?> m) => MilkCustomer(
        customerId: (m['customerId'] as num).toInt(),
        name: (m['name'] as String?) ?? '',
        phone: (m['phone'] as String?) ?? '',
        barcode: (m['barcode'] as String?) ?? '',
        morningQty: (m['morningQty'] as num?)?.toDouble() ?? 0,
        eveningQty: (m['eveningQty'] as num?)?.toDouble() ?? 0,
        rate: (m['rate'] as num?)?.toDouble() ?? 0,
        address: (m['address'] as String?) ?? '',
        sortNo: (m['sortNo'] as num?)?.toInt() ?? 0,
        active: ((m['active'] as num?) ?? 1) != 0,
      );
}

class MilkDelivery {
  static const given = 'given';
  static const naagha = 'naagha';

  final int customerId;
  final String day;
  final String shift;
  final String status;
  final double qty;
  final double rate;
  final double amount;
  final String invoice;
  const MilkDelivery({
    required this.customerId,
    required this.day,
    required this.shift,
    required this.status,
    this.qty = 0,
    this.rate = 0,
    this.amount = 0,
    this.invoice = '',
  });
  bool get isGiven => status == given;
}

class MilkSupplier {
  final int supplierId;
  final String name;
  final String phone;
  final String barcode;
  final String mode;
  final double rate;
  final double base;
  final bool active;
  const MilkSupplier({
    required this.supplierId,
    required this.name,
    this.phone = '',
    required this.barcode,
    this.mode = MilkRateMode.flat,
    this.rate = 0,
    this.base = 0,
    this.active = true,
  });

  factory MilkSupplier.fromMap(Map<String, Object?> m) => MilkSupplier(
        supplierId: (m['supplierId'] as num).toInt(),
        name: (m['name'] as String?) ?? '',
        phone: (m['phone'] as String?) ?? '',
        barcode: (m['barcode'] as String?) ?? '',
        mode: (m['mode'] as String?) ?? MilkRateMode.flat,
        rate: (m['rate'] as num?)?.toDouble() ?? 0,
        base: (m['base'] as num?)?.toDouble() ?? 0,
        active: ((m['active'] as num?) ?? 1) != 0,
      );
}

class MilkCollection {
  final int id;
  final int supplierId;
  final String supplierName;
  final String day;
  final String shift;
  final double qty;
  final double fat;
  final double lr;
  final double rate;
  final double amount;
  final String billNo;
  const MilkCollection({
    required this.id,
    required this.supplierId,
    required this.supplierName,
    required this.day,
    required this.shift,
    required this.qty,
    required this.fat,
    required this.lr,
    required this.rate,
    required this.amount,
    required this.billNo,
  });

  factory MilkCollection.fromMap(Map<String, Object?> m) => MilkCollection(
        id: (m['id'] as num).toInt(),
        supplierId: (m['supplierId'] as num).toInt(),
        supplierName: (m['name'] as String?) ?? '',
        day: m['day'] as String,
        shift: m['shift'] as String,
        qty: (m['qty'] as num).toDouble(),
        fat: (m['fat'] as num?)?.toDouble() ?? 0,
        lr: (m['lr'] as num?)?.toDouble() ?? 0,
        rate: (m['rate'] as num).toDouble(),
        amount: (m['amount'] as num).toDouble(),
        billNo: (m['billNo'] as String?) ?? '',
      );
}

/// Ek din ki line (mahana khata / gawala statement).
class MilkDayLine {
  final String day;
  double am = 0;
  double pm = 0;
  double amount = 0;
  bool amNaagha = false;
  bool pmNaagha = false;
  MilkDayLine(this.day);
  double get qty => am + pm;
}

/// Deliveries -> din ba din lines, purana din pehle.
List<MilkDayLine> milkDayLines(Iterable<MilkDelivery> rows) {
  final by = <String, MilkDayLine>{};
  for (final r in rows) {
    final l = by.putIfAbsent(r.day, () => MilkDayLine(r.day));
    final morning = r.shift == MilkShift.am;
    if (!r.isGiven) {
      morning ? l.amNaagha = true : l.pmNaagha = true;
      continue;
    }
    morning ? l.am += r.qty : l.pm += r.qty;
    l.amount += r.amount;
  }
  return by.values.toList()..sort((a, b) => a.day.compareTo(b.day));
}

List<MilkDayLine> collectionDayLines(Iterable<MilkCollection> rows) {
  final by = <String, MilkDayLine>{};
  for (final r in rows) {
    final l = by.putIfAbsent(r.day, () => MilkDayLine(r.day));
    r.shift == MilkShift.am ? l.am += r.qty : l.pm += r.qty;
    l.amount += r.amount;
  }
  return by.values.toList()..sort((a, b) => a.day.compareTo(b.day));
}

/// Mahine (ya kisi bhi muddat) ka khulasa. [balance] = aaj tak ka kul baqaya (poora khata, sirf doodh nahi).
class MilkStatement {
  final String name;
  final String phone;
  final String unit;
  final DateTime from;
  final DateTime to; // is din tak (shamil)
  final List<MilkDayLine> lines;
  final double paid; // muddat mein payment
  final double balance;
  const MilkStatement({
    required this.name,
    this.phone = '',
    required this.unit,
    required this.from,
    required this.to,
    required this.lines,
    this.paid = 0,
    this.balance = 0,
  });

  double get qty => lines.fold(0.0, (a, l) => a + l.qty);
  double get amount => lines.fold(0.0, (a, l) => a + l.amount);

  /// Pura din naagha (jis waqt ki entry hui us mein kuch na diya).
  int get naaghaDays => lines.where((l) => l.qty <= 0 && (l.amNaagha || l.pmNaagha)).length;
}

String milkQty(double v) {
  if (v == v.roundToDouble()) return v.round().toString();
  return v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// WhatsApp / copy ka matn. [supplier] = gawala ka hisaab (dukaan ne dena hai).
String milkStatementText(MilkStatement s, {String shopName = '', String shopPhone = '', bool supplier = false}) {
  String d(DateTime t) => '${t.day.toString().padLeft(2, '0')}-${t.month.toString().padLeft(2, '0')}-${t.year}';
  final b = StringBuffer();
  if (shopName.trim().isNotEmpty) b.writeln(shopName.trim().toUpperCase());
  if (shopPhone.trim().isNotEmpty) b.writeln('Ph: ${shopPhone.trim()}');
  b.writeln('--------------------------------');
  b.writeln(supplier ? 'DOODH KI KHAREED' : 'DOODH KA BILL');
  b.writeln('Naam: ${s.name}');
  b.writeln('${d(s.from)} se ${d(s.to)}');
  b.writeln('--------------------------------');
  b.writeln('Din  Subah  Shaam  Raqam');
  for (final l in s.lines) {
    String cell(double q, bool n) => (q > 0 ? milkQty(q) : (n ? 'naagha' : '-')).padLeft(6);
    b.writeln('${l.day.substring(8)}  ${cell(l.am, l.amNaagha)} ${cell(l.pm, l.pmNaagha)} ${l.amount.round().toString().padLeft(6)}');
  }
  b.writeln('--------------------------------');
  b.writeln('Kul doodh: ${milkQty(s.qty)} ${s.unit}');
  if (s.naaghaDays > 0) b.writeln('Naagha: ${s.naaghaDays} din');
  b.writeln('Doodh ki raqam: Rs ${s.amount.round()}');
  if (s.paid > 0) b.writeln('${supplier ? 'Ada ki' : 'Wusool'}: Rs ${s.paid.round()}');
  final bal = s.balance.round();
  if (bal >= 0) {
    b.writeln('KUL BAQAYA (aaj tak): Rs $bal');
  } else {
    b.writeln('ADVANCE (aaj tak): Rs ${-bal}');
  }
  b.write('Shukriya!');
  return b.toString();
}
