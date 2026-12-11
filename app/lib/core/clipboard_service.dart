import 'package:flutter/services.dart';

/// Destination of an explicit, user-initiated paste on `S2`. Each destination
/// has its own control; a paste never depends on focus or cursor position.
enum PasteDestination { message, sender }

/// User-initiated plain-text clipboard reader (`AC-UX-07`) invoked when the user taps a destination-specific paste control on
/// `S2`.
///
/// Implementations must NEVER be called automatically on app launch, resume, or
/// backgrounding — only in response to an explicit user Paste action, alongside
/// Flutter's standard user-initiated text-editing actions.
abstract class ClipboardReader {
  Future<String?> readPlainText();
}

/// Production [ClipboardReader] backed by Flutter's public [Clipboard.getData]
/// platform channel (`Clipboard.kTextPlain`).
///
/// There is deliberately no timeout. On iOS the read
/// waits while the user answers the system paste-permission prompt, which takes
/// as long as the user needs. Treating that wait as an empty clipboard was the
/// defect. The input screen stays usable while a read is pending: Clear, Check,
/// typing and a newer paste all supersede it, and its late result is discarded.
class PlatformClipboardReader implements ClipboardReader {
  const PlatformClipboardReader();

  @override
  Future<String?> readPlainText() async {
    try {
      final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
      return data?.text;
    } on Object {
      // Denied, unavailable, non-text or failed access is reported as "no
      // text", never as a successful paste.
      return null;
    }
  }
}
