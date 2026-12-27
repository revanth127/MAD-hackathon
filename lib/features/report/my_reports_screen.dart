/// "My reports" list (mock reporter).
library;

import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/core/models/ticket.dart';
import 'package:wardwatch/core/supabase.dart';

import 'ticket_detail_screen.dart';

class MyReportsScreen extends StatefulWidget {
  const MyReportsScreen({super.key});

  @override
  State<MyReportsScreen> createState() => _MyReportsScreenState();
}

class _MyReportsScreenState extends State<MyReportsScreen> {
  bool _loading = true;
  String? _error;
  List<Ticket> _mine = <Ticket>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final all = await WardWatchSupabase.instance.getTickets();
      final mine = all.where((t) => t.reporterId == 'mock-reporter' || t.reporterId == 'mock-user').toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      setState(() { _mine = mine; _loading = false; });
    } catch (e) {
      setState(() { _error = '$e'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My reports')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Error: $_error'), TextButton(onPressed: _load, child: const Text('Retry'))]))
              : _mine.isEmpty
                  ? const Center(child: Text('No reports yet. Your submitted reports will appear here.'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        itemCount: _mine.length,
                        itemBuilder: (context, i) {
                          final t = _mine[i];
                          return ListTile(
                            title: Text('${t.category} • ${t.status.name}'),
                            subtitle: Text('Severity ${t.severity} • upvotes ${t.upvotes}'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TicketDetailScreen(ticket: t))),
                          );
                        },
                      ),
                    ),
    );
  }
}
