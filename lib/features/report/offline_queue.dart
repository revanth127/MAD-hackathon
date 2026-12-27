/// Hive-based offline report queue (reporter-owned).
/// Each queued item carries a client-generated id so retries do not duplicate.
library;

import 'dart:math';

import 'package:hive_flutter/hive_flutter.dart';

import 'package:wardwatch/core/supabase.dart';

class OfflineQueue {
  OfflineQueue._();
  static const String _boxName = 'report_queue';
  static final OfflineQueue instance = OfflineQueue._();

  Future<Box<Map<dynamic, dynamic>>> _box() async {
    if (!Hive.isBoxOpen(_boxName)) {
      // In tests, Hive.init(...) may already have been called.
      // In the app, Hive.initFlutter() sets up storage.
      try {
        return await Hive.openBox<Map<dynamic, dynamic>>(_boxName);
      } catch (_) {
        await Hive.initFlutter();
        return Hive.openBox<Map<dynamic, dynamic>>(_boxName);
      }
    }
    return Hive.box<Map<dynamic, dynamic>>(_boxName);
  }

  String _newId() {
    final rnd = Random();
    final b = List<int>.generate(16, (_) => rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  Future<String> enqueue({
    required String category,
    required int severity,
    required double lat,
    required double lon,
    required double accuracy,
    String? photoUrl,
    String? reporterId,
  }) async {
    final box = await _box();
    final id = _newId();
    await box.put(id, <dynamic, dynamic>{
      'id': id,
      'category': category,
      'severity': severity,
      'lat': lat,
      'lon': lon,
      'accuracy': accuracy,
      'photo_url': photoUrl,
      'reporter_id': reporterId ?? 'mock-reporter',
      'submitted': false,
    });
    return id;
  }

  Future<List<Map<String, dynamic>>> pending() async {
    final box = await _box();
    final out = <Map<String, dynamic>>[];
    for (final key in box.keys) {
      final v = box.get(key);
      if (v == null) continue;
      final m = Map<String, dynamic>.from(v);
      if (m['submitted'] == true) continue;
      out.add(m);
    }
    return out;
  }

  Future<int> sync() async {
    final box = await _box();
    int synced = 0;
    for (final key in box.keys.toList()) {
      final v = box.get(key);
      if (v == null) continue;
      final m = Map<String, dynamic>.from(v);
      if (m['submitted'] == true) continue;
      try {
        await WardWatchSupabase.instance.submitReport(
          category: m['category'] as String,
          severity: (m['severity'] as num).toInt(),
          lat: (m['lat'] as num).toDouble(),
          lon: (m['lon'] as num).toDouble(),
          accuracy: (m['accuracy'] as num).toDouble(),
          photoUrl: m['photo_url'] as String?,
          reporterId: m['reporter_id'] as String?,
          clientId: m['id'] as String?,
        );
        m['submitted'] = true;
        await box.put(key, m);
        synced++;
      } catch (_) {
        // leave in queue for next sync attempt
      }
    }
    return synced;
  }
}
