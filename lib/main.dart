import 'package:material_ui/material_ui.dart';

import 'core/routing/app_router.dart';
import 'core/supabase.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await WardWatchSupabase.init();
  runApp(const WardWatchApp());
}

class WardWatchApp extends StatefulWidget {
  const WardWatchApp({super.key});

  @override
  State<WardWatchApp> createState() => _WardWatchAppState();
}

class _WardWatchAppState extends State<WardWatchApp> {
  ThemeMode _mode = ThemeMode.system;

  void _toggleTheme() {
    setState(() {
      _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WardWatch',
      theme: WardWatchTheme.light(),
      darkTheme: WardWatchTheme.dark(),
      themeMode: _mode,
      routes: AppRouter.routes(_toggleTheme),
      home: HomePage(onToggleTheme: _toggleTheme),
    );
  }
}
