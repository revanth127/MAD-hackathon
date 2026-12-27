/// Minimal named-route table (lead-owned routing shell).
library;

import 'package:material_ui/material_ui.dart';

import 'package:wardwatch/features/authority/authority_screen.dart';
import 'package:wardwatch/features/map/map_screen.dart';
import 'package:wardwatch/features/report/report_screen.dart';
import 'package:wardwatch/features/sensors/commute_mode_screen.dart';
import 'package:wardwatch/features/transit/bus_crowd_screen.dart';

abstract final class AppRouter {
  static final Map<String, WidgetBuilder> routes = {
    '/map': (context) => const MapScreen(),
    '/report': (context) => const ReportScreen(),
    '/authority': (context) => const AuthorityScreen(),
    '/bus': (context) => const BusCrowdScreen(),
    '/commute': (context) => const CommuteModeScreen(),
  };
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('WardWatch')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Report civic issues in under 10 seconds.', textAlign: TextAlign.center),
              const SizedBox(height: 24),
              ElevatedButton(onPressed: () => Navigator.pushNamed(context, '/report'), child: const Text('Report an issue')),
              ElevatedButton(onPressed: () => Navigator.pushNamed(context, '/map'), child: const Text('View map')),
              ElevatedButton(onPressed: () => Navigator.pushNamed(context, '/authority'), child: const Text('Authority (Proof-of-Fix)')),
              ElevatedButton(onPressed: () => Navigator.pushNamed(context, '/bus'), child: const Text('Bus crowd check-in')),
              ElevatedButton(onPressed: () => Navigator.pushNamed(context, '/commute'), child: const Text('Commute mode (suggestions)')),
            ],
          ),
        ),
      ),
    );
  }
}
