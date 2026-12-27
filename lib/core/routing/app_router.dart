/// Minimal named-route table (lead-owned routing shell).
library;

import 'package:material_ui/material_ui.dart';

abstract final class AppRouter {
  static final Map<String, WidgetBuilder> routes = {
    '/map': (context) => const MapPage(),
    '/report': (context) => const ReportPage(),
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
              child: const Text('Report'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pushNamed(context, '/map'),
              child: const Text('Map'),
            ),
          ],
        ),
      ),
    );
  }
}

class MapPage extends StatelessWidget {
  const MapPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Map')),
      body: const Center(child: Text('Map coming soon')),
    );
  }
}

class ReportPage extends StatelessWidget {
  const ReportPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Report')),
      body: const Center(child: Text('Report flow coming soon')),
    );
  }
}

class AuthorityPage extends StatelessWidget {
  const AuthorityPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Authority')),
      body: const Center(child: Text('Authority coming soon')),
    );
  }
}
