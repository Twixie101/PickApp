import 'package:flutter_test/flutter_test.dart';
import 'package:pickapp/features/vendor/providers/vendor_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('createProduct rejects a missing image URL before inserting', () async {
    final repository = VendorRepository(
      SupabaseClient('https://example.supabase.co', 'test-key'),
    );

    await expectLater(
      repository.createProduct(
        vendorId: 'vendor-id',
        name: 'Test item',
        category: 'General',
        price: 10,
        stock: 1,
        imageUrl: '  ',
        variantSchema: const {},
      ),
      throwsArgumentError,
    );
  });

  test('watchVendorOrders reports missing authentication', () async {
    final repository = VendorRepository(
      SupabaseClient('https://example.supabase.co', 'test-key'),
    );

    await expectLater(
      repository.watchVendorOrders('vendor-id').first,
      throwsA(isA<StateError>()),
    );
  });
}
