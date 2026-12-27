/// Authority dashboard and Proof-of-Fix flow (authority-owned).
/// Rules: live camera only (no gallery), distance and accuracy checks,
/// citizen confirmation screen. Server enforces close_ticket too.
library;

import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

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
  String _status = '';
  final String _authorityId = 'mock-authority'; // labelled mock (no auth configured)

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final t = await WardWatchSupabase.instance.getTickets();
      setState(() {
        _tickets = t;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _status = 'Load error: $e';
        _loading = false;
      });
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
    // Live camera only (no gallery). image_picker camera source captures live.
    final photo = await _picker.pickImage(source: ImageSource.camera);
    if (photo == null) return;

    Position pos;
    try {
      pos = await Geolocator.getCurrentPosition();
    } catch (e) {
      setState(() => _status = 'GPS required for proof: $e');
      return;
    }

    final dist = _distanceMeters(ticket.lat, ticket.lon, pos.latitude, pos.longitude);
    if (dist > 10) {
      setState(() => _status = 'Rejected: you are ${dist.toStringAsFixed(1)}m away (must be within 10m).');
      return;
    }
    if (pos.accuracy > 50) {
      setState(() => _status = 'Rejected: poor GPS accuracy ${pos.accuracy.toStringAsFixed(1)}m (must be <= 50m).');
      return;
    }

    try {
      await WardWatchSupabase.instance.closeTicket(
        ticketId: ticket.id,
        photoUrl: photo.path,
        lat: pos.latitude,
        lon: pos.longitude,
        accuracy: pos.accuracy,
        authorityId: _authorityId,
        liveCamera: true,
      );
      setState(() => _status = 'Proof submitted for ${ticket.id}. Status -> pending_confirmation (citizen must confirm).');
      await _load();
    } catch (e) {
      setState(() => _status = 'Close failed (server enforces rules): $e');
    }
  }

  Future<void> _confirm(Ticket ticket) async {
    try {
      await WardWatchSupabase.instance.confirmFix(ticket.id);
      setState(() => _status = 'Ticket ${ticket.id} confirmed fixed.');
      await _load();
    } catch (e) {
      setState(() => _status = 'Confirm failed: $e');
    }
  }

  Future<void> _reopen(Ticket ticket) async {
    try {
      await WardWatchSupabase.instance.reopenTicket(ticket.id);
      setState(() => _status = 'Ticket ${ticket.id} reopened.');
      await _load();
    } catch (e) {
      setState(() => _status = 'Reopen failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _tickets.where((t) => t.status == TicketStatus.pending_confirmation).toList();
    final open = _tickets.where((t) => t.status == TicketStatus.open).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Authority / Proof-of-Fix')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(_status),
                const SizedBox(height: 8),
                const Text('Open tickets (close with live camera proof within 10m):',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                for (final t in open)
                  Card(
                    child: ListTile(
                      title: Text('${t.category} (sev ${t.severity})'),
                      subtitle: Text('id ${t.id} • ${t.lat.toStringAsFixed(4)},${t.lon.toStringAsFixed(4)} • upvotes ${t.upvotes}'),
                      trailing: ElevatedButton(
                        onPressed: () => _proofOfFix(t),
                        child: const Text('Close (live photo)'),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                const Text('Pending confirmation (citizen confirms or reopens):',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                for (final t in pending)
                  Card(
                    child: ListTile(
                      title: Text('${t.category} (sev ${t.severity})'),
                      subtitle: Text('id ${t.id} • awaiting citizen confirmation'),
                      trailing: Wrap(
                        spacing: 8,
                        children: [
                          TextButton(onPressed: () => _confirm(t), child: const Text('Confirm')),
                          TextButton(onPressed: () => _reopen(t), child: const Text('Reopen')),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Note: gallery upload is not offered (live camera only). Distance/accuracy enforced client+server. '
                  'Auth/authority role is mocked (Needs me: real Supabase auth).',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
    );
  }
}
