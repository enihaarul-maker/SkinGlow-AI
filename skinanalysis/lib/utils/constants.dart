import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Primary Botanical Sage Palette
  static const Color primary = Color(0xFF4F705D);
  static const Color primaryDark = Color(0xFF3A5646);
  static const Color primaryDeep = Color(0xFF25372D);
  static const Color primaryLight = Color(0xFF7D9B89);
  static const Color primaryLighter = Color(0xFFB6C9BD);
  static const Color primarySubtle = Color(0xFFEEF3EF);

  // Subtle Editorial Lavender Continuity Accents
  static const Color lavender = Color(0xFF8C7BA6);
  static const Color lavenderLight = Color(0xFFDFD8EB);
  static const Color lavenderMist = Color(0xFFF4F1F8);
  static const Color lavenderSubtle = Color(0xFFF6F4FA);
  static const Color accent = Color(0xFFE8EFEA);

  // Warm Ivory & Crisp Paper Surfaces
  static const Color background = Color(0xFFFBF8F3);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFF5F1EA);
  static const Color surfaceVariant = Color(0xFFEFEAE0);
  static const Color surfaceLavender = Color(0xFFF4F1F8);
  static const Color sidebarSurface = Color(0xFFF3EFE6);

  // Editorial Charcoal Text Hierarchy
  static const Color textPrimary = Color(0xFF1E2022);
  static const Color textSecondary = Color(0xFF52565A);
  static const Color textLight = Color(0xFF7D8083);
  static const Color textMuted = Color(0xFFB5B2AB);

  // Hairline Warm Sand Borders & Dividers
  static const Color border = Color(0xFFE5DFD3);
  static const Color borderLight = Color(0xFFEFEAE0);
  static const Color divider = Color(0xFFECE7DD);

  // Status Colors & Category Accents
  static const Color success = Color(0xFF3B7A57);
  static const Color successLight = Color(0xFFE6F2EB);
  static const Color warning = Color(0xFFC98A3A);
  static const Color warningLight = Color(0xFFFAF1E2);
  static const Color error = Color(0xFFC24B4B);
  static const Color errorLight = Color(0xFFFBEAEA);
  static const Color emerald = Color(0xFF2E6B4B);
  static const Color emeraldLight = Color(0xFFE6F2EB);
  static const Color rose = Color(0xFFC95A6B);
  static const Color roseLight = Color(0xFFFAECEE);
  static const Color amber = Color(0xFFA96E24);
  static const Color amberLight = Color(0xFFFAF1E2);
  static const Color indigo = Color(0xFF5C588C);
  static const Color indigoLight = Color(0xFFEFEEF7);
  static const Color sky = Color(0xFF3E708C);
  static const Color skyLight = Color(0xFFEAF2F7);

  // Restrained Warm Ink Shadows
  static const Color shadow = Color(0x0A1E2022);
  static const Color softShadow = Color(0x081E2022);
  static const Color cardShadow = Color(0x0B1E2022);
  static const Color elevatedShadow = Color(0x141E2022);
  static const Color floatingShadow = Color(0x144F705D);

  // Restrained Botanical & Editorial Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFF4F705D), Color(0xFF3D5949)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient heroGradient = LinearGradient(
    colors: [Color(0xFF283A30), Color(0xFF3B5546), Color(0xFF4F705D)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient glowGradient = LinearGradient(
    colors: [Color(0xFF3D5949), Color(0xFF6B6583)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient lavenderGlowGradient = LinearGradient(
    colors: [Color(0xFF4F705D), Color(0xFF7D7098)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient cardGradient = LinearGradient(
    colors: [Color(0xFFFFFFFF), Color(0xFFFBF8F3)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient amRoutineGradient = LinearGradient(
    colors: [Color(0xFFD09446), Color(0xFFC27A3A)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient pmRoutineGradient = LinearGradient(
    colors: [Color(0xFF3B3654), Color(0xFF625A82)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient splashGradient = LinearGradient(
    colors: [Color(0xFF26382E), Color(0xFF3A5546), Color(0xFF4F705D)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient scoreGradient = LinearGradient(
    colors: [Color(0xFF4F705D), Color(0xFF7D9B89)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Chart Colors
  static const Color chartAcne = Color(0xFF4F705D);
  static const Color chartRedness = Color(0xFFC95A6B);
  static const Color chartTexture = Color(0xFFC98A3A);
  static const Color chartDryness = Color(0xFFC98A3A); // Kept for backward compatibility
  static const Color chartDarkSpots = Color(0xFF7D7098);
}

class AppSpacing {
  AppSpacing._();
  static const double xxs = 2.0;
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double xxl = 24.0;
  static const double xxxl = 32.0;
  static const double huge = 40.0;
}

class AppRadii {
  AppRadii._();
  static const double xs = 6.0;
  static const double sm = 10.0;
  static const double md = 14.0;
  static const double lg = 16.0;
  static const double card = 20.0;
  static const double sheet = 24.0;
  static const double pill = 999.0;
}

class AppConstants {
  AppConstants._();

  static const String appName = 'SKIN GLOW';
  static const String appTagline = 'Thoughtful Skincare Intelligence';

  // Backend API Base URL (Platform-Aware)
  // - Chrome/Web & Windows Desktop: http://127.0.0.1:8000
  // - Android (Phone LAN dev build): http://10.245.134.167:8000
  static const String _envApiBaseUrl =
      String.fromEnvironment('API_BASE_URL', defaultValue: '');

  static String resolveApiBaseUrl({
    required bool isWeb,
    required bool isAndroid,
    String overrideUrl = '',
  }) {
    final trimmedOverride = overrideUrl.trim();
    if (trimmedOverride.isNotEmpty) {
      return trimmedOverride;
    }
    if (isWeb) {
      return 'http://127.0.0.1:8000';
    }
    if (isAndroid) {
      return 'http://10.245.134.167:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  static String get apiBaseUrl {
    return resolveApiBaseUrl(
      isWeb: kIsWeb,
      isAndroid: !kIsWeb && Platform.isAndroid,
      overrideUrl: _envApiBaseUrl,
    );
  }

  static const String geminiApiKey = '';
  static const String geminiModel = 'gemini-2.5-flash';

  static const List<String> skinTypes = [
    'Oily',
    'Dry',
    'Combination',
    'Normal',
    'Sensitive',
  ];

  static const List<String> genders = ['Male', 'Female', 'Other'];

  static const List<String> skinConcerns = [
    'Acne & Blemishes',
    'Visible Redness',
    'Dark Spots & Pigmentation',
    'Uneven Texture',
    'Pores & Excess Oil',
    'Fine Lines & Elasticity',
    'Dryness & Flaking',
  ];

  static const List<String> skincarePreferences = [
    'Fragrance-Free',
    'Alcohol-Free',
    'Hypoallergenic',
    'Vegan & Cruelty-Free',
    'Dermatologist-Tested',
    'Minimalist Steps',
  ];

  static const Duration splashDuration = Duration(seconds: 3);
  static const Duration animationDuration = Duration(milliseconds: 600);
  static const Duration shortAnimation = Duration(milliseconds: 300);

  // Responsive Breakpoints & Content Bounds
  static const double desktopBreakpoint = 1024.0;
  static const double tabletBreakpoint = 680.0;
  static const double maxContentWidth = 1240.0;
  static const double maxAuthWidth = 460.0;
  static const double maxEditorialAuthWidth = 960.0;
}
