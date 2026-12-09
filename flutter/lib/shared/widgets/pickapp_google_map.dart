import 'package:material_ui/material_ui.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as google_maps;
import 'package:latlong2/latlong.dart' as latlong;

const lusakaMapCenter = latlong.LatLng(-15.4167, 28.2833);

google_maps.LatLng toGoogleMapsPoint(latlong.LatLng point) =>
    google_maps.LatLng(point.latitude, point.longitude);

latlong.LatLng fromGoogleMapsPoint(google_maps.LatLng point) =>
    latlong.LatLng(point.latitude, point.longitude);

String pickAppGoogleMapStyle(Brightness brightness) =>
    brightness == Brightness.dark ? _darkMapStyle : _lightMapStyle;

const _lightMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#DAF1DE"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#235347"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#DAF1DE"}]},
  {"featureType":"administrative","elementType":"geometry.stroke","stylers":[{"color":"#8EB69B"}]},
  {"featureType":"landscape.man_made","elementType":"geometry","stylers":[{"color":"#DAF1DE"}]},
  {"featureType":"landscape.natural","elementType":"geometry","stylers":[{"color":"#8EB69B"}]},
  {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#8EB69B"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#FFFFFF"}]},
  {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#8EB69B"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#235347"}]},
  {"featureType":"transit","elementType":"geometry","stylers":[{"color":"#8EB69B"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#8EB69B"}]}
]
''';

const _darkMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#051F20"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#8EB69B"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#051F20"}]},
  {"featureType":"administrative","elementType":"geometry.stroke","stylers":[{"color":"#163832"}]},
  {"featureType":"landscape.man_made","elementType":"geometry","stylers":[{"color":"#163832"}]},
  {"featureType":"landscape.natural","elementType":"geometry","stylers":[{"color":"#0B2B26"}]},
  {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#0B2B26"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#0B2B26"}]},
  {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#163832"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#8EB69B"}]},
  {"featureType":"transit","elementType":"geometry","stylers":[{"color":"#163832"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#0B2B26"}]}
]
''';

class PickAppGoogleMap extends StatefulWidget {
  const PickAppGoogleMap({
    super.key,
    this.initialCenter = lusakaMapCenter,
    this.cameraTarget,
    this.initialZoom = 14,
    this.markers = const {},
    this.polylines = const {},
    this.onTap,
    this.onCameraMoveStarted,
    this.onCameraMove,
    this.onCameraIdle,
    this.onMapCreated,
    this.myLocationEnabled = false,
    this.padding = EdgeInsets.zero,
  });

  final latlong.LatLng initialCenter;
  final latlong.LatLng? cameraTarget;
  final double initialZoom;
  final Set<google_maps.Marker> markers;
  final Set<google_maps.Polyline> polylines;
  final ValueChanged<latlong.LatLng>? onTap;
  final VoidCallback? onCameraMoveStarted;
  final ValueChanged<latlong.LatLng>? onCameraMove;
  final VoidCallback? onCameraIdle;
  final ValueChanged<google_maps.GoogleMapController>? onMapCreated;
  final bool myLocationEnabled;
  final EdgeInsets padding;

  @override
  State<PickAppGoogleMap> createState() => _PickAppGoogleMapState();
}

class _PickAppGoogleMapState extends State<PickAppGoogleMap> {
  google_maps.GoogleMapController? _controller;

  @override
  void didUpdateWidget(covariant PickAppGoogleMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.cameraTarget;
    if (target != null && target != oldWidget.cameraTarget) {
      _animateTo(target);
    }
  }

  void _handleMapCreated(google_maps.GoogleMapController controller) {
    _controller = controller;
    widget.onMapCreated?.call(controller);
    final target = widget.cameraTarget;
    if (target != null && target != widget.initialCenter) _animateTo(target);
  }

  void _animateTo(latlong.LatLng target) {
    final controller = _controller;
    if (controller == null) return;
    controller.animateCamera(
      google_maps.CameraUpdate.newLatLng(toGoogleMapsPoint(target)),
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return google_maps.GoogleMap(
      initialCameraPosition: google_maps.CameraPosition(
        target: toGoogleMapsPoint(widget.initialCenter),
        zoom: widget.initialZoom,
      ),
      style: pickAppGoogleMapStyle(Theme.of(context).brightness),
      markers: widget.markers,
      polylines: widget.polylines,
      myLocationEnabled: widget.myLocationEnabled,
      myLocationButtonEnabled: false,
      compassEnabled: false,
      mapToolbarEnabled: false,
      zoomControlsEnabled: false,
      rotateGesturesEnabled: false,
      padding: widget.padding,
      onMapCreated: _handleMapCreated,
      onTap: widget.onTap == null
          ? null
          : (point) => widget.onTap!(fromGoogleMapsPoint(point)),
      onCameraMoveStarted: widget.onCameraMoveStarted,
      onCameraMove: widget.onCameraMove == null
          ? null
          : (position) =>
                widget.onCameraMove!(fromGoogleMapsPoint(position.target)),
      onCameraIdle: widget.onCameraIdle,
    );
  }
}
