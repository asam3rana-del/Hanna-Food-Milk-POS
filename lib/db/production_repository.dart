import 'package:sqflite/sqflite.dart';

import '../models/product.dart';
import '../models/stock_movement.dart';
import '../services/session.dart';
import '../sync/sync_queue_helper.dart';
import 'app_database.dart';
import 'product_repository.dart';
import 'stock_ledger.dart';
import 'unit_cost.dart';

/// Stock ledger types jo production likhti hai.
class ProductionMovement {
  ProductionMovement._();
  static const made = MovementType.production; // tayyar maal (+)
  static const used = MovementType.productionUse; // kacha maal istemal (-)
}

class ProductionException implements Exception {
  final String message;
  const ProductionException(this.message);
  @override
  String toString() => message;
}

/// Jo maal laga wo stock se zyada hai — screen poochti hai "phir bhi?".
class ProductionShortException extends ProductionException {
  final List<String> items;
  ProductionShortException(this.items) : super('Stock kam hai: ${items.join(', ')}');
}

/// Pure: [total] laagat ko (miqdaar, sale qeemat) ke hisaab se baanto. Sab ki qeemat ho to qeemat se, warna miqdaar se.
List<double> splitCost(double total, List<(double, double)> items) {
  if (items.isEmpty) return const [];
  final byValue = items.every((i) => i.$2 > 0);
  double w((double, double) i) => byValue ? i.$2 : i.$1;
  final sum = items.fold<double>(0, (a, i) => a + w(i));
  if (sum <= 0) return List.filled(items.length, 0);
  return [for (final i in items) total * w(i) / sum];
}

/// Recipe ki ek line: kacha maal + ek batch mein kitna (product ki SMALLEST unit mein).
class RecipeItem {
  final String barcode;
  final double qty;
  const RecipeItem(this.barcode, this.qty);
}

/// Ek tayyar product ki recipe: ek batch mein [yieldQty] (smallest unit) banta hai.
class Recipe {
  final int? id;
  final String barcode;
  final double yieldQty;
  final String note;
  final List<RecipeItem> items;
  const Recipe({this.id, required this.barcode, required this.yieldQty, this.note = '', this.items = const []});
}

/// Production plan ki ek line (pure hisaab — test ke liye).
class ProductionNeed {
  final String barcode;
  final String name;
  final String unit;
  final double need;
  final double inStock;
  final double cost;
  const ProductionNeed({
    required this.barcode,
    required this.name,
    required this.unit,
    required this.need,
    required this.inStock,
    required this.cost,
  });
  bool get short => need > inStock + 1e-9;
}

class ProductionPlan {
  final double produce; // tayyar maal (smallest unit)
  final List<ProductionNeed> needs;
  const ProductionPlan(this.produce, this.needs);
  double get materialCost => needs.fold(0.0, (a, n) => a + n.cost);
  bool get anyShort => needs.any((n) => n.short);
  List<ProductionNeed> get shortages => needs.where((n) => n.short).toList();
}

/// Pure: [batches] ke liye kitna kacha maal chahiye aur kitni laagat.
ProductionPlan planProduction(Recipe r, double batches, Map<String, Product> products) {
  final needs = <ProductionNeed>[];
  for (final it in r.items) {
    final p = products[it.barcode];
    final need = it.qty * batches;
    needs.add(ProductionNeed(
      barcode: it.barcode,
      name: p?.name ?? it.barcode,
      unit: p?.smallestUnitName() ?? '',
      need: need,
      inStock: p?.stock ?? 0,
      cost: p == null ? 0 : need * costPerSmallestOf(p.cost, p.smallestUnitFactor()),
    ));
  }
  return ProductionPlan(r.yieldQty * batches, needs);
}

/// Pure: production ke baad tayyar item ki nayi laagat (PRIMARY unit par) — purane stock ke saath weighted average.
/// [oldStock] / [produced] SMALLEST unit mein; [factor] = smallest units per primary unit.
/// Purana stock 0 / minus ho ya purani laagat 0 ho to sirf is batch ki laagat.
double weightedProductionCost({
  required double oldStock,
  required double oldCost,
  required double produced,
  required double materialCost,
  required double factor,
}) {
  final f = factor > 0 ? factor : 1.0;
  final made = produced / f;
  if (made <= 0) return oldCost;
  final batch = materialCost / made;
  final have = oldStock > 0 ? oldStock / f : 0.0;
  if (have <= 0 || oldCost <= 0) return _round2(batch);
  return _round2((have * oldCost + materialCost) / (have + made));
}

double _round2(double v) => (v * 100).roundToDouble() / 100;

