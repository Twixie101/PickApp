class ProductVariantOptionDraft {
  const ProductVariantOptionDraft({
    required this.typeName,
    required this.choices,
  });

  final String typeName;
  final String choices;
}

List<ProductVariantOptionDraft> parseProductVariantSchema(
  Map<String, dynamic> schema,
) {
  final rows = <ProductVariantOptionDraft>[];
  for (final entry in schema.entries) {
    final typeName = entry.key.trim();
    if (typeName.isEmpty) continue;

    final value = entry.value;
    final List<dynamic>? options = value is List
        ? value
        : value is Map && value['options'] is List
        ? value['options'] as List<dynamic>
        : null;
    if (options == null) continue;

    final choices = <String>[];
    for (final option in options) {
      final choice = option?.toString().trim() ?? '';
      if (choice.isNotEmpty && !choices.contains(choice)) {
        choices.add(choice);
      }
    }

    rows.add(
      ProductVariantOptionDraft(
        typeName: typeName,
        choices: choices.join(', '),
      ),
    );
  }
  return rows;
}

Map<String, List<String>> buildProductVariantSchema(
  Iterable<ProductVariantOptionDraft> rows,
) {
  final schema = <String, List<String>>{};
  final canonicalKeyByLower = <String, String>{};

  for (final row in rows) {
    final typeName = row.typeName.trim();
    final choices = row.choices
        .split(',')
        .map((choice) => choice.trim())
        .where((choice) => choice.isNotEmpty)
        .toList();

    if (typeName.isEmpty && choices.isEmpty) continue;
    if (typeName.isEmpty) {
      throw const FormatException(
        'Enter an option type (such as Size, Colour, or Length) for every choice list.',
      );
    }
    if (choices.isEmpty) {
      throw FormatException(
        'Enter at least one choice separated by commas for "$typeName", or remove it.',
      );
    }

    final key = canonicalKeyByLower.putIfAbsent(
      typeName.toLowerCase(),
      () => typeName,
    );
    final target = schema.putIfAbsent(key, () => <String>[]);
    for (final choice in choices) {
      if (!target.contains(choice)) target.add(choice);
    }
  }

  return schema;
}
