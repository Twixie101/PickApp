import 'package:material_ui/material_ui.dart';
import 'package:pickapp/shared/errors/app_failure.dart';
import 'package:pickapp/shared/theme/app_colors.dart';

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
    final failure = AppFailure.from(error);
    final messageColor = compact
        ? Theme.of(context).colorScheme.error
        : AppColors.errorBannerText;
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.error_outline, color: messageColor),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                failure.message,
                style: TextStyle(color: messageColor),
              ),
              if (onAction != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      foregroundColor: messageColor,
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
      color: AppColors.errorBanner,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: content,
      ),
    );
  }
}
