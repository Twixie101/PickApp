import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/providers/theme_mode_provider.dart';

class AccountMenuDrawer extends ConsumerWidget {
  const AccountMenuDrawer({
    super.key,
    required this.role,
    this.customerId,
    this.onHome,
    this.onOrders,
    this.onCart,
    this.onUnlistedStore,
    this.onHomeToHome,
  });

  final UserRole role;
  final String? customerId;
  final VoidCallback? onHome;
  final VoidCallback? onOrders;
  final VoidCallback? onCart;
  final VoidCallback? onUnlistedStore;
  final VoidCallback? onHomeToHome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider).valueOrNull;
    final isDarkMode = ref.watch(themeModeProvider) == ThemeMode.dark;

    return Drawer(
      backgroundColor: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.primaryContainer,
                    backgroundImage: auth?.avatarUrl?.isNotEmpty == true
                        ? NetworkImage(auth!.avatarUrl!)
                        : null,
                    child: auth?.avatarUrl?.isNotEmpty == true
                        ? null
                        : Icon(
                            role == UserRole.rider
                                ? Icons.delivery_dining
                                : Icons.person_outline,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          auth?.fullName?.trim().isNotEmpty == true
                              ? auth!.fullName!
                              : 'PickApp ${role.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          auth?.email ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            if (onHome != null)
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('Home'),
                onTap: () {
                  Navigator.of(context).pop();
                  onHome!();
                },
              ),
            if (onOrders != null)
              ListTile(
                leading: Icon(
                  role == UserRole.rider
                      ? Icons.delivery_dining_outlined
                      : Icons.receipt_long_outlined,
                ),
                title: Text(
                  role == UserRole.rider ? 'My deliveries' : 'My orders',
                ),
                onTap: () {
                  Navigator.of(context).pop();
                  onOrders!();
                },
              ),
            if (onCart != null)
              ListTile(
                leading: const Icon(Icons.shopping_bag_outlined),
                title: const Text('Cart'),
                onTap: () {
                  Navigator.of(context).pop();
                  onCart!();
                },
              ),
            if (onUnlistedStore != null)
              ListTile(
                leading: const Icon(Icons.store_mall_directory_outlined),
                title: const Text('Unlisted store pickup'),
                subtitle: const Text('Buy from any local shop'),
                onTap: () {
                  Navigator.of(context).pop();
                  onUnlistedStore!();
                },
              ),
            if (onHomeToHome != null)
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('Home-to-home delivery'),
                subtitle: const Text('Send a parcel between pins'),
                onTap: () {
                  Navigator.of(context).pop();
                  onHomeToHome!();
                },
              ),
            ListTile(
              leading: Icon(
                isDarkMode
                    ? Icons.dark_mode_outlined
                    : Icons.light_mode_outlined,
              ),
              title: const Text('Dark mode'),
              subtitle: Text(isDarkMode ? 'On' : 'Off'),
              trailing: Switch.adaptive(
                value: isDarkMode,
                onChanged: (enabled) => _setDarkMode(context, ref, enabled),
              ),
              onTap: () => _setDarkMode(context, ref, !isDarkMode),
            ),
            const Spacer(),
            const Divider(),
            ListTile(
              leading: Icon(
                Icons.logout,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                'Sign out',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () async {
                Navigator.of(context).pop();
                await ref.read(authProvider.notifier).signOut();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _setDarkMode(
    BuildContext context,
    WidgetRef ref,
    bool enabled,
  ) async {
    try {
      await ref.read(themeModeProvider.notifier).setDarkMode(enabled);
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'settings.save_theme');
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(error).message)));
      }
    }
  }
}
