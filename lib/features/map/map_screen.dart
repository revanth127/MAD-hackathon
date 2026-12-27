/// Map screen: heatmap + ward-wise stats (sample wards labelled).
library;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/config/categories.dart';
import 'package:wardwatch/core/config/sample_wards.dart';
import 'package:wardwatch/core/models/ticket.dart';
import 'package:wardwatch/core/supabase.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  List<Ticket> _all = <Ticket>[];
  final Set<String> _enabled = kCategories.map((c) => c.id).toSet();
  bool _loading = true;
  String? _error;
  bool _showHeatmap = true;
  bool _showPins = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final t = await WardWatchSupabase.instance.getTickets();
      setState(() { _all = t; _loading = false; });
    } catch (e) {
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  List<Ticket> get _filtered => _all.where((t) => _enabled.contains(t.category)).toList();

  Color _colorFor(String category) {
    const colors = <String, Color>{
      'pothole': Colors.red,
      'damaged_road': Colors.orange,
      'drainage_sewage': Colors.brown,
      'stagnant_water': Colors.blue,
      'garbage_mosquito': Colors.green,
      'streetlight': Colors.amber,
      'bus_crowding': Colors.purple,
    };
    return colors[category] ?? Colors.grey;
  }

  /// Simple grid-binned heatmap (real heat visualization): bucket by ~0.005 deg.
  List<CircleMarker> _heatCircles(List<Ticket> pts) {
    final bins = <String, List<Ticket>>{};
    for (final t in pts) {
      final key = '${(t.lat / 0.005).floor()}_${(t.lon / 0.005).floor()}';
      bins.putIfAbsent(key, () => <Ticket>[]).add(t);
    }
    final maxCount = bins.values.fold<int>(0, (m, l) => l.length > m ? l.length : m);
    if (maxCount == 0) return const [];
    return bins.values.map((list) {
      final lat = list.map((t) => t.lat).reduce((a, b) => a + b) / list.length;
      final lon = list.map((t) => t.lon).reduce((a, b) => a + b) / list.length;
      final intensity = list.length / maxCount;
      final color = Color.lerp(Colors.yellow, Colors.red, intensity) ?? Colors.orange;
      return CircleMarker(
        point: LatLng(lat, lon),
        radius: 18 + (intensity * 28),
        useRadiusInMeter: false,
        color: color.withAlpha((80 + intensity * 100).round()),
        borderColor: color.withAlpha(180),
        borderStrokeWidth: 1,
      );
    }).toList();
  }

  Map<String, int> _countsByCategory(List<Ticket> list) {
    final m = <String, int>{};
    for (final c in kCategories) { m[c.id] = 0; }
    for (final t in list) { m[t.category] = (m[t.category] ?? 0) + 1; }
    return m;
  }

  Map<String, Map<String, int>> _wardStats(List<Ticket> list) {
    final out = <String, Map<String, int>>{};
    for (final w in kSampleWards) {
      out[w.name] = {'total': 0, 'open': 0, 'confirmed': 0};
    }
    out['Outside sample wards'] = {'total': 0, 'open': 0, 'confirmed': 0};
    for (final t in list) {
      final ward = wardForLocation(t.lat, t.lon);
      out.putIfAbsent(ward, () => {'total': 0, 'open': 0, 'confirmed': 0});
      out[ward]!['total'] = (out[ward]!['total'] ?? 0) + 1;
      if (t.status == TicketStatus.open) out[ward]!['open'] = (out[ward]!['open'] ?? 0) + 1;
      if (t.status == TicketStatus.confirmed) out[ward]!['confirmed'] = (out[ward]!['confirmed'] ?? 0) + 1;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    final center = filtered.isNotEmpty ? LatLng(filtered.first.lat, filtered.first.lon) : const LatLng(12.9716, 77.5946);
    final counts = _countsByCategory(filtered);
    final wardStats = _wardStats(filtered);
    final openCount = filtered.where((t) => t.status == TicketStatus.open).length;
    final confirmedCount = filtered.where((t) => t.status == TicketStatus.confirmed).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ward map'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Error: $_error'), TextButton(onPressed: _load, child: const Text('Retry'))]))
              : Column(
                  children: [
                    SizedBox(
                      height: 52,
                      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        children: kCategories.map((c) {
                          final on = _enabled.contains(c.id);
                          return Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FilterChip(label: Text(c.label), selected: on, onSelected: (v) => setState(() { v ? _enabled.add(c.id) : _enabled.remove(c.id); })));
                        }).toList()),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(children: [
                        FilterChip(label: const Text('Heatmap'), selected: _showHeatmap, onSelected: (v) => setState(() => _showHeatmap = v)),
                        const SizedBox(width: 8),
                        FilterChip(label: const Text('Pins'), selected: _showPins, onSelected: (v) => setState(() => _showPins = v)),
                        const Spacer(),
                        const Text('Ward data: SAMPLE', style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic)),
                      ]),
                    ),
                    Expanded(
                      child: FlutterMap(
                        options: MapOptions(initialCenter: center, initialZoom: 13),
                        children: [
                          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.example.wardwatch'),
                          if (_showHeatmap) CircleLayer(circles: _heatCircles(filtered)),
                          if (_showPins)
                            MarkerLayer(markers: filtered.map((t) => Marker(point: LatLng(t.lat, t.lon), width: 36, height: 36,
                              child: Tooltip(message: '${t.category} (${t.status.name})', child: Icon(Icons.location_pin, color: _colorFor(t.category), size: 32)))).toList()),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 170,
                      child: ListView(
                        padding: const EdgeInsets.all(10),
                        children: [
                          Text('Totals: ${filtered.length} tickets (open $openCount, confirmed $confirmedCount)', style: const TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          Wrap(spacing: 8, runSpacing: 4, children: kCategories.map((c) => Text('${c.label}: ${counts[c.id] ?? 0}', style: const TextStyle(fontSize: 12))).toList()),
                          const Divider(),
                          const Text('Ward-wise stats (SAMPLE wards):', style: TextStyle(fontWeight: FontWeight.bold)),
                          for (final e in wardStats.entries)
                            Text('${e.key}: total ${e.value['total']}, open ${e.value['open']}, confirmed ${e.value['confirmed']}', style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}
