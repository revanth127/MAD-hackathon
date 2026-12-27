/// Shared Supabase access layer (lead-owned).
///
/// The real client is used when --dart-define SUPABASE_URL and
/// --dart-define SUPABASE_ANON_KEY are provided. Otherwise a labelled
/// MockSupabase is used (Supabase project keys are "Needs me").
library;

import 'dart:math' as math;

import 'package:supabase/supabase.dart';

import 'models/bus_check_in.dart';
import 'models/ticket.dart';

/// Subset of the Supabase API used by the features (see docs/CONTRACT.md).
abstract class SupabaseBackend {
  Future<Ticket> submitReport({
    required String category,
    required int severity,
    required double lat,
    required double lon,
    required double accuracy,
    String? photoUrl,
    String? reporterId,
    String? clientId,
  });

  Future<List<Ticket>> getTickets({String? category});

  Future<void> closeTicket({
    required String ticketId,
    required String photoUrl,
    required double lat,
    required double lon,
    required double accuracy,
    required String authorityId,
    bool liveCamera = true,
  });

  Future<void> confirmFix(String ticketId);

  Future<void> reopenTicket(String ticketId);

  Future<void> checkBusCrowd({required String stopId, required BusLevel level});

  Future<List<BusCheckIn>> getBusCheckIns();

  Future<int> getTicketPriority(String ticketId);

  /// Returns status history for a ticket (oldest first). Mock stores in-memory.
  Future<List<Map<String, dynamic>>> getStatusHistory(String ticketId);
}

/// Access to Supabase. Uses the real backend when dart-define values are
/// set, otherwise the labelled MockSupabase.
class WardWatchSupabase {
  static SupabaseBackend? _instance;

  static SupabaseBackend get instance {
    final existing = _instance;
    if (existing != null) return existing;
    const String url = String.fromEnvironment('SUPABASE_URL');
    const String key = String.fromEnvironment('SUPABASE_ANON_KEY');
    if (url.isNotEmpty && key.isNotEmpty) {
      _instance = RealSupabaseBackend(SupabaseClient(url, key));
    } else {
      _instance = MockSupabase();
    }
    return _instance!;
  }

  /// Visible for tests.
  static void resetForTest(SupabaseBackend backend) {
    _instance = backend;
  }
}

Ticket _ticketFromRow(Map<String, dynamic> row) {
  return Ticket(
    id: row['id'] as String,
    reporterId: row['reporter_id'] as String,
    category: row['category'] as String,
    severity: (row['severity'] as num).toInt(),
    photoUrl: row['photo_url'] as String?,
    lat: (row['lat'] as num).toDouble(),
    lon: (row['lon'] as num).toDouble(),
    accuracy: (row['accuracy'] as num).toDouble(),
    status: switch (row['status'] as String) {
      'pending_confirmation' => TicketStatus.pending_confirmation,
      'confirmed' => TicketStatus.confirmed,
      'rejected' => TicketStatus.rejected,
      _ => TicketStatus.open,
    },
    upvotes: (row['upvotes'] as num).toInt(),
    createdAt: DateTime.parse(row['created_at'] as String),
    updatedAt: DateTime.parse(row['updated_at'] as String),
  );
}

BusCheckIn _busCheckInFromRow(Map<String, dynamic> row) {
  final createdAt = DateTime.parse(row['created_at'] as String);
  return BusCheckIn(
    id: row['id'] as String,
    stopId: row['stop_id'] as String,
    userId: row['user_id'] as String,
    level: switch (row['level'] as String) {
      'moderate' => BusLevel.moderate,
      'overcrowded' => BusLevel.overcrowded,
      _ => BusLevel.low,
    },
    createdAt: createdAt,
    expiresAt: DateTime.parse(row['expires_at'] as String),
  );
}

