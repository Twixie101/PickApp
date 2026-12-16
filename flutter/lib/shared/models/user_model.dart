enum UserRole { customer, vendor, rider, admin }

String _stringValue(dynamic value, {String fallback = ''}) =>
    value == null ? fallback : value.toString();

String? _optionalStringValue(dynamic value) => value?.toString();

int _intValue(dynamic value) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

DateTime? _dateTimeValue(dynamic value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

Map<String, dynamic>? _mapValue(dynamic value) {
  if (value is! Map) return null;
  return {
    for (final entry in value.entries)
      if (entry.key is String) entry.key as String: entry.value,
  };
}

class UserProfile {
  final String id;
  final String email;
  final String? fullName;
  final String? phone;
  final String? avatarUrl;
  final UserRole role;
  final DateTime? ageConfirmedAt;
  final String? acceptedLegalVersion;
  final bool legalAcceptanceRequired;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  UserProfile({
    required this.id,
    required this.email,
    this.fullName,
    this.phone,
    this.avatarUrl,
    required this.role,
    this.ageConfirmedAt,
    this.acceptedLegalVersion,
    this.legalAcceptanceRequired = false,
    this.createdAt,
    this.updatedAt,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    id: _stringValue(json['id']),
    email: _stringValue(json['email']),
    fullName: _optionalStringValue(json['full_name']),
    phone: _optionalStringValue(json['phone']),
    avatarUrl: _optionalStringValue(json['avatar_url']),
    role: UserRole.values.firstWhere(
      (e) => e.name == json['role']?.toString(),
      orElse: () => UserRole.customer,
    ),
    ageConfirmedAt: _dateTimeValue(json['age_confirmed_at']),
    acceptedLegalVersion: _optionalStringValue(json['accepted_legal_version']),
    legalAcceptanceRequired: json['legal_acceptance_required'] == true,
    createdAt: _dateTimeValue(json['created_at']),
    updatedAt: _dateTimeValue(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'full_name': fullName,
    'phone': phone,
    'avatar_url': avatarUrl,
    'role': role.name,
    'age_confirmed_at': ageConfirmedAt?.toIso8601String(),
    'accepted_legal_version': acceptedLegalVersion,
    'legal_acceptance_required': legalAcceptanceRequired,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };
}

class Vendor {
  final String id;
  final String ownerId;
  final String name;
  final String zone;
  final String address;
  final String? imageUrl;
  final String? logoUrl;
  final String? bannerUrl;
  final String? tagline;
  final String? primaryCategory;
  final String? approvalStatus;
  final bool isOpen;
  final bool? isActive;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Vendor({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.zone,
    required this.address,
    this.imageUrl,
    this.logoUrl,
    this.bannerUrl,
    this.tagline,
    this.primaryCategory,
    this.approvalStatus,
    this.isOpen = true,
    this.isActive,
    this.createdAt,
    this.updatedAt,
  });

  factory Vendor.fromJson(Map<String, dynamic> json) => Vendor(
    id: _stringValue(json['id']),
    ownerId: _stringValue(json['owner_id']),
    name: _stringValue(json['name']),
    zone: _stringValue(json['zone'] ?? json['market_zone']),
    address: _stringValue(json['address']),
    imageUrl: _optionalStringValue(json['image_url']),
    logoUrl:
        _optionalStringValue(json['logo_url']) ??
        _optionalStringValue(json['image_url']),
    bannerUrl: _optionalStringValue(json['banner_url']),
    tagline: _optionalStringValue(json['tagline']),
    primaryCategory: _optionalStringValue(json['primary_category']),
    approvalStatus: _optionalStringValue(json['approval_status']),
    isOpen: json['is_open'] is bool
        ? json['is_open'] as bool
        : json['is_active'] is bool
        ? json['is_active'] as bool
        : true,
    isActive: json['is_active'] is bool ? json['is_active'] as bool : null,
    createdAt: _dateTimeValue(json['created_at']),
    updatedAt: _dateTimeValue(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'owner_id': ownerId,
    'name': name,
    'zone': zone,
    'address': address,
    'image_url': imageUrl,
    'logo_url': logoUrl,
    'banner_url': bannerUrl,
    'tagline': tagline,
    'primary_category': primaryCategory,
    'approval_status': approvalStatus,
    'is_open': isOpen,
    'is_active': isActive,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };
}

class Product {
  final String id;
  final String vendorId;
  final String? vendorName;
  final String? vendorZone;
  final String name;
  final String category;
  final String? description;
  final double price;
  final String? imageUrl;
  final Map<String, dynamic> variantSchema;
  final int stock;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  Product({
    required this.id,
    required this.vendorId,
    this.vendorName,
    this.vendorZone,
    required this.name,
    this.category = 'General',
    this.description,
    required this.price,
    this.imageUrl,
    this.variantSchema = const {},
    required this.stock,
    this.createdAt,
    this.updatedAt,
  });

  factory Product.fromJson(Map<String, dynamic> json) {
    final vendorValue = json['vendors'] ?? json['vendor'];
    final vendor = vendorValue is List
        ? (vendorValue.isEmpty ? null : _mapValue(vendorValue.first))
        : _mapValue(vendorValue);
    final rawPrice = json['price_zmw'] ?? json['price'];
    final parsedPrice = rawPrice is num
        ? rawPrice.toDouble()
        : double.tryParse(rawPrice?.toString() ?? '');
    final price = parsedPrice != null && parsedPrice.isFinite
        ? parsedPrice
        : 0.0;

    return Product(
      id: _stringValue(json['id']),
      vendorId: _stringValue(json['vendor_id']),
      vendorName: _optionalStringValue(vendor?['name']),
      vendorZone: _optionalStringValue(
        vendor?['zone'] ?? vendor?['market_zone'],
      ),
      name: _stringValue(json['name']),
      category: _stringValue(json['category'], fallback: 'General'),
      variantSchema: _mapValue(json['variant_schema']) ?? const {},
      description: _optionalStringValue(json['description']),
      price: price,
      imageUrl: _optionalStringValue(json['image_url']),
      stock: _intValue(json['stock']),
      createdAt: _dateTimeValue(json['created_at']),
      updatedAt: _dateTimeValue(json['updated_at']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'vendor_id': vendorId,
    'name': name,
    'category': category,
    'description': description,
    'price': price,
    'image_url': imageUrl,
    'variant_schema': variantSchema,
    'stock': stock,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };
}
