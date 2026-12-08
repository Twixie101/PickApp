import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'app_colors.dart';

abstract final class MapStyles {
  static const userAgent = 'com.tktech.pickapp';
  static const standardTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  static const _lightFilter = ColorFilter.matrix([
    0.55,
    0,
    0,
    0,
    110,
    0,
    0.55,
    0,
    0,
    135,
    0,
    0,
    0.55,
    0,
    105,
    0,
    0,
    0,
    1,
    0,
  ]);
  static const _darkFilter = ColorFilter.matrix([
    0.22,
    0,
    0,
    0,
    8,
    0,
    0.22,
    0,
    0,
    30,
    0,
    0,
    0.22,
    0,
    26,
    0,
    0,
    0,
    1,
    0,
  ]);

  static TileLayer forBrightness(
    Brightness brightness, {
    String? customTileUrl,
  }) {
    final filter = brightness == Brightness.dark ? _darkFilter : _lightFilter;
    return TileLayer(
      urlTemplate: customTileUrl ?? standardTileUrl,
      userAgentPackageName: userAgent,
      tileBuilder: (context, tile, _) =>
          ColorFiltered(colorFilter: filter, child: tile),
    );
  }

  static TileLayer lightMode({String? customTileUrl}) =>
      forBrightness(Brightness.light, customTileUrl: customTileUrl);

  static TileLayer darkMode({String? customTileUrl}) =>
      forBrightness(Brightness.dark, customTileUrl: customTileUrl);

  static MapOptions defaultMapOptions({
    required LatLng center,
    double zoom = 16,
    VoidCallback? onMapReady,
    void Function(MapCamera, bool)? onPositionChanged,
  }) {
    return MapOptions(
      initialCenter: center,
      initialZoom: zoom,
      minZoom: 3,
      maxZoom: 19,
      interactionOptions: const InteractionOptions(
        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
      ),
      onMapReady: onMapReady,
      onPositionChanged: onPositionChanged,
    );
  }

  static Widget themeOverlay({
    required BuildContext context,
    required Widget child,
    double intensity = 0.08,
  }) {
    if (Theme.of(context).brightness != Brightness.dark) return child;
    return ColorFiltered(
      colorFilter: ColorFilter.mode(
        AppColors.darkPine.withValues(alpha: intensity),
        BlendMode.srcATop,
      ),
      child: child,
    );
  }
}
