/// Shared classifier abstraction (lead-owned).
///
/// The ml agent owns the concrete implementations (MockClassifier now,
/// TFLite MobileNet later). See AGENTS.md: "Provide a Classifier interface
/// with a MockClassifier first, then a TFLite MobileNet version".
library;

/// Result of on-device classification of a photo.
class Classification {
  const Classification({required this.category, required this.severity});

  /// Category id, one of the ids in lib/core/config/categories.dart.
  final String category;

  /// Severity 1..5.
  final int severity;
}

/// Interface implemented by the on-device classifier (MockClassifier now,
/// a TFLite model later).
abstract class Classifier {
  /// Classifies the image at [imagePath]. Never throws for missing files
  /// when running on the mock; the concrete classifier decides.
  Future<Classification> classify(String imagePath);
}
