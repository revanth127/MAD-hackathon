/// Priority explanation (lead-owned). Mirrors the contract's ticket_priority.
library;

import 'dart:math' as math;

import 'models/ticket.dart';

class PriorityExplanation {
  const PriorityExplanation({
    required this.score,
    required this.reasons,
  });

  final int score;
  final List<String> reasons;
}

/// Compute priority and a human explanation.
///
/// Boost rules (per contract): +5 for stagnant_water / garbage_mosquito when
/// "near schools/streetlights and at night (local hour >= 22 or < 6)".
/// In mock/demo mode we approximate "near school" as within 200m of a known
/// sample school point and "night" from the provided time.
PriorityExplanation explainPriority(
  Ticket ticket, {
  DateTime? now,
  bool nearSchoolOrStreetlight = false,
}) {
  final t = now ?? DateTime.now();
  final reasons = <String>['Base severity: ${ticket.severity}'];
  int score = ticket.severity;
  if (ticket.upvotes > 0) {
    score += ticket.upvotes;
    reasons.add('Upvotes merged: +${ticket.upvotes}');
  }
  final isSensitive = ticket.category == 'stagnant_water' || ticket.category == 'garbage_mosquito';
  final isNight = t.hour >= 22 || t.hour < 6;
  if (isSensitive && nearSchoolOrStreetlight && isNight) {
    score += 5;
    reasons.add('Boost +5: ${ticket.category} near school/streetlight at night');
  } else if (isSensitive && nearSchoolOrStreetlight) {
    reasons.add('Near school/streetlight (no night boost now)');
  } else if (isSensitive && isNight) {
    reasons.add('Night-time sensitive category (no nearby school/streetlight boost applied)');
  }
  if (ticket.status.name == 'pending_confirmation') {
    reasons.add('Status: pending confirmation');
  }
  return PriorityExplanation(score: score, reasons: reasons);
}

/// Sample school/streetlight points (LABELLED SAMPLE DATA) for near-boost demo.
const List<List<double>> kSampleSensitivePoints = [
  [12.9725, 77.6450], // near Ward 1 (sample)
  [12.9350, 77.6250], // near Ward 2 (sample)
];

bool isNearSensitivePoint(double lat, double lon, {double radiusMeters = 200}) {
  // rough equirectangular distance (fine for small demo distances)
  for (final p in kSampleSensitivePoints) {
    final dLat = (lat - p[0]) * 111320;
    final midLat = (lat + p[0]) / 2 * 3.141592653589793 / 180;
    final dLon = (lon - p[1]) * 111320 * math.cos(midLat);
    final d = (dLat * dLat + dLon * dLon);
    if (d <= radiusMeters * radiusMeters) return true;
  }
  return false;
}
