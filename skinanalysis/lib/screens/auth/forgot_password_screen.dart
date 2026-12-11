import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../utils/constants.dart';
import '../../utils/theme.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/editorial_shell.dart';

class ForgotPasswordScreen extends StatefulWidget {
  final String? initialEmail;
  final String? initialToken;

  const ForgotPasswordScreen({
    super.key,
    this.initialEmail,
    this.initialToken,
  });

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _requestFormKey = GlobalKey<FormState>();
  final _resetFormKey = GlobalKey<FormState>();

  late final TextEditingController _emailController;
  final _tokenController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isRequesting = false;
  bool _isResetting = false;
  bool _showResetStep = false;
  bool _resetComplete = false;

  bool? _emailSent;
  String? _deliveryMessage;
  int _expiresMinutes = 15;
  String? _errorMessage;
  String? _successMessage;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail ?? '');
    if (widget.initialToken != null && widget.initialToken!.trim().isNotEmpty) {
      _tokenController.text = _extractResetToken(widget.initialToken!);
      _showResetStep = true;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _tokenController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  String _extractResetToken(String rawInput) {
    final trimmed = rawInput.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      final queryToken = uri.queryParameters['token'];
      if (queryToken != null && queryToken.trim().isNotEmpty) {
        return queryToken.trim();
      }
      if (uri.fragment.contains('token=')) {
        final fragUri = Uri.tryParse(uri.fragment);
        final fragToken = fragUri?.queryParameters['token'];
        if (fragToken != null && fragToken.trim().isNotEmpty) {
          return fragToken.trim();
        }
      }
    }
    return trimmed;
  }

  double _getPasswordStrength(String password) {
    if (password.isEmpty) return 0;
    double strength = 0;
    if (password.length >= 6) strength += 0.2;
    if (password.length >= 8) strength += 0.1;
    if (password.contains(RegExp(r'[A-Z]'))) strength += 0.2;
    if (password.contains(RegExp(r'[a-z]'))) strength += 0.1;
    if (password.contains(RegExp(r'[0-9]'))) strength += 0.2;
    if (password.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'))) strength += 0.2;
    return strength.clamp(0.0, 1.0);
  }

  Color _getStrengthColor(double strength) {
    if (strength <= 0.3) return AppColors.error;
    if (strength <= 0.6) return AppColors.warning;
    return AppColors.success;
  }

  String _getStrengthLabel(double strength) {
    if (strength <= 0.3) return 'Weak';
    if (strength <= 0.6) return 'Medium';
    return 'Strong';
  }

  Future<void> _requestReset() async {
    if (!_requestFormKey.currentState!.validate()) return;

    setState(() {
      _isRequesting = true;
      _errorMessage = null;
      _successMessage = null;
      _resetComplete = false;
    });

    final result = await AuthService.instance.requestPasswordReset(
      email: _emailController.text.trim(),
    );

    if (!mounted) return;
    setState(() {
      _isRequesting = false;
      if (result.success) {
        _emailSent = result.emailSent;
        _deliveryMessage = result.message;
        _expiresMinutes = result.expiresInMinutes;
        if (result.emailSent) {
          _showResetStep = true;
        }
      } else {
        _errorMessage = result.message;
      }
    });
  }

  Future<void> _confirmReset() async {
    if (!_resetFormKey.currentState!.validate()) return;

    setState(() {
      _isResetting = true;
      _errorMessage = null;
      _successMessage = null;
    });

    final extractedToken = _extractResetToken(_tokenController.text);
    final result = await AuthService.instance.confirmPasswordReset(
      token: extractedToken,
      newPassword: _newPasswordController.text,
    );

    if (!mounted) return;
    setState(() {
      _isResetting = false;
      if (result.success) {
        _resetComplete = true;
        _successMessage = result.message;
        _tokenController.clear();
        _newPasswordController.clear();
        _confirmPasswordController.clear();
      } else {
        _errorMessage = result.message;
      }
    });

    if (result.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isSplitDesktop = screenWidth >= 900;
    final isTablet = screenWidth > 600 && !isSplitDesktop;

    final formBody = Container(
      padding: isTablet ? const EdgeInsets.all(28) : EdgeInsets.zero,
      decoration: isTablet
          ? BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.border),
              boxShadow: const [
                BoxShadow(
                  color: AppColors.softShadow,
                  blurRadius: 20,
                  offset: Offset(0, 6),
                ),
              ],
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isSplitDesktop) ...[
            Center(
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: AppColors.primarySubtle,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.primaryLighter),
                ),
                child: const Icon(
                  Icons.lock_reset_rounded,
                  size: 30,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            _resetComplete ? 'Password Updated' : 'Forgot Your Password?',
            textAlign: isSplitDesktop ? TextAlign.left : TextAlign.center,
            style: AppTheme.editorialHeadline(
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _resetComplete
                ? 'You can now sign in with your new password.'
                : 'Enter your registered email address to receive a single-use password reset link.',
            textAlign: isSplitDesktop ? TextAlign.left : TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),

          if (_errorMessage != null) ...[
            _buildStatusBanner(
              icon: Icons.error_outline_rounded,
              text: _errorMessage!,
              bgColor: AppColors.errorLight,
              fgColor: AppColors.error,
            ),
            const SizedBox(height: 16),
          ],

          if (_successMessage != null) ...[
            _buildStatusBanner(
              icon: Icons.check_circle_outline_rounded,
              text: _successMessage!,
              bgColor: AppColors.successLight,
              fgColor: AppColors.emerald,
            ),
            const SizedBox(height: 16),
          ],

          if (_resetComplete) ...[
            CustomButton(
              text: 'Back to Sign In',
              onPressed: () {
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  '/login',
                  (route) => false,
                );
              },
            ),
          ] else ...[
            Form(
              key: _requestFormKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CustomTextField(
                    controller: _emailController,
                    labelText: 'Email Address',
                    hintText: 'Enter your account email',
                    prefixIcon: Icons.email_outlined,
                    keyboardType: TextInputType.emailAddress,
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty) {
                        return 'Please enter your email address';
                      }
                      if (!RegExp(r'^[\w\.\+\-]+@([\w-]+\.)+[\w-]{2,}$')
                          .hasMatch(trimmed)) {
                        return 'Please enter a valid email address';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  CustomButton(
                    text: _emailSent == true ? 'Resend Reset Link' : 'Send Reset Link',
                    onPressed: _requestReset,
                    isLoading: _isRequesting,
                  ),
                ],
              ),
            ),

            if (_deliveryMessage != null) ...[
              const SizedBox(height: 16),
              _buildStatusBanner(
                icon: _emailSent == true
                    ? Icons.mark_email_read_outlined
                    : Icons.mail_lock_outlined,
                title: _emailSent == true
                    ? 'Check Your Email (valid for $_expiresMinutes min)'
                    : 'Password Recovery Temporarily Unavailable',
                text: _deliveryMessage!,
                bgColor: _emailSent == true
                    ? AppColors.successLight
                    : AppColors.warningLight,
                fgColor: _emailSent == true ? AppColors.emerald : AppColors.amber,
              ),
            ],

            if (!_showResetStep) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () {
                  setState(() => _showResetStep = true);
                },
                child: const Text(
                  'Already have a reset link or token?',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],

            if (_showResetStep) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Divider(color: AppColors.border),
              ),
              Form(
                key: _resetFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CustomTextField(
                      controller: _tokenController,
                      labelText: 'Reset Link or Token',
                      hintText: 'Paste the reset link or token from your email',
                      prefixIcon: Icons.vpn_key_outlined,
                      validator: (value) {
                        final extracted = _extractResetToken(value ?? '');
                        if (extracted.isEmpty) {
                          return 'Please enter your reset link or token';
                        }
                        if (extracted.length < 6) {
                          return 'Reset token appears invalid';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    CustomTextField(
                      controller: _newPasswordController,
                      labelText: 'New Password',
                      hintText: 'Enter new password (min 6 characters)',
                      prefixIcon: Icons.lock_outlined,
                      obscureText: true,
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please enter a new password';
                        }
                        if (value.trim().isEmpty) {
                          return 'Password cannot be blank spaces';
                        }
                        if (value.length < 6) {
                          return 'Password must be at least 6 characters';
                        }
                        return null;
                      },
                    ),
                    if (_newPasswordController.text.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _buildPasswordStrength(),
                    ],
                    const SizedBox(height: 14),
                    CustomTextField(
                      controller: _confirmPasswordController,
                      labelText: 'Confirm New Password',
                      hintText: 'Re-enter your new password',
                      prefixIcon: Icons.lock_outlined,
                      obscureText: true,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please confirm your new password';
                        }
                        if (value != _newPasswordController.text) {
                          return 'Passwords do not match';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    CustomButton(
                      text: 'Confirm Password Reset',
                      onPressed: _confirmReset,
                      isLoading: _isResetting,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );

    return EditorialAuthScaffold(
      showcaseTitle: 'Account Recovery, Handled Securely.',
      showcaseSubtitle:
          'Single-use, time-limited password reset links protect your skincare records and sign out old sessions automatically.',
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Reset Password',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
      ),
      formContent: formBody,
    );
  }

  Widget _buildPasswordStrength() {
    final strength = _getPasswordStrength(_newPasswordController.text);
    final color = _getStrengthColor(strength);
    final label = _getStrengthLabel(strength);
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: strength,
              backgroundColor: AppColors.surfaceVariant,
              color: color,
              minHeight: 4,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusBanner({
    required IconData icon,
    String? title,
    required String text,
    required Color bgColor,
    required Color fgColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fgColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: fgColor, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title,
                    style: TextStyle(
                      color: fgColor,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  text,
                  style: TextStyle(
                    color: fgColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
