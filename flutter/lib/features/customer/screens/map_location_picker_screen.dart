import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as google_maps;
import 'package:latlong2/latlong.dart';
import 'package:pickapp/features/customer/models/delivery_location.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/features/customer/services/delivery_pricing.dart';
import 'package:pickapp/features/customer/services/place_search_service.dart';
import 'package:pickapp/features/rider/providers/rider_providers.dart';
import 'package:pickapp/shared/models/order_model.dart';
import 'package:pickapp/shared/widgets/pickapp_google_map.dart';

class MapLocationPickerScreen extends ConsumerStatefulWidget {
  const MapLocationPickerScreen({
    super.key,
    required this.initialLocation,
    this.initialLocationConfirmed = true,
    this.pickupLocations = const [],
  });

  final DeliveryLocation initialLocation;
  final bool initialLocationConfirmed;
  final List<VendorPickupLocation> pickupLocations;

  @override
  ConsumerState<MapLocationPickerScreen> createState() =>
      _MapLocationPickerScreenState();
}

class _MapLocationPickerScreenState
    extends ConsumerState<MapLocationPickerScreen> {
  Timer? _reverseTimer;
  late LatLng _center;
  LatLng? _cameraTarget;
  late String _address;
  bool _isMoving = false;
  bool _isProgrammaticCameraMove = false;
  bool _isResolving = false;
  bool _isFetchingLocation = false;
  bool _initialLocationConfirmed = true;
  bool _retryCurrentLocation = false;
  int _locationRequestId = 0;
  int _addressLookupId = 0;
  String? _locationFailureCode;
  String? _lookupError;

  @override
  void initState() {
    super.initState();
    _center = LatLng(
      widget.initialLocation.latitude,
      widget.initialLocation.longitude,
    );
    _address = widget.initialLocation.address;
    _initialLocationConfirmed = widget.initialLocationConfirmed;
    if (!_initialLocationConfirmed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_recenter());
      });
    }
  }

  @override
  void dispose() {
    _reverseTimer?.cancel();
    super.dispose();
  }

  void _onCameraMoveStarted() {
    if (_isProgrammaticCameraMove) return;
    _locationRequestId++;
    _initialLocationConfirmed = true;
    _isFetchingLocation = false;
    _retryCurrentLocation = false;
    _reverseTimer?.cancel();
    setState(() {
      _isMoving = true;
      _isResolving = true;
      _lookupError = null;
      _locationFailureCode = null;
    });
  }

  void _onCameraMove(LatLng point) {
    _center = point;
  }

  void _onCameraIdle() {
    if (_isProgrammaticCameraMove) {
      _isProgrammaticCameraMove = false;
      return;
    }
    _address = _formattedAddress(_center);
    _reverseTimer?.cancel();
    _reverseTimer = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(_resolveAddress(_center)),
    );
  }

  Future<void> _resolveAddress(LatLng point) async {
    final lookupId = ++_addressLookupId;
    if (mounted && point == _center) {
      setState(() {
        _isMoving = false;
        _isResolving = true;
      });
    }
    try {
      final result = await ref
          .read(placeSearchServiceProvider)
          .reverseGeocode(point);
      if (!mounted || lookupId != _addressLookupId || point != _center) return;
      setState(() {
        _address = result.address;
        _isMoving = false;
        _isResolving = false;
        _lookupError = null;
        _retryCurrentLocation = false;
        _locationFailureCode = null;
      });
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'location.reverse_geocode',
        includeCauseDetails: true,
      );
      if (!mounted || lookupId != _addressLookupId || point != _center) return;
      setState(() {
        _address = _formattedAddress(point);
        _isMoving = false;
        _isResolving = false;
        _lookupError =
            'Your pin is saved, but its address could not be looked '
            'up. ${AppFailure.from(error).message}';
        _retryCurrentLocation = false;
        _locationFailureCode = null;
      });
    }
  }

  Future<void> _recenter() async {
    if (_isFetchingLocation) return;
    final requestId = ++_locationRequestId;
    setState(() {
      _isFetchingLocation = true;
      _lookupError = null;
      _retryCurrentLocation = false;
      _locationFailureCode = null;
    });
    try {
      final source = ref.read(locationSourceProvider);
      final cachedPoint = await source.lastKnownPosition();
      if (cachedPoint != null) {
        _showCurrentPoint(
          LatLng(cachedPoint.latitude, cachedPoint.longitude),
          requestId,
        );
      }

      final point = await source.currentPosition();
      _showCurrentPoint(LatLng(point.latitude, point.longitude), requestId);
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'location.recenter',
        includeCauseDetails: true,
      );
      if (mounted && requestId == _locationRequestId) {
        final message = AppFailure.from(error).message;
        setState(() {
          _locationFailureCode = AppFailure.from(error).code;
          _lookupError = _initialLocationConfirmed
              ? 'Keeping the last available pin. $message'
              : '$message You can also drag the map to choose a location.';
          _retryCurrentLocation = true;
          _isMoving = false;
          _isResolving = false;
        });
      }
    } finally {
      if (mounted && requestId == _locationRequestId) {
        setState(() => _isFetchingLocation = false);
      }
    }
  }

  void _showCurrentPoint(LatLng point, int requestId) {
    if (!mounted || requestId != _locationRequestId) return;
    _isProgrammaticCameraMove = point != _center;
    setState(() {
      _center = point;
      _cameraTarget = point;
      _address = _formattedAddress(point);
      _initialLocationConfirmed = true;
      _isMoving = false;
      _isResolving = true;
      _lookupError = null;
      _retryCurrentLocation = false;
      _locationFailureCode = null;
    });
    unawaited(_resolveAddress(point));
  }

  String _formattedAddress(LatLng point) =>
      'Location ${point.latitude.toStringAsFixed(5)}, '
      '${point.longitude.toStringAsFixed(5)}';

  Future<void> _openLocationSettings() async {
    try {
      final source = ref.read(locationSourceProvider);
      final opened = _locationFailureCode == 'location_service_disabled'
          ? await source.openLocationSettings()
          : await source.openAppSettings();
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Open your device settings to update location access.',
            ),
          ),
        );
      }
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'location.open_settings',
        includeCauseDetails: true,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open settings. Update location access manually.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pickupMarkers = <google_maps.Marker>{
      for (final pickup in widget.pickupLocations)
        google_maps.Marker(
          markerId: google_maps.MarkerId('pickup-${pickup.vendorId}'),
          position: google_maps.LatLng(
            pickup.location.latitude,
            pickup.location.longitude,
          ),
          icon: google_maps.BitmapDescriptor.defaultMarkerWithHue(
            google_maps.BitmapDescriptor.hueGreen,
          ),
          infoWindow: const google_maps.InfoWindow(title: 'Store pickup'),
        ),
    };
    final quote = _initialLocationConfirmed
        ? const DeliveryPricingService().calculateQuote(
            pickupLocations: widget.pickupLocations,
            dropoff: LocationPoint(
              latitude: _center.latitude,
              longitude: _center.longitude,
            ),
          )
        : null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose delivery location'),
        actions: [
          IconButton(
            tooltip: 'Use current location',
            onPressed: _isFetchingLocation ? null : _recenter,
            icon: _isFetchingLocation
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                PickAppGoogleMap(
                  initialCenter: _center,
                  cameraTarget: _cameraTarget,
                  initialZoom: 16,
                  markers: pickupMarkers,
                  onCameraMoveStarted: _onCameraMoveStarted,
                  onCameraMove: _onCameraMove,
                  onCameraIdle: _onCameraIdle,
                ),
                IgnorePointer(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 34),
                    child: Icon(
                      Icons.location_pin,
                      size: 52,
                      color: theme.colorScheme.primary,
                      shadows: [
                        Shadow(color: theme.colorScheme.shadow, blurRadius: 8),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  left: 16,
                  right: 16,
                  child: SafeArea(
                    bottom: false,
                    child: Center(
                      child: Card(
                        elevation: 3,
                        color: theme.colorScheme.surface.withValues(
                          alpha: 0.96,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                          side: BorderSide(color: theme.colorScheme.outline),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_isMoving ||
                                  _isResolving ||
                                  _isFetchingLocation) ...[
                                const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: Text(
                                  _isFetchingLocation
                                      ? 'Finding your location...'
                                      : !_initialLocationConfirmed
                                      ? 'Drag map to choose a location'
                                      : _isMoving
                                      ? 'Swipe to move map'
                                      : 'Pin location',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: FloatingActionButton.small(
                    heroTag: 'recenter-location-picker',
                    tooltip: 'Re-center on my location',
                    elevation: 3,
                    backgroundColor: theme.colorScheme.primary,
                    foregroundColor: theme.colorScheme.onPrimary,
                    onPressed: _isFetchingLocation ? null : _recenter,
                    child: _isFetchingLocation
                        ? Padding(
                            padding: const EdgeInsets.all(10),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.my_location),
                  ),
                ),
              ],
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(
                top: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Delivery address',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 8),
                  if (quote == null)
                    const Card(
                      child: ListTile(
                        leading: Icon(Icons.route_outlined),
                        title: Text('Delivery estimate pending'),
                        subtitle: Text(
                          'Confirm your current location or pin a place to calculate delivery.',
                        ),
                      ),
                    )
                  else
                    Card(
                      child: ListTile(
                        leading: Icon(
                          quote.hasOutOfZonePickup
                              ? Icons.add_road_outlined
                              : Icons.route_outlined,
                          color: quote.hasOutOfZonePickup
                              ? theme.colorScheme.tertiary
                              : theme.colorScheme.primary,
                        ),
                        title: Text(
                          '${quote.deliveryDistanceKm.toStringAsFixed(1)} km · '
                          'K ${quote.totalDeliveryFeeZmw.toStringAsFixed(0)} total delivery',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        subtitle: Text(
                          quote.hasOutOfZonePickup
                              ? 'Pickup ${quote.pickupDistanceFromCmaKm.toStringAsFixed(1)} km from CMA; '
                                    '+ K ${quote.outOfZonePickupFeeZmw.toStringAsFixed(0)} pickup fee'
                              : 'About ${quote.estimatedEtaMinutes} min',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  if (quote?.usesFallbackPickup == true) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Some vendors use the Lusaka CMA fallback pickup point.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (_lookupError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _lookupError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          onPressed: _isResolving || _isFetchingLocation
                              ? null
                              : _retryCurrentLocation
                              ? _recenter
                              : () => _resolveAddress(_center),
                          child: Text(
                            _retryCurrentLocation
                                ? 'Retry current location'
                                : 'Retry address lookup',
                          ),
                        ),
                        if (_locationFailureCode ==
                                'location_service_disabled' ||
                            _locationFailureCode ==
                                'location_permission_blocked')
                          TextButton(
                            onPressed: _openLocationSettings,
                            child: Text(
                              _locationFailureCode ==
                                      'location_service_disabled'
                                  ? 'Open location settings'
                                  : 'Open app settings',
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed:
                        _isMoving ||
                            _isFetchingLocation ||
                            !_initialLocationConfirmed
                        ? null
                        : () => Navigator.of(context).pop(
                            DeliveryLocation(
                              latitude: _center.latitude,
                              longitude: _center.longitude,
                              address: _address,
                            ),
                          ),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
