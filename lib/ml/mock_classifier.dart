/// MockClassifier: labelled stand-in for the TFLite model (Needs me:
/// assets/models/mobilenet.tflite). Not a real classifier.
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
