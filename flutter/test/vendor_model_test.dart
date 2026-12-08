import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/vendor/models/product_variant_schema.dart';
import 'package:pickapp/shared/models/user_model.dart';

void main() {
  const baseVendor = {
    'id': 'vendor-id',
    'owner_id': 'owner-id',
    'name': 'Shop',
    'address': 'Market stall',
  };

  test('Vendor.fromJson uses zone when both zone fields exist', () {
    final vendor = Vendor.fromJson({
      ...baseVendor,
      'zone': 'Central Market',
      'market_zone': 'Northmead',
    });

    expect(vendor.zone, 'Central Market');
  });

  test('Vendor.fromJson falls back to market_zone', () {
    final vendor = Vendor.fromJson({...baseVendor, 'market_zone': 'Northmead'});

    expect(vendor.zone, 'Northmead');
  });

  test('Vendor.fromJson reads storefront fields and open state', () {
    final vendor = Vendor.fromJson({
      ...baseVendor,
      'is_active': true,
      'is_open': false,
      'approval_status': 'pending',
      'logo_url': 'https://example.test/logo.png',
      'banner_url': 'https://example.test/banner.png',
      'tagline': 'Fresh local finds',
      'primary_category': 'Produce',
    });

    expect(vendor.isOpen, isFalse);
    expect(vendor.approvalStatus, 'pending');
    expect(vendor.logoUrl, 'https://example.test/logo.png');
    expect(vendor.bannerUrl, 'https://example.test/banner.png');
    expect(vendor.tagline, 'Fresh local finds');
    expect(vendor.primaryCategory, 'Produce');
  });

  test('Product.fromJson prefers price_zmw when present', () {
    final product = Product.fromJson({
      'id': 'product-id',
      'vendor_id': 'vendor-id',
      'name': 'Produce',
      'price_zmw': 18.5,
      'price': 9.5,
      'stock': 2,
    });

    expect(product.price, 18.5);
  });

  test('Product.fromJson falls back to price', () {
    final product = Product.fromJson({
      'id': 'product-id',
      'vendor_id': 'vendor-id',
      'name': 'Produce',
      'price': '9.5',
      'stock': 2,
    });

    expect(product.price, 9.5);
  });

  test('Product.fromJson reads variant schema', () {
    final product = Product.fromJson({
      'id': 'product-id',
      'vendor_id': 'vendor-id',
      'name': 'Shirt',
      'price': 9.5,
      'stock': 2,
      'variant_schema': {
        'Size': ['S', 'M', 'L'],
      },
    });

    expect(product.variantSchema, {
      'Size': ['S', 'M', 'L'],
    });
  });

  test('Product.fromJson tolerates malformed nested vendor and numbers', () {
    final product = Product.fromJson({
      'id': 7,
      'vendor_id': null,
      'name': null,
      'vendors': ['unexpected'],
      'price_zmw': double.infinity,
      'stock': double.infinity,
      'created_at': 'invalid date',
    });

    expect(product.id, '7');
    expect(product.vendorId, '');
    expect(product.name, '');
    expect(product.vendorName, isNull);
    expect(product.price, 0);
    expect(product.stock, 0);
    expect(product.createdAt, isNull);
  });

  test('variant schema leaves empty and blank rows optional', () {
    expect(
      buildProductVariantSchema(const [
        ProductVariantOptionDraft(typeName: '', choices: ''),
        ProductVariantOptionDraft(typeName: '  ', choices: ', ,'),
      ]),
      isEmpty,
    );
  });

  test('variant schema validates incomplete rows with actionable messages', () {
    expect(
      () => buildProductVariantSchema(const [
        ProductVariantOptionDraft(typeName: '', choices: 'S, M'),
      ]),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Size, Colour, or Length'),
        ),
      ),
    );
    expect(
      () => buildProductVariantSchema(const [
        ProductVariantOptionDraft(typeName: 'Size', choices: ', ,'),
      ]),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('at least one choice'),
        ),
      ),
    );
  });

  test(
    'variant schema trims, deduplicates, and merges matching type names',
    () {
      final schema = buildProductVariantSchema(const [
        ProductVariantOptionDraft(typeName: ' Size ', choices: ' S, M, , S '),
        ProductVariantOptionDraft(typeName: 'size', choices: 'M, L'),
      ]);

      expect(schema, {
        'Size': ['S', 'M', 'L'],
      });
    },
  );

  test('variant schema hydrates list and options-map values', () {
    final rows = parseProductVariantSchema({
      ' Size ': [' S ', 'S', '', 'M'],
      'Colour': {
        'options': [' Red ', 'Red', 'Blue'],
      },
      'Length': <String>[],
    });

    expect(rows.map((row) => (row.typeName, row.choices)).toList(), [
      ('Size', 'S, M'),
      ('Colour', 'Red, Blue'),
      ('Length', ''),
    ]);
  });
}
