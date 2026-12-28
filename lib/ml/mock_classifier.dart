/// MockClassifier: labelled stand-in / fallback for the real TFLite model.
///
/// NOT a real classifier. Used when a real model asset is unavailable or for
/// tests. The real on-device classifier is [TfliteClassifier] in
/// `lib/ml/tflite_classifier.dart` (MobileNetV3Small, 4 classes).
library;

import 'package:wardwatch/core/classifier.dart';

class MockClassifier implements Classifier {
  const MockClassifier();

  @override
  Future<Classification> classify(String imagePath) async {
    // Deterministic fake prediction so widget tests can rely on it.
    return const Classification(category: 'pothole', severity: 3);
  }
}
