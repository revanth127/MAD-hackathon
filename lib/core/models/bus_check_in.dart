/// BusCheckIn model (bus crowding check-in). Contract: docs/CONTRACT.md.
library;

/// Crowd level for a bus stop check-in.
enum BusLevel { low, moderate, overcrowded }

/// A bus crowding check-in; expires 30 minutes after creation.
class BusCheckIn {
  const BusCheckIn({
    required this.id,
    required this.stopId,
    required this.userId,
    required this.level,
    required this.createdAt,
    required this.expiresAt,
  });

  final String id;
  final String stopId;
  final String userId;
  final BusLevel level;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// True when this check-in is still valid (not past expiry).
  bool isExpired(DateTime now) => now.isAfter(expiresAt);
}
