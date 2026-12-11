import 'package:flutter/material.dart';
import '../utils/constants.dart';
import '../utils/theme.dart';
import 'bottom_nav_bar.dart';

class EditorialSectionHeader extends StatelessWidget {
  final String? eyebrow;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const EditorialSectionHeader({
    super.key,
    this.eyebrow,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow != null && eyebrow!.isNotEmpty) ...[
                Text(
                  eyebrow!.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Text(
                title,
                style: AppTheme.editorialHeadline(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 12),
          trailing!,
        ],
      ],
    );
  }
}

class EditorialAuthScaffold extends StatelessWidget {
  final Widget formContent;
  final String showcaseEyebrow;
  final String showcaseTitle;
  final String showcaseSubtitle;
  final List<({IconData icon, String title, String detail})> highlights;
  final PreferredSizeWidget? appBar;

  const EditorialAuthScaffold({
    super.key,
    required this.formContent,
    this.showcaseEyebrow = 'SKIN GLOW STUDIO',
    this.showcaseTitle = 'Mindful Skincare, Grounded in Optics.',
    this.showcaseSubtitle =
        'Track multi-indicator facial balance, verify INCI formulations, and curate thoughtful AM/PM routines.',
    this.highlights = const [
      (
        icon: Icons.spa_outlined,
        title: 'Botanical Skin Clarity',
        detail: 'Calm evaluation of acne, redness, texture, and dark spots.',
      ),
      (
        icon: Icons.science_outlined,
        title: 'Universal INCI Check',
        detail: 'Analyze ingredient labels for soothing actives and sensitizers.',
      ),
      (
        icon: Icons.auto_graph_rounded,
        title: 'Longitudinal Progress',
        detail: 'Compare scans side-by-side in an uncluttered studio view.',
      ),
    ],
    this.appBar,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isSplitDesktop = screenWidth >= 900;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: appBar,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: isSplitDesktop ? 32 : 20,
              vertical: isSplitDesktop ? 28 : 20,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isSplitDesktop
                    ? AppConstants.maxEditorialAuthWidth
                    : AppConstants.maxAuthWidth,
              ),
              child: isSplitDesktop
                  ? Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: AppColors.border),
                        boxShadow: const [
                          BoxShadow(
                            color: AppColors.softShadow,
                            blurRadius: 28,
                            offset: Offset(0, 10),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 5,
                              child: Container(
                                padding: const EdgeInsets.all(36),
                                decoration: const BoxDecoration(
                                  gradient: AppColors.heroGradient,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(AppRadii.pill),
                                            border: Border.all(
                                              color: AppColors.lavenderLight.withValues(alpha: 0.35),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                width: 6,
                                                height: 6,
                                                decoration: const BoxDecoration(
                                                  color: AppColors.lavenderLight,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                showcaseEyebrow,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 1.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 28),
                                        Text(
                                          showcaseTitle,
                                          style: AppTheme.editorialHeadline(
                                            fontSize: 30,
                                            color: Colors.white,
                                            height: 1.2,
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        Text(
                                          showcaseSubtitle,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.84),
                                            fontSize: 14,
                                            height: 1.55,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 32),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: highlights
                                          .map(
                                            (item) => Padding(
                                              padding: const EdgeInsets.only(bottom: 16),
                                              child: Row(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets.all(8),
                                                    decoration: BoxDecoration(
                                                      color: Colors.white.withValues(alpha: 0.12),
                                                      borderRadius: BorderRadius.circular(10),
                                                    ),
                                                    child: Icon(
                                                      item.icon,
                                                      size: 18,
                                                      color: AppColors.lavenderLight,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          item.title,
                                                          style: const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 13.5,
                                                            fontWeight: FontWeight.w600,
                                                          ),
                                                        ),
                                                        const SizedBox(height: 2),
                                                        Text(
                                                          item.detail,
                                                          style: TextStyle(
                                                            color: Colors.white.withValues(alpha: 0.72),
                                                            fontSize: 12,
                                                            height: 1.4,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 6,
                              child: Padding(
                                padding: const EdgeInsets.all(36),
                                child: formContent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : formContent,
            ),
          ),
        ),
      ),
    );
  }
}

class EditorialWorkspaceShell extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final Widget child;
  final VoidCallback? onOpenIngredients;
  final VoidCallback? onOpenCompare;

  const EditorialWorkspaceShell({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    required this.child,
    this.onOpenIngredients,
    this.onOpenCompare,
  });

  static const _navItems = [
    (
      index: 0,
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
      activeIcon: Icons.dashboard_rounded,
    ),
    (
      index: 1,
      label: 'Skin Scan',
      icon: Icons.camera_alt_outlined,
      activeIcon: Icons.camera_alt_rounded,
    ),
    (
      index: 2,
      label: 'History',
      icon: Icons.auto_graph_outlined,
      activeIcon: Icons.auto_graph_rounded,
    ),
    (
      index: 3,
      label: 'Profile',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= AppConstants.desktopBreakpoint;
    final isTablet = width >= AppConstants.tabletBreakpoint && !isDesktop;

    if (isDesktop) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Row(
          children: [
            _DesktopSidebar(
              currentIndex: currentIndex,
              onTabSelected: onTabSelected,
              onOpenIngredients: onOpenIngredients,
              onOpenCompare: onOpenCompare,
            ),
            Expanded(child: child),
          ],
        ),
      );
    }

    if (isTablet) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Row(
          children: [
            Container(
              width: 84,
              decoration: const BoxDecoration(
                color: AppColors.sidebarSurface,
                border: Border(
                  right: BorderSide(color: AppColors.border, width: 1),
                ),
              ),
              child: SafeArea(
                child: Column(
                  children: [
                    const SizedBox(height: 18),
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: AppColors.heroGradient,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.spa_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Expanded(
                      child: Column(
                        children: _navItems.map((item) {
                          final active = currentIndex == item.index;
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => onTabSelected(item.index),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  color: active ? AppColors.accent : Colors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                  border: active
                                      ? Border.all(color: AppColors.primaryLighter)
                                      : null,
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      active ? item.activeIcon : item.icon,
                                      size: 21,
                                      color: active ? AppColors.primary : AppColors.textSecondary,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      item.index == 1 ? 'Scan' : item.label,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                        color: active ? AppColors.primary : AppColors.textSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    if (onOpenIngredients != null) ...[
                      IconButton(
                        tooltip: 'Ingredient Checker',
                        icon: const Icon(Icons.science_outlined, color: AppColors.textSecondary),
                        onPressed: onOpenIngredients,
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(child: child),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: child,
      bottomNavigationBar: CustomBottomNavBar(
        currentIndex: currentIndex,
        onTap: onTabSelected,
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback? onOpenIngredients;
  final VoidCallback? onOpenCompare;

  const _DesktopSidebar({
    required this.currentIndex,
    required this.onTabSelected,
    this.onOpenIngredients,
    this.onOpenCompare,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 252,
      decoration: const BoxDecoration(
        color: AppColors.sidebarSurface,
        border: Border(
          right: BorderSide(color: AppColors.border, width: 1),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Editorial Brand Header
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: AppColors.heroGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.spa_outlined,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SkinGlow',
                          style: AppTheme.editorialHeadline(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                color: AppColors.lavender,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Flexible(
                              child: Text(
                                'SKINCARE STUDIO',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.4,
                                  color: AppColors.textLight,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  'WORKSPACE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: AppColors.textLight,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ...EditorialWorkspaceShell._navItems.map((item) {
                final active = currentIndex == item.index;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => onTabSelected(item.index),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          color: active ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          border: active
                              ? Border.all(color: AppColors.border)
                              : Border.all(color: Colors.transparent),
                          boxShadow: active
                              ? const [
                                  BoxShadow(
                                    color: AppColors.softShadow,
                                    blurRadius: 8,
                                    offset: Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              active ? item.activeIcon : item.icon,
                              size: 19,
                              color: active ? AppColors.primary : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                item.label,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                  color: active ? AppColors.textPrimary : AppColors.textSecondary,
                                ),
                              ),
                            ),
                            if (active)
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 22),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  'TOOLS',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: AppColors.textLight,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (onOpenIngredients != null)
                _SidebarActionLink(
                  icon: Icons.science_outlined,
                  label: 'Ingredient Checker',
                  onTap: onOpenIngredients!,
                ),
              if (onOpenCompare != null)
                _SidebarActionLink(
                  icon: Icons.compare_rounded,
                  label: 'Compare Scans',
                  onTap: onOpenCompare!,
                ),
              const Spacer(),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.lavenderMist,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.lavenderLight),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 16,
                      color: AppColors.lavender,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Cosmetic skin awareness platform — not medical diagnosis.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarActionLink extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SidebarActionLink({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: AppColors.lavender),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const Icon(
                  Icons.arrow_outward_rounded,
                  size: 14,
                  color: AppColors.textLight,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

