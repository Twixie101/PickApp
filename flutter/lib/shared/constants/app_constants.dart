class AppConstants {
  static const String appName = 'PickApp';
  static const String appVersion = '1.0.0';

  // Zones
  static const List<String> zones = [
    'Central Market',
    'Soweto Market',
    'Northmead',
  ];

  // Supabase Storage buckets
  static const String bucketProductImages = 'product-images';
  static const String bucketVendorImages = 'vendor-images';
  static const String bucketAvatars = 'avatars';
  static const String bucketStoreBanners = 'store-banners';
  static const String bucketDeliveryProofs = 'delivery-proofs';
  static const String bucketDeliveryVerifications = 'delivery-verifications';

  // API endpoints
  static const String apiBaseUrl = String.fromEnvironment(
    'PICKAPP_API_BASE_URL',
    defaultValue: '',
  );

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: '',
  );

  // Image compression
  static const int maxImageWidth = 1024;
  static const int maxImageHeight = 1024;
  static const int imageQuality = 85;

  // OTP
  static const int otpLength = 4;

  // Payment providers
  static const List<String> paymentProviders = ['mtn_momo', 'airtel_money'];
}
