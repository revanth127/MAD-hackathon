/// Camera report flow: photo, on-device category+severity (user can correct),
/// GPS + timestamp, submit or queue offline. Reporter-owned.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/classifier.dart';
import 'package:wardwatch/core/config/categories.dart';
import 'package:wardwatch/core/supabase.dart';
import 'package:wardwatch/core/report_id.dart';
import 'package:wardwatch/ml/mock_classifier.dart';
import 'package:wardwatch/ml/tflite_classifier.dart';

import 'offline_queue.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  late final Classifier _classifier = kIsWeb ? const MockClassifier() : TfliteClassifier();
  final ImagePicker _picker = ImagePicker();

  String? _photoPath;
  String _category = kCategories.first.id;
  int _severity = 3;
  double? _lat;
  double? _lon;
  double? _accuracy;
  bool _busy = false;
  String _status = '';

  Future<void> _takePhoto() async {
    setState(() => _busy = true);
    try {
      if (kIsWeb) {
        // Web mock (labelled): camera/GPS plugins are limited on web.
        const mockPath = 'web-mock-photo.jpg';
        final cls = await _classifier.classify(mockPath);
        final cat = kCategories.any((c) => c.id == cls.category) ? cls.category : kCategories.first.id;
        setState(() {
          _photoPath = mockPath;
          _category = cat;
          _severity = cls.severity.clamp(1, 5);
          _lat = 12.9716;
          _lon = 77.5946;
          _accuracy = 12.0;
          _status = 'Web mock photo + GPS used (labelled mock). Category/severity suggested by MockClassifier.';
        });
        return;
      }
      final photo = await _picker.pickImage(source: ImageSource.camera);
      if (photo == null) {
        setState(() => _status = 'Photo cancelled.');
        return;
      }
      String photoRef = photo.path;
      if (WardWatchSupabase.hasRealConfig) {
        try {
          final bytes = await photo.readAsBytes();
          final name = 'report-${DateTime.now().microsecondsSinceEpoch}.jpg';
          photoRef = await WardWatchSupabase.uploadPhoto(bucket: 'ticket-photos', objectName: name, bytes: bytes, contentType: 'image/jpeg');
        } catch (_) {
          photoRef = photo.path; // fallback to local path
        }
      }
      final cls = await _classifier.classify(photo.path);
      final cat = kCategories.any((c) => c.id == cls.category) ? cls.category : kCategories.first.id;
      final uncertain = cls is TfliteClassification && cls.isUncertain;
      setState(() {
        _photoPath = photoRef;
        _category = cat;
        _severity = cls.severity.clamp(1, 5);
        _status = uncertain
            ? 'Photo captured. Classifier uncertain (low confidence) — please confirm category/severity.'
            : 'Photo captured. Category/severity suggested (you can correct).';
      });
      await _getGps();
    } catch (e) {
      // Fallback mock so web/demo still works.
      setState(() {
        _photoPath = _photoPath ?? 'mock-photo.jpg';
        _lat = _lat ?? 12.9716;
        _lon = _lon ?? 77.5946;
        _accuracy = _accuracy ?? 20.0;
        _status = 'Camera/GPS unavailable ($e). Using labelled mock values.';
      });
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _getGps() async {
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        setState(() => _status = 'Location services disabled.');
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        setState(() => _status = 'Location permission denied.');
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      setState(() {
        _lat = pos.latitude;
        _lon = pos.longitude;
        _accuracy = pos.accuracy;
      });
    } catch (e) {
      setState(() => _status = 'GPS error: $e');
    }
  }

  Future<void> _submit() async {
    if (_lat == null || _lon == null || _accuracy == null) {
      setState(() => _status = 'GPS fix required before submit.');
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Submitting...';
    });
    final clientId = newReportId();
    try {
      final ticket = await WardWatchSupabase.instance.submitReport(
        category: _category,
        severity: _severity,
        lat: _lat!,
        lon: _lon!,
        accuracy: _accuracy!,
        photoUrl: _photoPath,
        reporterId: WardWatchSupabase.currentUserId ?? 'mock-reporter',
        clientId: clientId,
      );
      setState(() => _status = 'Submitted. Ticket ${ticket.id} (${ticket.status.name}), upvotes ${ticket.upvotes}.');
    } catch (e) {
      await OfflineQueue.instance.enqueue(
        category: _category,
        severity: _severity,
        lat: _lat!,
        lon: _lon!,
        accuracy: _accuracy!,
        photoUrl: _photoPath,
        reporterId: WardWatchSupabase.currentUserId ?? 'mock-reporter',
        clientId: clientId,
      );
      setState(() => _status = 'Submit failed ($e). Queued offline (client-generated id). Use Sync to retry.');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _sync() async {
    setState(() {
      _busy = true;
      _status = 'Syncing queued reports...';
    });
    try {
      final n = await OfflineQueue.instance.sync();
      setState(() => _status = 'Synced $n queued report(s).');
    } catch (e) {
      setState(() => _status = 'Sync failed: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Report an issue')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ElevatedButton.icon(
            onPressed: _busy ? null : _takePhoto,
            icon: const Icon(Icons.camera_alt),
            label: const Text('Take photo'),
          ),
          const SizedBox(height: 8),
          Text(_photoPath == null ? 'No photo yet.' : 'Photo: $_photoPath'),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Category (you can correct)'),
            items: kCategories
                .map((c) => DropdownMenuItem<String>(value: c.id, child: Text(c.label)))
                .toList(),
            onChanged: _busy ? null : (v) => setState(() => _category = v ?? _category),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text('Severity: '),
              DropdownButton<int>(
                value: _severity,
                items: [1, 2, 3, 4, 5]
                    .map((s) => DropdownMenuItem<int>(value: s, child: Text('$s')))
                    .toList(),
                onChanged: _busy ? null : (v) => setState(() => _severity = v ?? _severity),
              ),
              const Spacer(),
              Text(_lat == null ? 'No GPS' : 'GPS ${_lat!.toStringAsFixed(4)}, ${_lon!.toStringAsFixed(4)} (±${_accuracy!.toStringAsFixed(0)}m)'),
            ],
          ),
          const SizedBox(height: 8),
          Text('Timestamp: ${DateTime.now().toIso8601String()}'),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _busy ? null : _submit,
            child: const Text('Submit'),
          ),
          OutlinedButton(
            onPressed: _busy ? null : _sync,
            child: const Text('Sync offline queue'),
          ),
          const SizedBox(height: 12),
          Text(_status),
          const SizedBox(height: 8),
          const Text(
            'Note: photo upload and real TFLite classifier are mocked/labelled (Needs me).',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
