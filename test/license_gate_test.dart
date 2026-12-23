import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/license/license_screen.dart';
import 'package:ah_developer_kiryana_store/license/license_service.dart';
import 'package:ah_developer_kiryana_store/main.dart';
import 'package:ah_developer_kiryana_store/screens/dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/screens/login_screen.dart';
import 'package:ah_developer_kiryana_store/services/app_lock.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// POORI app ke saath: license khatam -> key lagao -> app khud khule (band kar ke dobara kholni na pare).
/// (Sirf screen ka test ye nahi pakarta: AppLock.navigatorKey purana Navigator License screen samet saath le aata tha.)
const _key = 'HFM1.eyJ2IjoxLCJkIjoiVEVTVC1ERVZJLUNFMTIiLCJzIjoiVGVzdCBCYWtlcnMiLCJwIjoicHJvIiwiaSI6IjIwMjYtMTItMTkiLCJlIjoiMjA5OS0xMi0zMSJ9.KTyiiUydP8VmcAlAU8iqoco8eRDLYslaG_fTZRMZP5DE4_VojB7hgN2mmnzIDQKu7VhS4PU1Liv3hipsxpCaAQ';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  Future<void> wait(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  // Asal Roboto: test ka apna font dugna chora hai aur dashboard par jhoota overflow dikhata hai.
  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final n in const ['Regular', 'Bold', 'Black']) {
      roboto.addFont(Future.value(ByteData.sublistView(File('$fonts/Roboto-$n.ttf').readAsBytesSync())));
    }
    await roboto.load();
  });

  for (final loggedIn in [true, false]) {
    testWidgets('license khatam -> nayi key -> ${loggedIn ? 'dashboard' : 'login'} khud khulta hai; dobara khatam -> License screen', (t) async {
      t.view.physicalSize = const Size(800, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(() {
        Session.username = null;
        Session.role = 'cashier';
      });
      await t.runAsync(() async {
        SharedPreferences.setMockInitialValues({
          'lic_device_id': 'TEST-DEVI-CE12',
          'lic_first_run': '${DateTime.now().subtract(const Duration(days: 400)).millisecondsSinceEpoch}',
        });
        await AppDatabase.instance.close();
        await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('gate_')).path);
        if (loggedIn) {
          Session.username = 'malik';
          Session.role = 'admin';
        }
        await LicenseService.check();
      });
      expect(LicenseService.current.state, LicenseState.trialOver);
      await t.pumpWidget(const AhDeveloperApp());
      await wait(t);
      expect(find.byType(LicenseScreen), findsOneWidget);

      await t.enterText(find.byType(TextField), _key);
      await t.tap(find.text('ACTIVATE'));
      await wait(t);
      expect(LicenseService.current.allowed, isTrue);
      expect(find.byType(LicenseScreen), findsNothing);
      expect(find.byType(loggedIn ? DashboardScreen : LoginScreen), findsOneWidget);
      expect(AppLock.navigatorKey.currentState!.canPop(), isFalse);

      LicenseService.notifier.value = const LicenseStatus(LicenseState.trialOver);
      await wait(t);
      expect(find.byType(LicenseScreen), findsOneWidget);
      expect(find.byType(DashboardScreen), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    });
  }
}
