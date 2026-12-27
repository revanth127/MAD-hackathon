/// Ticket details with status history.
library;

import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/config/sample_wards.dart';
import 'package:wardwatch/core/models/ticket.dart';
import 'package:wardwatch/core/priority.dart';
import 'package:wardwatch/core/supabase.dart';

class TicketDetailScreen extends StatefulWidget {
  const TicketDetailScreen({super.key, required this.ticket});
  final Ticket ticket;

  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _history = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final h = await WardWatchSupabase.instance.getStatusHistory(widget.ticket.id);
      setState(() { _history = h; _loading = false; });
    } catch (e) {
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ticket;
    final near = isNearSensitivePoint(t.lat, t.lon);
    final ex = explainPriority(t, now: DateTime.now(), nearSchoolOrStreetlight: near);
    final ward = wardForLocation(t.lat, t.lon);
    return Scaffold(
      appBar: AppBar(title: const Text('Ticket details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('${t.category} (${t.status.name})', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text('ID: ${t.id}'),
          Text('Severity: ${t.severity}   Upvotes: ${t.upvotes}'),
          Text('Location: ${t.lat.toStringAsFixed(5)}, ${t.lon.toStringAsFixed(5)} (±${t.accuracy.toStringAsFixed(0)}m)'),
          Text('Ward (sample): $ward'),
          Text('Reporter: ${t.reporterId}'),
          Text('Created: ${t.createdAt.toLocal()}'),
          Text('Updated: ${t.updatedAt.toLocal()}'),
          const SizedBox(height: 12),
          Text('Priority: ${ex.score}', style: const TextStyle(fontWeight: FontWeight.bold)),
          for (final r in ex.reasons) Text('• $r'),
          const Divider(height: 24),
          const Text('Status history', style: TextStyle(fontWeight: FontWeight.bold)),
          if (_loading) const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())
          else if (_error != null) Text('Error: $_error')
          else if (_history.isEmpty) const Text('No history recorded yet.')
          else for (final h in _history) Text('${h['at']}: ${h['status']}'),
        ],
      ),
    );
  }
}
