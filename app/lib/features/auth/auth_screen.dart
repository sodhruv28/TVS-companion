import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../providers/app_providers.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.allowSkip = true});

  final bool allowSkip;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _isCreateAccount = false;
  bool _showAdvanced = false;
  bool _obscurePassword = true;

  final _nameCtrl = TextEditingController();
  final _inviteCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  late final TextEditingController _serverCtrl;
  String? _localError;

  @override
  void initState() {
    super.initState();
    final currentUrl = ref.read(syncControllerProvider).serverUrl;
    _serverCtrl = TextEditingController(
      text: currentUrl.isEmpty ? AppConstants.defaultServerUrl : currentUrl,
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _inviteCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _serverCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;
    if (email.isEmpty || pass.isEmpty) {
      setState(() => _localError = 'Enter your email and password.');
      return;
    }
    if (_isCreateAccount && pass.length < 8) {
      setState(() => _localError = 'Password must be at least 8 characters.');
      return;
    }

    setState(() => _localError = null);
    final serverUrl = _showAdvanced ? _serverCtrl.text.trim() : null;

    try {
      if (_isCreateAccount) {
        await ref.read(syncControllerProvider.notifier).register(
              email: email,
              password: pass,
              displayName: _nameCtrl.text.trim(),
              inviteCode: _inviteCtrl.text.trim(),
              serverUrl: serverUrl,
            );
      } else {
        await ref.read(syncControllerProvider.notifier).login(
              emailOrUsername: email,
              password: pass,
              serverUrl: serverUrl,
            );
      }
      if (mounted && !widget.allowSkip) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _localError = ref.read(syncControllerProvider).lastError;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final syncState = ref.watch(syncControllerProvider);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: cs.primary.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Icon(
                      Icons.electric_scooter,
                      size: 34,
                      color: cs.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'TVS iQube Cockpit',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isCreateAccount
                        ? 'Create an account to back up and sync your rides, battery calibration, and service logs.'
                        : 'Sign in to sync your rides, range calibration, and charging logs.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 24),

                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Sign In')),
                      ButtonSegment(value: true, label: Text('Create Account')),
                    ],
                    selected: {_isCreateAccount},
                    onSelectionChanged: (sel) {
                      setState(() {
                        _isCreateAccount = sel.first;
                        _localError = null;
                      });
                    },
                  ),
                  const SizedBox(height: 20),

                  if (_isCreateAccount) ...[
                    TextField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Rider Name (optional)',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _inviteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Invite Code (if enabled on server)',
                        prefixIcon: Icon(Icons.key_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      hintText: 'rider@example.com',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  TextField(
                    controller: _passCtrl,
                    obscureText: _obscurePassword,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                    ),
                  ),

                  if (_localError != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cs.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _localError!,
                        style: TextStyle(color: cs.onErrorContainer),
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: syncState.isSyncing ? null : _submit,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    child: syncState.isSyncing
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            _isCreateAccount ? 'Create Account' : 'Sign In',
                          ),
                  ),

                  if (widget.allowSkip) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: syncState.isSyncing
                          ? null
                          : () => ref
                              .read(syncControllerProvider.notifier)
                              .continueOffline(),
                      child: const Text('Continue Offline (No Account)'),
                    ),
                  ],

                  const SizedBox(height: 12),
                  Center(
                    child: TextButton.icon(
                      onPressed: () =>
                          setState(() => _showAdvanced = !_showAdvanced),
                      icon: Icon(
                        _showAdvanced
                            ? Icons.keyboard_arrow_up
                            : Icons.tune_outlined,
                        size: 18,
                      ),
                      label: const Text('Advanced server settings'),
                    ),
                  ),
                  if (_showAdvanced) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _serverCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Self-hosted Server URL',
                        hintText: 'https://iqube.example.com',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (_serverCtrl.text.trim().startsWith('http://') &&
                        !_serverCtrl.text.trim().contains('127.0.0.1') &&
                        !_serverCtrl.text.trim().contains('localhost')) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Warning: Release APKs block unencrypted HTTP. Use HTTPS (e.g. Caddy or Tailscale) for remote servers.',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: cs.error),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