/// In-memory backend used when Supabase keys are missing (labelled mock).
double _distanceMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180.0;
  final dLon = (lon2 - lon1) * math.pi / 180.0;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180.0) * math.cos(lat2 * math.pi / 180.0) * math.sin(dLon / 2) * math.sin(dLon / 2);
  return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

class MockSupabase implements SupabaseBackend {
  final List<Ticket> _tickets = <Ticket>[];
  final List<BusCheckIn> _busCheckIns = <BusCheckIn>[];
  final Map<String, List<Map<String, dynamic>>> _history = <String, List<Map<String, dynamic>>>{};

  void _record(String ticketId, String status) {
    _history.putIfAbsent(ticketId, () => <Map<String, dynamic>>[]);
    _history[ticketId]!.add(<String, dynamic>{'status': status, 'at': DateTime.now().toIso8601String()});
  }

  @override
  Future<Ticket> submitReport({
    required String category,
    required int severity,
    required double lat,
    required double lon,
    required double accuracy,
    String? photoUrl,
    String? reporterId,
    String? clientId,
  }) async {
    final now = DateTime.now();
    final id = clientId ?? 'mock-${_tickets.length + 1}';
    final existing = _tickets.where((t) => t.id == id);
    if (existing.isNotEmpty) return existing.first;
    // Smart dedup (mock): same category, open, within 15m => merge/upvote.
    for (final t in _tickets) {
      if (t.status == TicketStatus.open && t.category == category) {
        final d = _distanceMeters(t.lat, t.lon, lat, lon);
        if (d <= 15) {
          t.upvotes++;
          return t;
        }
      }
    }
    final ticket = Ticket(
      id: id,
      reporterId: reporterId ?? 'mock-user',
      category: category,
      severity: severity,
      photoUrl: photoUrl,
      lat: lat,
      lon: lon,
      accuracy: accuracy,
      status: TicketStatus.open,
      upvotes: 0,
      createdAt: now,
      updatedAt: now,
    );
    _tickets.add(ticket);
    _record(ticket.id, 'open');
    return ticket;
  }

  @override
  Future<List<Ticket>> getTickets({String? category}) async {
    final result = _tickets.where((t) => category == null || t.category == category).toList();
    return result;
  }

  @override
  Future<void> closeTicket({
    required String ticketId,
    required String photoUrl,
    required double lat,
    required double lon,
    required double accuracy,
    required String authorityId,
    bool liveCamera = true,
  }) async {
    if (!liveCamera) {
      throw StateError('live_camera photo required (no gallery)');
    }
    if (accuracy > 50) {
      throw StateError('poor GPS accuracy');
    }
    final ticket = _tickets.firstWhere((t) => t.id == ticketId);
    final d = _distanceMeters(ticket.lat, ticket.lon, lat, lon);
    if (d > 10) {
      throw StateError('too far from ticket');
    }
    ticket.status = TicketStatus.pending_confirmation;
    _record(ticket.id, 'pending_confirmation');
  }

  @override
  Future<void> confirmFix(String ticketId) async {
    final ticket = _tickets.firstWhere((t) => t.id == ticketId);
    ticket.status = TicketStatus.confirmed;
    _record(ticket.id, 'confirmed');
  }

  @override
  Future<void> reopenTicket(String ticketId) async {
    final ticket = _tickets.firstWhere((t) => t.id == ticketId);
    ticket.status = TicketStatus.open;
    _record(ticket.id, 'open (reopened)');
  }

  @override
  Future<void> checkBusCrowd({required String stopId, required BusLevel level}) async {
    final now = DateTime.now();
    _busCheckIns.add(
      BusCheckIn(
        id: 'mock-bus-${_busCheckIns.length + 1}',
        stopId: stopId,
        userId: 'mock-user',
        level: level,
        createdAt: now,
        expiresAt: now.add(const Duration(minutes: 30)),
      ),
    );
  }

  @override
  Future<List<BusCheckIn>> getBusCheckIns() async => List<BusCheckIn>.from(_busCheckIns);

