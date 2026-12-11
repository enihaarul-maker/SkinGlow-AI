import 'package:flutter/material.dart';
import '../models/profile_model.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../utils/constants.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserModel? _user;
  ProfileModel? _profile;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    try {
      _user = await AuthService.instance.getCurrentUserFromBackend();
      if (_user == null && mounted) {
        Navigator.pushReplacementNamed(context, '/login');
        return;
      }

      try {
        final profileJson = await ApiService.instance.getProfile();
        if (profileJson != null) {
          _profile = ProfileModel(
            id: 0,
            userId: 0,
            age: (profileJson['age'] as num).toInt(),
            gender: (profileJson['gender'] as String?) ?? 'Other',
            height: ((profileJson['height_cm'] ?? 170.0) as num).toDouble(),
            weight: ((profileJson['weight_kg'] ?? 65.0) as num).toDouble(),
            skinType: (profileJson['skin_type'] as String?) ?? 'Normal',
            allergies: profileJson['allergies'] as String?,
          );
        }
      } catch (pErr) {
        debugPrint('Backend profile fetch error: $pErr');
        if (_user != null && _user!.id != null && _user!.id! > 0) {
          _profile = await DatabaseService.instance.getProfile(_user!.id!);
        }
      }
    } catch (e) {
      debugPrint('Error loading profile: $e');
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _logout({bool logoutAll = false}) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(logoutAll ? 'Sign Out All Devices' : 'Sign Out'),
        content: Text(
          logoutAll
              ? 'This will end all active sessions on every device. You will need to sign in again.'
              : 'Are you sure you want to sign out? This will end your current session.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              logoutAll ? 'Sign Out All' : 'Sign Out',
              style: const TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await AuthService.instance.logoutBackend(logoutAll: logoutAll);
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
    }
  }

  void _showScanTipsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Tips for Accurate Skin Scans',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 14),
                _buildGuidePoint(
                  Icons.wb_sunny_outlined,
                  'Use even, natural lighting',
                  'Face a soft light source and avoid harsh overhead shadows or direct flash.',
                ),
                const SizedBox(height: 12),
                _buildGuidePoint(
                  Icons.face_retouching_natural,
                  'Keep your full face clear',
                  'Pull hair away from your forehead and remove sunglasses before capturing.',
                ),
                const SizedBox(height: 12),
                _buildGuidePoint(
                  Icons.health_and_safety_outlined,
                  'Cosmetic wellness guidance',
                  'SkinGlow AI offers cosmetic skincare insights and routine tips, not medical diagnosis.',
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Got It',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGuidePoint(IconData icon, String title, String description) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.primarySubtle,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: AppColors.primary, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final displayName = (_user?.name ?? '').trim().isNotEmpty ? _user!.name.trim() : 'User';
    final initial = displayName.substring(0, 1).toUpperCase();

    final headerCard = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(
            color: AppColors.softShadow,
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              gradient: AppColors.heroGradient,
              borderRadius: BorderRadius.circular(26),
              boxShadow: const [
                BoxShadow(
                  color: AppColors.floatingShadow,
                  blurRadius: 16,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Center(
              child: Text(
                initial,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            displayName,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 21,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            _user?.email ?? '',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 13.5,
                ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.lavenderMist,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.lavenderLight),
            ),
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified_rounded, size: 14, color: AppColors.lavender),
                  SizedBox(width: 5),
                  Text(
                    'Skin Glow Member',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    final securitySection = _buildInfoSection('Account & Security', [
      _buildActionRow(
        icon: Icons.lock_reset_rounded,
        label: 'Change Password',
        subtitle: 'Update password and revoke old sessions',
        onTap: () {
          Navigator.pushNamed(context, '/change-password');
        },
      ),
      const Divider(height: 18, color: AppColors.borderLight),
      _buildActionRow(
        icon: Icons.devices_other_rounded,
        label: 'Sign Out All Devices',
        subtitle: 'End all active sessions on every device',
        onTap: () => _logout(logoutAll: true),
      ),
    ]);

    final helpSection = _buildInfoSection('Help & Support', [
      _buildActionRow(
        icon: Icons.help_outline_rounded,
        label: 'Skin Scan Guide & Tips',
        subtitle: 'Lighting and framing advice for clear photos',
        onTap: _showScanTipsSheet,
      ),
    ]);

    final aboutSection = _buildInfoSection('About SkinGlow AI', [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primarySubtle,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.auto_awesome_outlined,
              color: AppColors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your Personal Skincare Companion',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'SkinGlow AI helps you track visible skin wellness trends, '
                  'check cosmetic ingredient suitability, and organize daily AM/PM '
                  'skincare routines. Results are intended for general skincare '
                  'awareness and do not constitute medical diagnosis.',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ]);

    final logoutButton = SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton.icon(
        onPressed: _logout,
        icon: const Icon(Icons.logout_rounded, color: AppColors.error, size: 20),
        label: const Text(
          'Sign Out',
          style: TextStyle(
            color: AppColors.error,
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          side: const BorderSide(color: AppColors.error, width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _isLoading
            ? _buildLoadingState()
            : LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 820;
                  final hPad = constraints.maxWidth >= 1100 ? 32.0 : 20.0;

                  return SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 20),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: AppConstants.maxContentWidth),
                        child: Column(
                          crossAxisAlignment: isWide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                          children: [
                            const SizedBox(height: 6),
                            Text(
                              'Profile',
                              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const SizedBox(height: 20),
                            if (isWide)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Column(
                                      children: [
                                        headerCard,
                                        if (_profile != null) ...[
                                          const SizedBox(height: 18),
                                          _buildInfoSection('Personal Details', [
                                            _buildInfoRow(Icons.cake_outlined, 'Age', '${_profile!.age} years'),
                                            _buildInfoRow(Icons.person_outline_rounded, 'Gender', _profile!.gender),
                                            _buildInfoRow(Icons.height_rounded, 'Height', '${_profile!.height.toStringAsFixed(0)} cm'),
                                            _buildInfoRow(
                                              Icons.monitor_weight_outlined,
                                              'Weight',
                                              '${_profile!.weight.toStringAsFixed(0)} kg',
                                              isLast: true,
                                            ),
                                          ]),
                                          const SizedBox(height: 16),
                                          _buildInfoSection('Skin Profile & Sensitivities', [
                                            _buildInfoRow(
                                              Icons.spa_outlined,
                                              'Skin Type',
                                              _profile!.skinType,
                                              isLast: _profile!.allergies == null || _profile!.allergies!.isEmpty,
                                            ),
                                            if (_profile!.allergies != null && _profile!.allergies!.isNotEmpty)
                                              _buildInfoRow(
                                                Icons.warning_amber_outlined,
                                                'Known Allergies',
                                                _profile!.allergies!,
                                                isLast: true,
                                              ),
                                          ]),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 24),
                                  Expanded(
                                    flex: 6,
                                    child: Column(
                                      children: [
                                        securitySection,
                                        const SizedBox(height: 16),
                                        helpSection,
                                        const SizedBox(height: 16),
                                        aboutSection,
                                        const SizedBox(height: 24),
                                        logoutButton,
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            else ...[
                              headerCard,
                              const SizedBox(height: 18),
                              if (_profile != null) ...[
                                _buildInfoSection('Personal Details', [
                                  _buildInfoRow(Icons.cake_outlined, 'Age', '${_profile!.age} years'),
                                  _buildInfoRow(Icons.person_outline_rounded, 'Gender', _profile!.gender),
                                  _buildInfoRow(Icons.height_rounded, 'Height', '${_profile!.height.toStringAsFixed(0)} cm'),
                                  _buildInfoRow(
                                    Icons.monitor_weight_outlined,
                                    'Weight',
                                    '${_profile!.weight.toStringAsFixed(0)} kg',
                                    isLast: true,
                                  ),
                                ]),
                                const SizedBox(height: 16),
                                _buildInfoSection('Skin Profile & Sensitivities', [
                                  _buildInfoRow(
                                    Icons.spa_outlined,
                                    'Skin Type',
                                    _profile!.skinType,
                                    isLast: _profile!.allergies == null || _profile!.allergies!.isEmpty,
                                  ),
                                  if (_profile!.allergies != null && _profile!.allergies!.isNotEmpty)
                                    _buildInfoRow(
                                      Icons.warning_amber_outlined,
                                      'Known Allergies',
                                      _profile!.allergies!,
                                      isLast: true,
                                    ),
                                ]),
                                const SizedBox(height: 16),
                              ],
                              securitySection,
                              const SizedBox(height: 16),
                              helpSection,
                              const SizedBox(height: 16),
                              aboutSection,
                              const SizedBox(height: 24),
                              logoutButton,
                            ],
                            const SizedBox(height: 32),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.primarySubtle,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primaryLight.withValues(alpha: 0.3)),
            ),
            child: const Center(
              child: SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Loading profile information...',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoSection(String title, List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(
            color: AppColors.softShadow,
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _buildActionRow({
    required IconData icon,
    required String label,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: AppColors.primarySubtle,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: AppColors.primary, size: 18),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textLight,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(
    IconData icon,
    String label,
    String value, {
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primarySubtle,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primary, size: 18),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}
