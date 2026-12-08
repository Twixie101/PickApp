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

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);

    return authState.when(
      data: (user) {
        final isSignedIn = Supabase.instance.client.auth.currentUser != null;
        if (needsLegalConsent(isSignedIn: isSignedIn, profile: user)) {
          return LegalAcceptanceScreen(
            onAccepted: () => ref.read(authProvider.notifier).reloadProfile(),
          );
        }
        if (user == null) return const LoginScreen();
        if (user.role == UserRole.vendor) return const VendorHomeScreen();
        if (user.role == UserRole.rider) {
          return RiderHomeScreen(
            riderId: user.id,
            displayName: user.fullName ?? 'Rider',
          );
        }
        return HomeScreen(customerId: user.id);
      },
      loading: () => const Scaffold(
        body: Center(child: PickAppTruckLoader(message: 'Preparing PickApp')),
      ),
      error: (error, _) {
        if (error is AppFailure) return const LoginScreen();
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: AppErrorNotice(
                error: error,
                onAction: () =>
                    ref.read(authProvider.notifier).refreshSession(),
              ),
            ),
          ),
        );
      },
    );
  }
}