  @override
  Future<int> getTicketPriority(String ticketId) async {
    final ticket = _tickets.firstWhere((t) => t.id == ticketId);
    return ticket.severity + ticket.upvotes;
  }

  @override
  Future<List<Map<String, dynamic>>> getStatusHistory(String ticketId) async {
    return List<Map<String, dynamic>>.from(_history[ticketId] ?? const <Map<String, dynamic>>[]);
  }
}

/// Real Supabase backend built on the supabase package RPCs from the contract.
class RealSupabaseBackend implements SupabaseBackend {
  final SupabaseClient _client;

  RealSupabaseBackend(this._client);

  @override
  Future<Ticket> submitReport({
    required String category,
    required int severity,
    required double lat,
    required double lon,
    required double accuracy,
    String? photoUrl,
    String? reporterId,
    String? clientId,
  }) async {
    final params = <String, dynamic>{
      'category': category,
      'severity': severity,
      'lat': lat,
      'lon': lon,
      'accuracy': accuracy,
      'photo_url': photoUrl,
      'reporter_id': reporterId,
    };
    if (clientId != null) {
      params['client_id'] = clientId;
    }
    final res = await _client.rpc('submit_report', params: params);
    return _ticketFromRow((res as Map).cast<String, dynamic>());
  }

  @override
  Future<List<Ticket>> getTickets({String? category}) async {
    var query = _client.from('tickets').select();
    if (category != null) {
      query = query.eq('category', category);
    }
    final rows = await query;
    final list = (rows as List).cast<Map<String, dynamic>>();
    if (category != null) {
      return list.map(_ticketFromRow).where((t) => t.category == category).toList();
    }
    return list.map(_ticketFromRow).toList();
  }

  @override
  Future<void> closeTicket({
    required String ticketId,
    required String photoUrl,
    required double lat,
    required double lon,
    required double accuracy,
    required String authorityId,
    bool liveCamera = true,
  }) async {
    await _client.rpc(
      'close_ticket',
      params: <String, dynamic>{
        'ticket_id': ticketId,
        'authority_id': authorityId,
        'photo_url': photoUrl,
        'lat': lat,
        'lon': lon,
        'accuracy': accuracy,
        'live_camera': liveCamera,
      },
    );
  }

  @override
  Future<void> confirmFix(String ticketId) async {
    await _client.rpc('confirm_fix', params: <String, dynamic>{'ticket_id': ticketId});
  }

  @override
  Future<void> reopenTicket(String ticketId) async {
    await _client.rpc('reopen_ticket', params: <String, dynamic>{'ticket_id': ticketId});
  }

  @override
  Future<void> checkBusCrowd({required String stopId, required BusLevel level}) async {
    await _client.rpc(
      'check_bus_crowd',
      params: <String, dynamic>{'stop_id': stopId, 'level': level.name},
    );
  }

  @override
  Future<List<BusCheckIn>> getBusCheckIns() async {
    final rows = await _client.from('bus_checkins').select();
    final list = (rows as List).cast<Map<String, dynamic>>();
    return list.map(_busCheckInFromRow).toList();
  }

  @override
  Future<int> getTicketPriority(String ticketId) async {
    final res = await _client.rpc('ticket_priority', params: <String, dynamic>{'ticket_id': ticketId});
    if (res is int) return res;
    if (res is num) return res.toInt();
    if (res is Map) return (res['priority'] as num).toInt();
    throw StateError('Unexpected ticket_priority result: $res');
  }

  @override
  Future<List<Map<String, dynamic>>> getStatusHistory(String ticketId) async {
    // No dedicated table in contract; derive a minimal history from the ticket.
    final rows = await _client.from('tickets').select().eq('id', ticketId);
    final list = (rows as List).cast<Map<String, dynamic>>();
    if (list.isEmpty) return <Map<String, dynamic>>[];
    final t = list.first;
    return <Map<String, dynamic>>[
      {'status': t['status'], 'at': t['updated_at']},
    ];
  }
}
