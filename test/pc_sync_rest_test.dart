import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/branch_config_store.dart';
import 'package:ah_developer_kiryana_store/sync/cloud_config_store.dart';
import 'package:ah_developer_kiryana_store/sync/device_approval_screen.dart';
import 'package:ah_developer_kiryana_store/sync/firestore_rest.dart';
import 'package:ah_developer_kiryana_store/sync/settings_sync.dart';
import 'package:ah_developer_kiryana_store/sync/sync_api_rest.dart';
import 'package:ah_developer_kiryana_store/sync/sync_repository.dart';
import 'package:ah_developer_kiryana_store/sync/sync_types.dart';

/// PC ka sync (REST) ek naqli Google server ke saath: asal HTTP, asal JSON, preconditions, token refresh, rules ka radd.
class FakeGoogle {
  late HttpServer server;
  final docs = <String, Map<String, Object?>>{}; // 'products/p1' -> fields (REST format)
  final stamp = <String, int>{};
  var clock = 0, signUps = 0, refreshes = 0, token = 'T1', commits = 0;
  bool Function(String path)? deny;
  void Function(String path)? onRead; // parhne ke baad (doosra device beech mein likhe)

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle);
  }

  void put(String path, Map<String, Object?> data) {
    docs[path] = encodeFields(data);
    stamp[path] = ++clock;
  }

  Map<String, Object?> data(String path) => decodeFields(docs[path]!);
  String _time(String p) => 't${stamp[p]}';
  Map<String, Object?> _json(String p) => {'name': 'projects/x/databases/(default)/documents/$p', 'fields': docs[p], 'updateTime': _time(p)};

  Future<void> _handle(HttpRequest q) async {
    final body = await utf8.decoder.bind(q).join();
    final path = Uri.decodeFull(q.uri.path);
    void send(int code, Object? j) {
      q.response
        ..statusCode = code
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(j))
        ..close();
    }

    void err(int code, String status) => send(code, {'error': {'code': code, 'status': status, 'message': status}});
    if (path.contains('accounts:signUp')) {
      signUps++;
      return send(200, {'idToken': token, 'refreshToken': 'R1', 'localId': 'pc-uid', 'expiresIn': '3600'});
    }
    if (path.endsWith('/v1/token')) {
      refreshes++;
      return send(200, {'id_token': token, 'refresh_token': 'R2', 'user_id': 'pc-uid', 'expires_in': '3600'});
    }
    if (q.headers.value('authorization') != 'Bearer $token') return err(401, 'UNAUTHENTICATED');
    if (path.endsWith(':runQuery')) {
      final sq = (jsonDecode(body) as Map)['structuredQuery'] as Map;
      final col = ((sq['from'] as List).first as Map)['collectionId'] as String;
      if (deny?.call(col) ?? false) return err(403, 'PERMISSION_DENIED');
      final w = sq['where'] as Map?;
      final fs = w == null ? const [] : (w['compositeFilter'] == null ? [w] : (w['compositeFilter'] as Map)['filters'] as List);
      bool ok(Map<String, Object?> d) => fs.every((f) {
            final x = (f as Map)['fieldFilter'] as Map, v = d[(x['field'] as Map)['fieldPath']], want = decodeValue(x['value']);
            return x['op'] == 'EQUAL' ? v == want : (v is num && v > (want as num));
          });
      return send(200, [
        for (final p in docs.keys.toList())
          if (p.startsWith('$col/') && ok(data(p))) {'document': _json(p)}
      ]);
    }
    if (path.endsWith(':commit')) {
      final ws = (jsonDecode(body) as Map)['writes'] as List;
      String rel(Object? n) => '$n'.split('/documents/').last;
      for (final w in ws.cast<Map>()) {
        final p = rel(w['delete'] ?? (w['update'] as Map)['name']);
        if (deny?.call(p) ?? false) return err(403, 'PERMISSION_DENIED');
        final c = w['currentDocument'] as Map?;
        if (c != null && (c['exists'] == false ? docs.containsKey(p) : c['updateTime'] != _time(p))) return err(400, 'FAILED_PRECONDITION');
      }
      commits++;
      for (final w in ws.cast<Map>()) {
        if (w['delete'] != null) {
          docs.remove(rel(w['delete']));
          continue;
        }
        final u = w['update'] as Map, p = rel(u['name']);
        final mask = ((w['updateMask'] as Map?)?['fieldPaths'] as List?)?.cast<String>();
        final now = mask == null ? <String, Object?>{} : (docs.containsKey(p) ? data(p) : <String, Object?>{});
        final neu = decodeFields(u['fields'] as Map);
        if (mask == null) {
          now.addAll(neu);
        } else {
          for (final m in mask) {
            final parts = m.split('.').map((x) => x.replaceAll('`', '')).toList();
            Object? v = neu;
            for (final s in parts) {
              v = (v as Map)[s];
            }
            Map<String, Object?> t = now;
            for (final s in parts.take(parts.length - 1)) {
              t = t[s] = Map<String, Object?>.from((t[s] as Map?) ?? const {});
            }
            t[parts.last] = v;
          }
        }
        put(p, now);
      }
      return send(200, {});
    }
    final p = path.split('/documents/').last;
    if (deny?.call(p) ?? false) return err(403, 'PERMISSION_DENIED');
    final hit = docs.containsKey(p);
    final j = hit ? _json(p) : null;
    onRead?.call(p);
    hit ? send(200, j) : err(404, 'NOT_FOUND');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final g = FakeGoogle();
  final api = RestSyncApi.instance;

  Future<void> open() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('pcsync_')).path);
    await g.start();
    g
      ..docs.clear()
      ..deny = null
      ..onRead = null
      ..token = 'T1'
      ..signUps = 0
      ..refreshes = 0
      ..commits = 0;
    FirestoreRest.instance.httpClientFactory = () => HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = (uri, host, port) => Socket.startConnect(InternetAddress.loopbackIPv4, g.server.port);
    await CloudConfigStore.save(const CloudConfig(projectId: 'x', apiKey: 'K', appId: '1:2:android:3'));
    await BranchConfigStore.set('b1');
    Session.username = 'malik';
    Session.role = 'admin';
    await FirestoreRest.instance.idToken(forceRefresh: true);
  }

  tearDown(() async {
    Session.username = null;
    Session.role = 'cashier';
    await g.server.close(force: true);
  });

  SyncQueueEntry e(String type, String id, String op, Map<String, Object?> payload, {int n = 1}) =>
      SyncQueueEntry(id: n, entityType: type, entityId: id, operation: op, payloadJson: jsonEncode(payload), createdAt: 1000 + n);

  test('push: naya record, purani khabar nayi ko nahi mitati, delete = tombstone', () async {
    await open();
    expect(await api.push(e('customer', 'c1', 'upsert', {'name': 'Ali', 'updatedAt': 5000})), isTrue);
    expect([g.data('customers/c1')['name'], g.data('customers/c1')['branchId']], ['Ali', 'b1']);
    await api.push(e('customer', 'c1', 'upsert', {'name': 'Purana', 'updatedAt': 4000}, n: 2));
    expect(g.data('customers/c1')['name'], 'Ali');
    await api.push(e('customer', 'c1', 'delete', {}, n: 3));
    expect(g.data('customers/c1')['_deleted'], true);
    expect(await api.currentUid(), 'pc-uid');
  });

  test('stock: do devices ek saath — dono ki bikri ginti mein, wahi entry dobara = asar nahi', () async {
    await open();
    g.put('products/p1', {'branchId': 'b1', 'name': 'Suit', 'stock': 10.0, 'updatedAt': 1});
    var once = true;
    g.onRead = (p) {
      if (p == 'products/p1' && once) {
        once = false; // PC ne parh liya, tab tak mobile ne 3 bech diye
        g.put('products/p1', {...g.data('products/p1'), 'stock': 7.0});
      }
    };
    await api.push(e('product', 'p1', 'increment_stock', {'delta': -2.0}));
    expect(g.data('products/p1')['stock'], 5.0);
    await api.push(e('product', 'p1', 'increment_stock', {'delta': -2.0}));
    expect(g.data('products/p1')['stock'], 5.0);
  });

  test('token purana ho jaye to khud naya leta hai; Device ID wahi', () async {
    await open();
    final uid = await api.currentUid();
    g.token = 'T2';
    await api.push(e('customer', 'c1', 'upsert', {'name': 'Ali', 'updatedAt': 5}));
    expect(g.data('customers/c1')['name'], 'Ali');
    expect(await api.currentUid(), uid);
  });

  test('rules ka radd aur internet band: sahi qisam ki ghalti (app nahi girti)', () async {
    await open();
    g.deny = (p) => p.startsWith('products');
    await expectLater(api.push(e('product', 'p1', 'upsert', {'name': 'x', 'updatedAt': 5})), throwsA(isA<SyncPermissionDeniedException>()));
    await g.server.close(force: true);
    await expectLater(api.push(e('customer', 'c1', 'upsert', {'name': 'x', 'updatedAt': 5})), throwsA(isA<SyncOfflineException>()));
    await g.start();
  });

  test('pull: sirf apni branch; cashier PC par band collections khali, baqi data aata hai', () async {
    await open();
    g.put('customers/a', {'serverId': 'a', 'branchId': 'b1', 'name': 'Ali', 'updatedAt': 9000000000000});
    g.put('customers/b', {'serverId': 'b', 'branchId': 'b2', 'name': 'Doosri', 'updatedAt': 9000000000000});
    g.put('branch_members/pc-uid', {'branchId': 'b1', 'role': 'cashier'});
    g.deny = (p) => p == 'suppliers';
    final r = await api.pull(0);
    await api.applyServerChanges(await AppDatabase.instance.database, r);
    expect((await (await AppDatabase.instance.database).query('customers')).map((c) => c['name']), ['Ali']);
  });

  testWidgets('Staff Phones: naya phone nazar aata hai, manzoor karne par branch_members banta aur darkhwast hat jati hai', (t) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(open);
    g.put('branch_members/pc-uid', {'branchId': 'b1', 'role': 'admin', 'owner': true, 'name': 'Malik PC'});
    g.put('join_requests/new-phone', {'branchId': 'b1', 'name': 'Ali', 'device': 'Android', 'at': 5});
    SyncRepository.backend = api;
    SettingsSync.cloudConfigured = () async => true; // test Windows par nahi chalta
    addTearDown(() {
      SyncRepository.backend = null;
      SettingsSync.cloudConfigured = CloudConfigStore.cloudReady;
    });
    Future<void> wait() async {
      for (var i = 0; i < 60; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.pumpWidget(const MaterialApp(home: DeviceApprovalScreen()));
    await wait();
    expect(find.text('Ali'), findsOneWidget);
    expect(find.textContaining('Malik PC'), findsOneWidget);
    await t.tap(find.byIcon(Icons.check_circle));
    await wait();
    await t.tap(find.text('Manager'));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Approve'));
    await wait();
    expect(g.docs.containsKey('join_requests/new-phone'), isFalse);
    final m = g.data('branch_members/new-phone');
    expect([m['branchId'], m['role'], m['name'], m['approvedBy']], ['b1', 'manager', 'Ali', 'pc-uid']);
    expect(m.containsKey('owner'), isFalse);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
