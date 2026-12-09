import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:spotube/collections/spotube_icons.dart';

class BackButton extends StatelessWidget {
  final Color? color;
  final IconData icon;

  /// What the button does. Defaults to a plain `Navigator.pop`, the usual
  /// "go back one page" behaviour. Collection pages override it to return to
  /// Home instead of unwinding to wherever the page was opened from.
  final VoidCallback? onPressed;

  const BackButton({
    super.key,
    this.color,
    this.icon = SpotubeIcons.angleLeft,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton.ghost(
      size: const ButtonSize(1.2),
      icon: Icon(icon, color: color),
      onPressed: onPressed ?? () => Navigator.of(context).pop(),
    );
  }
}
