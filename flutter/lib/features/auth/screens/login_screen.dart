import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pickapp/features/auth/providers/auth_provider.dart';
import 'package:pickapp/features/auth/services/signup_draft_store.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/user_model.dart';
import 'package:pickapp/shared/widgets/app_error_notice.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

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
  bool _adultConfirmed = false;
  bool _draftCleared = false;
  bool _signupDraftExpired = false;
  UserRole _selectedRole = UserRole.customer;
  Timer? _draftSaveTimer;
  static const _draftStore = SignupDraftStore();

  @override
  void dispose() {
    _draftSaveTimer?.cancel();
    unawaited(_saveSignupDraft());
    _emailController.dispose();
    _passwordController.dispose();
    _fullNameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _restoreSignupDraft() async {
    try {
      final result = await _draftStore.loadWithStatus();
      final draft = result.draft;
      if (result.expired && mounted) {
        setState(() => _signupDraftExpired = true);
        return;
      }
      if (!mounted || draft == null) return;
      if (_emailController.text.isNotEmpty ||
          _fullNameController.text.isNotEmpty ||
          _phoneController.text.isNotEmpty ||
          _isSignUp) {
        return;
      }

      final role = UserRole.values.where((value) => value.name == draft.role);
      setState(() {
        _emailController.text = draft.email;
        _fullNameController.text = draft.fullName;
        _phoneController.text = draft.phone;
        if (role.isNotEmpty) _selectedRole = role.first;
        _isSignUp = true;
      });
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'auth.signup_draft.load');
    }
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
    if (!_isSignUp || _draftCleared) return;
    try {
      await _draftStore.save(
        email: _emailController.text.trim(),
        fullName: _fullNameController.text.trim(),
        phone: _phoneController.text.trim(),
        role: _selectedRole.name,
      );
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'auth.signup_draft.save');
    }
  }

  Future<void> _clearSignupDraft() async {
    _draftSaveTimer?.cancel();
    _draftCleared = true;
    try {
      await _draftStore.clear();
    } catch (error, stackTrace) {
      logAppError(error, stackTrace, operation: 'auth.signup_draft.clear');
    }
  }

  Future<void> _submit() async {
    if (_isSignUp && !_adultConfirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Confirm that you are at least 18 to sign up.'),
        ),
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final authNotifier = ref.read(authProvider.notifier);
    final email = _emailController.text.trim();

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
    if (ref.read(authProvider).value != null) {
      await _clearSignupDraft();
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_restoreSignupDraft());
  }

  String _roleLabel(UserRole role) {
    switch (role.name) {
      case 'customer':
        return 'Customer';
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
    final authState = ref.watch(authProvider);

    return Scaffold(
      appBar: AppBar(title: Text(_isSignUp ? 'Sign Up' : 'Login')),
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    Column(
                      children: [
                        Image.asset(
                          'assets/branding/pickapp_wordmark.jpg',
                          height: 112,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) => Icon(
                            Icons.storefront_outlined,
                            size: 72,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Local finds, delivered with care.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(alpha: 0.68),
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 28),
                    if (authState.hasError) ...[
                      AppErrorNotice(
                        error: authState.error!,
                        onAction: () =>
                            ref.read(authProvider.notifier).refreshSession(),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (_signupDraftExpired) ...[
                      const Card(
                        child: ListTile(
                          leading: Icon(Icons.info_outline),
                          title: Text('Saved sign-up details expired'),
                          subtitle: Text(
                            'They were cleared for your privacy. You can start a new sign-up at any time.',
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          if (_isSignUp) ...[
                            TextFormField(
                              controller: _fullNameController,
                              onChanged: (_) => _scheduleDraftSave(),
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Full name',
                              ),
                              validator: (value) {
                                if (_isSignUp &&
                                    (value == null || value.trim().isEmpty)) {
                                  return 'Please enter your full name';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _phoneController,
                              onChanged: (_) => _scheduleDraftSave(),
                              textInputAction: TextInputAction.next,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Phone number',
                                hintText: 'e.g. +260 97 000 0000',
                              ),
                              validator: (value) {
                                if (!_isSignUp) return null;
                                final digitsOnly = (value ?? '').replaceAll(
                                  RegExp(r'\D'),
                                  '',
                                );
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
                              decoration: const InputDecoration(
                                labelText: 'Role',
                              ),
                              items: UserRole.values
                                  .map(
                                    (role) => DropdownMenuItem<UserRole>(
                                      value: role,
                                      child: Text(_roleLabel(role)),
                                    ),
                                  )
                                  .toList(),
                              onChanged: authState.isLoading
                                  ? null
                                  : (value) {
                                      if (value != null) {
                                        setState(() => _selectedRole = value);
                                        _scheduleDraftSave();
                                      }
                                    },
                            ),
                            const SizedBox(height: 16),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: _adultConfirmed,
                              onChanged: authState.isLoading
                                  ? null
                                  : (value) => setState(
                                      () => _adultConfirmed = value ?? false,
                                    ),
                              title: const Text(
                                'I confirm that I am at least 18 years old.',
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          TextFormField(
                            controller: _emailController,
                            onChanged: (_) => _scheduleDraftSave(),
                            decoration: const InputDecoration(
                              labelText: 'Email',
                            ),
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            validator: (value) {
                              final email = value?.trim() ?? '';
                              if (email.isEmpty) return 'Please enter email';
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
                            decoration: const InputDecoration(
                              labelText: 'Password',
                            ),
                            obscureText: true,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) =>
                                authState.isLoading ? null : _submit(),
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
                          const SizedBox(height: 24),
                          ElevatedButton(
                            onPressed: authState.isLoading ? null : _submit,
                            child: authState.isLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(_isSignUp ? 'Sign Up' : 'Login'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: authState.isLoading
                          ? null
                          : () => setState(() {
                              _isSignUp = !_isSignUp;
                              _adultConfirmed = false;
                              _signupDraftExpired = false;
                            }),
                      child: Text(
                        _isSignUp
                            ? 'Already have an account? Login'
                            : "Don't have an account? Sign Up",
                      ),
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
}
