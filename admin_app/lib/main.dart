import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_theme.dart';
import 'screens/admin_auth_screen.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Sora'],
      await rootBundle.loadString('assets/fonts/Sora-OFL.txt'),
    );
    yield LicenseEntryWithLineBreaks(
      ['Manrope'],
      await rootBundle.loadString('assets/fonts/Manrope-OFL.txt'),
    );
  });

  if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) {
    runApp(const _ConfigurationRequiredApp());
    return;
  }

  try {
    await Supabase.initialize(
      url: _supabaseUrl,
      publishableKey: _supabaseAnonKey,
    );
    runApp(_PickAppAdminApp(client: Supabase.instance.client));
  } catch (error, stackTrace) {
    if (kDebugMode) {
      debugPrint('PickApp Admin initialization failed: $error\n$stackTrace');
    }
    runApp(_StartupFailureApp(message: error.toString()));
  }
}

class _PickAppAdminApp extends StatelessWidget {
  const _PickAppAdminApp({required this.client});

  final SupabaseClient client;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PickApp Admin',
    theme: AdminTheme.dark,
    debugShowCheckedModeBanner: false,
    home: AdminAuthGate(client: client),
  );
}

class _ConfigurationRequiredApp extends StatelessWidget {
  const _ConfigurationRequiredApp();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PickApp Admin',
    theme: AdminTheme.dark,
    debugShowCheckedModeBanner: false,
    home: const _StartupMessage(
      title: 'Configuration required',
      message:
          'Build with SUPABASE_URL and SUPABASE_ANON_KEY dart-defines to connect this private admin app.',
    ),
  );
}

class _StartupFailureApp extends StatelessWidget {
  const _StartupFailureApp({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PickApp Admin',
    theme: AdminTheme.dark,
    debugShowCheckedModeBanner: false,
    home: _StartupMessage(
      title: 'Could not connect',
      message: message,
    ),
  );
}

class _StartupMessage extends StatelessWidget {
  const _StartupMessage({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.settings_ethernet_rounded,
                    color: AdminColors.accent,
                    size: 40,
                  ),
                  const SizedBox(height: 16),
                  Text(title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
