import 'package:material_ui/material_ui.dart';

import '../core/design/design.dart';
import '../core/telemetry.dart';
import '../data/firebase/push_service.dart';
import '../features/home/home_screen.dart';
import '../features/inspection/inspection_screen.dart';
import 'services.dart';

/// Light/dark/system, toggled from the home navbar (brandkit `#themeBtn`).
final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);

/// The signed-in app. [uid] registers push notifications for this device.
class DelokApp extends StatefulWidget {
  const DelokApp({super.key, required this.services, this.uid});
  final AppServices services;
  final String? uid;

  @override
  State<DelokApp> createState() => _DelokAppState();
}

class _DelokAppState extends State<DelokApp> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    final uid = widget.uid;
    if (uid != null) {
      widget.services.push?.start(uid, onForeground: _showPush, onOpen: _openPush);
    }
  }

  void _showPush(InspectionPush push) {
    final context = _navigator.currentContext;
    if (context == null) return;
    DsToast.show(context, push.body.isEmpty ? push.title : '${push.title} · ${push.body}');
  }

  void _openPush(InspectionPush push) {
    Telemetry.event('push_opened');
    // Wait for the first frame when the app was launched from the notification.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _navigator.currentState?.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'inspection'),
          builder: (_) => InspectionScreen(inspectionId: push.inspectionId),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ServicesScope(
      services: widget.services,
      child: ValueListenableBuilder(
        valueListenable: themeMode,
        builder: (context, mode, _) => MaterialApp(
          title: 'Delokbase',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigator,
          navigatorObservers: Telemetry.observers,
          theme: DsTheme.light(),
          darkTheme: DsTheme.dark(),
          themeMode: mode,
          home: const HomeScreen(),
        ),
      ),
    );
  }
}
