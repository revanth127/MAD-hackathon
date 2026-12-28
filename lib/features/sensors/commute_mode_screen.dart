/// Commute mode: accelerometer spikes + GPS speed => *suggested* pothole the
/// user confirms. Lowest priority (sensors-owned).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'package:wardwatch/core/supabase.dart';

class CommuteModeScreen extends StatefulWidget {
  const CommuteModeScreen({super.key});

  @override
  State<CommuteModeScreen> createState() => _CommuteModeScreenState();
}

class _CommuteModeScreenState extends State<CommuteModeScreen> {
  StreamSubscription<AccelerometerEvent>? _accSub;
  bool _running = false;
  String _status = 'Stopped.';
  double _lastMagnitude = 0;
  Position? _lastPosition;

  // Tunables: spike threshold (m/s^2 above gravity) and minimum speed (m/s).
  static const double _spikeThreshold = 18.0;
  static const double _minSpeedMps = 2.0; // ~7 km/h

  void _start() {
    if (kIsWeb) {
      setState(() { _running = true; _status = 'Web mock mode: use "Simulate bump" (sensors limited on web).'; });
      return;
    }
    _accSub?.cancel();
    _accSub = accelerometerEventStream().listen(_onAccel);
    setState(() {
      _running = true;
      _status = 'Listening for bumps (suggestions only)...';
    });
  }

  Future<void> _simulateBump() async {
    // Labelled web/demo mock.
    _lastMagnitude = 22.0;
    _lastPosition = null;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Suggested pothole detected (mock)'),
        content: const Text('Simulated spike 22.0 m/s² at ~18 km/h near 12.9716,77.5946 (labelled mock). Confirm to report?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Dismiss')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm report')),
        ],
      ),
    );
    if (confirm == true) {
      await WardWatchSupabase.instance.submitReport(category: 'pothole', severity: 2, lat: 12.9716, lon: 77.5946, accuracy: 15, photoUrl: null, reporterId: WardWatchSupabase.currentUserId ?? 'mock-reporter', clientId: 'commute-web-${DateTime.now().microsecondsSinceEpoch}');
      if (mounted) setState(() => _status = 'Suggested pothole reported (mock).');
    } else {
      if (mounted) setState(() => _status = 'Suggestion dismissed.');
    }
  }

  void _stop() {
    _accSub?.cancel();
    _accSub = null;
    setState(() {
      _running = false;
      _status = 'Stopped.';
    });
  }

  Future<void> _onAccel(AccelerometerEvent e) async {
    final mag = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
    _lastMagnitude = mag;
    if (mag < _spikeThreshold) return;
    // Spike detected; check speed.
    try {
      final pos = await Geolocator.getCurrentPosition();
      _lastPosition = pos;
      final speed = pos.speed; // m/s
      if (speed < _minSpeedMps) {
        return; // moving too slowly; ignore
      }
      if (!mounted) return;
      _accSub?.pause();
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Suggested pothole detected'),
          content: Text(
            'Spike ${mag.toStringAsFixed(1)} m/s² at speed ${(speed * 3.6).toStringAsFixed(1)} km/h.\n'
            'Location ${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)} (±${pos.accuracy.toStringAsFixed(0)}m).\n\n'
            'This is a SUGGESTION (lowest priority). Confirm to report as pothole?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Dismiss')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm report')),
          ],
        ),
      );
      if (confirm == true) {
        await WardWatchSupabase.instance.submitReport(
          category: 'pothole',
          severity: 2, // lowest-priority suggestion
          lat: pos.latitude,
          lon: pos.longitude,
          accuracy: pos.accuracy,
          photoUrl: null,
          reporterId: WardWatchSupabase.currentUserId ?? 'mock-reporter',
          clientId: 'commute-${DateTime.now().microsecondsSinceEpoch}',
        );
        if (mounted) setState(() => _status = 'Suggested pothole reported (severity 2, lowest priority).');
      } else {
        if (mounted) setState(() => _status = 'Suggestion dismissed.');
      }
      _accSub?.resume();
    } catch (e) {
      if (mounted) setState(() => _status = 'Sensor/GPS error: $e');
    }
  }

  @override
  void dispose() {
    _accSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Commute mode (suggestions)')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Detects accelerometer spikes + GPS speed and suggests a pothole. '
              'You must confirm. Lowest priority feature.',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                ElevatedButton(onPressed: _running ? null : _start, child: const Text('Start')),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: _running ? _stop : null, child: const Text('Stop')),
                const SizedBox(width: 8),
                if (kIsWeb) OutlinedButton(onPressed: _simulateBump, child: const Text('Simulate bump (web mock)')),
              ],
            ),
            const SizedBox(height: 16),
            Text('Status: $_status'),
            Text('Last magnitude: ${_lastMagnitude.toStringAsFixed(2)} m/s²'),
            if (_lastPosition != null)
              Text('Last GPS: ${_lastPosition!.latitude.toStringAsFixed(5)}, ${_lastPosition!.longitude.toStringAsFixed(5)}'),
            const Spacer(),
            const Text('Note: uses real sensors when available; on desktop/emulator may not emit events.',
                style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
