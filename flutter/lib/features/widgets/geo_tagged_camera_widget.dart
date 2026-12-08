import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:camera/camera.dart';
import 'package:geolocator/geolocator.dart';
import '../../shared/services/supabase_storage_service.dart';
import '../../shared/utils/image_compressor.dart';
import '../../shared/errors/app_failure.dart';
import '../../shared/models/order_model.dart';
import '../../shared/widgets/pickapp_truck_loader.dart';

class GeoTaggedCameraWidget extends StatefulWidget {
  final String orderId;
  final VerificationType verificationType;
  final Future<void> Function(
    String photoPath,
    double lat,
    double lon,
    Map<String, dynamic> metadata,
  )
  onVerificationComplete;

  const GeoTaggedCameraWidget({
    super.key,
    required this.orderId,
    required this.verificationType,
    required this.onVerificationComplete,
  });

  @override
  State<GeoTaggedCameraWidget> createState() => _GeoTaggedCameraWidgetState();
}

class _GeoTaggedCameraWidgetState extends State<GeoTaggedCameraWidget> {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  bool _isInitialized = false;
  bool _isUploading = false;
  String? _cameraError;

  static const double _lusakaFallbackLat = -15.3875;
  static const double _lusakaFallbackLon = 28.3228;

  bool get _isDesktop =>
      !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);

  @override
  void initState() {
    super.initState();
    if (_isDesktop) {
      _isInitialized = true;
    } else {
      _initializeCamera();
    }
  }

  Future<void> _initializeCamera() async {
    if (_isDesktop) {
      if (mounted) setState(() => _isInitialized = true);
      return;
    }

    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        throw CameraException('no_camera', 'No camera is available');
      }

      await _controller?.dispose();
      _controller = CameraController(
        _cameras.first,
        ResolutionPreset.high,
        enableAudio: false,
      );

      await _controller!.initialize();
      if (mounted) setState(() => _isInitialized = true);
    } catch (error) {
      logAppError(
        error,
        StackTrace.current,
        operation: 'camera.initialize',
        context: {'orderId': widget.orderId},
      );
      if (mounted) {
        setState(() => _cameraError = AppFailure.from(error).message);
      }
    }
  }

  Future<({double lat, double lon, double accuracy})> _resolvePosition() async {
    if (_isDesktop) {
      return (lat: _lusakaFallbackLat, lon: _lusakaFallbackLon, accuracy: 15.0);
    }

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Location services are disabled');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('Location permission is required');
    }

    final position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
    return (
      lat: position.latitude,
      lon: position.longitude,
      accuracy: position.accuracy,
    );
  }

  Future<File> _captureImageFile() async {
    if (_controller != null && _controller!.value.isInitialized) {
      final XFile imageFile = await _controller!.takePicture();
      return File(imageFile.path);
    }

    if (_isDesktop) {
      final fallbackFile = File(
        '${Directory.systemTemp.path}/pickapp_desktop_verify_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      // Minimal 1x1 transparent PNG bytes for desktop testing when no camera is active.
      const minimalPngBase64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
      await fallbackFile.writeAsBytes(
        Uri.parse(
          'data:image/png;base64,$minimalPngBase64',
        ).data!.contentAsBytes(),
      );
      return fallbackFile;
    }

    throw Exception('Camera is not initialized');
  }

  Future<void> _captureAndUpload() async {
    if (!_isDesktop &&
        (_controller == null || !_controller!.value.isInitialized)) {
      return;
    }

    setState(() => _isUploading = true);

    try {
      final pos = await _resolvePosition();
      final File image = await _captureImageFile();
      final capturedAt = DateTime.now().toUtc();

      final compressedPath = await ImageCompressor.compress(
        image,
        maxWidth: 1024,
        maxHeight: 1024,
        quality: 85,
      );

      final photoPath = await SupabaseStorageService.uploadDeliveryProof(
        orderId: widget.orderId,
        verificationType: widget.verificationType,
        file: File(compressedPath),
        latitude: pos.lat,
        longitude: pos.lon,
        capturedAt: capturedAt,
      );

      await widget.onVerificationComplete(photoPath, pos.lat, pos.lon, {
        'captured_at': capturedAt.toIso8601String(),
        'accuracy': pos.accuracy,
      });
      if (mounted) Navigator.of(context).pop();
    } catch (e, stackTrace) {
      logAppError(
        e,
        stackTrace,
        operation: 'verification.capture_upload',
        context: {'orderId': widget.orderId},
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppFailure.from(e).message)));
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final titleText = widget.verificationType == VerificationType.pickup
        ? 'Pickup Verification'
        : 'Dropoff Verification';

    if (!_isInitialized) {
      if (_cameraError != null) {
        return Scaffold(
          appBar: AppBar(title: Text(titleText)),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Could not initialize camera: $_cameraError'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () {
                      setState(() => _cameraError = null);
                      _initializeCamera();
                    },
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return const Scaffold(
        body: Center(child: PickAppTruckLoader(message: 'Starting camera')),
      );
    }

    final hasLiveCamera =
        _controller != null && _controller!.value.isInitialized;

    return Scaffold(
      appBar: AppBar(title: Text(titleText)),
      body: Stack(
        children: [
          if (hasLiveCamera)
            CameraPreview(_controller!)
          else
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Desktop test mode: tap capture to simulate geo-tagged verification.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          Positioned(
            bottom: 16,
            left: 16,
            right: 16,
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isUploading ? null : _captureAndUpload,
                  icon: _isUploading
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.camera_alt),
                  label: Text(
                    _isUploading ? 'Uploading photo…' : 'Capture photo',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
