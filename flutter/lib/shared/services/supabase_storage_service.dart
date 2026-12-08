import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../constants/app_constants.dart';
import '../errors/app_failure.dart';
import '../models/order_model.dart';

class SupabaseStorageService {
  static final SupabaseClient _client = Supabase.instance.client;

  static Future<String> uploadDeliveryProof({
    required String orderId,
    required VerificationType verificationType,
    required File file,
    required double latitude,
    required double longitude,
    required DateTime capturedAt,
  }) async {
    if (!await file.exists()) {
      throw StateError('Verification photo file does not exist: ${file.path}');
    }
    await _ensureUploadSession();

    final timestamp = capturedAt.millisecondsSinceEpoch;
    final fileName = '${orderId}_${verificationType.name}_$timestamp.jpg';
    final filePath = '$orderId/$fileName';

    final metadata = {
      'lat': latitude.toString(),
      'lng': longitude.toString(),
      'orderId': orderId,
      'verificationType': verificationType.name,
      'captured_at': capturedAt.toUtc().toIso8601String(),
    };

    await _client.storage
        .from(AppConstants.bucketDeliveryProofs)
        .uploadBinary(
          filePath,
          await file.readAsBytes(),
          fileOptions: FileOptions(
            upsert: false,
            contentType: 'image/jpeg',
            metadata: metadata,
          ),
        );

    return filePath;
  }

  static Future<void> _ensureUploadSession() async {
    final session = _client.auth.currentSession;
    if (session == null) {
      throw StateError('Sign in before uploading delivery verification.');
    }
    if (!session.isExpired) return;

    final refreshed = await _client.auth.refreshSession();
    if (refreshed.session == null ||
        refreshed.session!.user.id != session.user.id) {
      throw StateError('Could not refresh the delivery verification session.');
    }
  }

  static Future<String> createDeliveryProofSignedUrl(String filePath) async {
    try {
      return await _client.storage
          .from(AppConstants.bucketDeliveryProofs)
          .createSignedUrl(filePath, 60 * 60);
    } on StorageException catch (error, stackTrace) {
      logAppError(
        error,
        stackTrace,
        operation: 'storage.delivery_proof_signed_url',
      );
      return _client.storage
          .from(AppConstants.bucketDeliveryVerifications)
          .createSignedUrl(filePath, 60 * 60);
    }
  }

  static Future<String> uploadAvatar({
    required String userId,
    required File file,
  }) async {
    final path = await _uploadPublicImage(
      bucket: AppConstants.bucketAvatars,
      folder: userId,
      file: file,
    );
    return _client.storage.from(AppConstants.bucketAvatars).getPublicUrl(path);
  }

  static Future<String> uploadStoreBanner({
    required String vendorId,
    required File file,
  }) async {
    final path = await _uploadPublicImage(
      bucket: AppConstants.bucketStoreBanners,
      folder: vendorId,
      file: file,
    );
    return _client.storage
        .from(AppConstants.bucketStoreBanners)
        .getPublicUrl(path);
  }

  static Future<String> _uploadPublicImage({
    required String bucket,
    required String folder,
    required File file,
  }) async {
    if (!await file.exists()) {
      throw StateError('Image file does not exist: ${file.path}');
    }

    final timestamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final filePath = '$folder/$timestamp.jpg';
    await _client.storage
        .from(bucket)
        .uploadBinary(
          filePath,
          await file.readAsBytes(),
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    return filePath;
  }

  static Future<String> uploadProductImage({
    required String vendorId,
    required File file,
  }) async {
    if (!await file.exists()) {
      throw StateError('Product image file does not exist: ${file.path}');
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fileName = '${vendorId}_$timestamp.jpg';
    final filePath = '$vendorId/$fileName';

    await _client.storage
        .from(AppConstants.bucketProductImages)
        .uploadBinary(
          filePath,
          await file.readAsBytes(),
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );

    return _client.storage
        .from(AppConstants.bucketProductImages)
        .getPublicUrl(filePath);
  }
}
