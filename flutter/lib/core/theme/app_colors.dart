import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const obsidianGreen = Color(0xFF051F20);
  static const darkPine = Color(0xFF0B2B26);
  static const evergreenSlate = Color(0xFF163832);
  static const forestEmerald = Color(0xFF235347);
  static const sageMint = Color(0xFF8EB69B);
  static const paleHoneydew = Color(0xFFDAF1DE);

  static const canvas = obsidianGreen;
  static const cardSurface = darkPine;
  static const elevatedSurface = evergreenSlate;
  static const border = sageMint;
  static const accent = sageMint;
  static const primaryText = paleHoneydew;
  static const primaryEmerald = forestEmerald;
  static const brightEmerald = sageMint;
  static const mutedMint = sageMint;

  // Clean neutral surfaces paired with PickApp's forest-emerald primary palette
  static const lightBackground = Color(0xFFF6FAF7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightElevatedSurface = Color(0xFFEAF2EC);
  static const lightInk = obsidianGreen;
  static const lightCaption = forestEmerald;
  static const lightBorder = Color(0xFFC2D6C8);
  static const lightInput = Color(0xFFFFFFFF);
  static const lightPrimaryContainer = Color(0xFFD6ECE0);
  static const lightSecondaryContainer = Color(0xFFEAF2EC);

  static const darkButtonText = paleHoneydew;
  static const deepEmerald = forestEmerald;
  static const darkBackground = obsidianGreen;
  static const darkSurface = darkPine;
  static const darkElevatedSurface = evergreenSlate;
  static const darkInk = paleHoneydew;
  static const darkCaption = sageMint;
  static const darkBorder = evergreenSlate;
  static const darkInput = evergreenSlate;
  static const darkOutlineVariant = evergreenSlate;
  static const darkSecondaryContainer = evergreenSlate;

  static const nightBackground = obsidianGreen;
  static const nightSurface = darkPine;
  static const nightElevatedSurface = evergreenSlate;
  static const paleMint = paleHoneydew;
  static const lightOutlineVariant = Color(0xFFD7E5DC);

  static const warmAmber = Color(0xFFE5A93C);
  static const errorBanner = Color(0xFF4E1A1A);
  static const errorBannerText = Color(0xFFFFDAD6);
  static const lightErrorContainer = Color(0xFFFDECEC);
  static const lightOnErrorContainer = Color(0xFF601410);
  static const darkErrorContainer = errorBanner;
  static const darkOnErrorContainer = errorBannerText;
  static const lightSuccess = forestEmerald;
  static const darkSuccess = sageMint;
  static const lightWarning = Color(0xFF9A5B00);
  static const darkWarning = warmAmber;
  static const lightError = Color(0xFFB3261E);
  static const darkError = Color(0xFFFFB4AB);
  static const lightInfo = forestEmerald;
  static const darkInfo = sageMint;
}
