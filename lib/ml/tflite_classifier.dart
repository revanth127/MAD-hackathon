/// TFLite-backed on-device classifier (MobileNetV3Small, 4 classes).
///
/// Model contract (see ml_training/README.md):
/// - input: 224x224 RGB float32, raw [0..255] pixels (model graph rescales
///   internally to [-1, 1] via Rescaling(1/127.5, offset=-1)).
/// - output: softmax over 4 classes in assets/models/labels.txt order:
///   [pothole, garbage, stagnant_water, other]
///
/// This classifier maps model labels to app categories:
///   pothole        -> pothole
///   garbage        -> garbage_mosquito
///   stagnant_water -> stagnant_water
///   other          -> (no civic category) => uncertain
///
/// "Uncertain" is returned when the model is not confident enough to make a
/// safe suggestion. This is represented as a [TfliteClassification] with
/// [isUncertain] == true (and [category] set to the best civic guess when
/// available, or 'pothole' as a harmless placeholder when the model is
/// missing/unreadable). Callers can check `result is TfliteClassification &&
/// result.isUncertain`.
///
/// Dependencies: uses only packages already in pubspec (tflite_flutter) and
/// Flutter's dart:ui for image decode/resize. No extra pubspec deps required.
///
/// This is a real classifier implementation. It is NOT a mock. If the model
/// asset is missing, it returns an explicit uncertain result rather than
/// faking a confident prediction.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:wardwatch/core/classifier.dart';

import 'file_bytes.dart';

/// Classification result with confidence/uncertainty metadata.
///
/// Extends the lead-owned [Classification] so it can be returned anywhere a
/// [Classification] is expected (no core contract change required).
class TfliteClassification extends Classification {
  const TfliteClassification({
    required super.category,
    required super.severity,
    required this.isUncertain,
    required this.confidence,
    required this.modelLabel,
    required this.scores,
  });

  /// True when the model output should not be trusted as a confident suggestion.
  /// The UI should prompt the user to pick a category manually.
  final bool isUncertain;

  /// Top softmax probability (0..1).
  final double confidence;

  /// Raw model label (one of: pothole, garbage, stagnant_water, other).
  final String modelLabel;

  /// Softmax scores by model label.
  final Map<String, double> scores;

  @override
  String toString() =>
      'TfliteClassification(category: $category, severity: $severity, '
      'isUncertain: $isUncertain, confidence: ${confidence.toStringAsFixed(3)}, '
      'modelLabel: $modelLabel)';
}

class TfliteClassifier implements Classifier {
  TfliteClassifier({
    this.modelAssetPath = 'assets/models/model.tflite',
    this.labelsAssetPath = 'assets/models/labels.txt',
    this.uncertainConfidenceThreshold = 0.55,
    this.uncertainMarginThreshold = 0.10,
    this.inputSize = 224,
    Interpreter? interpreter,
    List<String>? labels,
  })  : _interpreter = interpreter,
        _labels = labels;

  final String modelAssetPath;
  final String labelsAssetPath;

  /// Below this top-1 confidence => uncertain.
  final double uncertainConfidenceThreshold;

  /// Below this (top1 - top2) margin => uncertain.
  final double uncertainMarginThreshold;

  final int inputSize;

  Interpreter? _interpreter;
  List<String>? _labels;
  bool _loadAttempted = false;

  static const Map<String, String> _labelToCategory = {
    'pothole': 'pothole',
    'garbage': 'garbage_mosquito',
    'stagnant_water': 'stagnant_water',
    // 'other' has no civic category mapping.
  };

  /// Loads the model + labels. Safe to call multiple times.
  Future<void> load() async {
    if (_interpreter != null && _labels != null) return;
    if (_loadAttempted) return;
    _loadAttempted = true;
    try {
      final options = InterpreterOptions()..threads = 2;
      _interpreter = await _loadInterpreter(options);
      _labels = await _loadLabels(labelsAssetPath);
      _validateShape();
    } catch (e) {
      // Keep nulls; classify() will return an explicit uncertain result.
      _interpreter = null;
      _labels = null;
      // ignore: avoid_print
      print('TfliteClassifier: model not loaded ($e). Returning uncertain results.');
    }
  }

