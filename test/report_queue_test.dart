import 'package:flutter_test/flutter_test.dart';
import 'package:wardwatch/core/supabase.dart';
import 'package:wardwatch/core/models/ticket.dart';

void main() {
  test('MockSupabase submitReport stores ticket and dedup-friendly id', () async {
    final backend = MockSupabase();
    final t = await backend.submitReport(
      category: 'pothole',
      severity: 3,
      lat: 12.0,
      lon: 77.0,
      accuracy: 5.0,
      reporterId: 'mock-reporter',
    );
    expect(t.category, 'pothole');
    expect(t.severity, 3);
    expect(t.status, TicketStatus.open);
    final list = await backend.getTickets();
    expect(list.length, 1);
  });

  test('MockSupabase priority is severity+upvotes', () async {
    final backend = MockSupabase();
    final t = await backend.submitReport(
      category: 'pothole',
      severity: 4,
      lat: 12.0,
      lon: 77.0,
      accuracy: 5.0,
      reporterId: 'mock-reporter',
    );
    t.addUpvote();
    final p = await backend.getTicketPriority(t.id);
    expect(p, 5);
  });
}
