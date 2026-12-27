/// Minimal named-route table (lead-owned routing shell).
library;

import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/features/map/map_screen.dart';
import 'package:wardwatch/features/report/report_screen.dart';

abstract final class AppRouter {
  static final Map<String, WidgetBuilder> routes = {
    '/map': (context) => const MapScreen(),
    '/report': (context) => const ReportScreen(),
    '/authority': (context) => const AuthorityPage(),
  };
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('WardWatch')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Report civic issues in under 10 seconds.'),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => Navigator.pushNamed(context, '/report'),
              child: const Text('Report an issue'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pushNamed(context, '/map'),
              child: const Text('View map'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pushNamed(context, '/authority'),
              child: const Text('Authority (Proof-of-Fix)'),
            ),
          ],
        ),
      ),
    );
  }
}

class AuthorityPage extends StatelessWidget {
  const AuthorityPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Authority')),
      body: const Center(child: Text('Authority dashboard coming soon')),
    );
  }
}
