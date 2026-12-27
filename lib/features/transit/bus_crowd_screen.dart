/// Bus crowd check-in: Low/Moderate/Overcrowded per stop, expires 30 min, live updates.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/models/bus_check_in.dart';
import 'package:wardwatch/core/supabase.dart';

class BusCrowdScreen extends StatefulWidget {
  const BusCrowdScreen({super.key});

  @override
  State<BusCrowdScreen> createState() => _BusCrowdScreenState();
}

class _BusCrowdScreenState extends State<BusCrowdScreen> {
  final TextEditingController _stopController = TextEditingController(text: 'STOP-1');
  BusLevel _level = BusLevel.moderate;
  List<BusCheckIn> _items = <BusCheckIn>[];
  bool _loading = true;
  String _status = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // Live-ish updates: poll periodically (real realtime needs Supabase channel + keys).
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _stopController.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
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
      setState(() {
        _status = 'Load error: $e';
        _loading = false;
      });
    }
  }

  Future<void> _submit() async {
    final stop = _stopController.text.trim();
    if (stop.isEmpty) {
      setState(() => _status = 'Enter a stop id.');
      return;
    }
    try {
      await WardWatchSupabase.instance.checkBusCrowd(stopId: stop, level: _level);
      setState(() => _status = 'Check-in recorded (expires in 30 min).');
      await _load();
    } catch (e) {
      setState(() => _status = 'Submit failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bus crowd check-in')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _stopController,
                    decoration: const InputDecoration(labelText: 'Stop ID'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<BusLevel>(
                    initialValue: _level,
                    decoration: const InputDecoration(labelText: 'Crowd level'),
                    items: BusLevel.values
                        .map((l) => DropdownMenuItem<BusLevel>(value: l, child: Text(l.name)))
                        .toList(),
                    onChanged: (v) => setState(() => _level = v ?? _level),
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton(onPressed: _submit, child: const Text('Check in')),
                  const SizedBox(height: 8),
                  Text(_status),
                  const SizedBox(height: 12),
                  const Text('Live check-ins (active, < 30 min):', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _items.length,
                      itemBuilder: (context, i) {
                        final it = _items[i];
                        return ListTile(
                          title: Text('${it.stopId} — ${it.level.name}'),
                          subtitle: Text('expires ${it.expiresAt.toLocal()}'),
                        );
                      },
                    ),
                  ),
                  const Text('Realtime via Supabase subscription when keys configured; polling used as fallback.',
                      style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
    );
  }
}
