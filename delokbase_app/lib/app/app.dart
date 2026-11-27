import 'package:material_ui/material_ui.dart';

import '../core/design/design.dart';
import '../features/home/home_screen.dart';
import 'services.dart';

/// Light/dark/system, toggled from the home navbar (brandkit `#themeBtn`).
final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);

class DelokApp extends StatelessWidget {
  const DelokApp({super.key, required this.services});
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return ServicesScope(
      services: services,
      child: ValueListenableBuilder(
        valueListenable: themeMode,
        builder: (context, mode, _) => MaterialApp(
          title: 'DelokBase',
          debugShowCheckedModeBanner: false,
          theme: DsTheme.light(),
          darkTheme: DsTheme.dark(),
          themeMode: mode,
          home: const HomeScreen(),
        ),
      ),
    );
  }
}
