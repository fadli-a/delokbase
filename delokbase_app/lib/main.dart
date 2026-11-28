import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/services.dart';
import 'core/design/design.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Bootstrap());
}

class _Bootstrap extends StatefulWidget {
  const _Bootstrap();

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  Future<AppServices> _services = AppServices.create();

  @override
  Widget build(BuildContext context) => FutureBuilder<AppServices>(
    future: _services,
    builder: (context, snapshot) {
      final services = snapshot.data;
      if (services != null) return DelokApp(services: services);
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Delokbase',
        theme: DsTheme.light(),
        darkTheme: DsTheme.dark(),
        home: Scaffold(
          body: Center(
            child: snapshot.hasError
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Could not connect to Delokbase. Check your connection and Firebase setup.',
                        ),
                        TextButton(
                          onPressed: () =>
                              setState(() => _services = AppServices.create()),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  )
                : const CircularProgressIndicator(
                    semanticsLabel: 'Connecting to Delokbase',
                  ),
          ),
        ),
      );
    },
  );
}
