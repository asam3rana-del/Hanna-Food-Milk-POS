import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/menu_repository.dart';
import 'package:ah_developer_kiryana_store/db/milk_repository.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/db/production_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

void main() {
  group('milk maths', () {
    test('effective rate: flat / fat / total solids', () {
      expect(milkEffectiveRate(mode: 'flat', rate: 180, base: 0), 180);
      // 5.4 fat, base 6: 200 x 5.4 / 6 = 180
      expect(milkEffectiveRate(mode: 'fat', rate: 200, base: 6, fat: 5.4), 180);
      // SNF = 28/4 + 0.22*6 + 0.72 = 9.04 ; TS = 15.04 ; 200 x 15.04 / 13 = 231.38
      expect(milkSnf(28, 6), closeTo(9.04, 1e-9));
      expect(milkEffectiveRate(mode: 'ts', rate: 200, base: 13, fat: 6, lr: 28), 231.38);
      expect(milkEffectiveRate(mode: 'ts', rate: 200, base: 13, fat: 6), 0); // LR nahi
    });

    test('validateCollection catches typing mistakes', () {
      expect(validateCollection(mode: 'flat', qty: 10, rate: 180), isNull);
      expect(validateCollection(mode: 'flat', qty: 0, rate: 180), isNotNull);
      expect(validateCollection(mode: 'fat', qty: 10, rate: 180, fat: 65), isNotNull); // 6.5 ki jagah 65
      expect(validateCollection(mode: 'ts', qty: 10, rate: 180, fat: 6, lr: 2.8), isNotNull);
    });

    test('entry time: purana din usi din par', () {
      final now = DateTime(2026, 12, 19, 15);
      expect(milkEntryTime(DateTime(2026, 12, 19), 'am', now), now);
      expect(milkEntryTime(DateTime(2026, 12, 1), 'pm', now), DateTime(2026, 12, 1, 18));
      expect(milkDay(DateTime(2026, 2, 3)), '2026-02-03');
    });

    test('splitCost by value, else by quantity', () {
      expect(splitCost(100, [(1, 300), (1, 100)]), [75, 25]);
      expect(splitCost(100, [(3, 300), (1, 0)]), [75, 25]);
      expect(splitCost(0, [(1, 5)]), [0]);
    });
  });

  group('database', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    late Directory dir;
    late Database db;
    final milk = MilkRepository.instance;
    final menu = MenuRepository.instance;
    final today = DateTime.now();

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      dir = await Directory.systemTemp.createTemp('food_milk_');
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath(dir.path);
      db = await AppDatabase.instance.database;
      Session.username = 'malik';
      Session.role = 'admin';
    });
    tearDown(() async {
      await AppDatabase.instance.close();
      Session.username = null;
      Session.role = 'cashier';
      await dir.delete(recursive: true);
    });

    Future<Product> prod(String code) async => Product.fromMap((await db.query('products', where: 'barcode=?', whereArgs: [code])).single);
    Future<int> count(String t) async => (await db.rawQuery('SELECT COUNT(*) AS n FROM $t')).first['n'] as int;
    Future<double> ledger(String code) async =>
        ((await db.rawQuery('SELECT COALESCE(SUM(qty),0) AS s FROM stock_movements WHERE barcode=?', [code])).first['s'] as num).toDouble();

    test('ghar ka doodh: bill, stock, khata, naagha, mahana statement', () async {
      final d = await menu.save(name: 'Doodh', section: 'milk', unit: 'Kg', price: 200, openingStock: 50);
      final id = await milk.saveCustomer(name: 'Ali', barcode: d, morningQty: 2, eveningQty: 1.5, openingBalance: 500);
      final c = (await milk.customers()).single;

      await milk.deliver(c, today, 'am', 2);
      expect((await prod(d)).stock, 48);
      expect(await PartyRepository.instance.closingBalance(isCustomer: true, partyId: id), 900);
      expect((await milk.deliveriesFor(today, 'am'))[id]!.amount, 400);

      // Do dafa dabaya: na bill bane na stock kate
      await expectLater(milk.deliver(c, today, 'am', 2), throwsA(isA<MilkException>()));
      expect(await count('sales'), 1);
      expect((await prod(d)).stock, 48);

      await milk.markNaagha(id, today, 'pm');
      await expectLater(milk.markNaagha(id, today, 'am'), throwsA(isA<MilkException>()));
      await PaymentRepository.instance.save(
          isCustomer: true, partyId: id, partyName: 'Ali', amount: 300, method: 'cash', note: '', dateMillis: today.millisecondsSinceEpoch);

      final s = await milk.customerStatement(c, DateTime(today.year, today.month), today);
      expect(s.qty, 2);
      expect(s.amount, 400);
      expect(s.paid, 300);
      expect(s.balance, 600);
      expect(s.naaghaDays, 0);
      final text = milkStatementText(s, shopName: 'Hanna Dairy');
      expect(text, contains('KUL BAQAYA (aaj tak): Rs 600'));
      expect(text, contains('naagha'));

      // Naagha ke baad doodh dena ho to seedha de sakte hain
      await milk.deliver(c, today, 'pm', 1.5);
      expect((await milk.deliveriesFor(today, 'pm'))[id]!.isGiven, isTrue);

      // Wapas
      await milk.undoDelivery((await milk.deliveriesFor(today, 'pm'))[id]!);
      expect((await prod(d)).stock, 48);
      expect((await milk.deliveriesFor(today, 'pm')), isEmpty);
      expect(await ledger(d), (await prod(d)).stock);
    });

    test('bill Sale History se delete ho to delivery bhi khatam, dobara entry ho sakti hai', () async {
      final d = await menu.save(name: 'Doodh', section: 'milk', unit: 'Kg', price: 200, openingStock: 10);
      final id = await milk.saveCustomer(name: 'Ali', barcode: d, morningQty: 1, eveningQty: 0, rate: 190);
      final c = (await milk.customers()).single;
      final inv = await milk.deliver(c, today, 'am', 1);
      expect((await milk.deliveriesFor(today, 'am'))[id]!.amount, 190); // gahak ka apna rate
      await SaleRepository.instance.deleteSale(inv);
      expect(await milk.deliveriesFor(today, 'am'), isEmpty);
      await milk.deliver(c, today, 'am', 1);
      expect(await count('milk_deliveries'), 1);
      await expectLater(milk.deliver(c, today.add(const Duration(days: 1)), 'am', 1), throwsA(isA<MilkException>()));
    });

    test('credit limit: pehle rokta hai, override par jata hai', () async {
      final d = await menu.save(name: 'Doodh', section: 'milk', unit: 'Kg', price: 200, openingStock: 10);
      final id = await milk.saveCustomer(name: 'Ali', barcode: d, morningQty: 1, eveningQty: 0);
      await db.update('customers', {'creditLimit': 100.0}, where: 'id=?', whereArgs: [id]);
      final c = (await milk.customers()).single;
      await expectLater(milk.deliver(c, today, 'am', 1), throwsA(isA<SaleCreditLimitException>()));
      expect(await count('milk_deliveries'), 0);
      await milk.deliver(c, today, 'am', 1, overrideCreditLimit: true);
      expect(await count('milk_deliveries'), 1);
    });

    test('gawala: fat par khareed, stock + laagat + khata, undo', () async {
      final d = await menu.save(name: 'Doodh', section: 'milk', unit: 'Kg', price: 220);
      final sid = await milk.saveSupplier(name: 'Aslam', barcode: d, mode: 'fat', rate: 200, base: 6);
      final s = (await milk.suppliers()).single;
      await milk.collect(s, today, 'am', qty: 40.5, fat: 5.4);
      final p = await prod(d);
      expect(p.stock, 40.5);
      expect(p.cost, closeTo(180, 0.01));
      expect(p.salePrice, 220); // khareed se sale rate nahi badla
      expect(await PartyRepository.instance.closingBalance(isCustomer: false, partyId: sid), 7290);
      final rows = await milk.collections(today, today);
      expect(rows.single.amount, 7290);
      expect((await milk.today(DateTime(today.year, today.month, today.day, 9))).collected, 40.5);

      await expectLater(milk.collect(s, today, 'am', qty: 10, fat: 54), throwsA(isA<MilkException>()));
      Session.role = 'cashier';
      await expectLater(milk.collect(s, today, 'pm', qty: 10, fat: 5), throwsA(isA<MilkException>()));
      Session.role = 'admin';

      await milk.undoCollection(rows.single);
      expect((await prod(d)).stock, 0);
      expect(await PartyRepository.instance.closingBalance(isCustomer: false, partyId: sid), 0);
      expect(await milk.collections(today, today), isEmpty);
    });

    test('merge duplicate: doodh ka khata rakhi jane wali party par', () async {
      final d = await menu.save(name: 'Doodh', section: 'milk', unit: 'Kg', price: 200, openingStock: 10);
      final keep = await db.insert('customers', {'name': 'Ali'});
      await db.insert('customers', {'name': 'Bilal'});
      await milk.saveCustomer(name: 'Bilal', barcode: d, morningQty: 1, eveningQty: 0);
      await milk.deliver((await milk.customers()).single, today, 'am', 1);
      await db.update('customers', {'name': 'ali '}, where: "name='Bilal'");
      await PartyRepository.instance.mergeDuplicateParties();
      expect((await milk.customers()).single.customerId, keep);
      expect((await milk.deliveriesFor(today, 'am')).keys.single, keep);
    });

    test('doodh se dahi + makkhan: stock, laagat ka batwara, undo', () async {
      final d = await menu.save(name: 'Doodh', section: 'milk', unit: 'Kg', price: 220, cost: 180, openingStock: 50);
      final y = await menu.save(name: 'Dahi', section: 'milk', unit: 'Kg', price: 250);
      final b = await menu.save(name: 'Makkhan', section: 'milk', unit: 'Kg', price: 1500);
      final repo = ProductionRepository.instance;
      final cost = await repo.convert(
          used: [RecipeItem(d, 20)], made: [RecipeItem(y, 18), RecipeItem(b, 1)], extraCost: 300);
      expect(cost, 3900); // 20 x 180 + 300
      expect((await prod(d)).stock, 30);
      expect((await prod(y)).stock, 18);
      // qeemat 4500 : 1500 => 2925 aur 975
      expect((await prod(y)).cost, closeTo(162.5, 0.01));
      expect((await prod(b)).cost, closeTo(975, 0.01));

      await expectLater(repo.convert(used: [RecipeItem(d, 99)], made: [RecipeItem(y, 1)]), throwsA(isA<ProductionShortException>()));
      expect((await prod(d)).stock, 30);

      await repo.undo((await db.query('production_log')).first['createdAt'] as int);
      expect((await prod(d)).stock, 50);
      expect((await prod(d)).cost, 180);
      expect((await prod(y)).stock, 0);
      expect((await prod(y)).cost, 0);
      for (final c in [d, y, b]) {
        expect(await ledger(c), (await prod(c)).stock);
      }
      expect(await count('production_log'), 0);
      await expectLater(repo.undo(1), throwsA(isA<ProductionException>()));
    });

    test('biryani poori / aadhi: apna rate, ek hi stock, sahi laagat', () async {
      final code = await menu.save(name: 'Biryani', section: 'food', unit: 'plate', price: 300, halfPrice: 170);
      await ProductionRepository.instance.convert(used: [], made: [RecipeItem(code, 160)], extraCost: 14400); // 80 plate
      final e = (await menu.all()).single;
      expect(e.hasHalf, isTrue);
      expect(e.product.cost, 180);
      expect(e.product.defaultUnitIndex, 0);
      var cart = addToCart([], counterLine(e.product, qty: 1, unit: 'plate', unitPrice: 300), e.product);
      cart = addToCart(cart, counterLine(e.product, qty: 1, unit: 'plate', unitPrice: 300), e.product);
      cart = addToCart(cart, counterLine(e.product, qty: 1, unit: kHalfUnit, unitPrice: 170), e.product);
      expect(cart.length, 2);
      expect(cart.first.qty, 2);
      expect(cart.first.amount, 600);
      expect(cart.first.cost, 360);
      expect(cart.last.cost, 90);
      await SaleRepository.instance.saveSale(
          lines: cart, customerName: '', discountInput: 0, paidInput: 770, saleType: 'retail',
          saleDateMillis: DateTime.now().millisecondsSinceEpoch);
      expect((await prod(code)).stock, 155); // 160 - 4 - 1 aadhi

      // Aadhi plate band: stock poori plate mein (77.5), laagat wahi
      await menu.save(existing: await prod(code), name: 'Biryani', section: 'food', unit: 'plate', price: 320);
      final p = await prod(code);
      expect(p.stock, closeTo(77.5, 1e-9));
      expect(p.cost, closeTo(180, 1e-9));
      expect((await menu.all()).single.hasHalf, isFalse);
    });

    test('Rs 100 ka doodh: raqam poori 100', () async {
      final d = await menu.save(name: 'Doodh', section: 'milk', unit: 'Kg', price: 220, cost: 180, openingStock: 10);
      final p = await prod(d);
      final l = counterLine(p, qty: 0.455, unit: 'Kg', unitPrice: 220, amount: 100);
      await SaleRepository.instance.saveSale(lines: [l], customerName: '', discountInput: 0, paidInput: 100,
          saleType: 'retail', saleDateMillis: DateTime.now().millisecondsSinceEpoch);
      expect((await db.query('sales')).single['total'], 100);
      expect((await prod(d)).stock, closeTo(9.545, 1e-9));
    });

    test('starter menu: hisse, dobara chalane par duplicate nahi, mode', () async {
      expect(await menu.addStarter(kStarterMenu, {'Biryani': (300, 170), 'Samosa': (50, 0)}), kStarterMenu.length);
      expect(await menu.addStarter(kStarterMenu, {}), 0);
      final all = await menu.all();
      expect(all.where((e) => e.section == 'milk').length, 5);
      expect(all.firstWhere((e) => e.product.name == 'Biryani').halfPrice, 170);
      expect(all.firstWhere((e) => e.product.name == 'Dahi').byWeight, isTrue);
      await expectLater(menu.save(name: 'samosa', section: 'food', unit: 'pcs', price: 1), throwsA(isA<MenuException>()));
      await ShopMode.save('milk');
      expect(await ShopMode.load(), 'milk');
      expect(ShopMode.food, isFalse);
      await ShopMode.save('both');
    });
  });
}
