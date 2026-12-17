import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/auth/services/signup_draft_store.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum _AuthAction { emailPassword, google, apple }

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    this.draftStore = const SignupDraftStore(),
  });

  final SignupDraftStore draftStore;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _fullNameController = TextEditingController();
  final _phoneController = TextEditingController();

  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _adultConfirmed = false;
  bool _draftCleared = false;
  bool _signupDraftExpired = false;
  bool _isSubmitting = false;
  _AuthAction? _lastAuthAction;
  String? _activeSocialProvider;
  UserRole _selectedRole = UserRole.customer;
  Timer? _draftSaveTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreSignupDraft());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final initialError = ref.read(authProvider).error;
      if (initialError != null) {
        final failure = AppFailure.from(initialError);
        _showFeedbackSnackBar(
          '${failure.message} (${failure.code})',
          isError: true,
        );
      }
    });
  }

  @override
  void dispose() {
    final wasTimerPending = _draftSaveTimer?.isActive ?? false;
    _draftSaveTimer?.cancel();
    if (wasTimerPending && _isSignUp && !_draftCleared) {
      final email = _emailController.text.trim();
      final fullName = _fullNameController.text.trim();
      final phone = _phoneController.text.trim();
      final role = _selectedRole.name;
      unawaited(
        widget.draftStore
            .save(
              email: email,
              fullName: fullName,
              phone: phone,
              role: role,
            )
            .catchError((Object error, StackTrace stackTrace) {
              logAppError(
                error,
                stackTrace,
                operation: 'auth.signup_draft.save',
              );
            }),
      );
    }
    _emailController.dispose();
    _passwordController.dispose();
    _fullNameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _restoreSignupDraft() async {
    try {
      final result = await widget.draftStore.loadWithStatus();
      final draft = result.draft;
      if (result.expired && mounted) {
        setState(() => _signupDraftExpired = true);
        return;
      }
      if (!mounted || draft == null) return;
      if (_emailController.text.isNotEmpty ||
          _fullNameController.text.isNotEmpty ||
          _phoneController.text.isNotEmpty) {
        return;
      }

      final matchingRoles = UserRole.values.where(
        (value) => value.name == draft.role,
      );
      setState(() {
        _emailController.text = draft.email;
        _fullNameController.text = draft.fullName;
        _phoneController.text = draft.phone;
        if (matchingRoles.isNotEmpty) _selectedRole = matchingRoles.first;
        _isSignUp = true;
      });
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'auth.signup_draft.load');
    }
  }

  void _onFormEdited({bool saveDraft = true}) {
    if (ref.read(authProvider).hasError) {
      ref.read(authProvider.notifier).clearError();
    }
    if (saveDraft) _scheduleDraftSave();
  }

  void _scheduleDraftSave() {
    if (!_isSignUp) return;
    _draftCleared = false;
    _draftSaveTimer?.cancel();
    _draftSaveTimer = Timer(
      const Duration(milliseconds: 400),
      _saveSignupDraft,
    );
  }

  Future<void> _saveSignupDraft() async {
    if (!_isSignUp || _draftCleared || !mounted) return;
    final email = _emailController.text.trim();
    final fullName = _fullNameController.text.trim();
    final phone = _phoneController.text.trim();
    final role = _selectedRole.name;
    try {
      await widget.draftStore.save(
        email: email,
        fullName: fullName,
        phone: phone,
        role: role,
      );
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'auth.signup_draft.save');
    }
  }

  Future<void> _clearSignupDraft() async {
    _draftSaveTimer?.cancel();
    _draftCleared = true;
    try {
      await widget.draftStore.clear();
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'auth.signup_draft.clear');
    }
  }

  void _switchAuthMode({required bool signUp}) {
    ref.read(authProvider.notifier).clearError();
    setState(() {
      _isSignUp = signUp;
      _adultConfirmed = false;
      _signupDraftExpired = false;
      _lastAuthAction = null;
    });
  }

  void _showFeedbackSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final colorScheme = Theme.of(context).colorScheme;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: isError ? colorScheme.errorContainer : null,
          content: Text(
            message,
            style: isError
                ? TextStyle(color: colorScheme.onErrorContainer)
                : null,
          ),
        ),
      );
  }

  Future<void> _handleErrorAction(Object error) async {
    final failure = AppFailure.from(error);
    if (failure.action == AppFailureAction.refreshSession &&
        Supabase.instance.client.auth.currentSession != null) {
      await ref.read(authProvider.notifier).refreshSession();
      return;
    }
    switch (_lastAuthAction) {
      case _AuthAction.google:
        await _startSocialSignIn('Google');
      case _AuthAction.apple:
        await _startSocialSignIn('Apple');
      case _AuthAction.emailPassword:
        await _submit();
      case null:
        ref.read(authProvider.notifier).clearError();
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting || ref.read(authProvider).isLoading) return;

    if (_isSignUp && !_adultConfirmed) {
      _showFeedbackSnackBar('Confirm that you are at least 18 to sign up.');
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    _lastAuthAction = _AuthAction.emailPassword;
    setState(() => _isSubmitting = true);
    final authNotifier = ref.read(authProvider.notifier);
    authNotifier.clearError();
    final email = _emailController.text.trim();

    try {
      if (_isSignUp) {
        await authNotifier.signUp(
          email: email,
          password: _passwordController.text,
          fullName: _fullNameController.text.trim(),
          phone: _phoneController.text.trim(),
          adultConfirmed: _adultConfirmed,
          role: _selectedRole,
        );
      } else {
        await authNotifier.signIn(email, _passwordController.text);
      }

      if (mounted && ref.read(authProvider).valueOrNull != null) {
        await _clearSignupDraft();
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _startSocialSignIn(String provider) async {
    if (_isSubmitting ||
        _activeSocialProvider != null ||
        ref.read(authProvider).isLoading) {
      return;
    }

    _lastAuthAction = provider == 'Google'
        ? _AuthAction.google
        : _AuthAction.apple;
    setState(() {
      _isSubmitting = true;
      _activeSocialProvider = provider;
    });
    final authNotifier = ref.read(authProvider.notifier);
    authNotifier.clearError();

    var needsOnboarding = false;
    try {
      needsOnboarding = provider == 'Google'
          ? await authNotifier.signInWithGoogle()
          : await authNotifier.signInWithApple();
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _activeSocialProvider = null;
        });
      }
    }

    if (!mounted) return;
    if (!needsOnboarding) {
      final currentAuthState = ref.read(authProvider);
      if (currentAuthState.valueOrNull != null) {
        await _clearSignupDraft();
        return;
      }
      if (!currentAuthState.hasError) {
        _showFeedbackSnackBar('$provider sign-in was canceled.');
      }
      return;
    }

    UserRole selectedRole = UserRole.customer;
    bool adultConfirmed = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Set up your $provider account',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<UserRole>(
                  initialValue: selectedRole,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: UserRole.values
                      .map(
                        (role) => DropdownMenuItem<UserRole>(
                          value: role,
                          child: Text(_roleLabel(role)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setSheetState(() => selectedRole = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: adultConfirmed,
                  onChanged: (value) =>
                      setSheetState(() => adultConfirmed = value ?? false),
                  title: Text(
                    'I confirm that I am at least 18 years old.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: adultConfirmed
                      ? () => Navigator.of(sheetContext).pop()
                      : null,
                  child: const Text('Continue'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!adultConfirmed || !mounted) {
      if (mounted) {
        _showFeedbackSnackBar(
          'Complete role and age confirmation to finish signing in.',
        );
      }
      return;
    }
    await authNotifier.finishSocialOnboarding(
      role: selectedRole,
      adultConfirmed: adultConfirmed,
    );
    if (mounted && ref.read(authProvider).valueOrNull != null) {
      await _clearSignupDraft();
    }
  }

  String _roleLabel(UserRole role) {
    switch (role.name) {
      case 'customer':
        return 'Customer';
      case 'vendor':
        return 'Vendor';
      case 'rider':
        return 'Rider';
      case 'shopper':
        return 'Shopper';
      default:
        return role.name;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<UserProfile?>>(authProvider, (previous, next) {
      if (!next.hasError || next.isLoading) return;
      if (identical(previous?.error, next.error)) return;
      final failure = AppFailure.from(next.error!);
      _showFeedbackSnackBar(
        '${failure.message} (${failure.code})',
        isError: true,
      );
    });

    final authState = ref.watch(authProvider);
    final isBusy = _isSubmitting || authState.isLoading;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final showErrorBanner = authState.hasError && !isBusy;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cardPadding = constraints.maxWidth < 360 ? 16.0 : 24.0;
            final minContentHeight = math.max(
              0.0,
              constraints.maxHeight - 52 - viewInsetsBottom,
            );

            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(20, 24, 20, 28 + viewInsetsBottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: minContentHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Image.asset(
                            'assets/branding/pickapp_wordmark.jpg',
                            height: 68,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) => Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.storefront_outlined,
                                  size: 32,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'PickApp',
                                    style: theme.textTheme.headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _isSignUp
                              ? 'Join PickApp — fast local delivery in Lusaka'
                              : 'Sign in to PickApp',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Local finds, delivered with care.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Card(
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: colorScheme.outlineVariant.withValues(
                                alpha: 0.45,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(cardPadding),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (showErrorBanner) ...[
                                  AppErrorNotice(
                                    error: authState.error!,
                                    onAction: () =>
                                        _handleErrorAction(authState.error!),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                                if (_signupDraftExpired) ...[
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      color: colorScheme.surfaceContainerHighest
                                          .withValues(alpha: 0.6),
                                    ),
                                    child: const Text(
                                      'Saved sign-up details expired and were cleared for your privacy.',
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                ],
                                Form(
                                  key: _formKey,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (_isSignUp) ...[
                                        TextFormField(
                                          controller: _fullNameController,
                                          readOnly: isBusy,
                                          onChanged: (_) => _onFormEdited(),
                                          textInputAction: TextInputAction.next,
                                          decoration: const InputDecoration(
                                            labelText: 'Full name',
                                            border: OutlineInputBorder(),
                                          ),
                                          validator: (value) {
                                            if (_isSignUp &&
                                                (value == null ||
                                                    value.trim().isEmpty)) {
                                              return 'Please enter your full name';
                                            }
                                            return null;
                                          },
                                        ),
                                        const SizedBox(height: 16),
                                        TextFormField(
                                          controller: _phoneController,
                                          readOnly: isBusy,
                                          onChanged: (_) => _onFormEdited(),
                                          textInputAction: TextInputAction.next,
                                          keyboardType: TextInputType.phone,
                                          decoration: const InputDecoration(
                                            labelText: 'Phone number',
                                            hintText: 'e.g. +260 97 000 0000',
                                            border: OutlineInputBorder(),
                                          ),
                                          validator: (value) {
                                            if (!_isSignUp) return null;
                                            final digitsOnly = (value ?? '')
                                                .replaceAll(RegExp(r'\D'), '');
                                            if (digitsOnly.isEmpty) {
                                              return 'Please enter your phone number';
                                            }
                                            if (digitsOnly.length < 9) {
                                              return 'Please enter a valid phone number';
                                            }
                                            return null;
                                          },
                                        ),
                                        const SizedBox(height: 16),
                                        DropdownButtonFormField<UserRole>(
                                          initialValue: _selectedRole,
                                          isExpanded: true,
                                          decoration: const InputDecoration(
                                            labelText: 'Role',
                                            border: OutlineInputBorder(),
                                          ),
                                          items: UserRole.values
                                              .map(
                                                (role) =>
                                                    DropdownMenuItem<UserRole>(
                                                      value: role,
                                                      child: Text(
                                                        _roleLabel(role),
                                                      ),
                                                    ),
                                              )
                                              .toList(),
                                          onChanged: isBusy
                                              ? null
                                              : (value) {
                                                  if (value != null) {
                                                    setState(
                                                      () =>
                                                          _selectedRole = value,
                                                    );
                                                    _onFormEdited();
                                                  }
                                                },
                                        ),
                                        const SizedBox(height: 16),
                                      ],
                                      TextFormField(
                                        controller: _emailController,
                                        readOnly: isBusy,
                                        onChanged: (_) => _onFormEdited(),
                                        keyboardType:
                                            TextInputType.emailAddress,
                                        textInputAction: TextInputAction.next,
                                        autocorrect: false,
                                        decoration: const InputDecoration(
                                          labelText: 'Email',
                                          border: OutlineInputBorder(),
                                        ),
                                        validator: (value) {
                                          final email = value?.trim() ?? '';
                                          if (email.isEmpty) {
                                            return 'Please enter email';
                                          }
                                          if (!email.contains('@') ||
                                              !email.contains('.')) {
                                            return 'Please enter valid email';
                                          }
                                          return null;
                                        },
                                      ),
                                      const SizedBox(height: 16),
                                      TextFormField(
                                        controller: _passwordController,
                                        readOnly: isBusy,
                                        obscureText: _obscurePassword,
                                        onChanged: (_) =>
                                            _onFormEdited(saveDraft: false),
                                        textInputAction: TextInputAction.done,
                                        onFieldSubmitted: (_) =>
                                            isBusy ? null : _submit(),
                                        decoration: InputDecoration(
                                          labelText: 'Password',
                                          border: const OutlineInputBorder(),
                                          suffixIcon: Semantics(
                                            button: true,
                                            label: _obscurePassword
                                                ? 'Show password'
                                                : 'Hide password',
                                            child: TextButton(
                                              style: TextButton.styleFrom(
                                                minimumSize: const Size(48, 40),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                    ),
                                              ),
                                              onPressed: () => setState(
                                                () => _obscurePassword =
                                                    !_obscurePassword,
                                              ),
                                              child: Text(
                                                _obscurePassword
                                                    ? 'Show'
                                                    : 'Hide',
                                              ),
                                            ),
                                          ),
                                        ),
                                        validator: (value) {
                                          if (value == null || value.isEmpty) {
                                            return 'Please enter password';
                                          }
                                          if (value.length < 8) {
                                            return 'Password must be at least 8 characters';
                                          }
                                          return null;
                                        },
                                      ),
                                      if (_isSignUp) ...[
                                        const SizedBox(height: 12),
                                        CheckboxListTile(
                                          contentPadding: EdgeInsets.zero,
                                          controlAffinity:
                                              ListTileControlAffinity.leading,
                                          value: _adultConfirmed,
                                          onChanged: isBusy
                                              ? null
                                              : (value) {
                                                  setState(
                                                    () => _adultConfirmed =
                                                        value ?? false,
                                                  );
                                                  _onFormEdited(
                                                    saveDraft: false,
                                                  );
                                                },
                                          title: Text(
                                            'I confirm that I am at least 18 years old.',
                                            style: theme.textTheme.bodyMedium,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                      ] else
                                        const SizedBox(height: 16),
                                      Text(
                                        'By continuing, you agree to PickApp\'s Terms of Service and Privacy Policy.',
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                      const SizedBox(height: 16),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size.fromHeight(
                                            48,
                                          ),
                                          shape: const StadiumBorder(),
                                        ),
                                        onPressed: isBusy ? null : _submit,
                                        child:
                                            isBusy &&
                                                _activeSocialProvider == null
                                            ? const SizedBox(
                                                width: 20,
                                                height: 20,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : Text(
                                                _isSignUp
                                                    ? 'Agree & Join'
                                                    : 'Sign in',
                                              ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Row(
                                  children: [
                                    const Expanded(child: Divider()),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      child: Text(
                                        'or',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                    const Expanded(child: Divider()),
                                  ],
                                ),
                                const SizedBox(height: 20),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(48),
                                    backgroundColor: colorScheme.surface,
                                    foregroundColor: colorScheme.onSurface,
                                    side: BorderSide(
                                      color: colorScheme.outline,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: isBusy
                                      ? null
                                      : () => _startSocialSignIn('Google'),
                                  child:
                                      isBusy &&
                                          _activeSocialProvider == 'Google'
                                      ? const Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.max,
                                          children: [
                                            SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            ),
                                            SizedBox(width: 12),
                                            Flexible(
                                              child: Text(
                                                'Signing in with Google...',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        )
                                      : const Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.max,
                                          children: [
                                            _GoogleGlyphMark(size: 18),
                                            SizedBox(width: 12),
                                            Flexible(
                                              child: Text(
                                                'Continue with Google',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                ),
                                if (defaultTargetPlatform ==
                                    TargetPlatform.iOS) ...[
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size.fromHeight(48),
                                      shape: const StadiumBorder(),
                                    ),
                                    onPressed: isBusy
                                        ? null
                                        : () => _startSocialSignIn('Apple'),
                                    icon:
                                        isBusy &&
                                            _activeSocialProvider == 'Apple'
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.apple),
                                    label: Text(
                                      isBusy && _activeSocialProvider == 'Apple'
                                          ? 'Signing in with Apple...'
                                          : 'Continue with Apple',
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 20),
                                Center(
                                  child: Wrap(
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        _isSignUp
                                            ? 'Already on PickApp? '
                                            : 'New to PickApp? ',
                                        style: theme.textTheme.bodyMedium,
                                      ),
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: isBusy
                                            ? null
                                            : () => _switchAuthMode(
                                                signUp: !_isSignUp,
                                              ),
                                        child: Text(
                                          _isSignUp ? 'Sign in' : 'Join now',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GoogleGlyphMark extends StatelessWidget {
  const _GoogleGlyphMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GoogleGlyphPainter()),
    );
  }
}

class _GoogleGlyphPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final arcRect = Rect.fromCircle(center: center, radius: radius * 0.74);
    final strokeWidth = size.width * 0.2;

    Paint segment(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(arcRect, -0.55, -1.75, false, segment(const Color(0xFFEA4335)));
    canvas.drawArc(arcRect, -2.30, -1.45, false, segment(const Color(0xFFFBBC05)));
    canvas.drawArc(arcRect, 2.53, -1.22, false, segment(const Color(0xFF34A853)));
    canvas.drawArc(arcRect, 1.25, -1.80, false, segment(const Color(0xFF4285F4)));

    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawLine(
      Offset(center.dx, center.dy),
      Offset(center.dx + radius * 0.78, center.dy),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}