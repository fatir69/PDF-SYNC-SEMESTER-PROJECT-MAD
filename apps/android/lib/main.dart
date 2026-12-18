import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'library_page.dart';
import 'store.dart';
import 'sync.dart';
import 'theme.dart';

late final Store store;
late final Syncer syncer;
final themeMode = ValueNotifier(ThemeMode.system);
final _notifications = FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize(); // background text extraction opens documents directly
  final dir = await getApplicationDocumentsDirectory();
  store = await Store.open(p.join(dir.path, 'pdf_sync.db'), p.join(dir.path, 'pdfs'));
  themeMode.value = ThemeMode.values.asNameMap()[store.meta('theme')] ?? ThemeMode.system;

  await _notifications.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  syncer = Syncer(store, onFirstFailure: (message) => _notifications.show(
        id: 1,
        title: 'PDF Sync',
        body: message,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('sync', 'Sync problems', channelDescription: 'Shown when syncing with your server fails'),
        ),
      ));
  // Leaving the app pushes what was read and highlighted; coming back pulls the other device's changes.
  AppLifecycleListener(onPause: syncer.sync, onResume: syncer.sync);
  Connectivity().onConnectivityChanged.listen((c) {
    if (!c.contains(ConnectivityResult.none)) syncer.sync();
  });
  syncer.sync();
  runApp(const App());
}

Future<void> requestNotificationPermission() async => _notifications
    .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
    ?.requestNotificationsPermission();

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: themeMode,
        builder: (_, mode, _) => MaterialApp(
          title: 'PDF Sync',
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: mode,
          home: const LibraryPage(),
        ),
      );
}

/// Follows the system theme until the user picks one.
class ThemeToggle extends StatelessWidget {
  const ThemeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: dark ? 'Switch to light mode' : 'Switch to night mode',
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
      onPressed: () {
        themeMode.value = dark ? ThemeMode.light : ThemeMode.dark;
        store.setMeta('theme', themeMode.value.name);
      },
    );
  }
}
