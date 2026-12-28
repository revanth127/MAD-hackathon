/// CivicPin TFLite classifier (Tanay Tole / CivicPin).
///
/// Model: assets/models/civicpin_model.tflite
/// Labels: assets/models/labels.txt (file order preserved)
/// Preprocessing (per CivicPin docs/app code): 128x128 RGB, float32 0..1.
/// Resize: shrinkSmoothly (halve repeatedly, then final scale) as in
/// CivicIssueClassifier.java, approximated in Dart.
/// Output: 4-class softmax.
///
/// Label mapping to WardWatch categories:
///   Potholes          -> pothole
///   Garbage           -> garbage_mosquito
///   Water_Leak_Sewer  -> drainage_sewage
///   Others / confidence < 0.6 -> uncertain (user can change category)
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:wardwatch/core/classifier.dart';

import 'file_bytes.dart';

class TfliteClassification extends Classification {
  const TfliteClassification({
    required super.category,
    required super.severity,
    required this.isUncertain,
    required this.confidence,
    required this.modelLabel,
    required this.scores,
  });

  final bool isUncertain;
  final double confidence;
  final String modelLabel;
  final Map<String, double> scores;

  @override
  String toString() =>
      'TfliteClassification(category: $category, severity: $severity, '
      'isUncertain: $isUncertain, confidence: ${confidence.toStringAsFixed(3)}, '
      'modelLabel: $modelLabel)';
}

class TfliteClassifier implements Classifier {
  TfliteClassifier({
    this.modelAssetPath = 'assets/models/civicpin_model.tflite',
    this.labelsAssetPath = 'assets/models/labels.txt',
    this.uncertainConfidenceThreshold = 0.6,
    this.inputSize = 128,
    Interpreter? interpreter,
    List<String>? labels,
  })  : _interpreter = interpreter,
        _labels = labels;

  final String modelAssetPath;
  final String labelsAssetPath;
  final double uncertainConfidenceThreshold;
  final int inputSize;

  Interpreter? _interpreter;
  List<String>? _labels;
  bool _loadAttempted = false;

  static const Map<String, String> _labelToCategory = {
    'Potholes': 'pothole',
    'Garbage': 'garbage_mosquito',
    'Water_Leak_Sewer': 'drainage_sewage',
    // 'Others' => uncertain
  };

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
      _interpreter = null;
      _labels = null;
      // ignore: avoid_print
      print('TfliteClassifier: model not loaded ($e). Returning uncertain results.');
    }
  }

  Future<Interpreter> _loadInterpreter(InterpreterOptions options) async {
    final candidates = <String>{
      modelAssetPath,
      modelAssetPath.replaceFirst('assets/', ''),
      modelAssetPath.split('/').last,
      'civicpin_model.tflite',
      'assets/models/civicpin_model.tflite',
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
      return const ['Garbage', 'Water_Leak_Sewer', 'Potholes', 'Others'];
    }
  }

  static List<String> _parseLabels(String raw) {
    final labels = raw
        .split(RegExp(r'\r?\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .map((line) {
          // CivicPin format: "0 Garbage" -> "Garbage" (keep file order)
          final space = line.indexOf(' ');
          if (space > 0 && int.tryParse(line.substring(0, space)) != null) {
            return line.substring(space + 1).trim();
          }
          return line;
        })
        .toList();
    return labels.isEmpty
        ? const ['Garbage', 'Water_Leak_Sewer', 'Potholes', 'Others']
        : labels;
  }

  void _validateShape() {
    final i = _interpreter!;
    final inShape = i.getInputTensor(0).shape;
    final outShape = i.getOutputTensor(0).shape;
    if (inShape.length != 4 || inShape[1] != inputSize || inShape[2] != inputSize || inShape[3] != 3) {
      // ignore: avoid_print
      print('TfliteClassifier: unexpected input shape $inShape (expected [1,$inputSize,$inputSize,3])');
    }
    if (outShape.isEmpty || outShape.last != (_labels?.length ?? 4)) {
      // ignore: avoid_print
      print('TfliteClassifier: unexpected output shape $outShape for labels ${_labels?.length}');
    }
  }

  bool get isLoaded => _interpreter != null && _labels != null;
  List<String> get labels => List.unmodifiable(_labels ?? const ['Garbage', 'Water_Leak_Sewer', 'Potholes', 'Others']);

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

  /// Preprocess to match CivicPin: 128x128 RGB, float32 [0,1].
  /// Resize uses shrinkSmoothly approximation (progressive halving then final).
  Future<List<List<List<List<double>>>>> _preprocess(String imagePath) async {
    if (kIsWeb) {
      throw UnsupportedError('TfliteClassifier not supported on web; use MockClassifier.');
    }
    final bytes = await readImageBytes(imagePath);

    // Decode to an intermediate size for shrinkSmoothly approximation.
    final codec0 = await ui.instantiateImageCodec(bytes);
    final frame0 = await codec0.getNextFrame();
    final srcW = frame0.image.width;
    final srcH = frame0.image.height;
    frame0.image.dispose();

    // Halve until close to target, then final target size (matches shrinkSmoothly).
    int tw = srcW;
    int th = srcH;
    while (tw >= 2 * inputSize && th >= 2 * inputSize) {
      tw = (tw / 2).floor();
      th = (th / 2).floor();
    }
    // Decode at intermediate then final; if already small just decode at target.
    Uint8List rgba;
    if (tw != srcW || th != srcH) {
      // intermediate decode
      final codecMid = await ui.instantiateImageCodec(bytes, targetWidth: tw, targetHeight: th);
      final frameMid = await codecMid.getNextFrame();
      final midData = await frameMid.image.toByteData(format: ui.ImageByteFormat.png);
      frameMid.image.dispose();
      final midBytes = midData!.buffer.asUint8List();
      final codecFinal = await ui.instantiateImageCodec(midBytes, targetWidth: inputSize, targetHeight: inputSize);
      final frameFinal = await codecFinal.getNextFrame();
      final bd = await frameFinal.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frameFinal.image.dispose();
      rgba = bd!.buffer.asUint8List();
    } else {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: inputSize, targetHeight: inputSize);
      final frame = await codec.getNextFrame();
      final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      rgba = bd!.buffer.asUint8List();
    }

    return [
      List.generate(inputSize, (y) {
        return List.generate(inputSize, (x) {
          final i = (y * inputSize + x) * 4;
          // Normalize to [0,1] as in CivicPin: r/255.0f
          return <double>[
            rgba[i].toDouble() / 255.0,
            rgba[i + 1].toDouble() / 255.0,
            rgba[i + 2].toDouble() / 255.0,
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

    final ranked = scores.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final top = ranked.isNotEmpty ? ranked[0] : const MapEntry('Others', 0.0);

    final isOthers = top.key == 'Others';
    final lowConfidence = top.value < uncertainConfidenceThreshold;
    final isUncertain = isOthers || lowConfidence;

    String category;
    if (_labelToCategory.containsKey(top.key)) {
      category = _labelToCategory[top.key]!;
    } else {
      // Others or unknown: suggest best mapped civic class if any, else pothole placeholder.
      final bestCivic = ranked.firstWhere(
        (e) => _labelToCategory.containsKey(e.key),
        orElse: () => const MapEntry('Potholes', 0.0),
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