/// Recipes + roz ki production. Production: tayyar product ka stock (+), har kache maal ka stock (-),
/// dono stock ledger (Stock History) mein, aur product stock sync hota hai — ek hi transaction mein.
class ProductionRepository {
  ProductionRepository._();
  static final ProductionRepository instance = ProductionRepository._();

  Future<Database> get _db => AppDatabase.instance.database;

  Future<List<Product>> products() async {
    final rows = await (await _db).query('products', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(Product.fromMap).toList();
  }

  Future<List<Recipe>> recipes() async {
    final db = await _db;
    final rs = await db.query('recipes', orderBy: 'id ASC');
    final items = await db.query('recipe_items', orderBy: 'id ASC');
    final byRecipe = <int, List<RecipeItem>>{};
    for (final i in items) {
      byRecipe
          .putIfAbsent((i['recipeId'] as num).toInt(), () => [])
          .add(RecipeItem(i['barcode'] as String, (i['qty'] as num).toDouble()));
    }
    return rs.map((r) {
      final id = (r['id'] as num).toInt();
      return Recipe(
        id: id,
        barcode: r['barcode'] as String,
        yieldQty: (r['yieldQty'] as num).toDouble(),
        note: (r['note'] as String?) ?? '',
        items: byRecipe[id] ?? const [],
      );
    }).toList();
  }

  /// Recipe save (naya ya purana — tayyar product ke barcode se pehchana jata hai).
  Future<void> saveRecipe(Recipe r) async {
    if (!Session.isAdminOrManager) throw const ProductionException('Recipe sirf Admin/Manager bana sakta hai');
    if (!r.yieldQty.isFinite || r.yieldQty <= 0) throw const ProductionException('Ek batch mein kitna banta hai — likhen');
    if (r.items.isEmpty) throw const ProductionException('Kam az kam ek kacha maal shamil karein');
    for (final it in r.items) {
      if (it.barcode == r.barcode) throw const ProductionException('Product apni hi recipe mein nahi aa sakta');
      if (!it.qty.isFinite || it.qty <= 0) throw const ProductionException('Har kache maal ki miqdaar likhen');
    }
    final db = await _db;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final existing = await txn.query('recipes', where: 'barcode=?', whereArgs: [r.barcode], limit: 1);
      int id;
      if (existing.isEmpty) {
        id = await txn.insert('recipes', {'barcode': r.barcode, 'yieldQty': r.yieldQty, 'note': r.note, 'updatedAt': now});
      } else {
        id = (existing.first['id'] as num).toInt();
        await txn.update('recipes', {'yieldQty': r.yieldQty, 'note': r.note, 'updatedAt': now},
            where: 'id=?', whereArgs: [id]);
        await txn.delete('recipe_items', where: 'recipeId=?', whereArgs: [id]);
      }
      for (final it in r.items) {
        await txn.insert('recipe_items', {'recipeId': id, 'barcode': it.barcode, 'qty': it.qty});
      }
    });
  }

  Future<void> deleteRecipe(int id) async {
    if (!Session.isAdminOrManager) throw const ProductionException('Sirf Admin/Manager');
    final db = await _db;
    await db.transaction((txn) async {
      await txn.delete('recipe_items', where: 'recipeId=?', whereArgs: [id]);
      await txn.delete('recipes', where: 'id=?', whereArgs: [id]);
    });
  }

  /// [batches] banao. [allowShort] = kacha maal kam ho tab bhi (stock minus mein chala jaye).
  /// [updateCost] = tayyar item ki laagat (cost) kache maal se khud set karo (weighted average) — taake sale par
  /// munafa sahi aaye. Kache maal ki laagat 0 ho to cost nahi chhedi jati.
  Future<ProductionPlan> produce(Recipe r, double batches,
      {bool allowShort = false, String note = '', bool updateCost = true}) async {
    if (!Session.isAdminOrManager) throw const ProductionException('Production sirf Admin/Manager likh sakta hai');
    if (!batches.isFinite || batches <= 0) throw const ProductionException('Batch ki ginti likhen');
    final db = await _db;
    late ProductionPlan plan;
    await db.transaction((txn) async {
      final barcodes = {r.barcode, ...r.items.map((i) => i.barcode)}.toList();
      final rows = await txn.query('products',
          where: 'barcode IN (${List.filled(barcodes.length, '?').join(',')})', whereArgs: barcodes);
      final byCode = {for (final m in rows) m['barcode'] as String: Product.fromMap(m)};
      final finished = byCode[r.barcode];
      if (finished == null) throw const ProductionException('Tayyar product nahi mila (shayad delete ho gaya)');
      for (final it in r.items) {
        if (!byCode.containsKey(it.barcode)) {
          throw ProductionException('Kacha maal nahi mila: ${it.barcode} — recipe theek karein');
        }
      }
      plan = planProduction(r, batches, byCode);
      if (plan.anyShort && !allowShort) {
        final s = plan.shortages.map((n) => n.name).join(', ');
        throw ProductionException('Kacha maal kam hai: $s');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final ref = 'production-$now';
      for (final n in plan.needs) {
        if (n.need <= 0) continue;
        await txn.rawUpdate('UPDATE products SET stock = stock - ?, dirty = 1, updatedAt = ? WHERE barcode = ?',
            [n.need, now, n.barcode]);
        await StockLedger.log(txn,
            barcode: n.barcode,
            type: ProductionMovement.used,
            signedQty: -n.need,
            reference: ref,
            unitCost: byCode[n.barcode]!.cost,
            note: 'Production: ${finished.name}',
            now: now);
        await SyncQueueHelper.enqueueStockDelta(txn, n.barcode, -n.need);
      }
      await txn.rawUpdate('UPDATE products SET stock = stock + ?, dirty = 1, updatedAt = ? WHERE barcode = ?',
          [plan.produce, now, r.barcode]);
      if (updateCost && plan.materialCost > 0) {
        final cost = weightedProductionCost(
          oldStock: finished.stock,
          oldCost: finished.cost,
          produced: plan.produce,
          materialCost: plan.materialCost,
          factor: finished.smallestUnitFactor(),
        );
        if (cost > 0 && (cost - finished.cost).abs() > 0.004) {
          await txn.rawUpdate('UPDATE products SET cost = ?, dirty = 1, updatedAt = ? WHERE barcode = ?', [cost, now, r.barcode]);
          await SyncQueueHelper.enqueueProduct(txn, r.barcode);
        }
      }
      await StockLedger.log(txn,
          barcode: r.barcode,
          type: ProductionMovement.made,
          signedQty: plan.produce,
          reference: ref,
          unitCost: finished.cost,
          note: note.isEmpty ? 'Production ${_n(batches)} batch' : note,
          now: now);
      await SyncQueueHelper.enqueueStockDelta(txn, r.barcode, plan.produce);
      await txn.insert('production_log', {
        'recipeId': r.id ?? 0,
        'barcode': r.barcode,
        'productName': finished.name,
        'batches': batches,
        'producedQty': plan.produce,
        'materialCost': plan.materialCost,
        'note': note,
        'createdBy': Session.username ?? '',
        'createdAt': now,
      });
    });
    await ProductionRepository._refreshProducts();
    return plan;
  }

  /// "Aaj banaya": recipe ke baghair. [used] = jo laga (doodh 40 Kg), [made] = jo bana (dahi 30 Kg, makkhan 1 Kg) —
  /// miqdaar product ki SMALLEST unit mein. [extraCost] = gas / masala / mazdoori, sirf laagat mein jata hai (cash mein nahi).
  /// Kul laagat bani hui cheezon par un ki sale qeemat ke hisaab se bat-ti hai (kisi ka rate na ho to miqdaar se).
  Future<double> convert({
    required List<RecipeItem> used,
    required List<RecipeItem> made,
    double extraCost = 0,
    String note = '',
    bool allowShort = false,
  }) async {
    if (!Session.isAdminOrManager) throw const ProductionException('Production sirf Admin/Manager likh sakta hai');
    if (made.isEmpty) throw const ProductionException('Kya bana — kam az kam ek item likhen');
    if (!extraCost.isFinite || extraCost < 0) throw const ProductionException('Kharcha sahi likhen');
    final codes = <String>{};
    for (final i in [...used, ...made]) {
      if (!i.qty.isFinite || i.qty <= 0) throw const ProductionException('Har item ki miqdaar likhen');
      if (!codes.add(i.barcode)) throw const ProductionException('Ek item do dafa nahi aa sakta');
    }
    final db = await _db;
    var total = 0.0;
    await db.transaction((txn) async {
      final rows = await txn.query('products',
          where: 'barcode IN (${List.filled(codes.length, '?').join(',')})', whereArgs: codes.toList());
      final byCode = {for (final m in rows) m['barcode'] as String: Product.fromMap(m)};
      if (byCode.length != codes.length) throw const ProductionException('Item nahi mila (shayad delete ho gaya)');
      for (final i in [...used, ...made]) {
        final p = byCode[i.barcode]!;
        if (!p.isValidSmallestQty(i.qty)) throw ProductionException('"${p.name}" ki miqdaar poori honi chahiye');
      }
      final short = [for (final u in used) if (u.qty > byCode[u.barcode]!.stock + 1e-9) byCode[u.barcode]!.name];
      if (short.isNotEmpty && !allowShort) throw ProductionShortException(short);

      total = extraCost;
      for (final u in used) {
        final p = byCode[u.barcode]!;
        total += u.qty * costPerSmallestOf(p.cost, p.smallestUnitFactor());
      }
      final shares = splitCost(total, [
        for (final x in made) (x.qty, x.qty * costPerSmallestOf(byCode[x.barcode]!.salePrice, byCode[x.barcode]!.smallestUnitFactor())),
      ]);

      final now = DateTime.now().millisecondsSinceEpoch;
      final ref = 'production-$now';
      final names = made.map((x) => byCode[x.barcode]!.name).join(', ');
      for (final u in used) {
        await _move(txn, byCode[u.barcode]!, -u.qty, ProductionMovement.used, ref, 'Bana: $names', now);
      }
      for (var i = 0; i < made.length; i++) {
        final p = byCode[made[i].barcode]!;
        await _move(txn, p, made[i].qty, ProductionMovement.made, ref, note.isEmpty ? 'Aaj banaya' : note, now);
        if (shares[i] > 0) {
          final cost = weightedProductionCost(
              oldStock: p.stock, oldCost: p.cost, produced: made[i].qty, materialCost: shares[i], factor: p.smallestUnitFactor());
          if (cost > 0 && (cost - p.cost).abs() > 0.004) {
            await txn.rawUpdate('UPDATE products SET cost = ?, dirty = 1, updatedAt = ? WHERE barcode = ?', [cost, now, p.barcode]);
            await SyncQueueHelper.enqueueProduct(txn, p.barcode);
          }
        }
        await txn.insert('production_log', {
          'recipeId': 0,
          'barcode': p.barcode,
          'productName': p.name,
          'batches': 1,
          'producedQty': made[i].qty,
          'materialCost': shares[i],
          'note': note,
          'createdBy': Session.username ?? '',
          'createdAt': now,
        });
      }
    });
    await _refreshProducts();
    return total;
  }

  Future<void> _move(Transaction txn, Product p, double qty, String type, String ref, String note, int now) async {
    await txn.rawUpdate('UPDATE products SET stock = stock + ?, dirty = 1, updatedAt = ? WHERE barcode = ?', [qty, now, p.barcode]);
    await StockLedger.log(txn, barcode: p.barcode, type: type, signedQty: qty, reference: ref, unitCost: p.cost, note: note, now: now);
    await SyncQueueHelper.enqueueStockDelta(txn, p.barcode, qty);
  }

  /// Ghalat production entry wapas (admin): us ka saara stock ulta, log se hata. [createdAt] = log row ka waqt.
  /// Laagat bhi purani par — magar sirf agar us ke baad is item ki koi aur khareed / production na hui ho.
  Future<void> undo(int createdAt) async {
    if (!Session.isAdmin) throw const ProductionException('Entry sirf Admin wapas kar sakta hai');
    final db = await _db;
    await db.transaction((txn) async {
      final ref = 'production-$createdAt';
      final logs = await txn.query('production_log', where: 'createdAt=?', whereArgs: [createdAt]);
      if (logs.isEmpty) throw const ProductionException('Entry pehle hi wapas ho chuki hai');
      final moves = await txn.query('stock_movements', where: 'reference=?', whereArgs: [ref]);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final mv in moves) {
        final code = mv['barcode'] as String;
        final pr = await txn.query('products', where: 'barcode=?', whereArgs: [code], limit: 1);
        if (pr.isEmpty) continue;
        final p = Product.fromMap(pr.first);
        final type = mv['type'] as String;
        await _move(txn, p, -(mv['qty'] as num).toDouble(), type, '$ref-undo', 'Entry wapas', now);
        if (type != ProductionMovement.made) continue;
        final later = await txn.rawQuery(
            'SELECT 1 FROM stock_movements WHERE barcode=? AND id > ? AND reference != ? AND type IN (?, ?, ?) LIMIT 1',
            [code, mv['id'], '$ref-undo', ProductionMovement.made, MovementType.purchase, MovementType.purchaseEdit]);
        final old = (mv['cost'] as num?)?.toDouble() ?? 0;
        if (later.isEmpty && (old - p.cost).abs() > 0.004) {
          await txn.rawUpdate('UPDATE products SET cost = ?, dirty = 1, updatedAt = ? WHERE barcode = ?', [old, now, code]);
          await SyncQueueHelper.enqueueProduct(txn, code);
        }
      }
      await txn.delete('production_log', where: 'createdAt=?', whereArgs: [createdAt]);
    });
    await _refreshProducts();
  }

  /// Production log (naya pehle) — [from]..[to].
  Future<List<Map<String, Object?>>> log(DateTime from, DateTime to) async {
    return (await _db).query('production_log',
        where: 'createdAt >= ? AND createdAt < ?',
        whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
        orderBy: 'createdAt DESC, id DESC');
  }

  static Future<void> _refreshProducts() async {
    try {
      await ProductRepository.instance.refresh();
    } catch (_) {}
  }

  static String _n(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(2);
}
