import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/expense_repository.dart';
import 'package:ah_developer_kiryana_store/db/product_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/desktop/desktop_prefs.dart';
import 'package:ah_developer_kiryana_store/license/license_service.dart';
import 'package:ah_developer_kiryana_store/main.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/about_screen.dart';
import 'package:ah_developer_kiryana_store/screens/backup_export_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bakery_orders_screen.dart';
import 'package:ah_developer_kiryana_store/screens/balance_sheet_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bill_cost_repair_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bulk_default_unit_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bulk_missing_rates_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bulk_rate_tool_screen.dart';
import 'package:ah_developer_kiryana_store/screens/bulk_translate_screen.dart';
import 'package:ah_developer_kiryana_store/screens/cash_register_screen.dart';
import 'package:ah_developer_kiryana_store/screens/cash_screen.dart';
import 'package:ah_developer_kiryana_store/screens/cost_check_screen.dart';
import 'package:ah_developer_kiryana_store/screens/counter_screen.dart';
import 'package:ah_developer_kiryana_store/screens/daily_bills_screen.dart';
import 'package:ah_developer_kiryana_store/screens/dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/screens/day_book_screen.dart';
import 'package:ah_developer_kiryana_store/screens/expense_screen.dart';
import 'package:ah_developer_kiryana_store/screens/expiry_report_screen.dart';
import 'package:ah_developer_kiryana_store/screens/history_screen.dart';
import 'package:ah_developer_kiryana_store/screens/inventory_insights_screen.dart';
import 'package:ah_developer_kiryana_store/screens/item_search_screen.dart';
import 'package:ah_developer_kiryana_store/screens/items_screen.dart';
import 'package:ah_developer_kiryana_store/screens/login_screen.dart';
import 'package:ah_developer_kiryana_store/screens/menu_screen.dart';
import 'package:ah_developer_kiryana_store/screens/milk_collection_screen.dart';
import 'package:ah_developer_kiryana_store/screens/milk_route_screen.dart';
import 'package:ah_developer_kiryana_store/screens/monthly_screen.dart';
import 'package:ah_developer_kiryana_store/screens/party_dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/screens/party_reports_screen.dart';
import 'package:ah_developer_kiryana_store/screens/party_screen.dart';
import 'package:ah_developer_kiryana_store/screens/payments_screen.dart';
import 'package:ah_developer_kiryana_store/screens/pending_cost_screen.dart';
import 'package:ah_developer_kiryana_store/screens/product_screen.dart';
import 'package:ah_developer_kiryana_store/screens/production_screen.dart';
import 'package:ah_developer_kiryana_store/screens/purchase_history_screen.dart';
import 'package:ah_developer_kiryana_store/screens/purchase_screen.dart';
import 'package:ah_developer_kiryana_store/screens/rate_comparison_screen.dart';
import 'package:ah_developer_kiryana_store/screens/recycle_bin_screen.dart';
import 'package:ah_developer_kiryana_store/screens/reports_screen.dart';
import 'package:ah_developer_kiryana_store/screens/returns_report_screen.dart';
import 'package:ah_developer_kiryana_store/screens/sale_history_screen.dart';
import 'package:ah_developer_kiryana_store/screens/sale_screen.dart';
import 'package:ah_developer_kiryana_store/screens/settings_screen.dart';
import 'package:ah_developer_kiryana_store/screens/setup_guide_screen.dart';
import 'package:ah_developer_kiryana_store/screens/shop_rate_screen.dart';
import 'package:ah_developer_kiryana_store/screens/stock_adjustment_screen.dart';
import 'package:ah_developer_kiryana_store/screens/stock_audit_screen.dart';
import 'package:ah_developer_kiryana_store/screens/stock_movement_screen.dart';
import 'package:ah_developer_kiryana_store/screens/stock_report_screen.dart';
import 'package:ah_developer_kiryana_store/screens/stock_taking_screen.dart';
import 'package:ah_developer_kiryana_store/screens/user_management_screen.dart';
import 'package:ah_developer_kiryana_store/screens/wastage_screen.dart';
import 'package:ah_developer_kiryana_store/screens/workers_screen.dart';
import 'package:ah_developer_kiryana_store/services/app_lock.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/device_approval_screen.dart';
import 'package:ah_developer_kiryana_store/utils/loc.dart';

