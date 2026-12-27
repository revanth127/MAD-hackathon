/// Shared Supabase access layer (lead-owned).
///
/// The real client is used when --dart-define SUPABASE_URL and
/// --dart-define SUPABASE_ANON_KEY are provided. Otherwise a labelled
/// MockSupabase is used (Supabase project keys are "Needs me").
library;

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
  });

  Future<List<Ticket>> getTickets({String? category});

  Future<void> closeTicket({
    required String ticketId,
    required String photoUrl,
    required double lat,
    required double lon,
    required double accuracy,
    required String authorityId,
  });

  Future<void> confirmFix(String ticketId);

  Future<void> reopenTicket(String ticketId);

  Future<void> checkBusCrowd({required String stopId, required BusLevel level});

  Future<List<BusCheckIn>> getBusCheckIns();

  Future<int> getTicketPriority(String ticketId);
}

/// Access to Supabase. Uses the real backend when dart-define values are
/// set, otherwise the labelled MockSupabase.
class WardWatchSupabase {
  static SupabaseBackend get instance {
    const String url = String.fromEnvironment('SUPABASE_URL');
    const String key = String.fromEnvironment('SUPABASE_ANON_KEY');
    if (url.isNotEmpty && key.isNotEmpty) {
      return RealSupabaseBackend(SupabaseClient(url, key));
    }
    return MockSupabase();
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
class MockSupabase implements SupabaseBackend {
  final List<Ticket> _tickets = <Ticket>[];
  final List<BusCheckIn> _busCheckIns = <BusCheckIn>[];

  @override
  Future<Ticket> submitReport({
    required String category,
    required int severity,
    required double lat,
    required double lon,
    required double accuracy,
    String? photoUrl,
    String? reporterId,
  }) async {
    final now = DateTime.now();
    final ticket = Ticket(
      id: 'mock-${_tickets.length + 1}',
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
  }) async {
    final ticket = _tickets.firstWhere((t) => t.id == ticketId);
    ticket.status = TicketStatus.pending_confirmation;
  }

  @override
  Future<void> confirmFix(String ticketId) async {
    final ticket = _tickets.firstWhere((t) => t.id == ticketId);
    ticket.status = TicketStatus.confirmed;
  }

  @override
  Future<void> reopenTicket(String ticketId) async {
    final ticket = _tickets.firstWhere((t) => t.id == ticketId);
    ticket.status = TicketStatus.open;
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
  }) async {
    final res = await _client.rpc(
      'submit_report',
      params: <String, dynamic>{
        'category': category,
        'severity': severity,
        'lat': lat,
        'lon': lon,
        'accuracy': accuracy,
        'photo_url': photoUrl,
        'reporter_id': reporterId,
      },
    );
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
    return (res as Map)['priority'] as int;
  }
}
