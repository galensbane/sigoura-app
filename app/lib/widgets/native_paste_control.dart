import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Platform view type registered by the iOS `Runner` for Apple's public
/// `UIPasteControl` (see `SigouraPasteControlFactory` in `AppDelegate.swift`).
const String kNativePasteControlViewType = 'org.sigoura.app/paste_control';

/// Prefix of the per-view channel on which the native control reports a
/// user-initiated paste: `pasteStarted` with `{requestId: int}`, then
/// `pasted` with `{requestId: int, text: String?}` for that same request.
/// Messages without an integer `requestId` are ignored.
const String kNativePasteControlChannelPrefix =
    'org.sigoura.app/paste_control/';

/// Side of the square native control; also its minimum touch target.
const double kNativePasteControlSize = 48;

/// Whether `S2` uses the native icon-only paste controls by default (iOS
/// only). Elsewhere the Flutter paste buttons and clipboard read remain.
bool get nativePasteControlsByDefault =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// One icon-only system paste control bound to one destination field.
///
/// iOS delivers the clipboard text only after the user taps it, so there is
/// no "Allow Paste" prompt and no automatic read. The destination is named to
/// VoiceOver through [accessibilityLabel] and [accessibilityHint], in the
/// in-app language. Creation parameters are fixed per view, so the view is
/// recreated when the language or appearance changes.
class NativePasteControl extends StatefulWidget {
  const NativePasteControl({
    required this.destinationId,
    required this.accessibilityLabel,
    required this.accessibilityHint,
    required this.onPasteStarted,
    required this.onPasted,
    super.key,
  });

  final String destinationId;
  final String accessibilityLabel;
  final String accessibilityHint;

  /// The user's tap started native request `requestId`.
  final ValueChanged<int> onPasteStarted;

  /// Native request `requestId` completed with the plain text, if any.
  final void Function(int requestId, String? text) onPasted;

  @override
  State<NativePasteControl> createState() => _NativePasteControlState();
}

class _NativePasteControlState extends State<NativePasteControl> {
  MethodChannel? _channel;

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    _channel = null;
    super.dispose();
  }

  void _onPlatformViewCreated(int viewId) {
    _channel?.setMethodCallHandler(null);
    final MethodChannel channel = MethodChannel(
      '$kNativePasteControlChannelPrefix$viewId',
    );
    channel.setMethodCallHandler((MethodCall call) async {
      if (!mounted) {
        return;
      }
      final Object? arguments = call.arguments;
      if (arguments is! Map) {
        return;
      }
      final Object? requestId = arguments['requestId'];
      if (requestId is! int) {
        return;
      }
      switch (call.method) {
        case 'pasteStarted':
          widget.onPasteStarted(requestId);
        case 'pasted':
          // Text is a string or absent; any other payload is malformed and
          // must not consume the pending request.
          final Object? text = arguments['text'];
          if (text != null && text is! String) {
            return;
          }
          widget.onPasted(requestId, text as String?);
      }
    });
    _channel = channel;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String localeTag = Localizations.localeOf(context).toLanguageTag();
    return SizedBox.square(
      dimension: kNativePasteControlSize,
      child: UiKitView(
        key: ValueKey<String>(
          '${widget.destinationId}|$localeTag|${theme.brightness.name}',
        ),
        viewType: kNativePasteControlViewType,
        creationParams: <String, Object?>{
          'destination': widget.destinationId,
          'accessibilityLabel': widget.accessibilityLabel,
          'accessibilityHint': widget.accessibilityHint,
          'foreground': theme.colorScheme.primary.toARGB32(),
          'background': theme.colorScheme.surface.toARGB32(),
        },
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _onPlatformViewCreated,
      ),
    );
  }
}
