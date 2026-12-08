import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../admin_theme.dart';
import '../services/admin_repository.dart';
import 'admin_dashboard.dart';

class AdminAuthGate extends StatefulWidget {
  const AdminAuthGate({required this.client, super.key});

  final SupabaseClient client;

  @override
  State<AdminAuthGate> createState() => _AdminAuthGateState();
}

class _AdminAuthGateState extends State<AdminAuthGate> {
  late final AdminRepository _repository;
  late final StreamSubscription<AuthState> _authSubscription;
  bool _checking = false;
  bool _isAdmin = false;
  String? _verifiedUserId;
  String? _gateMessage;

  @override
  void initState() {
    super.initState();
    _repository = AdminRepository(widget.client);
    _authSubscription = widget.client.auth.onAuthStateChange.listen(
      (state) {
        final userId = state.session?.user.id;
        if (userId == null) {
          if (!mounted) return;
          setState(() {
            _checking = false;
            _isAdmin = false;
            _verifiedUserId = null;
          });
          return;
        }
        unawaited(_verify(userId));
      },
      onError: (Object error, StackTrace stackTrace) {
        if (kDebugMode) debugPrint('Admin auth stream failed: $error');
        if (mounted) {
          setState(() {
            _checking = false;
            _isAdmin = false;
            _gateMessage = 'Your admin session could not be verified.';
          });
        }
      },
    );
    final userId = widget.client.auth.currentUser?.id;
    if (userId != null) unawaited(_verify(userId));
  }

  Future<void> _verify(String userId) async {
    if (_verifiedUserId == userId && (_checking || _isAdmin)) return;
    setState(() {
      _checking = true;
      _isAdmin = false;
      _verifiedUserId = userId;
    });
    try {
      final allowed = await _repository.isAdmin(userId);
      if (!mounted || widget.client.auth.currentUser?.id != userId) return;
      if (!allowed) {
        await widget.client.auth.signOut();
        if (!mounted) return;
        setState(() {
          _checking = false;
          _isAdmin = false;
          _gateMessage = 'Access denied. This account is not an admin.';
          _verifiedUserId = null;
        });
        return;
      }
      setState(() {
        _checking = false;
        _isAdmin = true;
        _gateMessage = null;
      });
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Admin profile verification failed: $error\n$stackTrace');
      }
      if (!mounted || widget.client.auth.currentUser?.id != userId) return;
      await widget.client.auth.signOut();
      if (!mounted) return;
      setState(() {
        _checking = false;
        _isAdmin = false;
        _gateMessage = 'We could not verify admin access. Please sign in again.';
        _verifiedUserId = null;
      });
    }
  }

  @override
  void dispose() {
    unawaited(_authSubscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_isAdmin) {
      return AdminDashboard(client: widget.client);
    }
    return AdminSignInScreen(
      client: widget.client,
      repository: _repository,
      initialMessage: _gateMessage,
      onSignedIn: _verify,
    );
  }
}

class AdminSignInScreen extends StatefulWidget {
  const AdminSignInScreen({
    required this.client,
    required this.repository,
    this.initialMessage,
    this.onSignedIn,
    super.key,
  });

  final SupabaseClient client;
  final AdminRepository repository;
  final String? initialMessage;
  final ValueChanged<String>? onSignedIn;

  @override
  State<AdminSignInScreen> createState() => _AdminSignInScreenState();
}

class _AdminSignInScreenState extends State<AdminSignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _submitting = false;
  bool _obscurePassword = true;
  String? _message;

  @override
  void initState() {
    super.initState();
    _message = widget.initialMessage;
  }

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _message = null;
    });
    try {
      final response = await widget.client.auth.signInWithPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      final userId = response.user?.id;
      if (userId == null || !await widget.repository.isAdmin(userId)) {
        await widget.client.auth.signOut();
        if (mounted) {
          setState(() {
            _message = 'Access denied. This account is not an admin.';
          });
        }
        return;
      }
      widget.onSignedIn?.call(userId);
    } on AuthException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Admin sign-in failed: $error\n$stackTrace');
      }
      if (mounted) {
        setState(() {
          _message = 'Sign-in failed. Check your connection and try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.forest_rounded,
                          size: 44,
                          color: AdminColors.accent,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'PickApp Admin',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Private operations for the founding team',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AdminColors.accent,
                          ),
                        ),
                        const SizedBox(height: 28),
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          validator: (value) => value == null ||
                                  !value.trim().contains('@')
                              ? 'Enter a valid email address'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          autofillHints: const [AutofillHints.password],
                          onFieldSubmitted: (_) => _signIn(),
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          validator: (value) => value == null || value.isEmpty
                              ? 'Enter your password'
                              : null,
                        ),
                        if (_message != null) ...[
                          const SizedBox(height: 16),
                          _MessageBanner(message: _message!),
                        ],
                        const SizedBox(height: 22),
                        FilledButton(
                          onPressed: _submitting ? null : _signIn,
                          child: _submitting
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AdminColors.canvas,
                                  ),
                                )
                              : const Text('Sign in'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AdminColors.elevated,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AdminColors.error.withValues(alpha: 0.6)),
    ),
    child: Text(
      message,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: AdminColors.error,
      ),
    ),
  );
}
