/// Ticket model. Contract: docs/CONTRACT.md.
library;
// ignore_for_file: constant_identifier_names

/// Lifecycle status of a ticket.
enum TicketStatus { open, pending_confirmation, confirmed, rejected }

/// A reported civic issue.
class Ticket {
  Ticket({
    required this.id,
    required this.reporterId,
    required this.category,
    required this.severity,
    required this.lat,
    required this.lon,
    required this.accuracy,
    required this.status,
    this.photoUrl,
    this.upvotes = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String reporterId;
  final String category;
  final int severity;
  final String? photoUrl;
  final double lat;
  final double lon;
  final double accuracy;
  final TicketStatus status;
  int upvotes;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Adds an upvote (smart dedup merges duplicates into the same ticket).
  void addUpvote() => upvotes++;

  /// Copies the ticket with the given status change.
  Ticket copyWithStatus(TicketStatus status) {
    return Ticket(
      id: id,
      reporterId: reporterId,
      category: category,
      severity: severity,
      photoUrl: photoUrl,
      lat: lat,
      lon: lon,
      accuracy: accuracy,
      status: status,
      upvotes: upvotes,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}
