import 'package:material_ui/material_ui.dart';
import 'package:pickapp/shared/errors/app_failure.dart';

class AppErrorNotice extends StatelessWidget {
  const AppErrorNotice({
    super.key,
    required this.error,
    this.onAction,
    this.compact = false,
  });

  final Object error;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final failure = AppFailure.from(error);
    final messageColor = compact
        ? colorScheme.error
        : colorScheme.onErrorContainer;
    final iconColor = compact ? colorScheme.error : colorScheme.error;

    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.error_outline, color: iconColor),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                failure.message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: messageColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (onAction != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      foregroundColor: messageColor,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(failure.actionLabel),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    if (compact) return content;
    return Card(
      color: colorScheme.errorContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colorScheme.error.withValues(alpha: 0.35)),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: content),
    );
  }
}
