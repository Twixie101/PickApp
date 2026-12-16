import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'features/notifications/order_notification_payload.dart';
import 'features/notifications/order_push_initializer.dart';
import 'features/notifications/order_push_service.dart';
import 'features/rider/screens/tracking_screen.dart';
import 'shared/constants/app_constants.dart';
import 'features/screens/app.dart';
import 'shared/errors/app_failure.dart';
import 'shared/providers/theme_mode_provider.dart';
import 'core/theme/app_theme.dart';
import 'shared/widgets/app_error_notice.dart';
import 'shared/widgets/pickapp_truck_loader.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Sora',
    ], await rootBundle.loadString('assets/fonts/Sora-OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'Manrope',
    ], await rootBundle.loadString('assets/fonts/Manrope-OFL.txt'));
  });
  runApp(const _BootstrapApp());
}

class _BootstrapApp extends StatefulWidget {
  const _BootstrapApp();

  @override
  State<_BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<_BootstrapApp> {
  late Future<SharedPreferences> _initialization;
  bool _supabaseInitialized = false;

  @override
  void initState() {
    super.initState();
    _initialization = _initialize();
  }

  Future<SharedPreferences> _initialize() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!_supabaseInitialized) {
        const supabaseUrl = AppConstants.supabaseUrl;
        const supabasePublishableKey = AppConstants.supabasePublishableKey;
        if (supabaseUrl.isEmpty || supabasePublishableKey.isEmpty) {
          throw StateError(
            'SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY must be configured.',
          );
        }
        await Supabase.initialize(
          url: supabaseUrl,
          publishableKey: supabasePublishableKey,
        );
        _supabaseInitialized = true;
      }
      return preferences;
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'app.initialize');
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: AppConstants.appName,
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: ThemeMode.dark,
    debugShowCheckedModeBanner: false,
    home: FutureBuilder<SharedPreferences>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: AppErrorNotice(
                  error: snapshot.error!,
                  onAction: () => setState(() {
                    _initialization = _initialize();
                  }),
                ),
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(
              child: PickAppTruckLoader(message: 'Starting PickApp'),
            ),
          );
        }
        return ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(snapshot.data!),
          ],
          child: const PickApp(),
        );
      },
    ),
  );
}

class PickApp extends ConsumerWidget {
  const PickApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    ref
        .watch(orderPushServiceProvider)
        .configure(
          navigatorKey: _rootNavigatorKey,
          openOrder: _openOrderNotification,
        );

    return MaterialApp(
      navigatorKey: _rootNavigatorKey,
      title: AppConstants.appName,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      home: const OrderPushInitializer(child: App()),
      debugShowCheckedModeBanner: false,
    );
  }

  void _openOrderNotification(OrderNotificationPayload payload) {
    _rootNavigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => TrackingScreen(orderId: payload.orderId),
      ),
    );
  }
}
