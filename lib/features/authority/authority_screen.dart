/// Authority dashboard and Proof-of-Fix flow (authority-owned).
/// Filters: status, ward, category. Live camera only, distance/accuracy checks.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/config/categories.dart';
import 'package:wardwatch/core/config/sample_wards.dart';
import 'package:wardwatch/core/models/ticket.dart';
import 'package:wardwatch/core/supabase.dart';

class AuthorityScreen extends StatefulWidget {
  const AuthorityScreen({super.key});

  @override
  State<AuthorityScreen> createState() => _AuthorityScreenState();
}

class _AuthorityScreenState extends State<AuthorityScreen> {
  final ImagePicker _picker = ImagePicker();
  List<Ticket> _tickets = <Ticket>[];
  bool _loading = true;
  String? _error;
  String _status = '';
  String get _authorityId => WardWatchSupabase.currentUserId ?? 'mock-authority'; // mock fallback

  String _statusFilter = 'all';
  String _categoryFilter = 'all';
  String _wardFilter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final t = await WardWatchSupabase.instance.getTickets();
      setState(() { _tickets = t; _loading = false; });
    } catch (e) {
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  double _distanceMeters(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) * math.cos(lat2 * math.pi / 180.0) * math.sin(dLon / 2) * math.sin(dLon / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  Future<void> _proofOfFix(Ticket ticket) async {
    String photoPath;
    double lat;
    double lon;
    double accuracy;
    if (kIsWeb) {
      // Web mock (labelled): simulate a live camera capture + GPS near the ticket.
      photoPath = 'web-live-mock-photo.jpg';
      lat = ticket.lat;
      lon = ticket.lon;
      accuracy = 10.0;
      setState(() => _status = 'Using web mock camera/GPS (labelled) for proof.');
    } else {
      final photo = await _picker.pickImage(source: ImageSource.camera); // live camera only
      if (photo == null) return;
      photoPath = photo.path;
      if (WardWatchSupabase.hasRealConfig) {
        try {
          final bytes = await photo.readAsBytes();
          final name = 'proof-${DateTime.now().microsecondsSinceEpoch}.jpg';
          photoPath = await WardWatchSupabase.uploadPhoto(bucket: 'proof-photos', objectName: name, bytes: bytes, contentType: 'image/jpeg');
        } catch (_) {
          photoPath = photo.path;
        }
      }
      try {
        final pos = await Geolocator.getCurrentPosition();
        lat = pos.latitude;
        lon = pos.longitude;
        accuracy = pos.accuracy;
      } catch (e) {
        setState(() => _status = 'GPS required for proof: $e');
        return;
      }
    }
    final dist = _distanceMeters(ticket.lat, ticket.lon, lat, lon);
    if (dist > 10) { setState(() => _status = 'Rejected: ${dist.toStringAsFixed(1)}m away (must be within 10m).'); return; }
    if (accuracy > 50) { setState(() => _status = 'Rejected: poor GPS accuracy ${accuracy.toStringAsFixed(1)}m (must be <= 50m).'); return; }
    try {
      await WardWatchSupabase.instance.closeTicket(
        ticketId: ticket.id, photoUrl: photoPath, lat: lat, lon: lon, accuracy: accuracy, authorityId: _authorityId, liveCamera: true);
      setState(() => _status = 'Proof submitted for ${ticket.id}. Status -> pending_confirmation.');
      await _load();
    } catch (e) {
      setState(() => _status = 'Close failed (server enforces rules): $e');
    }
  }

  Future<void> _confirm(Ticket ticket) async {
    try { await WardWatchSupabase.instance.confirmFix(ticket.id); setState(() => _status = 'Ticket ${ticket.id} confirmed fixed.'); await _load(); } catch (e) { setState(() => _status = 'Confirm failed: $e'); }
  }
  Future<void> _reopen(Ticket ticket) async {
    try { await WardWatchSupabase.instance.reopenTicket(ticket.id); setState(() => _status = 'Ticket ${ticket.id} reopened.'); await _load(); } catch (e) { setState(() => _status = 'Reopen failed: $e'); }
  }

  List<Ticket> get _filtered {
    return _tickets.where((t) {
      if (_statusFilter != 'all' && t.status.name != _statusFilter) return false;
      if (_categoryFilter != 'all' && t.category != _categoryFilter) return false;
      if (_wardFilter != 'all' && wardForLocation(t.lat, t.lon) != _wardFilter) return false;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    return Scaffold(
      appBar: AppBar(title: const Text('Authority dashboard')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Error: $_error'), TextButton(onPressed: _load, child: const Text('Retry'))]))
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        DropdownButton<String>(value: _statusFilter, items: const [
                          DropdownMenuItem(value: 'all', child: Text('All statuses')),
                          DropdownMenuItem(value: 'open', child: Text('open')),
                          DropdownMenuItem(value: 'pending_confirmation', child: Text('pending_confirmation')),
                          DropdownMenuItem(value: 'confirmed', child: Text('confirmed')),
                          DropdownMenuItem(value: 'rejected', child: Text('rejected')),
                        ], onChanged: (v) => setState(() => _statusFilter = v ?? 'all')),
                        DropdownButton<String>(value: _categoryFilter, items: [
                          const DropdownMenuItem(value: 'all', child: Text('All categories')),
                          ...kCategories.map((c) => DropdownMenuItem(value: c.id, child: Text(c.label))),
                        ], onChanged: (v) => setState(() => _categoryFilter = v ?? 'all')),
                        DropdownButton<String>(value: _wardFilter, items: [
                          const DropdownMenuItem(value: 'all', child: Text('All wards')),
                          ...kSampleWards.map((w) => DropdownMenuItem(value: w.name, child: Text(w.id))),
                          const DropdownMenuItem(value: 'Outside sample wards', child: Text('Outside sample wards')),
                        ], onChanged: (v) => setState(() => _wardFilter = v ?? 'all')),
                      ]),
                    ),
                    if (_status.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(_status)),
                    Expanded(
                      child: items.isEmpty
                          ? const Center(child: Text('No tickets match these filters.'))
                          : ListView.builder(
                              itemCount: items.length,
                              itemBuilder: (context, i) {
                                final t = items[i];
                                final ward = wardForLocation(t.lat, t.lon);
                                return Card(
                                  child: ListTile(
                                    title: Text('${t.category} • ${t.status.name}'),
                                    subtitle: Text('id ${t.id} • sev ${t.severity} • upvotes ${t.upvotes}\n$ward'),
                                    isThreeLine: true,
                                    trailing: t.status == TicketStatus.open
                                        ? ElevatedButton(onPressed: () => _proofOfFix(t), child: const Text('Close (live)'))
                                        : t.status == TicketStatus.pending_confirmation
                                            ? Wrap(spacing: 4, children: [
                                                TextButton(onPressed: () => _confirm(t), child: const Text('Confirm')),
                                                TextButton(onPressed: () => _reopen(t), child: const Text('Reopen')),
                                              ])
                                            : null,
                                  ),
                                );
                              },
                            ),
                    ),
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text('Live camera only. Distance/accuracy enforced. Wards are SAMPLE data. Auth is mocked.', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
    );
  }
}
