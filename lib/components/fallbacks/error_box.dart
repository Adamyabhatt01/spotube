import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:shadcn_flutter/shadcn_flutter_extension.dart';
import 'package:spotube/collections/routes.gr.dart';
import 'package:spotube/collections/spotube_icons.dart';
import 'package:spotube/extensions/context.dart';
import 'package:spotube/services/metadata/errors/rate_limit.dart';

/// What to show in place of the raw error. Both branches replace a dump that
/// no user can act on: a 429 needs waiting, a 401 needs the login fixed in
/// settings, and only the log view should ever say `DioException`.
String _explainError(BuildContext context, Object error) {
  if (isRateLimitedError(error)) return context.l10n.rate_limited_please_retry;
  if (isCredentialError(error)) return context.l10n.spotify_login_expired;
  return error.toString();
}

class ErrorBox extends StatelessWidget {
  final Object error;
  final VoidCallback? onRetry;
  const ErrorBox({
    super.key,
    required this.error,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    // Make a monospace error log view. Make sure it's only 4 lines
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              Basic(
                leading: const Icon(SpotubeIcons.error),
                contentSpacing: 8,
                title: Text(context.l10n.an_error_occurred),
              ),
              Card(
                padding: const EdgeInsets.all(8.0),
                filled: true,
                fillColor: context.theme.colorScheme.muted,
                child: Text(
                  _explainError(context, error),
                  style: TextStyle(
                    // Use monospace
                    fontFamily: 'Ubuntu Mono',
                    color: context.theme.colorScheme.mutedForeground,
                    fontSize: 14,
                  ),
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Show a dialog with full log and a retry button as well
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Button.text(
                    leading: const Icon(SpotubeIcons.logs),
                    onPressed: () {
                      showDialog(
                        context: context,
                        builder: (context) {
                          return ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: 480,
                              maxHeight:
                                  MediaQuery.of(context).size.height * 0.8,
                            ),
                            child: AlertDialog(
                              padding: const EdgeInsets.all(12),
                              title: Row(
                                spacing: 8,
                                children: [
                                  const Icon(SpotubeIcons.logs),
                                  Text(context.l10n.logs),
                                  const Spacer(),
                                  IconButton.ghost(
                                    icon: const Icon(SpotubeIcons.close),
                                    onPressed: () => context.maybePop(),
                                  )
                                ],
                              ),
                              actions: [
                                HookBuilder(builder: (context) {
                                  final copied = useState(false);

                                  return Button.ghost(
                                    leading: copied.value
                                        ? const Icon(SpotubeIcons.done)
                                        : const Icon(SpotubeIcons.clipboard),
                                    child: Text(context.l10n.copy_to_clipboard),
                                    onPressed: () {
                                      Clipboard.setData(
                                        ClipboardData(text: error.toString()),
                                      );
                                      copied.value = true;
                                    },
                                  );
                                })
                              ],
                              content: SingleChildScrollView(
                                child: Card(
                                  padding: const EdgeInsets.all(8.0),
                                  filled: true,
                                  fillColor: context.theme.colorScheme.muted,
                                  child: SelectableText(
                                    error.toString(),
                                    style: TextStyle(
                                      // Use monospace
                                      fontFamily: 'Ubuntu Mono',
                                      color: context
                                          .theme.colorScheme.mutedForeground,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                    child: Text(context.l10n.view_logs),
                  ),
                  if (onRetry != null)
                    Button.text(
                      leading: const Icon(SpotubeIcons.refresh),
                      onPressed: onRetry,
                      child: Text(context.l10n.retry),
                    ),
                  // A rejected login cannot be fixed by retrying the same
                  // request with the same dead token — the only way out is
                  // to re-authenticate, which lives in the metadata-plugin
                  // settings. Offer that directly instead of making the
                  // user hunt for it.
                  if (isCredentialError(error))
                    Button.text(
                      leading: const Icon(SpotubeIcons.login),
                      onPressed: () {
                        context
                            .pushRoute(const SettingsMetadataProviderRoute());
                      },
                      child: Text(context.l10n.login),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
