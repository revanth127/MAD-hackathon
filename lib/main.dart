import 'package:material_ui/material_ui.dart';

import 'core/routing/app_router.dart';
import 'core/theme/app_theme.dart';

void main() {
  runApp(const WardWatchApp());
}

class WardWatchApp extends StatelessWidget {
  const WardWatchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WardWatch',
      theme: WardWatchTheme.light(),
      routes: AppRouter.routes,
      home: const HomePage(),
    );
  }
}
