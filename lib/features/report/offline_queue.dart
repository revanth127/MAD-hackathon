/// Hive-based offline report queue (reporter-owned).
/// Each queued item carries a client-generated id so retries do not duplicate.
library;

import 'package:hive_flutter/hive_flutter.dart';

import 'package:wardwatch/core/supabase.dart';
import 'package:wardwatch/core/report_id.dart';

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

  Future<String> enqueue({
    required String category,
    required int severity,
    required double lat,
    required double lon,
    required double accuracy,
    String? photoUrl,
    String? reporterId,
    String? clientId,
  }) async {
    final box = await _box();
    final id = clientId ?? newReportId();
    if (box.containsKey(id)) return id;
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
