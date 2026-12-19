import 'package:sqflite/sqflite.dart';

import '../models/milk.dart';
import '../models/party.dart';
import '../models/product.dart';
import '../services/permissions.dart';
import '../services/session.dart';
import 'app_database.dart';
import 'bill_cost_repair_repository.dart' show repairedLineCost;
import 'customer_repository.dart';
import 'party_repository.dart';
import 'purchase_history_repository.dart';
import 'purchase_repository.dart';
import 'sale_repository.dart';
import 'supplier_repository.dart';

export '../models/milk.dart';

class MilkException implements Exception {
  final String message;
  const MilkException(this.message);
  @override
  String toString() => message;
}

/// Ghar ka doodh aur gawala ki khareed.
///
/// Alag khata NAHI: har delivery aam udhaar sale bill ([SaleRepository.saveSale]) aur har khareed aam purchase bill
/// ([PurchaseRepository.savePurchase]) banati hai — stock, khata, Day Book, munafa aur cloud sync khud sahi. Doodh ki
/// table ki row usi transaction mein likhi jati hai, is liye ya dono bante hain ya koi nahi (do dafa dabane par bhi).
/// Bill kahin aur se delete / return ho jaye to us ki delivery yahan bhi khud "nahi di" ho jati hai (bill se JOIN).
class MilkRepository {
  MilkRepository._();
  static final MilkRepository instance = MilkRepository._();

  Future<Database> get _db => AppDatabase.instance.database;

  // ------------------------------------------------------------------ gahak

  Future<List<MilkCustomer>> customers({bool activeOnly = false}) async {
    final rows = await (await _db).rawQuery(
      'SELECT m.*, c.name AS name, c.phone AS phone FROM milk_customers m JOIN customers c ON c.id = m.customerId '
      '${activeOnly ? 'WHERE m.active = 1 ' : ''}ORDER BY m.sortNo ASC, c.name COLLATE NOCASE ASC',
    );
    return rows.map(MilkCustomer.fromMap).toList();
  }

