/// Proof model (Proof-of-Fix evidence). Contract: docs/CONTRACT.md.
library;

/// A proof-of-fix photo and its GPS evidence.
class Proof {
  const Proof({
    required this.id,
    required this.ticketId,
    required this.authorityId,
    required this.photoUrl,
    required this.lat,
    required this.lon,
    required this.accuracy,
    required this.takenAt,
    required this.liveCamera,
  });

  final String id;
  final String ticketId;
  final String authorityId;
  final String photoUrl;
  final double lat;
  final double lon;
  final double accuracy;
  final DateTime takenAt;
  final bool liveCamera;
}
