/// Named routes + home screen (lead-owned).
library;

import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/features/authority/authority_screen.dart';
import 'package:wardwatch/features/map/map_screen.dart';
import 'package:wardwatch/features/report/my_reports_screen.dart';
import 'package:wardwatch/features/report/priority_screen.dart';
import 'package:wardwatch/features/report/report_screen.dart';
import 'package:wardwatch/features/sensors/commute_mode_screen.dart';
import 'package:wardwatch/features/transit/bus_crowd_screen.dart';

abstract final class AppRouter {
  static Map<String, WidgetBuilder> routes(void Function() onToggleTheme) => {
        '/map': (context) => const MapScreen(),
        '/report': (context) => const ReportScreen(),
        '/authority': (context) => const AuthorityScreen(),
        '/bus': (context) => const BusCrowdScreen(),
        '/commute': (context) => const CommuteModeScreen(),
        '/priority': (context) => const PriorityScreen(),
        '/mine': (context) => const MyReportsScreen(),
      };
}

class HomePage extends StatelessWidget {
  const HomePage({super.key, this.onToggleTheme});
  final VoidCallback? onToggleTheme;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('WardWatch'),
        actions: [
          IconButton(
            tooltip: 'Toggle light/dark',
            onPressed: onToggleTheme,
            icon: const Icon(Icons.brightness_6),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 8),
          Text('WardWatch', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          const Text('Report, verify and track civic issues in under 10 seconds.', textAlign: TextAlign.center),
          const SizedBox(height: 24),
          _HomeCard(icon: Icons.camera_alt, title: 'Report an issue', subtitle: 'Photo + GPS + category in seconds', route: '/report'),
          _HomeCard(icon: Icons.map, title: 'Ward map', subtitle: 'Heatmap, pins & ward-wise stats', route: '/map'),
          _HomeCard(icon: Icons.priority_high, title: 'Priority list', subtitle: 'Why each ticket is ranked', route: '/priority'),
          _HomeCard(icon: Icons.list_alt, title: 'My reports', subtitle: 'Track your submissions', route: '/mine'),
          _HomeCard(icon: Icons.verified, title: 'Authority / Proof-of-Fix', subtitle: 'Close with live photo, citizen confirms', route: '/authority'),
          _HomeCard(icon: Icons.directions_bus, title: 'Bus crowd check-in', subtitle: 'Live crowd levels per stop', route: '/bus'),
          _HomeCard(icon: Icons.sensors, title: 'Commute mode', subtitle: 'Suggested potholes (confirm to report)', route: '/commute'),
          const SizedBox(height: 16),
          const Text('Mock backend active (no Supabase keys). Sample ward data labelled.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

class _HomeCard extends StatelessWidget {
  const _HomeCard({required this.icon, required this.title, required this.subtitle, required this.route});
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.pushNamed(context, route),
      ),
    );
  }
}