  /// Naya ya purana gahak. [customerId] null = naam se: maujooda customer ho to wahi, warna naya khata.
  /// [openingBalance] sirf naye khate par (purana baqaya).
  Future<int> saveCustomer({
    int? customerId,
    required String name,
    String phone = '',
    required String barcode,
    required double morningQty,
    required double eveningQty,
    double rate = 0,
    String address = '',
    int? sortNo,
    bool active = true,
    double openingBalance = 0,
  }) async {
    if (!Session.isAdminOrManager) throw const MilkException('Gahak sirf Admin/Manager bana ya badal sakta hai');
    if (name.trim().isEmpty) throw const MilkException('Gahak ka naam likhen');
    if (barcode.isEmpty) throw const MilkException('Doodh ka item chunein');
    for (final v in [morningQty, eveningQty, rate]) {
      if (!v.isFinite || v < 0) throw const MilkException('Miqdaar aur rate sahi likhen');
    }
    if (morningQty <= 0 && eveningQty <= 0) throw const MilkException('Subah ya shaam ka doodh likhen');
    final db = await _db;
    var id = customerId;
    if (id == null) {
      final existing = await _partyByName(db, 'customers', name);
      if (existing != null) {
        final already = await db.query('milk_customers', where: 'customerId=?', whereArgs: [existing], limit: 1);
        if (already.isNotEmpty) throw MilkException('"${name.trim()}" pehle se list mein hai');
        id = existing;
      } else {
        id = await PartyRepository.instance
            .saveCustomer(Customer(name: name.trim(), phone: phone.trim(), openingBalance: openingBalance));
      }
    }
    var sort = sortNo;
    if (sort == null) {
      final cur = await db.query('milk_customers', columns: ['sortNo'], where: 'customerId=?', whereArgs: [id], limit: 1);
      if (cur.isNotEmpty) {
        sort = (cur.first['sortNo'] as num).toInt();
      } else {
        final r = await db.rawQuery('SELECT COALESCE(MAX(sortNo),0) + 1 AS n FROM milk_customers');
        sort = (r.first['n'] as num).toInt();
      }
    }
    await db.insert(
        'milk_customers',
        {
          'customerId': id,
          'barcode': barcode,
          'morningQty': morningQty,
          'eveningQty': eveningQty,
          'rate': rate,
          'address': address.trim(),
          'sortNo': sort,
          'active': active ? 1 : 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
    await CustomerRepository.instance.refresh();
    return id;
  }

  /// Raste ki tarteeb (pehla ghar upar).
  Future<void> reorderCustomers(List<int> customerIds) async {
    await (await _db).transaction((txn) async {
      for (var i = 0; i < customerIds.length; i++) {
        await txn.update('milk_customers', {'sortNo': i + 1}, where: 'customerId=?', whereArgs: [customerIds[i]]);
      }
    });
  }

  Future<int?> _partyByName(Database db, String table, String name) async {
    final r = await db.rawQuery(
        'SELECT id FROM $table WHERE LOWER(TRIM(name)) = ? ORDER BY id LIMIT 1', [name.trim().toLowerCase()]);
    return r.isEmpty ? null : (r.first['id'] as num).toInt();
  }

  // ------------------------------------------------------------------ delivery

  /// Sirf zinda deliveries: naagha, ya jin ka bill abhi maujood hai. Miqdaar / raqam bill se (bill edit ho to wahi).
  static const _deliverySql = '''
    SELECT d.customerId, d.day, d.shift, d.status, d.rate, d.invoice,
           CASE WHEN d.status = 'given' THEN COALESCE((SELECT SUM(si.qty) FROM sale_items si WHERE si.invoice = d.invoice), 0) ELSE 0 END AS qty,
           CASE WHEN d.status = 'given' THEN COALESCE(s.total, 0) ELSE 0 END AS amount
    FROM milk_deliveries d LEFT JOIN sales s ON s.invoice = d.invoice
    WHERE (d.status = 'naagha' OR (s.invoice IS NOT NULL AND s.status != 'returned'))
  ''';

  static MilkDelivery _delivery(Map<String, Object?> m) => MilkDelivery(
        customerId: (m['customerId'] as num).toInt(),
        day: m['day'] as String,
        shift: m['shift'] as String,
        status: m['status'] as String,
        qty: (m['qty'] as num).toDouble(),
        rate: (m['rate'] as num).toDouble(),
        amount: (m['amount'] as num).toDouble(),
        invoice: (m['invoice'] as String?) ?? '',
      );

  /// Ek din + waqt ki deliveries, customerId se.
  Future<Map<int, MilkDelivery>> deliveriesFor(DateTime day, String shift) async {
    final rows = await (await _db).rawQuery('$_deliverySql AND d.day = ? AND d.shift = ?', [milkDay(day), shift]);
    return {for (final r in rows) (r['customerId'] as num).toInt(): _delivery(r)};
  }

  Future<List<MilkDelivery>> deliveriesBetween(DateTime from, DateTime to, {int? customerId}) async {
    final rows = await (await _db).rawQuery(
      '$_deliverySql AND d.day >= ? AND d.day <= ?${customerId == null ? '' : ' AND d.customerId = ?'} ORDER BY d.day, d.shift',
      [milkDay(from), milkDay(to), if (customerId != null) customerId],
    );
    return rows.map(_delivery).toList();
  }

  /// Is slot ki wo row hatao jis ka bill ab nahi (delete / return) ya jo naagha thi — nayi entry ke liye jagah.
  static Future<void> _clearStale(Transaction txn, int customerId, String day, String shift) => txn.rawDelete('''
    DELETE FROM milk_deliveries WHERE customerId = ? AND day = ? AND shift = ?
      AND (status = 'naagha' OR NOT EXISTS (
        SELECT 1 FROM sales s WHERE s.invoice = milk_deliveries.invoice AND s.status != 'returned'))
  ''', [customerId, day, shift]);

  void _notFuture(DateTime day) {
    final n = DateTime.now();
    if (DateTime(day.year, day.month, day.day).isAfter(DateTime(n.year, n.month, n.day))) {
      throw const MilkException('Aane wale din ki entry nahi ho sakti');
    }
  }

  Future<Product> _product(String barcode) async {
    final r = await (await _db).query('products', where: 'barcode=?', whereArgs: [barcode], limit: 1);
    if (r.isEmpty) throw const MilkException('Doodh ka item nahi mila — gahak / gawala ki setting mein item dobara chunein');
    return Product.fromMap(r.first);
  }

  /// Doodh diya: udhaar bill + delivery row ek saath. [overrideCreditLimit] = limit se upar bhi.
  Future<String> deliver(MilkCustomer c, DateTime day, String shift, double qty, {bool overrideCreditLimit = false}) async {
    _notFuture(day);
    if (!qty.isFinite || qty <= 0) throw const MilkException('Miqdaar likhen');
    final p = await _product(c.barcode);
    final rate = c.rate > 0 ? c.rate : p.salePrice;
    if (rate <= 0) throw MilkException('"${p.name}" ka rate set nahi — Menu mein rate likhen');
    final d = milkDay(day);
    return SaleRepository.instance.saveSale(
      lines: [
        SaleLine(
          itemName: p.name,
          barcode: p.barcode,
          qty: qty,
          unit: p.unit,
          unitPrice: rate,
          cost: repairedLineCost(p, qty, p.unit, 0),
          amount: qty * rate,
        ),
      ],
      customerName: c.name,
      discountInput: 0,
      paidInput: 0,
      saleType: 'retail',
      saleDateMillis: milkEntryTime(day, shift).millisecondsSinceEpoch,
      overrideCreditLimit: overrideCreditLimit,
      alsoInTransaction: (txn, invoice) async {
        await _clearStale(txn, c.customerId, d, shift);
        final dup = await txn.query('milk_deliveries',
            where: 'customerId=? AND day=? AND shift=?', whereArgs: [c.customerId, d, shift], limit: 1);
        if (dup.isNotEmpty) throw MilkException('${c.name} ki entry pehle se ho chuki hai');
        await txn.insert('milk_deliveries', {
          'customerId': c.customerId,
          'day': d,
          'shift': shift,
          'status': MilkDelivery.given,
          'qty': qty,
          'rate': rate,
          'invoice': invoice,
          'createdBy': Session.username ?? '',
          'createdAt': DateTime.now().millisecondsSinceEpoch,
        });
      },
    );
  }

  Future<void> markNaagha(int customerId, DateTime day, String shift) async {
    _notFuture(day);
    final d = milkDay(day);
    await (await _db).transaction((txn) async {
      await _clearStale(txn, customerId, d, shift);
      final dup = await txn.query('milk_deliveries',
          where: 'customerId=? AND day=? AND shift=?', whereArgs: [customerId, d, shift], limit: 1);
      if (dup.isNotEmpty) throw const MilkException('Doodh diya ja chuka hai — pehle entry wapas karein');
      await txn.insert('milk_deliveries', {
        'customerId': customerId,
        'day': d,
        'shift': shift,
        'status': MilkDelivery.naagha,
        'createdBy': Session.username ?? '',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  /// Ghalat entry wapas. Naagha koi bhi hata sakta hai; diya hua doodh (bill) sirf Admin (baqi bills jaisa).
  Future<void> undoDelivery(MilkDelivery d) async {
    if (d.isGiven) {
      if (!Session.isAdmin) throw const MilkException('Di hui entry sirf Admin wapas kar sakta hai');
      await SaleRepository.instance.deleteSale(d.invoice);
    }
    await (await _db).delete('milk_deliveries',
        where: 'customerId=? AND day=? AND shift=?', whereArgs: [d.customerId, d.day, d.shift]);
  }

  // ------------------------------------------------------------------ mahana khata

  Future<double> _payments(bool customer, int partyId, DateTime from, DateTime to) async {
    final r = await (await _db).rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS s FROM payments WHERE partyType=? AND partyId=? AND createdAt >= ? AND createdAt < ?',
      [
        customer ? 'customer' : 'supplier',
        partyId,
        DateTime(from.year, from.month, from.day).millisecondsSinceEpoch,
        DateTime(to.year, to.month, to.day + 1).millisecondsSinceEpoch,
      ],
    );
    return (r.first['s'] as num).toDouble();
  }

  Future<String> _unitOf(String barcode) async {
    final r = await (await _db).query('products', columns: ['unit'], where: 'barcode=?', whereArgs: [barcode], limit: 1);
    return r.isEmpty ? 'Kg' : (r.first['unit'] as String?) ?? 'Kg';
  }

  Future<MilkStatement> customerStatement(MilkCustomer c, DateTime from, DateTime to) async => MilkStatement(
        name: c.name,
        phone: c.phone,
        unit: await _unitOf(c.barcode),
        from: from,
        to: to,
        lines: milkDayLines(await deliveriesBetween(from, to, customerId: c.customerId)),
        paid: await _payments(true, c.customerId, from, to),
        balance: await PartyRepository.instance.closingBalance(isCustomer: true, partyId: c.customerId),
      );

  // ------------------------------------------------------------------ gawala

  void _requireCollection() {
    if (!Permissions.can('milk_collection')) throw const MilkException('Aap ko doodh ki khareed likhne ki ijazat nahi');
  }

  Future<List<MilkSupplier>> suppliers({bool activeOnly = false}) async {
    final rows = await (await _db).rawQuery(
      'SELECT m.*, s.name AS name, s.phone AS phone FROM milk_suppliers m JOIN suppliers s ON s.id = m.supplierId '
      '${activeOnly ? 'WHERE m.active = 1 ' : ''}ORDER BY s.name COLLATE NOCASE ASC',
    );
    return rows.map(MilkSupplier.fromMap).toList();
  }

  Future<int> saveSupplier({
    int? supplierId,
    required String name,
    String phone = '',
    required String barcode,
    required String mode,
    required double rate,
    double? base,
    bool active = true,
    double openingBalance = 0,
  }) async {
    if (!Session.isAdminOrManager) throw const MilkException('Gawala sirf Admin/Manager bana ya badal sakta hai');
    if (name.trim().isEmpty) throw const MilkException('Gawala ka naam likhen');
    if (barcode.isEmpty) throw const MilkException('Doodh ka item chunein');
    if (!rate.isFinite || rate <= 0) throw const MilkException('Rate likhen');
    final b = base ?? MilkRateMode.defaultBase(mode);
    if (mode != MilkRateMode.flat && (!b.isFinite || b <= 0)) throw const MilkException('Base sahi likhen');
    final db = await _db;
    var id = supplierId;
    if (id == null) {
      final existing = await _partyByName(db, 'suppliers', name);
      if (existing != null) {
        final already = await db.query('milk_suppliers', where: 'supplierId=?', whereArgs: [existing], limit: 1);
        if (already.isNotEmpty) throw MilkException('"${name.trim()}" pehle se list mein hai');
        id = existing;
      } else {
        id = await PartyRepository.instance
            .saveSupplier(Supplier(name: name.trim(), phone: phone.trim(), openingBalance: openingBalance));
      }
    }
    await db.insert(
        'milk_suppliers',
        {'supplierId': id, 'barcode': barcode, 'mode': mode, 'rate': rate, 'base': b, 'active': active ? 1 : 0},
        conflictAlgorithm: ConflictAlgorithm.replace);
    await SupplierRepository.instance.refresh();
    return id;
  }

  /// Doodh khareeda: udhaar purchase bill + collection row ek saath. Wapas: bill number.
  Future<String> collect(MilkSupplier s, DateTime day, String shift,
      {required double qty, double fat = 0, double lr = 0, double? rate}) async {
    _requireCollection();
    _notFuture(day);
    final base = rate ?? s.rate;
    final err = validateCollection(mode: s.mode, qty: qty, rate: base, fat: fat, lr: lr);
    if (err != null) throw MilkException(err);
    final p = await _product(s.barcode);
    final eff = milkEffectiveRate(mode: s.mode, rate: base, base: s.base, fat: fat, lr: lr);
    if (eff <= 0) throw const MilkException('Rate nahi ban saka — fat / LR check karein');
    final amount = (qty * eff).roundToDouble();
    final d = milkDay(day);
    return PurchaseRepository.instance.savePurchase(
      supplierName: s.name,
      lines: [PurchaseLine(itemName: p.name, barcode: p.barcode, qty: qty, unit: p.unit, rate: eff, amount: amount)],
      amountPaid: 0,
      purchaseDateMillis: milkEntryTime(day, shift).millisecondsSinceEpoch,
      alsoInTransaction: (txn, billNo) => txn.insert('milk_collections', {
        'supplierId': s.supplierId,
        'day': d,
        'shift': shift,
        'qty': qty,
        'fat': fat,
        'lr': lr,
        'rate': eff,
        'amount': amount,
        'billNo': billNo,
        'createdBy': Session.username ?? '',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      }),
    );
  }

  /// Sirf wo entries jin ka purchase bill abhi maujood hai; miqdaar / raqam bill se.
  Future<List<MilkCollection>> collections(DateTime from, DateTime to, {int? supplierId, String? shift}) async {
    final rows = await (await _db).rawQuery('''
      SELECT c.id, c.supplierId, c.day, c.shift, c.fat, c.lr, c.rate, c.billNo, s.name AS name,
             COALESCE((SELECT SUM(pi.qty) FROM purchase_items pi WHERE pi.billNo = c.billNo), 0) AS qty,
             p.total AS amount
      FROM milk_collections c
      JOIN purchases p ON p.billNo = c.billNo AND p.status != 'returned'
      LEFT JOIN suppliers s ON s.id = c.supplierId
      WHERE c.day >= ? AND c.day <= ?
        ${supplierId == null ? '' : 'AND c.supplierId = ?'} ${shift == null ? '' : 'AND c.shift = ?'}
      ORDER BY c.day DESC, c.id DESC
    ''', [milkDay(from), milkDay(to), if (supplierId != null) supplierId, if (shift != null) shift]);
    return rows.map(MilkCollection.fromMap).toList();
  }

  Future<void> undoCollection(MilkCollection c) async {
    if (!Session.isAdmin) throw const MilkException('Khareed ki entry sirf Admin wapas kar sakta hai');
    await PurchaseHistoryRepository.instance.deletePurchase(c.billNo);
    await (await _db).delete('milk_collections', where: 'id=?', whereArgs: [c.id]);
  }

  Future<MilkStatement> supplierStatement(MilkSupplier s, DateTime from, DateTime to) async => MilkStatement(
        name: s.name,
        phone: s.phone,
        unit: await _unitOf(s.barcode),
        from: from,
        to: to,
        lines: collectionDayLines(await collections(from, to, supplierId: s.supplierId)),
        paid: await _payments(false, s.supplierId, from, to),
        balance: await PartyRepository.instance.closingBalance(isCustomer: false, partyId: s.supplierId),
      );

  // ------------------------------------------------------------------ dashboard + merge

  /// Aaj: gawala se kitna aaya, gharon ko kitna gaya, is waqt ke kitne ghar baqi.
  Future<({double collected, double delivered, int pending})> today([DateTime? now]) async {
    final n = now ?? DateTime.now();
    final got = (await collections(n, n)).fold<double>(0, (a, c) => a + c.qty);
    final out = (await deliveriesBetween(n, n)).fold<double>(0, (a, d) => a + d.qty);
    final shift = MilkShift.now(n);
    final done = await deliveriesFor(n, shift);
    final pending = (await customers(activeOnly: true))
        .where((c) => c.qtyFor(shift) > 0 && !done.containsKey(c.customerId))
        .length;
    return (collected: got, delivered: out, pending: pending);
  }

  /// Duplicate parties merge: doodh ka khata bhi rakhi jane wali party par (PartyRepository.mergeDuplicateParties).
  static Future<void> repoint(DatabaseExecutor ex, {required bool customer, required int from, required int to}) async {
    if (customer) {
      await ex.rawUpdate('UPDATE OR IGNORE milk_customers SET customerId = ? WHERE customerId = ?', [to, from]);
      await ex.delete('milk_customers', where: 'customerId = ?', whereArgs: [from]);
      await ex.rawUpdate('UPDATE OR IGNORE milk_deliveries SET customerId = ? WHERE customerId = ?', [to, from]);
    } else {
      await ex.rawUpdate('UPDATE OR IGNORE milk_suppliers SET supplierId = ? WHERE supplierId = ?', [to, from]);
      await ex.delete('milk_suppliers', where: 'supplierId = ?', whereArgs: [from]);
      await ex.rawUpdate('UPDATE milk_collections SET supplierId = ? WHERE supplierId = ?', [to, from]);
    }
  }
}
