import 'package:material_ui/material_ui.dart';

class ProductVariantOptionsSheet extends StatefulWidget {
  const ProductVariantOptionsSheet({super.key, required this.schema});

  final Map<String, dynamic> schema;

  @override
  State<ProductVariantOptionsSheet> createState() =>
      _ProductVariantOptionsSheetState();
}

class _ProductVariantOptionsSheetState
    extends State<ProductVariantOptionsSheet> {
  final Map<String, String> _selected = {};
  late final List<_VariantField> _fields = _parseFields(widget.schema);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Choose options', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final field in _fields) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _selected[field.key],
                isExpanded: true,
                decoration: InputDecoration(labelText: field.label),
                items: [
                  for (final option in field.options)
                    DropdownMenuItem(value: option, child: Text(option)),
                ],
                onChanged: (value) => setState(() {
                  if (value == null) {
                    _selected.remove(field.key);
                  } else {
                    _selected[field.key] = value;
                  }
                }),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _selected.length == _fields.length
                  ? () => Navigator.of(context).pop(_selected)
                  : null,
              child: const Text('Add to cart'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<Map<String, dynamic>?> chooseProductOptions(
  BuildContext context,
  Map<String, dynamic> schema,
) async {
  final fields = _parseFields(schema);
  if (fields.isEmpty) return const {};
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ProductVariantOptionsSheet(schema: schema),
  );
}

List<_VariantField> _parseFields(Map<String, dynamic> schema) {
  final fields = <_VariantField>[];
  for (final entry in schema.entries) {
    final rawOptions = entry.value is List
        ? entry.value
        : entry.value is Map
        ? (entry.value as Map)['options']
        : null;
    if (rawOptions is! List || rawOptions.isEmpty) continue;
    final options = rawOptions
        .where(
          (option) => option != null && option.toString().trim().isNotEmpty,
        )
        .map((option) => option.toString())
        .toSet()
        .toList();
    if (options.isEmpty) continue;
    final rawLabel = entry.value is Map ? (entry.value as Map)['label'] : null;
    fields.add(
      _VariantField(
        key: entry.key,
        label: rawLabel?.toString().trim().isNotEmpty == true
            ? rawLabel.toString()
            : entry.key,
        options: options,
      ),
    );
  }
  return fields;
}

class _VariantField {
  const _VariantField({
    required this.key,
    required this.label,
    required this.options,
  });

  final String key;
  final String label;
  final List<String> options;
}

class SelectedOptionsView extends StatelessWidget {
  const SelectedOptionsView({super.key, required this.options});

  final Map<String, dynamic> options;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final entry in options.entries)
          Chip(
            visualDensity: VisualDensity.compact,
            label: Text('${entry.key}: ${entry.value}'),
          ),
      ],
    );
  }
}
