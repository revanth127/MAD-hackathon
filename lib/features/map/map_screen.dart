/// Map screen: category filters, pins, heatmap (circle intensity), ward stats.
library;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/config/categories.dart';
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await WardWatchSupabase.instance.getTickets();
      setState(() {
        _all = t;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _error = '$e';
        _loading = false;
      });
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

  Map<String, int> _countsByCategory(List<Ticket> list) {
    final m = <String, int>{};
    for (final c in kCategories) {
      m[c.id] = 0;
    }
    for (final t in list) {
      m[t.category] = (m[t.category] ?? 0) + 1;
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    final center = filtered.isNotEmpty
        ? LatLng(filtered.first.lat, filtered.first.lon)
        : const LatLng(12.9716, 77.5946); // default: Bengaluru
    final counts = _countsByCategory(filtered);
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
              ? Center(child: Text('Error: $_error'))
              : Column(
                  children: [
                    SizedBox(
                      height: 56,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        children: kCategories.map((c) {
                          final on = _enabled.contains(c.id);
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: FilterChip(
                              label: Text(c.label),
                              selected: on,
                              onSelected: (v) => setState(() {
                                if (v) {
                                  _enabled.add(c.id);
                                } else {
                                  _enabled.remove(c.id);
                                }
                              }),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    Expanded(
                      child: FlutterMap(
                        options: MapOptions(initialCenter: center, initialZoom: 13),
                        children: [
                          TileLayer(
                            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.example.wardwatch',
                          ),
                          // Heatmap-style intensity circles: size grows with count.
                          CircleLayer(
                            circles: counts.entries
                                .where((e) => e.value > 0)
                                .map((e) {
                                  final pts = filtered.where((t) => t.category == e.key).toList();
                                  if (pts.isEmpty) return null;
                                  final lat = pts.map((t) => t.lat).reduce((a, b) => a + b) / pts.length;
                                  final lon = pts.map((t) => t.lon).reduce((a, b) => a + b) / pts.length;
                                  return CircleMarker(
                                    point: LatLng(lat, lon),
                                    radius: (10 + e.value * 6).toDouble(),
                                    useRadiusInMeter: false,
                                    color: _colorFor(e.key).withAlpha(60),
                                    borderColor: _colorFor(e.key),
                                    borderStrokeWidth: 1,
                                  );
                                })
                                .whereType<CircleMarker>()
                                .toList(),
                          ),
                          MarkerLayer(
                            markers: filtered
                                .map(
                                  (t) => Marker(
                                    point: LatLng(t.lat, t.lon),
                                    width: 36,
                                    height: 36,
                                    child: Icon(Icons.location_pin, color: _colorFor(t.category), size: 32),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Ward stats: ${filtered.length} tickets (open $openCount, confirmed $confirmedCount)'),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: kCategories
                                .map((c) => Text('${c.label}: ${counts[c.id] ?? 0}', style: const TextStyle(fontSize: 12)))
                                .toList(),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}
