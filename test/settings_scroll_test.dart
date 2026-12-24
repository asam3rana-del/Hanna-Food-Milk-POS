import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/screens/settings_screen.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Settings ke khane khol kar neeche / upar scroll: pehle "type 'bool' is not a subtype of type 'double?'" crash hota tha
/// (ExpansionTile ka PageStorageKey us ke andar ke TextField ke scroll se takrata tha).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  testWidgets('khane khol kar scroll karne par crash nahi', (t) async {
    t.view.physicalSize = const Size(390, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Future<void> wait([int n = 8]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    // Test machine par internet check karne wala plugin nahi hota.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'), (c) async => c.method == 'check' ? <String>['none'] : null);
    await t.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('set_')).path);
      Session.username = 'malik';
      Session.role = 'admin';
      await AppDatabase.instance.database;
    });
    await t.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await wait(14);
    final list = find.byType(Scrollable).first;
    var opened = 0;
    for (var round = 0; round < 3; round++) {
      final step = round.isEven ? -300.0 : 300.0;
      for (var i = 0; i < 25; i++) {
        if (round == 0) {
          final closed = find.byIcon(Icons.expand_more).hitTestable();
          if (closed.evaluate().isNotEmpty && opened < 12) {
            await t.tap(closed.first);
            opened++;
            await wait(4);
          }
        }
        await t.drag(list, Offset(0, step), warnIfMissed: false);
        await wait(1);
      }
    }
    expect(opened, greaterThan(0));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
    Session.username = null;
    Session.role = 'cashier';
  });
}
