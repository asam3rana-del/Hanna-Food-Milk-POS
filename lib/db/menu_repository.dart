import 'package:sqflite/sqflite.dart';

import '../models/category_unit.dart' as m;
import '../models/product.dart';
import '../services/session.dart';
import 'app_database.dart';
import 'bill_cost_repair_repository.dart' show repairedLineCost;
import 'category_unit_repository.dart';
import 'product_repository.dart';
import 'sale_repository.dart' show SaleLine;
import 'user_repository.dart';

class MenuSection {
  MenuSection._();
  static const food = 'food';
  static const milk = 'milk';
  static const raw = 'raw'; // kacha maal: counter par nahi dikhta
  static const all = <String>[food, milk, raw];
}

/// Dukaan kya karti hai: sirf food, sirf milk, ya dono. Dashboard, menu aur counter isi se banta hai.
class ShopMode {
  ShopMode._();
  static const settingKey = 'shop_mode';
  static const both = 'both';

  /// Screens ke liye cache; [load] app khulte hi aur Dashboard par.
  static String current = both;
  static bool get food => current != MenuSection.milk;
  static bool get milk => current != MenuSection.food;

  static Future<String> load() async {
    final v = await UserRepository.instance.getSetting(settingKey);
    return current = (v == MenuSection.food || v == MenuSection.milk) ? v! : both;
  }

  static Future<void> save(String v) async {
    await UserRepository.instance.setSetting(settingKey, v);
    current = v;
  }
}

class MenuException implements Exception {
  final String message;
  const MenuException(this.message);
  @override
  String toString() => message;
}

const kHalfUnit = 'half';

/// Counter ka ek item: product + hissa + aadhi plate ka apna rate.
class MenuEntry {
  final Product product;
  final String section;

  /// 0 = aadhi plate nahi. Aadhi ka rate poori ka aadha hona zaroori nahi (poori 300, aadhi 170).
  final double halfPrice;
  const MenuEntry(this.product, this.section, [this.halfPrice = 0]);

  bool get hasHalf => halfPrice > 0 && product.secondaryUnit == kHalfUnit;

  /// Tol / naap kar bikne wala (doodh, dahi): counter par pao / kilo / rupay poochta hai.
  bool get byWeight => product.isFractionalUnit();
}

/// Cart ki line. [amount] diya ho (Rs 100 ka doodh) to wahi raqam, warna miqdaar x rate.
SaleLine counterLine(Product p, {required double qty, required String unit, required double unitPrice, double? amount}) => SaleLine(
      itemName: p.name,
      barcode: p.barcode,
      qty: qty,
      unit: unit,
      unitPrice: unitPrice,
      cost: repairedLineCost(p, qty, unit, 0),
      amount: amount ?? qty * unitPrice,
      mainUnit: p.unit,
      secondaryUnit: p.secondaryUnit,
      secondaryUnitQty: p.secondaryUnitQty,
    );

/// Wahi item + unit + rate dobara dabaya => miqdaar barhe, nayi line nahi.
List<SaleLine> addToCart(List<SaleLine> cart, SaleLine line, Product p) {
  final i = cart.indexWhere((l) => l.barcode == line.barcode && l.unit == line.unit && (l.unitPrice - line.unitPrice).abs() < 0.001);
  if (i < 0) return [...cart, line];
  final old = cart[i];
  final qty = ((old.qty + line.qty) * 1000).roundToDouble() / 1000;
  final merged = old.copyWith(qty: qty, amount: old.amount + line.amount, cost: repairedLineCost(p, qty, old.unit, 0));
  return [...cart]..[i] = merged;
}

class StarterItem {
  final String name;
  final String section;
  final String unit;
  final bool half;
  const StarterItem(this.name, this.section, this.unit, {this.half = false});
}

const kStarterMenu = <StarterItem>[
  StarterItem('Biryani', MenuSection.food, 'plate', half: true),
  StarterItem('Samosa', MenuSection.food, 'pcs'),
  StarterItem('Dahi Bhalle', MenuSection.food, 'plate', half: true),
  StarterItem('Fruit Chat', MenuSection.food, 'plate', half: true),
  StarterItem('Taley Hue Naan', MenuSection.food, 'pcs'),
  StarterItem('Shami Kabab', MenuSection.food, 'pcs'),
  StarterItem('Doodh (Bhains)', MenuSection.milk, 'Kg'),
  StarterItem('Doodh (Gaye)', MenuSection.milk, 'Kg'),
  StarterItem('Dahi', MenuSection.milk, 'Kg'),
  StarterItem('Khoya', MenuSection.milk, 'Kg'),
  StarterItem('Desi Ghee', MenuSection.milk, 'Kg'),
];

class MenuRepository {
  MenuRepository._();
  static final MenuRepository instance = MenuRepository._();

  Future<Database> get _db => AppDatabase.instance.database;

