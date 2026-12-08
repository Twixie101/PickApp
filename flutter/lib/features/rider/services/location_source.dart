import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/models/order_model.dart';

abstract interface class LocationSource {
  Future<LocationPoint?> lastKnownPosition();

  Future<LocationPoint> currentPosition({
    Duration timeLimit = const Duration(seconds: 12),
  });

  Future<bool> openAppSettings();

  Future<bool> openLocationSettings();

  Stream<LocationPoint> watchPositions();
}

class GeolocatorLocationSource implements LocationSource {
  const GeolocatorLocationSource();

  static const double _lusakaFallbackLat = -15.3875;
  static const double _lusakaFallbackLon = 28.3228;
  static const Duration _desktopPollInterval = Duration(seconds: 5);

  bool get _isDesktop =>
      !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

  LocationPoint _lusakaFallbackPoint() => const LocationPoint(
    latitude: _lusakaFallbackLat,
    longitude: _lusakaFallbackLon,
  );

  Future<void> _ensurePermission() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const AppFailure(
          code: 'location_service_disabled',
          message:
              'Location services are off. Turn on device location and retry.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        throw const AppFailure(
          code: 'location_permission_blocked',
          message:
              'Location permission is blocked. Allow location access in app settings, then retry.',
        );
      }
      if (permission == LocationPermission.denied) {
        throw const AppFailure(
          code: 'location_permission_denied',
          message:
              'Location permission is needed to find your delivery location. Allow it and retry.',
        );
      }
      if (permission == LocationPermission.unableToDetermine) {
        throw const AppFailure(
          code: 'location_permission_unavailable',
          message:
              'Could not determine location permission. Check app permissions and retry.',
        );
      }
    } on AppFailure {
      rethrow;
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'location.check_permission',
        includeCauseDetails: true,
      );
      throw const AppFailure(
        code: 'location_permission_unavailable',
        message:
            'Could not check location permission. Review app permissions and retry.',
      );
    }
  }

  @override
  Future<LocationPoint?> lastKnownPosition() async {
    if (_isDesktop) {
      return _lusakaFallbackPoint();
    }

    await _ensurePermission();
    try {
      final position = await Geolocator.getLastKnownPosition();
      if (position == null) return null;
      return LocationPoint(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'location.last_known',
        includeCauseDetails: true,
      );
      return null;
    }
  }

  @override
  Future<LocationPoint> currentPosition({
    Duration timeLimit = const Duration(seconds: 12),
  }) async {
    if (_isDesktop) {
      return _lusakaFallbackPoint();
    }

    await _ensurePermission();
    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: timeLimit,
      );
      return LocationPoint(
        latitude: position.latitude,
        longitude: position.longitude,
      );
    } on TimeoutException catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'location.current_timeout',
        includeCauseDetails: true,
      );
      throw const AppFailure(
        code: 'location_timeout',
        message:
            'GPS is taking too long. Move to an open area or choose a pin on the map.',
      );
    } catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'location.current_position',
        includeCauseDetails: true,
      );
      throw const AppFailure(
        code: 'location_unavailable',
        message:
            'Could not get a device location. Check location services or choose a pin on the map.',
      );
    }
  }

  @override
  Future<bool> openAppSettings() async {
    if (_isDesktop) return false;
    return Geolocator.openAppSettings();
  }

  @override
  Future<bool> openLocationSettings() async {
    if (_isDesktop) return false;
    return Geolocator.openLocationSettings();
  }

  @override
  Stream<LocationPoint> watchPositions() async* {
    if (_isDesktop) {
      yield _lusakaFallbackPoint();
      yield* Stream<LocationPoint>.periodic(
        _desktopPollInterval,
        (_) => _lusakaFallbackPoint(),
      );
      return;
    }

    await _ensurePermission();
    yield* Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).map(
      (position) => LocationPoint(
        latitude: position.latitude,
        longitude: position.longitude,
      ),
    );
  }
}
