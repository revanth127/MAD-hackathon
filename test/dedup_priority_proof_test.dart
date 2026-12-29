import 'package:flutter_test/flutter_test.dart';
import 'package:wardwatch/core/models/ticket.dart';
import 'package:wardwatch/core/priority.dart';
import 'package:wardwatch/core/supabase.dart';

void main() {
  group('dedup (mock, mirrors server rule)', () {
    test('same category within 15m and open merges/upvotes', () async {
      final b = MockSupabase();
      final t1 = await b.submitReport(category: 'pothole', severity: 3, lat: 12.0, lon: 77.0, accuracy: 5, reporterId: 'u1', clientId: 'a');
      final t2 = await b.submitReport(category: 'pothole', severity: 4, lat: 12.00005, lon: 77.00005, accuracy: 5, reporterId: 'u2', clientId: 'b');
      expect(t1.id, t2.id);
      expect(t2.upvotes, 1);
      final all = await b.getTickets();
      expect(all.length, 1);
    });

    test('retry of a merged submission never adds another upvote', () async {
      final b = MockSupabase();
      final original = await b.submitReport(category: 'pothole', severity: 3, lat: 12, lon: 77, accuracy: 5, reporterId: 'u1', clientId: 'a');
      final merged = await b.submitReport(category: 'pothole', severity: 3, lat: 12, lon: 77, accuracy: 5, reporterId: 'u2', clientId: 'b');
      final retry = await b.submitReport(category: 'pothole', severity: 3, lat: 12, lon: 77, accuracy: 5, reporterId: 'u2', clientId: 'b');
      expect(merged.id, original.id);
      expect(retry.id, original.id);
      expect(retry.upvotes, 1);
      expect(await b.getTickets(), hasLength(1));
    });

    test('submission IDs are scoped to each reporter', () async {
      final b = MockSupabase();
      final a = await b.submitReport(category: 'pothole', severity: 3, lat: 12, lon: 77, accuracy: 5, reporterId: 'u1', clientId: 'same');
      final other = await b.submitReport(category: 'streetlight', severity: 3, lat: 12, lon: 77, accuracy: 5, reporterId: 'u2', clientId: 'same');
      expect(a.id, isNot(other.id));
      expect(await b.getTickets(), hasLength(2));
    });

    test('different category does not merge', () async {
      final b = MockSupabase();
      await b.submitReport(category: 'pothole', severity: 3, lat: 12.0, lon: 77.0, accuracy: 5, reporterId: 'u1');
      await b.submitReport(category: 'streetlight', severity: 3, lat: 12.0, lon: 77.0, accuracy: 5, reporterId: 'u1');
      expect((await b.getTickets()).length, 2);
    });
  });

  group('priority explanation', () {
    test('base severity + upvotes', () {
      final t = Ticket(id: '1', reporterId: 'u', category: 'pothole', severity: 3, lat: 0, lon: 0, accuracy: 1, status: TicketStatus.open, upvotes: 2, createdAt: DateTime(2026), updatedAt: DateTime(2026));
      final ex = explainPriority(t, now: DateTime(2026, 1, 1, 12));
      expect(ex.score, 5);
      expect(ex.reasons.join(' '), contains('Base severity'));
      expect(ex.reasons.join(' '), contains('Upvotes'));
    });

    test('near school + night boost for stagnant water', () {
      final t = Ticket(id: '1', reporterId: 'u', category: 'stagnant_water', severity: 2, lat: 12.9725, lon: 77.6450, accuracy: 1, status: TicketStatus.open, upvotes: 0, createdAt: DateTime(2026), updatedAt: DateTime(2026));
      final near = isNearSensitivePoint(t.lat, t.lon);
      final ex = explainPriority(t, now: DateTime(2026, 1, 1, 23), nearSchoolOrStreetlight: near);
      expect(near, isTrue);
      expect(ex.score, 7); // 2 + 5
      expect(ex.reasons.join(' '), contains('Boost +5'));
    });

    test('no night boost during day', () {
      final t = Ticket(id: '1', reporterId: 'u', category: 'garbage_mosquito', severity: 2, lat: 12.9725, lon: 77.6450, accuracy: 1, status: TicketStatus.open, upvotes: 0, createdAt: DateTime(2026), updatedAt: DateTime(2026));
      final ex = explainPriority(t, now: DateTime(2026, 1, 1, 12), nearSchoolOrStreetlight: true);
      expect(ex.score, 2);
      expect(ex.reasons.join(' '), isNot(contains('Boost +5')));
    });
  });

  group('proof distance/accuracy checks (mock)', () {
    test('rejects when too far', () async {
      final b = MockSupabase();
      final t = await b.submitReport(category: 'pothole', severity: 3, lat: 12.0, lon: 77.0, accuracy: 5, reporterId: 'u1');
      expect(
        () => b.closeTicket(ticketId: t.id, photoUrl: 'p.jpg', lat: 12.001, lon: 77.001, accuracy: 5, authorityId: 'a', liveCamera: true),
        throwsA(isA<StateError>()),
      );
    });

    test('rejects poor accuracy', () async {
      final b = MockSupabase();
      final t = await b.submitReport(category: 'pothole', severity: 3, lat: 12.0, lon: 77.0, accuracy: 5, reporterId: 'u1');
      expect(
        () => b.closeTicket(ticketId: t.id, photoUrl: 'p.jpg', lat: 12.0, lon: 77.0, accuracy: 80, authorityId: 'a', liveCamera: true),
        throwsA(isA<StateError>()),
      );
    });

    test('rejects gallery (not live)', () async {
      final b = MockSupabase();
      final t = await b.submitReport(category: 'pothole', severity: 3, lat: 12.0, lon: 77.0, accuracy: 5, reporterId: 'u1');
      expect(
        () => b.closeTicket(ticketId: t.id, photoUrl: 'p.jpg', lat: 12.0, lon: 77.0, accuracy: 5, authorityId: 'a', liveCamera: false),
        throwsA(isA<StateError>()),
      );
    });

    test('accepts valid proof', () async {
      final b = MockSupabase();
      final t = await b.submitReport(category: 'pothole', severity: 3, lat: 12.0, lon: 77.0, accuracy: 5, reporterId: 'u1');
      await b.closeTicket(ticketId: t.id, photoUrl: 'p.jpg', lat: 12.0, lon: 77.0, accuracy: 5, authorityId: 'a', liveCamera: true);
      final updated = (await b.getTickets()).first;
      expect(updated.status, TicketStatus.pending_confirmation);
    });
  });
}
