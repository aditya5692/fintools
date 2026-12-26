import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../main.dart';
import '../../domain/user_profile.dart';
import '../../providers/auth_provider.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _nameController = TextEditingController();
  final _companyController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isSignUpMode = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _rememberMe = true;
  bool _showRolePreview = false;
  Role _sandboxRole = Role.userAdmin;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    if (!isFirebaseConfigured) {
      _emailController.text = 'finance@yourcompany.com';
      _passwordController.text = 'demo-sandbox-123';
      _confirmPasswordController.text = 'demo-sandbox-123';
    }
  }

  void _submit() {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (_isSignUpMode && _nameController.text.trim().isEmpty) {
      setState(() => _validationError = 'Please enter your full name.');
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _validationError = 'Please enter a valid work email.');
      return;
    }
    if (password.length < 6) {
      setState(
        () => _validationError = 'Password must be at least 6 characters.',
      );
      return;
    }
    if (_isSignUpMode && password != _confirmPasswordController.text) {
      setState(() => _validationError = 'Passwords do not match.');
      return;
    }
    setState(() => _validationError = null);

    if (_isSignUpMode) {
      ref.read(authProvider.notifier).signUpWithEmail(
        email,
        password,
        fullName: _nameController.text.trim(),
        companyName: _companyController.text.trim(),
        rememberMe: _rememberMe,
        sandboxRole: _sandboxRole,
      );
    } else {
      ref.read(authProvider.notifier).signInWithEmail(
        email,
        password,
        rememberMe: _rememberMe,
        sandboxRole: _sandboxRole,
      );
    }
  }

  Future<void> _handleOAuth(bool isGoogle) async {
    final msg = isGoogle
        ? await ref
              .read(authProvider.notifier)
              .signInWithGoogle(rememberMe: _rememberMe)
        : await ref
              .read(authProvider.notifier)
              .signInWithMicrosoft(rememberMe: _rememberMe);
    if (msg != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: BrandColors.navy),
      );
    }
  }

  void _openForgotPasswordDialog() {
    final resetCtrl = TextEditingController(text: _emailController.text.trim());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset your password'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter your registered work email and we will send a password reset link.',
                style: TextStyle(fontSize: 13, color: BrandColors.textMuted),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: resetCtrl,
                decoration: const InputDecoration(
                  labelText: 'Work Email',
                  hintText: 'name@company.com',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final result = await ref
                  .read(authProvider.notifier)
                  .sendPasswordReset(resetCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(result)));
              }
            },
            child: const Text('Send Reset Link'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _companyController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final screenW = MediaQuery.sizeOf(context).width;
    final showSplitBrand = screenW >= 920;

    final formWidget = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: EdgeInsets.all(screenW < 520 ? 22 : 30),
            decoration: BoxDecoration(
              color: BrandColors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: BrandColors.border),
              boxShadow: [
                BoxShadow(
                  color: BrandColors.navy.withAlpha(10),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Back to Home Link
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => context.go('/'),
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('Back to Home'),
                    style: TextButton.styleFrom(
                      foregroundColor: BrandColors.textMuted,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (!showSplitBrand) ...[
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: BrandColors.indigo,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.auto_graph,
                          color: BrandColors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'Fintools',
                        style: TextStyle(
                          color: BrandColors.textPrimary,
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
                Text(
                  _isSignUpMode ? 'Create your account' : 'Sign in to Fintools',
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: BrandColors.textPrimary,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _isSignUpMode
                      ? 'Start your 14-day free trial. No credit card required.'
                      : 'Enter your work email and password to continue.',
                  style: const TextStyle(
                    color: BrandColors.textMuted,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 22),

                if (_validationError != null) _errorBanner(_validationError!),
                if (authState.hasError) _errorBanner('${authState.error}'),

                // Show SSO buttons cleanly only when Firebase Auth is configured
                if (isFirebaseConfigured) ...[
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _handleOAuth(true),
                          icon: const Icon(Icons.g_mobiledata, size: 22),
                          label: const Text('Google', style: TextStyle(fontSize: 13.5)),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _handleOAuth(false),
                          icon: const Icon(Icons.window, size: 16),
                          label: const Text('Microsoft', style: TextStyle(fontSize: 13.5)),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Row(
                    children: [
                      Expanded(child: Divider(color: BrandColors.border)),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'or continue with email',
                          style: TextStyle(
                            color: BrandColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Expanded(child: Divider(color: BrandColors.border)),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],

                if (_isSignUpMode) ...[
                  _formLabel('Full Name'),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _nameController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      hintText: 'e.g. CA Aditya Sharma',
                    ),
                  ),
                  const SizedBox(height: 14),
                  _formLabel('Company / CA Firm (Optional)'),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _companyController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      hintText: 'e.g. Acme Industries Pvt Ltd',
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                _formLabel('Work Email'),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: 'you@company.com',
                    prefixIcon: Icon(Icons.mail_outline, size: 18),
                  ),
                ),
                const SizedBox(height: 14),

                _formLabel('Password'),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    hintText: 'Enter your password',
                    prefixIcon: const Icon(Icons.lock_outline, size: 18),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  onFieldSubmitted: (_) => _isSignUpMode ? null : _submit(),
                ),

                if (_isSignUpMode) ...[
                  const SizedBox(height: 14),
                  _formLabel('Confirm Password'),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _confirmPasswordController,
                    obscureText: _obscureConfirm,
                    decoration: InputDecoration(
                      hintText: 'Re-enter your password',
                      prefixIcon: const Icon(Icons.lock_outline, size: 18),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureConfirm
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 18,
                        ),
                        onPressed: () =>
                            setState(() => _obscureConfirm = !_obscureConfirm),
                      ),
                    ),
                    onFieldSubmitted: (_) => _submit(),
                  ),
                ],

                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: () => setState(() => _rememberMe = !_rememberMe),
                      borderRadius: BorderRadius.circular(6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 22,
                            width: 22,
                            child: Checkbox(
                              value: _rememberMe,
                              onChanged: (v) =>
                                  setState(() => _rememberMe = v ?? true),
                              activeColor: BrandColors.indigo,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Keep me signed in',
                            style: TextStyle(
                              fontSize: 13,
                              color: BrandColors.textBody,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!_isSignUpMode)
                      TextButton(
                        onPressed: _openForgotPasswordDialog,
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          foregroundColor: BrandColors.indigo,
                        ),
                        child: const Text(
                          'Forgot password?',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),

                ElevatedButton(
                  onPressed: authState.isLoading ? null : _submit,
                  child: authState.isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: BrandColors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : Text(
                          _isSignUpMode ? 'Create Workspace' : 'Sign In',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
                const SizedBox(height: 18),

                // Clean single toggle between Sign In & Register
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _isSignUpMode
                          ? 'Already have an account? '
                          : 'New to Fintools? ',
                      style: const TextStyle(
                        color: BrandColors.textMuted,
                        fontSize: 13.5,
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() {
                        _isSignUpMode = !_isSignUpMode;
                        _validationError = null;
                      }),
                      child: Text(
                        _isSignUpMode ? 'Sign in' : 'Create free workspace',
                        style: const TextStyle(
                          color: BrandColors.indigo,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ),

                // Optional collapsed role preview in local sandbox mode (never clutters main form)
                if (!isFirebaseConfigured) ...[
                  const SizedBox(height: 16),
                  const Divider(color: BrandColors.border),
                  const SizedBox(height: 8),
                  Center(
                    child: InkWell(
                      onTap: () =>
                          setState(() => _showRolePreview = !_showRolePreview),
                      child: Text(
                        _showRolePreview
                            ? 'Hide demo role selector'
                            : 'Demo workspace · Preview as another role',
                        style: const TextStyle(
                          fontSize: 12,
                          color: BrandColors.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  if (_showRolePreview) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<Role>(
                      initialValue: _sandboxRole,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Preview Role',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: Role.userAdmin,
                          child: Text('Workspace Admin'),
                        ),
                        DropdownMenuItem(
                          value: Role.reviewer,
                          child: Text('Approver / Reviewer'),
                        ),
                        DropdownMenuItem(
                          value: Role.editor,
                          child: Text('Lease Preparer'),
                        ),
                        DropdownMenuItem(
                          value: Role.userTenant,
                          child: Text('Statutory Auditor (Read-Only)'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _sandboxRole = v);
                      },
                    ),
                  ],
                ],

                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  children: [
                    const Text(
                      'By continuing, you agree to our',
                      style: TextStyle(fontSize: 11.5, color: BrandColors.textMuted),
                    ),
                    InkWell(
                      onTap: () => context.go('/terms'),
                      child: const Text(
                        'Terms',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: BrandColors.indigo,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Text(
                      '&',
                      style: TextStyle(fontSize: 11.5, color: BrandColors.textMuted),
                    ),
                    InkWell(
                      onTap: () => context.go('/privacy'),
                      child: const Text(
                        'Privacy Policy',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: BrandColors.indigo,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!showSplitBrand) {
      return Scaffold(
        backgroundColor: BrandColors.surface,
        body: SafeArea(child: formWidget),
      );
    }

    return Scaffold(
      backgroundColor: BrandColors.surface,
      body: Row(
        children: [
          Expanded(
            flex: 5,
            child: Container(
              decoration: const BoxDecoration(
                gradient: BrandColors.heroDarkGradient,
              ),
              padding: const EdgeInsets.all(48.0),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: BrandColors.indigo,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.auto_graph,
                                color: BrandColors.white,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Text(
                              'Fintools',
                              style: TextStyle(
                                color: BrandColors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 36),
                        const Text(
                          'Audit-Ready\nInd AS 116 & 118.',
                          style: TextStyle(
                            fontSize: 40,
                            fontWeight: FontWeight.w800,
                            color: BrandColors.white,
                            height: 1.12,
                            letterSpacing: -0.8,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Deterministic ROU schedules, 3-column comparative Schedule III disclosures, Ind AS 118 / IFRS 18 MPM EBITDA bridges, and balanced ERP journal vouchers.',
                          style: TextStyle(
                            fontSize: 15.5,
                            color: BrandColors.textOnDarkMuted,
                            height: 1.6,
                          ),
                        ),
                        const SizedBox(height: 32),
                        _brandHighlight(
                          Icons.verified_outlined,
                          'Zero-Drift Compound IBR Math',
                          '100% parity across Schedules, Disclosures & formula-linked Excel packs.',
                        ),
                        const SizedBox(height: 14),
                        _brandHighlight(
                          Icons.shield_outlined,
                          'ICFR Controls & Tenant Isolation',
                          'Maker-Checker approvals, period-close locks & retained sessions.',
                        ),
                        const SizedBox(height: 14),
                        _brandHighlight(
                          Icons.layers_outlined,
                          'Scales from 1 to 5,000+ Leases',
                          '3-sheet Excel bulk onboarding & compact enterprise workbook exports.',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(flex: 5, child: formWidget),
        ],
      ),
    );
  }

  Widget _errorBanner(String msg) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: BrandColors.dangerTint,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 16, color: BrandColors.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              msg,
              style: const TextStyle(color: Color(0xFF991B1B), fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _brandHighlight(IconData icon, String title, String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: BrandColors.white.withAlpha(18),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: BrandColors.indigoLight, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: BrandColors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: BrandColors.textOnDarkMuted,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _formLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: BrandColors.textBody,
      ),
    );
  }
}
