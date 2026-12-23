import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/db_indexes.dart';
import 'package:ah_developer_kiryana_store/db/reports_repository.dart';
import 'package:ah_developer_kiryana_store/db/balance_sheet_repository.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Asal dukaan ke haalat: saalon ka data, naya version purane data par, aur purani app naye data par.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  late String path;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    final dir = await Directory.systemTemp.createTemp('prod_');
    await databaseFactory.setDatabasesPath(dir.path);
    Session.username = 'malik';
    Session.role = 'admin';
    path = (await AppDatabase.instance.database).path;
  });
  tearDown(() {
    Session.username = null;
    Session.role = 'cashier';
  });

  String nameOf(String sql) => RegExp(r'EXISTS (\w+)').firstMatch(sql)!.group(1)!;
  Future<Set<String>> indexes() async =>
      {for (final r in await (await AppDatabase.instance.database).query('sqlite_master', where: "type='index'")) '${r['name']}'};

  test('naye aur purane dono data mein index hain; upgrade se pehle poori copy banti hai', () async {
    expect(await indexes(), containsAll(dbIndexesSql.map(nameOf)));
    final db = await AppDatabase.instance.database;
    await db.insert('customers', {'name': 'Ali', 'phone': '', 'balance': 500.0, 'updatedAt': 1, 'dirty': 0});
    for (final s in dbIndexesSql) {
      await db.execute('DROP INDEX ${nameOf(s)}');
    }
    await db.execute('PRAGMA user_version = ${AppDatabase.schemaVersion - 1}');
    await AppDatabase.instance.close();

    expect(await indexes(), containsAll(dbIndexesSql.map(nameOf)));
    expect((await (await AppDatabase.instance.database).query('customers')).single['balance'], 500.0);
    final copy = await openDatabase('$path.pre_upgrade', singleInstance: false);
    expect(await copy.getVersion(), AppDatabase.schemaVersion - 1);
    expect((await copy.query('customers')).single['name'], 'Ali');
    await copy.close();
    expect(File('$path.pre_upgrade_tmp').existsSync(), isFalse);
  });

  test('purani app naye version ke data par: saaf paigham, data ko haath nahi', () async {
    final db = await AppDatabase.instance.database;
    await db.insert('customers', {'name': 'Ali', 'phone': '', 'balance': 500.0, 'updatedAt': 1, 'dirty': 0});
    await db.execute('PRAGMA user_version = ${AppDatabase.schemaVersion + 5}');
    await AppDatabase.instance.close();
    final before = await File(path).readAsBytes();
    await expectLater(AppDatabase.instance.database, throwsA(isA<StateError>().having((e) => e.message, 'message', contains('data mehfooz hai'))));
    expect(await File(path).readAsBytes(), before);
    expect(p.basename(path), isNotEmpty);
  });

  test('20,000 bills par Reports aur Balance Sheet jaldi khulte hain (index ke baghair minton lagte thay)', () async {
    final db = await AppDatabase.instance.database;
    await db.transaction((t) async {
      final b = t.batch();
      for (var i = 0; i < 20000; i++) {
        final at = 1700000000000 + i * 1000;
        b.insert('sales', {'invoice': 'I$i', 'subtotal': 100.0, 'discount': 0.0, 'tax': 0.0, 'total': 100.0, 'paid': 100.0, 'paymentMethod': 'Cash', 'createdAt': at, 'status': 'active'});
        b.insert('sale_items', {'invoice': 'I$i', 'barcode': 'B${i % 50}', 'product': 'x', 'qty': 1.0, 'unitPrice': 100.0, 'cost': 60.0, 'amount': 100.0});
      }
      await b.commit(noResult: true);
    });
    final w = Stopwatch()..start();
    final r = await ReportsRepository.instance.load(const ReportRange(0, 9999999999999));
    await BalanceSheetRepository.instance.load();
    expect([r.pl.revenue, r.pl.cogs], [2000000.0, 1200000.0]);
    expect(w.elapsed, lessThan(const Duration(seconds: 8)));
  });
}
