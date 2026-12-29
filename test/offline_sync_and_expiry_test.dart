import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:wardwatch/core/models/bus_check_in.dart';
import 'package:wardwatch/core/supabase.dart';
import 'package:wardwatch/core/report_id.dart';
import 'package:wardwatch/features/report/offline_queue.dart';

void main() {
  group('crowd expiry', () {
    test('expires after 30 minutes', () {
      final now = DateTime(2026, 1, 1, 12, 0);
      final item = BusCheckIn(id: '1', stopId: 'S1', userId: 'u', level: BusLevel.low, createdAt: now, expiresAt: now.add(const Duration(minutes: 30)));
      expect(item.isExpired(now.add(const Duration(minutes: 29))), isFalse);
      expect(item.isExpired(now.add(const Duration(minutes: 31))), isTrue);
    });
  });

  group('offline sync', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('wardwatch_hive_test');
      Hive.init(dir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });

    test('enqueue and sync pushes to backend and marks submitted', () async {
      final backend = MockSupabase();
      WardWatchSupabase.resetForTest(backend);
      final q = OfflineQueue.instance;

      final id = await q.enqueue(category: 'pothole', severity: 3, lat: 12.0, lon: 77.0, accuracy: 5, photoUrl: null, reporterId: 'mock-reporter');
      final pending1 = await q.pending();
      expect(pending1.any((m) => m['id'] == id), isTrue);

      final synced = await q.sync();
      expect(synced, 1);
      final pending2 = await q.pending();
      expect(pending2.any((m) => m['id'] == id), isFalse);

      final tickets = await backend.getTickets();
      expect(tickets.length, 1);
      expect(tickets.first.category, 'pothole');
    });

    test('queue retains the ID of a submission whose response was lost', () async {
      final backend = MockSupabase();
      WardWatchSupabase.resetForTest(backend);
      final q = OfflineQueue.instance;
      final id = newReportId();
      await backend.submitReport(category: 'pothole', severity: 3, lat: 12, lon: 77, accuracy: 5, reporterId: 'mock-reporter', clientId: id);
      expect(await q.enqueue(category: 'pothole', severity: 3, lat: 12, lon: 77, accuracy: 5, reporterId: 'mock-reporter', clientId: id), id);
      expect((await q.pending()).single['id'], id);
      expect(await q.sync(), 1);
      final tickets = await backend.getTickets();
      expect(tickets, hasLength(1));
      expect(tickets.single.upvotes, 0);
    });

    test('sync retry does not duplicate (client id idempotent)', () async {
      final backend = MockSupabase();
      WardWatchSupabase.resetForTest(backend);
      final q = OfflineQueue.instance;

      await q.enqueue(category: 'pothole', severity: 2, lat: 1, lon: 2, accuracy: 5, photoUrl: null, reporterId: 'mock-reporter');
      await q.sync();
      // second sync has nothing pending
      final synced2 = await q.sync();
      expect(synced2, 0);
      expect((await backend.getTickets()).length, 1);
    });
  });
}