/// Har screen (jo bina kisi cheez ke khulti hai) asal data ke saath: chhota mobile + bara text, dono zabanein, aur PC.
/// Crash, laal screen ya kata hua layout (overflow) = fail.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Future<void> load(String family, List<File> files) async {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      }
      await l.load();
    }

    final dir = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    await load('Roboto', [for (final n in const ['Regular', 'Medium', 'Bold', 'Black']) File('$dir/Roboto-$n.ttf')]);
    await load('MaterialIcons', [File('$dir/MaterialIcons-Regular.otf')]);
    await load('NotoNastaliqUrdu', [File('assets/fonts/NotoNastaliqUrdu-Regular.ttf')]);
  });

  final screens = <String, Widget Function()>{
    'AboutScreen': () => AboutScreen(),
    'BackupExportScreen': () => BackupExportScreen(),
    'BakeryOrderFormScreen': () => BakeryOrderFormScreen(),
    'BakeryOrderSummaryScreen': () => BakeryOrderSummaryScreen(),
    'BakeryOrdersScreen': () => BakeryOrdersScreen(),
    'BalanceSheetScreen': () => BalanceSheetScreen(),
    'BillCostRepairScreen': () => BillCostRepairScreen(),
    'BulkDefaultUnitScreen': () => BulkDefaultUnitScreen(),
    'BulkMissingRatesScreen': () => BulkMissingRatesScreen(),
    'BulkRateToolScreen': () => BulkRateToolScreen(),
    'BulkTranslateScreen': () => BulkTranslateScreen(),
    'CashRegisterScreen': () => CashRegisterScreen(),
    'CashScreen': () => CashScreen(),
    'CostCheckScreen': () => CostCheckScreen(),
    'CounterScreen': () => CounterScreen(),
    'DailyBillsScreen': () => DailyBillsScreen(),
    'DashboardScreen': () => DashboardScreen(),
    'DayBookScreen': () => DayBookScreen(),
    'DeviceApprovalScreen': () => DeviceApprovalScreen(),
    'ExpenseScreen': () => ExpenseScreen(),
    'ExpiryReportScreen': () => ExpiryReportScreen(),
    'HistoryScreen': () => HistoryScreen(),
    'InventoryInsightsScreen': () => InventoryInsightsScreen(),
    'ItemSearchScreen': () => ItemSearchScreen(),
    'ItemsScreen': () => ItemsScreen(),
    'LoginScreen': () => LoginScreen(),
    'MenuScreen': () => MenuScreen(),
    'MilkCollectionScreen': () => MilkCollectionScreen(),
    'MilkRouteScreen': () => MilkRouteScreen(),
    'MonthlyScreen': () => MonthlyScreen(),
    'PartyDashboardScreen': () => PartyDashboardScreen(),
    'PartyReportsScreen': () => PartyReportsScreen(),
    'PartyScreen': () => PartyScreen(),
    'PaymentsScreen': () => PaymentsScreen(),
    'PendingCostScreen': () => PendingCostScreen(),
    'ProductScreen': () => ProductScreen(),
    'ProductionScreen': () => ProductionScreen(),
    'PurchaseHistoryScreen': () => PurchaseHistoryScreen(),
    'PurchaseScreen': () => PurchaseScreen(),
    'RateComparisonScreen': () => RateComparisonScreen(),
    'RecycleBinScreen': () => RecycleBinScreen(),
    'ReportsScreen': () => ReportsScreen(),
    'ReturnsReportScreen': () => ReturnsReportScreen(),
    'SaleHistoryScreen': () => SaleHistoryScreen(),
    'SaleScreen': () => SaleScreen(),
    'SettingsScreen': () => SettingsScreen(),
    'SetupGuideScreen': () => SetupGuideScreen(),
    'ShopRateScreen': () => ShopRateScreen(),
    'StarterMenuScreen': () => StarterMenuScreen(),
    'StockAdjustmentScreen': () => StockAdjustmentScreen(),
    'StockAuditScreen': () => StockAuditScreen(),
    'StockMovementScreen': () => StockMovementScreen(),
    'StockReportScreen': () => StockReportScreen(),
    'StockTakingScreen': () => StockTakingScreen(),
    'UserManagementScreen': () => UserManagementScreen(),
    'WastageScreen': () => WastageScreen(),
    'WorkersScreen': () => WorkersScreen(),
  };
  for (final (label, size, scale, urdu) in const [('mobile urdu', Size(360, 640), 1.2, true), ('mobile english', Size(360, 640), 1.2, false), ('pc', Size(1366, 768), 1.0, false)]) {
    testWidgets('har screen theek khulti hai: $label', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(() => DesktopPrefs.debugIsDesktop = null);
      addTearDown(() => Loc.language.value = 'en');
      addTearDown(() => Session.username = null);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        await AppDatabase.instance.close();
        await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('smoke_')).path);
        Session.username = 'malik';
        Session.role = 'admin';
        DesktopPrefs.debugIsDesktop = label == 'pc';
        await LicenseService.check();
        await Loc.setLanguage(urdu ? 'ur' : 'en');
        const name = 'Bohat Lamba Naam Wala Item Jo Aik Line Mein Nahi Aata 500ml';
        await ProductRepository.instance.upsert(const Product(barcode: '1001', name: name, category: 'General', cost: 98765, salePrice: 123456, wholesalePrice: 111111, stock: 0, reorderLevel: 5), isNew: true);
        final now = DateTime.now().millisecondsSinceEpoch;
        await PurchaseRepository.instance.savePurchase(supplierName: 'Azam Cloth Market Traders Faisalabad', amountPaid: 1000, purchaseDateMillis: now,
            lines: const [PurchaseLine(itemName: name, barcode: '1001', qty: 100, unit: 'pcs', rate: 98765, amount: 9876500)]);
        await SaleRepository.instance.saveSale(
            lines: const [SaleLine(itemName: name, barcode: '1001', qty: 12, unit: 'pcs', unitPrice: 123456, cost: 1185180, amount: 1481472)],
            customerName: 'Chaudhry Muhammad Abdul Rehman Sahib', discountInput: 472, paidInput: 1000, saleType: 'retail', saleDateMillis: now, overrideCreditLimit: true);
        await ExpenseRepository.instance.save(amount: 1234567, category: 'Bijli ka bill', method: 'cash');
      });
      const net = MethodChannel('dev.fluttercommunity.plus/connectivity');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(net, (_) async => ['wifi']);
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(net, null));
      final bad = <String>[];
      final old = FlutterError.onError;
      var current = '';
      FlutterError.onError = (d) {
        final m = d.exceptionAsString().split('\n').first;
        final at = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch('$d')?.group(0) ?? '';
        if (!m.contains('MissingPluginException')) bad.add('$current: $m $at'); // phone ka plugin test mein nahi hota
      };
      Future<void> settle(int n) async {
        for (var i = 0; i < n; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
          await t.pump(const Duration(milliseconds: 200));
        }
      }

      current = 'App';
      await t.pumpWidget(const AhDeveloperApp());
      await settle(8);
      for (final e in screens.entries) {
        current = e.key;
        final nav = AppLock.navigatorKey.currentState!;
        nav.push(MaterialPageRoute<void>(builder: (_) => e.value()));
        await settle(6);
        nav.popUntil((r) => r.isFirst);
        await settle(2);
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
      FlutterError.onError = old;
      expect(bad.toSet().join('\n'), isEmpty);
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}
