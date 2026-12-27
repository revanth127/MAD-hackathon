/// Priority list: tickets ranked by priority with "why ranked" explanation.
library;

import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/config/sample_wards.dart';
import 'package:wardwatch/core/models/ticket.dart';
import 'package:wardwatch/core/priority.dart';
import 'package:wardwatch/core/supabase.dart';

class PriorityScreen extends StatefulWidget {
  const PriorityScreen({super.key});

  @override
  State<PriorityScreen> createState() => _PriorityScreenState();
}

class _PriorityScreenState extends State<PriorityScreen> {
  bool _loading = true;
  String? _error;
  List<_Ranked> _items = <_Ranked>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final tickets = await WardWatchSupabase.instance.getTickets();
      final now = DateTime.now();
      final ranked = tickets.map((t) {
        final near = isNearSensitivePoint(t.lat, t.lon);
        final ex = explainPriority(t, now: now, nearSchoolOrStreetlight: near);
        return _Ranked(t, ex);
      }).toList();
      ranked.sort((a, b) => b.explanation.score.compareTo(a.explanation.score));
      setState(() { _items = ranked; _loading = false; });
    } catch (e) {
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Priority list')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Error: $_error'), TextButton(onPressed: _load, child: const Text('Retry'))]))
              : _items.isEmpty
                  ? const Center(child: Text('No tickets yet. Submit a report to see priorities.'))
                  : ListView.builder(
                      itemCount: _items.length,
                      itemBuilder: (context, i) {
                        final r = _items[i];
                        final ward = wardForLocation(r.ticket.lat, r.ticket.lon);
                        return Card(
                          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: ListTile(
                            leading: CircleAvatar(child: Text('${r.explanation.score}')),
                            title: Text('${r.ticket.category} • ${r.ticket.status.name}'),
                            subtitle: Text('Ward: $ward\nWhy: ${r.explanation.reasons.join('; ')}'),
                            isThreeLine: true,
                          ),
                        );
                      },
                    ),
    );
  }
}

class _Ranked {
  _Ranked(this.ticket, this.explanation);
  final Ticket ticket;
  final PriorityExplanation explanation;
}
