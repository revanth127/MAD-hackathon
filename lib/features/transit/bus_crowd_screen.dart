/// Bus crowd check-in: several sample stops, crowd status, time since last check-in.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/models/bus_check_in.dart';
import 'package:wardwatch/core/supabase.dart';

/// Sample stops (LABELLED SAMPLE DATA).
const List<Map<String, String>> kSampleStops = [
  {'id': 'STOP-1', 'name': 'Majestic (sample)'},
  {'id': 'STOP-2', 'name': 'Indiranagar 100ft Rd (sample)'},
  {'id': 'STOP-3', 'name': 'Koramangala BDA (sample)'},
  {'id': 'STOP-4', 'name': 'Jayanagar 4th Block (sample)'},
  {'id': 'STOP-5', 'name': 'Yelahanka New Town (sample)'},
];

class BusCrowdScreen extends StatefulWidget {
  const BusCrowdScreen({super.key});

  @override
  State<BusCrowdScreen> createState() => _BusCrowdScreenState();
}

class _BusCrowdScreenState extends State<BusCrowdScreen> {
  String _stopId = kSampleStops.first['id']!;
  BusLevel _level = BusLevel.moderate;
  List<BusCheckIn> _items = <BusCheckIn>[];
  bool _loading = true;
  String? _error;
  String _status = '';
  Timer? _timer;

  StreamSubscription<List<Map<String, dynamic>>>? _rtSub;

  @override
  void initState() {
    super.initState();
    _load();
    final stream = WardWatchSupabase.busCheckinsStream();
    if (stream != null) {
      _rtSub = stream.listen((rows) {
        final now = DateTime.now();
        final active = rows.map((r) => BusCheckIn(
          id: r['id'] as String,
          stopId: r['stop_id'] as String,
          userId: r['user_id'] as String,
          level: switch (r['level'] as String) { 'moderate' => BusLevel.moderate, 'overcrowded' => BusLevel.overcrowded, _ => BusLevel.low },
          createdAt: DateTime.parse(r['created_at'] as String),
          expiresAt: DateTime.parse(r['expires_at'] as String),
        )).where((r) => !r.isExpired(now)).toList()
          ..sort((a,b)=>b.createdAt.compareTo(a.createdAt));
        if (mounted) setState(() { _items = active; _loading = false; });
      }, onError: (_) { /* fall back to polling */ });
    } else {
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load(silent: true));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rtSub?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() { _loading = true; _error = null; });
    try {
      final rows = await WardWatchSupabase.instance.getBusCheckIns();
      final now = DateTime.now();
      final active = rows.where((r) => !r.isExpired(now)).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      setState(() {
        _items = active;
        _loading = false;
      });
    } catch (e) {
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  Future<void> _submit() async {
    try {
      await WardWatchSupabase.instance.checkBusCrowd(stopId: _stopId, level: _level);
      setState(() => _status = 'Check-in recorded (expires in 30 min).');
      await _load();
    } catch (e) {
      setState(() => _status = 'Submit failed: $e');
    }
  }

  String _since(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return '${d.inSeconds}s ago';
    if (d.inHours < 1) return '${d.inMinutes}m ago';
    return '${d.inHours}h ${d.inMinutes % 60}m ago';
  }

  BusCheckIn? _latestFor(String stopId) {
    for (final it in _items) {
      if (it.stopId == stopId) return it;
    }
    return null;
  }

  Color _levelColor(BusLevel? l) {
    switch (l) {
      case BusLevel.low:
        return Colors.green;
      case BusLevel.moderate:
        return Colors.orange;
      case BusLevel.overcrowded:
        return Colors.red;
      case null:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bus crowd check-in')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Error: $_error'), TextButton(onPressed: _load, child: const Text('Retry'))]))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text('Sample stops (labelled sample data):', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    for (final s in kSampleStops)
                      Card(
                        child: ListTile(
                          leading: CircleAvatar(backgroundColor: _levelColor(_latestFor(s['id']!)?.level), child: const Icon(Icons.directions_bus, color: Colors.white)),
                          title: Text(s['name']!),
                          subtitle: Text(() {
                            final latest = _latestFor(s['id']!);
                            if (latest == null) return '${s['id']} • No recent check-in';
                            return '${s['id']} • ${latest.level.name} • ${_since(latest.createdAt)} (exp ${_since(latest.expiresAt).replaceAll('ago', 'left')})';
                          }()),
                        ),
                      ),
                    const Divider(),
                    DropdownButtonFormField<String>(
                      initialValue: _stopId,
                      decoration: const InputDecoration(labelText: 'Stop'),
                      items: kSampleStops.map((s) => DropdownMenuItem<String>(value: s['id']!, child: Text('${s['name']} (${s['id']})'))).toList(),
                      onChanged: (v) => setState(() => _stopId = v ?? _stopId),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<BusLevel>(
                      initialValue: _level,
                      decoration: const InputDecoration(labelText: 'Crowd level'),
                      items: BusLevel.values.map((l) => DropdownMenuItem<BusLevel>(value: l, child: Text(l.name))).toList(),
                      onChanged: (v) => setState(() => _level = v ?? _level),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton(onPressed: _submit, child: const Text('Check in')),
                    const SizedBox(height: 8),
                    Text(_status),
                    const SizedBox(height: 8),
                    const Text('Active check-ins (< 30 min). Polling fallback; Realtime needs Supabase keys.', style: TextStyle(fontSize: 12)),
                  ],
                ),
    );
  }
}