  Future<Interpreter> _loadInterpreter(InterpreterOptions options) async {
    // Try configured path, then common variants.
    final candidates = <String>{
      modelAssetPath,
      modelAssetPath.replaceFirst('assets/', ''),
      modelAssetPath.split('/').last,
    }.where((s) => s.isNotEmpty).toList();
    Object? lastError;
    for (final path in candidates) {
      try {
        return await Interpreter.fromAsset(path, options: options);
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? StateError('No model asset path candidates');
  }

  Future<List<String>> _loadLabels(String path) async {
    try {
      final data = await rootBundle.loadString(path);
      return _parseLabels(data);
    } catch (_) {
      // File fallback omitted for web-safe build.
      // Default contract labels.
      return const ['pothole', 'garbage', 'stagnant_water', 'other'];
    }
  }

  static List<String> _parseLabels(String raw) {
    final labels = raw
        .split(RegExp(r'\r?\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return labels.isEmpty
        ? const ['pothole', 'garbage', 'stagnant_water', 'other']
        : labels;
  }

  void _validateShape() {
    final i = _interpreter!;
    final inShape = i.getInputTensor(0).shape;
    final outShape = i.getOutputTensor(0).shape;
    // Expected: [1, 224, 224, 3] and [1, 4]
    if (inShape.length != 4 ||
        inShape[1] != inputSize ||
        inShape[2] != inputSize ||
        inShape[3] != 3) {
      // ignore: avoid_print
      print(
        'TfliteClassifier: unexpected input shape $inShape '
        '(expected [1,$inputSize,$inputSize,3])',
      );
    }
    if (outShape.isEmpty || outShape.last != (_labels?.length ?? 4)) {
      // ignore: avoid_print
      print(
        'TfliteClassifier: unexpected output shape $outShape for labels ${_labels?.length}',
      );
    }
  }

  bool get isLoaded => _interpreter != null && _labels != null;
  List<String> get labels =>
      List.unmodifiable(_labels ?? const ['pothole', 'garbage', 'stagnant_water', 'other']);

  @override
  Future<Classification> classify(String imagePath) async {
    await load();
    if (_interpreter == null || _labels == null) {
      return const TfliteClassification(
        category: 'pothole',
        severity: 1,
        isUncertain: true,
        confidence: 0.0,
        modelLabel: 'unavailable',
        scores: {},
      );
    }

    try {
      final input = await _preprocess(imagePath);
      final output = List.generate(1, (_) => List.filled(_labels!.length, 0.0));
      _interpreter!.run(input, output);
      final probs = List<double>.from(output[0].map((e) => (e as num).toDouble()));
      return _toClassification(probs);
    } catch (e) {
      // ignore: avoid_print
      print('TfliteClassifier: inference failed ($e)');
      return const TfliteClassification(
        category: 'pothole',
        severity: 1,
        isUncertain: true,
        confidence: 0.0,
        modelLabel: 'error',
        scores: {},
      );
    }
  }

  /// Decodes and resizes the image to [inputSize]x[inputSize], returning
  /// an NHWC float32 tensor with raw [0..255] RGB values.
  /// The model graph applies Rescaling(1/127.5, offset=-1) internally.
  Future<List<List<List<List<double>>>>> _preprocess(String imagePath) async {
    if (kIsWeb) {
      throw UnsupportedError('TfliteClassifier not supported on web; use MockClassifier.');
    }
    final bytes = await readImageBytes(imagePath);
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: inputSize,
      targetHeight: inputSize,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) {
      image.dispose();
      throw StateError('Unable to decode image: $imagePath');
    }
    final rgba = byteData.buffer.asUint8List();
    image.dispose();

    return [
      List.generate(inputSize, (y) {
        return List.generate(inputSize, (x) {
          final i = (y * inputSize + x) * 4;
          return <double>[
            rgba[i].toDouble(), // R
            rgba[i + 1].toDouble(), // G
            rgba[i + 2].toDouble(), // B
          ];
        });
      }),
    ];
  }

  TfliteClassification _toClassification(List<double> probs) {
    final labels = _labels!;
    final scores = <String, double>{};
    for (var i = 0; i < labels.length && i < probs.length; i++) {
      scores[labels[i]] = probs[i];
    }

    // Sort by confidence desc.
    final ranked = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = ranked.isNotEmpty ? ranked[0] : const MapEntry('other', 0.0);
    final second = ranked.length > 1 ? ranked[1].value : 0.0;
    final margin = top.value - second;

    final isOther = top.key == 'other';
    final lowConfidence = top.value < uncertainConfidenceThreshold;
    final lowMargin = margin < uncertainMarginThreshold;
    final isUncertain = isOther || lowConfidence || lowMargin;

    // Map to app category. If 'other' wins, pick the best civic class for a
    // suggestion but mark uncertain.
    String category;
    if (_labelToCategory.containsKey(top.key)) {
      category = _labelToCategory[top.key]!;
    } else {
      // top is 'other' (or unknown) — suggest best civic class if any.
      final bestCivic = ranked.firstWhere(
        (e) => _labelToCategory.containsKey(e.key),
        orElse: () => const MapEntry('pothole', 0.0),
      );
      category = _labelToCategory[bestCivic.key] ?? 'pothole';
    }

    final severity = _severityFor(top.value, isUncertain);

    return TfliteClassification(
      category: category,
      severity: severity,
      isUncertain: isUncertain,
      confidence: top.value,
      modelLabel: top.key,
      scores: scores,
    );
  }

  static int _severityFor(double confidence, bool uncertain) {
    if (uncertain) return 1;
    // Simple confidence->severity heuristic (user can override in UI).
    if (confidence >= 0.85) return 4;
    if (confidence >= 0.70) return 3;
    return 2;
  }

  void close() {
    _interpreter?.close();
    _interpreter = null;
    _loadAttempted = false;
  }
}