  /// Saare items hisse ke saath. Menu mein na hone wala purana / sync se aaya item: rate ho to khud pehchana jata hai
  /// (tol wala = milk, baqi = food), rate na ho to kacha maal.
  Future<List<MenuEntry>> all() async {
    final rows = await (await _db).rawQuery(
        'SELECT p.*, f.section AS fmSection, f.halfPrice AS fmHalf FROM products p LEFT JOIN fm_menu f ON f.barcode = p.barcode '
        'ORDER BY CASE WHEN f.sortNo IS NULL THEN 1 ELSE 0 END, f.sortNo, p.name COLLATE NOCASE');
    return rows.map((r) {
      final p = Product.fromMap(r);
      final s = r['fmSection'] as String?;
      final section = s ?? (p.salePrice <= 0 ? MenuSection.raw : (p.isFractionalUnit() ? MenuSection.milk : MenuSection.food));
      return MenuEntry(p, section, (r['fmHalf'] as num?)?.toDouble() ?? 0);
    }).toList();
  }

  /// Item banao / badlo. [half] = aadhi plate bhi bikti hai ([halfPrice] us ka rate). Stock aadhi plate mein chalta hai,
  /// is liye 1 poori = 2 aadhi. Maujooda stock / laagat [ProductRepository.upsert] khud nayi unit mein badalta hai.
  Future<String> save({
    Product? existing,
    required String name,
    required String section,
    required String unit,
    required double price,
    double halfPrice = 0,
    double? cost,
    double openingStock = 0,
  }) async {
    return AppDatabase.instance.atomic((_) async {
      if (!Session.isAdmin) throw const MenuException('Item sirf Admin bana ya badal sakta hai');
      final n = name.trim();
      if (n.isEmpty) throw const MenuException('Item ka naam likhen');
      if (unit.trim().isEmpty) throw const MenuException('Unit chunein');
      for (final v in [price, halfPrice, cost ?? 0, openingStock]) {
        if (!v.isFinite || v < 0) throw const MenuException('Rate sahi likhen');
      }
      final half = halfPrice > 0;
      if (half && price > 0 && halfPrice > price) throw const MenuException('Aadhi plate ka rate poori se zyada nahi ho sakta');
      final db = await AppDatabase.instance.executor;
      final dup = await db.rawQuery('SELECT barcode FROM products WHERE LOWER(TRIM(name)) = ? AND barcode != ? LIMIT 1',
          [n.toLowerCase(), existing?.barcode ?? '']);
      if (dup.isNotEmpty) throw MenuException('"$n" pehle se maujood hai');

      final category = switch (section) { MenuSection.milk => 'Milk', MenuSection.raw => 'Kacha Maal', _ => 'Food' };
      await CategoryRepository.instance.insert(m.Category(category));
      for (final u in [unit, if (half) kHalfUnit]) {
        await UnitRepository.instance.insert(m.UnitType(u));
      }

      final barcode = existing?.barcode ?? 'P${DateTime.now().microsecondsSinceEpoch}';
      // Pehle se half set hai aur ab hata diya: purani unit chhodi nahi jati jab tak koi aur ladder na ho.
      final wasHalf = existing?.secondaryUnit == kHalfUnit;
      final secondary = half ? kHalfUnit : (wasHalf ? '' : existing?.secondaryUnit ?? '');
      final secondaryQty = half ? 2.0 : (wasHalf ? 0.0 : existing?.secondaryUnitQty ?? 0.0);
      final p = (existing ?? Product(barcode: barcode, name: n)).copyWith(
        name: n,
        category: existing == null || existing.category.isEmpty ? category : existing.category,
        unit: unit.trim(),
        salePrice: price,
        cost: cost ?? existing?.cost ?? 0,
        secondaryUnit: secondary,
        secondaryUnitQty: secondaryQty,
        // Aam Sale screen bhi poori plate se shuru ho, aadhi se nahi.
        defaultUnitIndex: half ? 0 : null,
        quickSaleDefaultUnitIndex: half ? 0 : null,
        stock: existing == null ? openingStock * (half ? 2 : 1) : null,
        openingStock: existing == null ? openingStock * (half ? 2 : 1) : null,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        dirty: true,
      );
      await ProductRepository.instance.upsert(p, isNew: existing == null);
      final cur = await db.query('fm_menu', where: 'barcode=?', whereArgs: [barcode], limit: 1);
      final sort = cur.isNotEmpty
          ? (cur.first['sortNo'] as num).toInt()
          : ((await db.rawQuery('SELECT COALESCE(MAX(sortNo),0)+1 AS n FROM fm_menu')).first['n'] as num).toInt();
      await db.insert('fm_menu', {'barcode': barcode, 'section': section, 'halfPrice': halfPrice, 'sortNo': sort},
          conflictAlgorithm: ConflictAlgorithm.replace);
      return barcode;
    });
  }

  /// Nayi dukaan ka menu ek dabane par. [prices]: naam -> (poori, aadhi). Jo pehle se hai wo chhor diya jata hai.
  Future<int> addStarter(Iterable<StarterItem> items, Map<String, (double, double)> prices) async {
    var n = 0;
    final have = (await all()).map((e) => e.product.name.trim().toLowerCase()).toSet();
    for (final s in items) {
      if (have.contains(s.name.toLowerCase())) continue;
      final (full, half) = prices[s.name] ?? (0.0, 0.0);
      await save(name: s.name, section: s.section, unit: s.unit, price: full, halfPrice: s.half ? half : 0);
      n++;
    }
    return n;
  }
}
