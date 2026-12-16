import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/auth/services/legal_consent.dart';
import 'package:pickapp/features/auth/screens/login_screen.dart';
import 'package:pickapp/features/customer/screens/home_screen.dart';
import 'package:pickapp/features/rider/screens/rider_home_screen.dart';
import 'package:pickapp/features/screens/legal_acceptance_screen.dart';
import 'package:pickapp/features/vendor/screens/vendor_home_screen.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:pickapp/shared/widgets/pickapp_truck_loader.dart';

class App extends ConsumerStatefulWidget {
  const App({super.key});

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> {
  bool _hasCompletedInitialLoad = false;

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    if (!authState.isLoading && (authState.hasValue || authState.hasError)) {
      _hasCompletedInitialLoad = true;
    }

    if (!_hasCompletedInitialLoad && authState.isLoading) {
      return const Scaffold(
        body: Center(child: PickAppTruckLoader(message: 'Preparing PickApp')),
      );
    }

    final user = authState.valueOrNull;
    final isSignedIn = Supabase.instance.client.auth.currentUser != null;
    if (needsLegalConsent(isSignedIn: isSignedIn, profile: user)) {
      return LegalAcceptanceScreen(
        onAccepted: () => ref.read(authProvider.notifier).reloadProfile(),
      );
    }

    if (user != null) {
      if (user.role == UserRole.vendor) return const VendorHomeScreen();
      if (user.role == UserRole.rider) {
        return RiderHomeScreen(
          riderId: user.id,
          displayName: user.fullName ?? 'Rider',
        );
      }
      return HomeScreen(customerId: user.id);
    }

    if (authState.hasError &&
        authState.error is! AppFailure &&
        isSignedIn) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppErrorNotice(
              error: authState.error!,
              onAction: () =>
                  ref.read(authProvider.notifier).refreshSession(),
            ),
          ),
        ),
      );
    }

    // Keep LoginScreen mounted across loading/error transitions so form state,
    // inline error notices, snackbars, and social onboarding sheets are preserved.
    return const LoginScreen();
  }
}
