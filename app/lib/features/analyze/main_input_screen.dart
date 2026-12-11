import 'package:flutter/material.dart';

import '../../core/app_preferences.dart';
import '../../core/clipboard_service.dart';
import '../../core/engine_session.dart';
import '../../core/privacy_lifecycle.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../theme/sigoura_theme.dart';
import '../../widgets/native_paste_control.dart';
import '../../widgets/sigoura_scaffold_widgets.dart';
import '../legal/legal_screens.dart';
import '../legal/offline_legal_documents.dart';

/// Allowed local in-field selection menu action types (`Cut`, `Copy`, `Paste`,
/// `Select All`, and local `Delete`), excluding `Share`, `Search Web`,
/// `Look Up`, `Live Text`, and external `ACTION_PROCESS_TEXT` (`custom`) items.
const Set<ContextMenuButtonType> kLocalEditingContextMenuTypes =
    <ContextMenuButtonType>{
      ContextMenuButtonType.cut,
      ContextMenuButtonType.copy,
      ContextMenuButtonType.paste,
      ContextMenuButtonType.selectAll,
      ContextMenuButtonType.delete,
    };

/// Builds the standard platform text-selection menu filtered strictly to local
/// editing actions so selected suspicious text or URLs are not offered to
/// external Share, Search Web, Look Up, or `PROCESS_TEXT` targets.
Widget buildLocalEditingContextMenu(
  BuildContext context,
  EditableTextState editableTextState,
) {
  if (SystemContextMenu.isSupportedByField(editableTextState)) {
    final List<IOSSystemContextMenuItem> localSystemItems =
        SystemContextMenu.getDefaultItems(editableTextState)
            .where(
              (IOSSystemContextMenuItem item) =>
                  item is IOSSystemContextMenuItemCut ||
                  item is IOSSystemContextMenuItemCopy ||
                  item is IOSSystemContextMenuItemPaste ||
                  item is IOSSystemContextMenuItemSelectAll,
            )
            .toList(growable: false);
    return SystemContextMenu.editableText(
      editableTextState: editableTextState,
      items: localSystemItems,
    );
  }

  final List<ContextMenuButtonItem> localButtonItems = editableTextState
      .contextMenuButtonItems
      .where(
        (ContextMenuButtonItem item) =>
            kLocalEditingContextMenuTypes.contains(item.type),
      )
      .toList(growable: false);

  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: editableTextState.contextMenuAnchors,
    buttonItems: localButtonItems,
  );
}

/// Screen `S2` — Modern Trust Main Input Screen.
///
/// Key invariants:
/// - Reachable strictly AFTER explicit acceptance of the current versioned
///   disclaimer (`S1`).
/// - Uses standard Flutter `TextField` editing behavior (supporting normal
///   user-initiated Copy, Cut, Paste, Select All, Undo, Redo, keyboard
///   shortcuts, and accessibility actions) alongside two destination-specific
///   paste controls (message, sender) and one shared Clear action.
/// - Never automatically reads or monitors the clipboard on launch, resume, or
///   backgrounding, and never persists or restores submitted content across
///   process restarts (`restorationId: null`).
/// - Submits the full editor text without silent editor-side truncation so the
///   frozen `BoundedEngineRunner` applies and discloses its own `16,384`-unit
///   analysis limit.
class MainInputScreen extends StatefulWidget {
  const MainInputScreen({
    required this.onToggleLocale,
    required this.sessionController,
    required this.engineSession,
    required this.isEngineInitializing,
    required this.isSubmittingAnalysis,
    required this.onSubmitCheck,
    required this.appVersion,
    this.clipboardReader = const PlatformClipboardReader(),
    this.useNativePasteControls,
    this.disclaimerVersion = kCurrentDisclaimerVersion,
    this.legalHubButtonKey,
    this.reviewDisclaimerButtonKey,
    super.key,
  });

  static const Key inputFieldKey = ValueKey<String>('s2_message_input_field');
  static const Key senderFieldKey = ValueKey<String>('s2_sender_input_field');
  static const Key pasteMessageButtonKey = ValueKey<String>(
    's2_paste_message_button',
  );
  static const Key pasteSenderButtonKey = ValueKey<String>(
    's2_paste_sender_button',
  );
  static const Key clearButtonKey = ValueKey<String>('s2_clear_button');
  static const Key checkButtonKey = ValueKey<String>('s2_check_button');
  static const Key clipboardNoticeKey = ValueKey<String>(
    's2_clipboard_empty_notice',
  );
  static const Key statusBannerKey = ValueKey<String>(
    's2_engine_status_banner',
  );
  static const Key pastePendingNoticeKey = ValueKey<String>(
    's2_paste_pending_notice',
  );
  static const Key keyboardActionStripKey = ValueKey<String>(
    's2_keyboard_action_strip',
  );
  static const Key hideKeyboardButtonKey = ValueKey<String>(
    's2_hide_keyboard_button',
  );
  static const Key safeCopyWarningKey = ValueKey<String>(
    's2_safe_copy_warning',
  );

  /// Below this visible height (logical units above the keyboard), or from
  /// 200% text size, Check stays in the scroll body under Clear and the
  /// keyboard strip keeps only Hide.
  static const double minHeightForDockedCheck = 300;
  static const double maxTextScaleForDockedCheck = 2.0;

  final VoidCallback onToggleLocale;
  final PrivacySessionController sessionController;
  final VerifiedEngineSession? engineSession;
  final bool isEngineInitializing;
  final bool isSubmittingAnalysis;

  /// Receives the message and the optional sender field (never concatenated).
  final void Function(String message, String sender) onSubmitCheck;
  final ClipboardReader clipboardReader;

  /// Use the icon-only native iOS `UIPasteControl` inside each field instead
  /// of the Flutter paste buttons. `null` selects it on iOS only.
  final bool? useNativePasteControls;
  final String appVersion;
  final String disclaimerVersion;
  final Key? legalHubButtonKey;
  final Key? reviewDisclaimerButtonKey;

  @override
  State<MainInputScreen> createState() => MainInputScreenState();
}

class MainInputScreenState extends State<MainInputScreen> {
  late final TextEditingController _textController;
  late final FocusNode _inputFocusNode;
  late final TextEditingController _senderController;
  late final FocusNode _senderFocusNode;

  /// Receives focus after Hide so it returns to the input action group
  /// without reopening the keyboard.
  late final FocusNode _clearButtonFocusNode;

  // Rendered heights of the fixed header and of the strip with a docked
  // Check, used to decide whether docking leaves room to edit (UI-F1).
  final GlobalKey _topBarKey = GlobalKey(debugLabel: 'S2TopBar');
  final GlobalKey _stripMeasureKey = GlobalKey(debugLabel: 'S2Strip');
  double? _fixedTopBarHeight;
  double? _dockedStripHeight;

  /// Horizontal padding of S2 Clear and Check, as in the approved prototype.
  static const double _actionPaddingH = 10;

  late int _lastObservedEpoch;

  /// The newest explicit paste request. Only this request may change an
  /// editor; any older completion is discarded.
  _PendingPaste? _pendingPaste;

  /// Field under which the calm "no text on the clipboard" notice is shown.
  PasteDestination? _emptyClipboardNoticeDestination;

  bool get _hasClearableState =>
      _textController.text.isNotEmpty ||
      _senderController.text.isNotEmpty ||
      _pendingPaste != null ||
      _emptyClipboardNoticeDestination != null;

  bool get _canSubmitCheck {
    final VerifiedEngineSession? session = widget.engineSession;
    return !widget.isEngineInitializing &&
        !widget.isSubmittingAnalysis &&
        session != null &&
        session.isReadyForChecks &&
        (_textController.text.trim().isNotEmpty ||
            _senderController.text.trim().isNotEmpty);
  }

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController();
    _textController.addListener(_onTextChanged);
    _inputFocusNode = FocusNode();
    _senderController = TextEditingController();
    _senderController.addListener(_onTextChanged);
    _senderFocusNode = FocusNode();
    _clearButtonFocusNode = FocusNode(debugLabel: 'S2ClearButton');
    _lastObservedEpoch = widget.sessionController.sessionEpoch;
    widget.sessionController.addListener(_onSessionEpochChanged);
  }

  @override
  void didUpdateWidget(covariant MainInputScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionController != widget.sessionController) {
      oldWidget.sessionController.removeListener(_onSessionEpochChanged);
      _lastObservedEpoch = widget.sessionController.sessionEpoch;
      widget.sessionController.addListener(_onSessionEpochChanged);
      _clearInputState();
    }
  }

  @override
  void dispose() {
    widget.sessionController.removeListener(_onSessionEpochChanged);
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    _inputFocusNode.dispose();
    _senderController.removeListener(_onTextChanged);
    _senderController.dispose();
    _senderFocusNode.dispose();
    _clearButtonFocusNode.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (!mounted) {
      return;
    }
    setState(() {
      // The first real text change in a pending paste's destination
      // invalidates it, even if later edits restore the original text.
      // Selection-only changes leave the text equal and keep it valid.
      final _PendingPaste? pending = _pendingPaste;
      if (pending != null &&
          _controllerFor(pending.destination).text != pending.textAtRequest) {
        _pendingPaste = null;
      }
      final PasteDestination? notice = _emptyClipboardNoticeDestination;
      if (notice != null && _controllerFor(notice).text.isNotEmpty) {
        _emptyClipboardNoticeDestination = null;
      }
    });
  }

  TextEditingController _controllerFor(PasteDestination destination) {
    switch (destination) {
      case PasteDestination.message:
        return _textController;
      case PasteDestination.sender:
        return _senderController;
    }
  }

  void _onSessionEpochChanged() {
    final int currentEpoch = widget.sessionController.sessionEpoch;
    if (currentEpoch == _lastObservedEpoch) {
      return;
    }
    _lastObservedEpoch = currentEpoch;
    if (!mounted) {
      return;
    }
    setState(_clearInputState);
  }

  void _clearInputState() {
    _inputFocusNode.unfocus();
    _senderFocusNode.unfocus();
    _textController.clear();
    _senderController.clear();
    _pendingPaste = null;
    _emptyClipboardNoticeDestination = null;
  }

  /// Applies a completed paste to its own destination field only.
  ///
  /// The result is discarded when the screen is gone, a newer paste started,
  /// Clear or Check ran (pending request dropped), the session was invalidated,
  /// or the user changed the destination field's text in the meantime (even
  /// if later edits restored it; see [_onTextChanged]). A late
  /// completion therefore never refills cleared editors, reaches another field,
  /// overwrites newer input or restores earlier session content.
  void _completePaste(_PendingPaste request, String? rawClipboard) {
    if (!mounted ||
        !identical(_pendingPaste, request) ||
        widget.sessionController.sessionEpoch != request.epoch) {
      return;
    }
    final TextEditingController target = _controllerFor(request.destination);
    if (target.text != request.textAtRequest) {
      setState(() => _pendingPaste = null);
      return;
    }
    if (rawClipboard == null || rawClipboard.trim().isEmpty) {
      setState(() {
        _pendingPaste = null;
        _emptyClipboardNoticeDestination = request.destination;
      });
      return;
    }
    // Whole-field replacement with the raw text: no trimming, normalization
    // or line-break removal (the sender parser rejects pasted line breaks).
    setState(() {
      _pendingPaste = null;
      _emptyClipboardNoticeDestination = null;
      target.value = TextEditingValue(
        text: rawClipboard,
        selection: TextSelection.collapsed(offset: rawClipboard.length),
      );
    });
  }

  /// Explicit paste into [destination] only, whatever the focus or cursor.
  /// Reads the clipboard only now, on the user's tap, and supersedes any
  /// earlier request. No timeout: on iOS the read waits for the user's answer
  /// to the system paste prompt (D-01).
  Future<void> _handleExplicitPaste(PasteDestination destination) async {
    final _PendingPaste request = _startPasteRequest(destination);
    final String? rawClipboard = await widget.clipboardReader.readPlainText();
    _completePaste(request, rawClipboard);
  }

  /// Records [destination]'s paste as the newest request, superseding any
  /// earlier one. [nativeRequestId] is the native control's identifier for
  /// the request, when it came from that control.
  _PendingPaste _startPasteRequest(
    PasteDestination destination, {
    int? nativeRequestId,
  }) {
    final _PendingPaste request = _PendingPaste(
      destination: destination,
      epoch: widget.sessionController.sessionEpoch,
      textAtRequest: _controllerFor(destination).text,
      nativeRequestId: nativeRequestId,
    );
    setState(() {
      _pendingPaste = request;
      _emptyClipboardNoticeDestination = null;
    });
    return request;
  }

  /// Native iOS control: the user's tap on the system control starts the
  /// request (no app-initiated read, no permission prompt); the text then
  /// arrives under the same stale-completion rules as the Flutter path.
  void _handleNativePasteStarted(PasteDestination destination, int requestId) {
    _startPasteRequest(destination, nativeRequestId: requestId);
  }

  /// A native completion applies only to the request that started it: same
  /// destination and same native request identifier. A completion of an
  /// older, cleared or otherwise superseded request is discarded, as is one
  /// for which no request is pending.
  void _handleNativePasteDelivered(
    PasteDestination destination,
    int requestId,
    String? text,
  ) {
    final _PendingPaste? request = _pendingPaste;
    if (request == null ||
        request.destination != destination ||
        request.nativeRequestId != requestId) {
      return;
    }
    _completePaste(request, text);
  }

  void _handleExplicitClear() {
    widget.sessionController.invalidateSession();
  }

  void _handleSubmitCheck() {
    if (!_canSubmitCheck) {
      return;
    }
    final String capturedText = _textController.text;
    final String capturedSender = _senderController.text;
    setState(_clearInputState);
    widget.onSubmitCheck(capturedText, capturedSender);
  }

  /// Dismisses the keyboard without submitting, clearing or editing, and
  /// moves focus to the action group (Clear) when it is available.
  void _handleHideKeyboard() {
    _inputFocusNode.unfocus();
    _senderFocusNode.unfocus();
    if (_hasClearableState) {
      _clearButtonFocusNode.requestFocus();
    }
  }

  /// Records the rendered header height while it is fixed (including with
  /// the keyboard closed, so it is known before the keyboard opens) and the
  /// strip height while Check is docked. Rebuilds only when a new value
  /// arrives while the keyboard is open; a larger value can only move the
  /// layout to the scroll fallback, which records nothing new, so it settles.
  void _scheduleChromeMeasurement({
    required bool headerFixed,
    required bool checkDocked,
    required bool keyboardVisible,
  }) {
    if (!headerFixed && !checkDocked) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      double? heightOf(GlobalKey key) {
        final RenderObject? box = key.currentContext?.findRenderObject();
        return box is RenderBox && box.hasSize ? box.size.height : null;
      }

      bool changed = false;
      final double? header = headerFixed ? heightOf(_topBarKey) : null;
      if (header != null && (header - (_fixedTopBarHeight ?? -1)).abs() > 0.5) {
        _fixedTopBarHeight = header;
        changed = true;
      }
      final double? strip = checkDocked ? heightOf(_stripMeasureKey) : null;
      if (strip != null && (strip - (_dockedStripHeight ?? -1)).abs() > 0.5) {
        _dockedStripHeight = strip;
        changed = true;
      }
      if (changed && keyboardVisible) {
        setState(() {});
      }
    });
  }

  void _openLegalHub(BuildContext context) {
    Navigator.of(context).push<void>(
      buildAccessibleRoute<void>(
        context: context,
        builder: (_) => LegalHubScreen(onToggleLocale: widget.onToggleLocale),
      ),
    );
  }

  void _openUserDisclaimerDocument(BuildContext context) {
    Navigator.of(context).push<void>(
      buildAccessibleRoute<void>(
        context: context,
        builder: (_) => LegalDocumentReaderScreen(
          documentId: LegalDocumentId.userDisclaimer,
          onToggleLocale: widget.onToggleLocale,
        ),
      ),
    );
  }

  Widget _buildEngineStatusBanner(
    AppLocalizations l10n,
    SigouraRiskTokens tokens,
  ) {
    if (widget.isEngineInitializing) {
      return SigouraCalloutBanner(
        key: MainInputScreen.statusBannerKey,
        style: tokens.noIndicatorsDetected,
        body: l10n.engineInitLoadingNotice,
      );
    }
    final VerifiedEngineSession? session = widget.engineSession;
    // The "production registry pending" wording applies only when this build
    // genuinely has no production registry pin. In a provisioned build an
    // asset load or verification failure is reported as an integrity error
    // (classification and fail-closed behavior unchanged).
    if ((session == null || session.isReleaseUnprovisioned) &&
        !isProductionRegistryProvisioned) {
      return SigouraCalloutBanner(
        key: MainInputScreen.statusBannerKey,
        style: tokens.caution,
        title: l10n.releaseAssetsUnprovisionedTitle,
        body: l10n.releaseAssetsUnprovisionedBody,
      );
    }
    if (session == null || !session.isReadyForChecks) {
      return SigouraCalloutBanner(
        key: MainInputScreen.statusBannerKey,
        style: tokens.caution,
        body: l10n.evAssetIntegrityError,
      );
    }
    if (session.isSyntheticDevelopmentData) {
      return SigouraCalloutBanner(
        key: MainInputScreen.statusBannerKey,
        style: tokens.caution,
        title: l10n.syntheticDevDataBannerTitle,
        body: l10n.syntheticDevDataBannerBody,
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final SigouraRiskTokens tokens =
        theme.extension<SigouraRiskTokens>() ?? SigouraRiskTokens.light;
    final MediaQueryData media = MediaQuery.of(context);
    final double textScale = media.textScaler.scale(1.0);
    final VerifiedEngineSession? session = widget.engineSession;

    // Field headers and the action row stack at larger text sizes
    // (AC-A11Y-04).
    final bool stackControls = textScale >= 1.35;
    final double gutter = media.size.width < 380 ? 16 : 20;

    // Keyboard layout. The hero yields, a strip above the
    // keyboard offers Hide and, when there is room, Check. Only one Check is
    // ever built. The editors keep their position in the tree, so their
    // state, focus and input connection survive the change.
    final double keyboardInset = media.viewInsets.bottom;
    final bool keyboardVisible = keyboardInset > 0;
    final double visibleHeight =
        media.size.height - keyboardInset - media.padding.top;
    // Docking keeps the header and a two-button strip fixed. It needs room
    // left for the caret line, one more line and the editor's keyboard
    // scroll padding (96), measured from the rendered header and strip.
    final double editorLine = (TextPainter(
      text: TextSpan(text: 'Ag', style: theme.textTheme.bodyLarge),
      textScaler: media.textScaler,
      textDirection: Directionality.of(context),
    )..layout()).height;
    final double dockedChrome =
        (_fixedTopBarHeight ?? 0) +
        (_dockedStripHeight ?? SigouraTheme.primaryButtonHeight + 17);
    final bool roomToEditWhenDocked =
        visibleHeight - dockedChrome >= editorLine * 2 + 96;

    // Natural width of an icon button with a one-line label at the requested
    // text size: label, horizontal padding, 18-unit icon and the 8-unit icon
    // gap (Flutter narrows it at large sizes, so this never undercounts).
    double actionWidth(String label, ButtonStyle? style, double padH) {
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: label,
          style: style?.textStyle?.resolve(<WidgetState>{}),
        ),
        textScaler: media.textScaler,
        textDirection: Directionality.of(context),
        maxLines: 1,
      )..layout();
      final double width = painter.width;
      painter.dispose();
      return width + padH * 2 + 18 + 8 + 2;
    }

    final double clearWidth = actionWidth(
      l10n.clearButtonLabel,
      theme.outlinedButtonTheme.style,
      _actionPaddingH,
    );
    final double checkWidth = actionWidth(
      l10n.checkMessageButtonLabel,
      theme.filledButtonTheme.style,
      _actionPaddingH,
    );
    // The docked strip holds Hide at its natural width, an 8-unit gap and
    // Check, inside 16-unit side padding.
    final bool stripLabelsFit =
        actionWidth(
              l10n.hideKeyboardButtonLabel,
              theme.outlinedButtonTheme.style,
              14,
            ) +
            8 +
            checkWidth <=
        media.size.width - 32;
    final bool checkInStrip =
        keyboardVisible &&
        textScale < MainInputScreen.maxTextScaleForDockedCheck &&
        visibleHeight >= MainInputScreen.minHeightForDockedCheck &&
        roomToEditWhenDocked &&
        stripLabelsFit;
    // Scroll fallback under extreme text size or inset pressure: the header
    // scrolls with the content so the fixed area is only the Hide strip.
    final bool headerInBody = keyboardVisible && !checkInStrip;
    _scheduleChromeMeasurement(
      headerFixed: !headerInBody,
      checkDocked: checkInStrip,
      keyboardVisible: keyboardVisible,
    );

    final bool nativePaste =
        widget.useNativePasteControls ?? nativePasteControlsByDefault;

    Widget nativePasteControl(
      PasteDestination destination,
      String label,
      String hint,
      Key key,
    ) {
      return NativePasteControl(
        key: key,
        destinationId: destination.name,
        accessibilityLabel: label,
        accessibilityHint: hint,
        onPasteStarted: (int requestId) =>
            _handleNativePasteStarted(destination, requestId),
        onPasted: (int requestId, String? text) =>
            _handleNativePasteDelivered(destination, requestId, text),
      );
    }

    Widget pasteButton(PasteDestination destination, String label, Key key) {
      return OutlinedButton.icon(
        key: key,
        style: OutlinedButton.styleFrom(
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        ),
        onPressed: () => _handleExplicitPaste(destination),
        icon: const ExcludeSemantics(
          child: Icon(Icons.content_paste_rounded, size: 20),
        ),
        label: Text(label),
      );
    }

    // Visible short label (DR-04); the editor carries the full accessible
    // name, so the visible label is excluded from semantics.
    Widget fieldHeader(String label, String? qualifier, Widget? control) {
      final Widget labelText = ExcludeSemantics(
        // The qualifier follows the label inline, in parentheses, and wraps
        // only when the width or text size requires it.
        child: Text.rich(
          TextSpan(
            text: label,
            style: theme.textTheme.titleMedium,
            children: <InlineSpan>[
              if (qualifier != null)
                TextSpan(
                  text: ' ($qualifier)',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      );
      if (control == null) {
        return labelText;
      }
      if (stackControls) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[labelText, const SizedBox(height: 6), control],
        );
      }
      // Label and paste control share one row when they fit; otherwise the
      // control moves directly below its label.
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: <Widget>[labelText, control],
      );
    }

    // One status slot per destination, always present so the editors keep
    // their tree position: pending paste text or the empty-clipboard notice.
    Widget pasteStatus(PasteDestination destination) {
      final bool pending = _pendingPaste?.destination == destination;
      final bool empty = _emptyClipboardNoticeDestination == destination;
      if (!pending && !empty) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Semantics(
          liveRegion: true,
          child: Container(
            key: pending
                ? MainInputScreen.pastePendingNoticeKey
                : MainInputScreen.clipboardNoticeKey,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ExcludeSemantics(
                  child: Icon(
                    pending ? Icons.content_paste_rounded : Icons.info_outline,
                    color: theme.colorScheme.onSurface,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    pending
                        ? l10n.pastePendingNotice
                        : l10n.clipboardEmptyOrUnavailableNotice,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final Widget clearButton = OutlinedButton.icon(
      key: MainInputScreen.clearButtonKey,
      focusNode: _clearButtonFocusNode,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(
          SigouraTheme.minTouchTargetSize,
          SigouraTheme.primaryButtonHeight,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: _actionPaddingH,
          vertical: 10,
        ),
      ),
      onPressed: _hasClearableState ? _handleExplicitClear : null,
      icon: const ExcludeSemantics(child: Icon(Icons.clear_rounded)),
      label: Text(l10n.clearButtonLabel),
    );

    final String? checkDisabledHint = _canSubmitCheck
        ? null
        : (session != null && session.isReadyForChecks)
        ? l10n.checkDisabledEmptySemanticsHint
        : l10n.checkUnavailableSemanticsHint;

    final Widget checkButton = Semantics(
      container: true,
      hint: checkDisabledHint,
      child: FilledButton.icon(
        key: MainInputScreen.checkButtonKey,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: _actionPaddingH,
            vertical: 12,
          ),
        ),
        onPressed: _canSubmitCheck ? _handleSubmitCheck : null,
        icon: const ExcludeSemantics(child: Icon(Icons.arrow_forward_rounded)),
        label: Text(l10n.checkMessageButtonLabel),
      ),
    );

    final Widget hideKeyboardButton = OutlinedButton.icon(
      key: MainInputScreen.hideKeyboardButtonKey,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(
          SigouraTheme.minTouchTargetSize,
          SigouraTheme.primaryButtonHeight,
        ),
      ),
      onPressed: _handleHideKeyboard,
      icon: const ExcludeSemantics(child: Icon(Icons.keyboard_hide_outlined)),
      label: Text(
        l10n.hideKeyboardButtonLabel,
        semanticsLabel: l10n.hideKeyboardSemanticsLabel,
      ),
    );

    final String registryFooterStatus =
        (session != null &&
            session.isMetadataVerified &&
            session.verifiedMetadata != null)
        ? session.verifiedMetadata!.registryVersion
        : l10n.metadataUnverifiedData;

    final TextStyle? supportingStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final Widget topBar = KeyedSubtree(
      key: _topBarKey,
      child: SigouraTopBar(
        title: l10n.appTitle,
        languageSwitchLabel: l10n.languageSwitchLabel,
        languageSwitchSemanticsLabel: l10n.languageSwitchTooltip,
        onToggleLocale: widget.onToggleLocale,
        onOpenLegalInfo: () => _openLegalHub(context),
        legalInfoTooltip: l10n.legalInfoTooltip,
        legalInfoLabel: l10n.infoButtonLabel,
        useWordmark: true,
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (!headerInBody) topBar,
            Expanded(
              // Keyed so the scroll body and its editors keep their elements
              // when the header moves in or out of it.
              key: const ValueKey<String>('s2_scroll_body'),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (headerInBody) topBar,
                    _HeroSlot(
                      visible: !keyboardVisible,
                      tagline: l10n.appTagline,
                    ),
                    // Safe-copy warning: static, non-interactive and always
                    // in the tree (also with the keyboard open), so the
                    // editors after it keep their identity. Read as one
                    // node between the tagline and the instruction.
                    _SafeCopyWarning(
                      key: MainInputScreen.safeCopyWarningKey,
                      style: tokens.caution,
                      title: l10n.safeCopyWarningTitle,
                      body: l10n.safeCopyWarningBody,
                    ),
                    const SizedBox(height: 8),
                    Text(l10n.inputInstruction, style: supportingStyle),
                    const SizedBox(height: 10),
                    fieldHeader(
                      l10n.messageFieldVisibleLabel,
                      null,
                      nativePaste
                          ? null
                          : pasteButton(
                              PasteDestination.message,
                              l10n.pasteMessageButtonLabel,
                              MainInputScreen.pasteMessageButtonKey,
                            ),
                    ),
                    const SizedBox(height: 4),
                    _EmbeddedPasteControl(
                      control: nativePaste
                          ? nativePasteControl(
                              PasteDestination.message,
                              l10n.pasteMessageButtonLabel,
                              l10n.pasteMessageHint,
                              MainInputScreen.pasteMessageButtonKey,
                            )
                          : null,
                      child: Semantics(
                        label: l10n.inputFieldSemanticsLabel,
                        child: TextField(
                          key: MainInputScreen.inputFieldKey,
                          controller: _textController,
                          focusNode: _inputFocusNode,
                          restorationId: null,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          // Compact initial height; longer content scrolls
                          // inside the editor.
                          minLines: 4,
                          maxLines: 6,
                          autocorrect: false,
                          enableSuggestions: false,
                          enableIMEPersonalizedLearning: false,
                          smartDashesType: SmartDashesType.disabled,
                          smartQuotesType: SmartQuotesType.disabled,
                          contextMenuBuilder: buildLocalEditingContextMenu,
                          spellCheckConfiguration:
                              const SpellCheckConfiguration.disabled(),
                          scrollPadding: EdgeInsets.only(
                            bottom: checkInStrip || keyboardVisible ? 96 : 20,
                          ),
                          style: theme.textTheme.bodyLarge,
                          decoration: InputDecoration(
                            hintText: l10n.inputFieldHint,
                            // Text, caret and selection handles stay clear of
                            // the embedded control's column.
                            contentPadding: nativePaste
                                ? const EdgeInsetsDirectional.fromSTEB(
                                    14,
                                    12,
                                    14 + _EmbeddedPasteControl.reservedWidth,
                                    12,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                    pasteStatus(PasteDestination.message),
                    const SizedBox(height: 10),
                    fieldHeader(
                      l10n.senderFieldVisibleLabel,
                      l10n.senderFieldOptionalQualifier,
                      nativePaste
                          ? null
                          : pasteButton(
                              PasteDestination.sender,
                              l10n.pasteSenderButtonLabel,
                              MainInputScreen.pasteSenderButtonKey,
                            ),
                    ),
                    const SizedBox(height: 4),
                    Semantics(
                      label: l10n.senderFieldLabel,
                      child: TextField(
                        key: MainInputScreen.senderFieldKey,
                        controller: _senderController,
                        focusNode: _senderFocusNode,
                        restorationId: null,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.done,
                        // Not `maxLines: 1`: Flutter's single-line formatter
                        // would silently delete pasted line breaks (SND-01).
                        // Kept visible so the parser rejects them instead.
                        // The email keyboard and Done action insert none.
                        minLines: 1,
                        maxLines: 3,
                        autofillHints: null,
                        autocorrect: false,
                        enableSuggestions: false,
                        enableIMEPersonalizedLearning: false,
                        smartDashesType: SmartDashesType.disabled,
                        smartQuotesType: SmartQuotesType.disabled,
                        contextMenuBuilder: buildLocalEditingContextMenu,
                        spellCheckConfiguration:
                            const SpellCheckConfiguration.disabled(),
                        scrollPadding: EdgeInsets.only(
                          bottom: checkInStrip || keyboardVisible ? 96 : 20,
                        ),
                        style: theme.textTheme.bodyLarge,
                        decoration: InputDecoration(
                          helperText: l10n.senderFieldHelper,
                          helperMaxLines: 4,
                          helperStyle: supportingStyle,
                          constraints: const BoxConstraints(minHeight: 56),
                          // Trailing edge of the field, inside its border.
                          suffixIcon: nativePaste
                              ? Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    end: 4,
                                  ),
                                  child: nativePasteControl(
                                    PasteDestination.sender,
                                    l10n.pasteSenderButtonLabel,
                                    l10n.pasteSenderHint,
                                    MainInputScreen.pasteSenderButtonKey,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                    pasteStatus(PasteDestination.sender),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder:
                          (BuildContext context, BoxConstraints constraints) {
                            if (checkInStrip) {
                              // Clear stays after the editors in scroll order;
                              // Check is in the keyboard strip.
                              return Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: clearButton,
                              );
                            }
                            // Stack rather than break or shrink a label.
                            if (stackControls ||
                                constraints.maxWidth < 340 ||
                                clearWidth + 8 + checkWidth >
                                    constraints.maxWidth) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  clearButton,
                                  const SizedBox(height: 8),
                                  checkButton,
                                ],
                              );
                            }
                            return Row(
                              children: <Widget>[
                                // Clear takes its natural width and Check
                                // takes the rest.
                                clearButton,
                                const SizedBox(width: 8),
                                Expanded(child: checkButton),
                              ],
                            );
                          },
                    ),
                    const SizedBox(height: 12),
                    _buildEngineStatusBanner(l10n, tokens),
                    const SizedBox(height: 16),
                    Divider(height: 1, color: theme.colorScheme.outlineVariant),
                    const SizedBox(height: 14),
                    SigouraOfflineBadge(
                      label: l10n.offlinePrivacyBadge,
                      tokens: tokens,
                    ),
                    const SizedBox(height: 8),
                    Text(l10n.inputPrivacyHelperNotice, style: supportingStyle),
                    const SizedBox(height: 4),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: widget.legalHubButtonKey,
                        onPressed: () => _openLegalHub(context),
                        icon: const ExcludeSemantics(
                          child: Icon(Icons.info_outline_rounded),
                        ),
                        label: Text(l10n.legalInfoActionLabel),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: widget.reviewDisclaimerButtonKey,
                        onPressed: () => _openUserDisclaimerDocument(context),
                        icon: const ExcludeSemantics(
                          child: Icon(Icons.arrow_forward_rounded),
                        ),
                        label: Text(l10n.shellReviewDisclaimerButton),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.shellFooterStatus(
                        widget.appVersion,
                        widget.disclaimerVersion,
                        registryFooterStatus,
                      ),
                      style: supportingStyle,
                    ),
                  ],
                ),
              ),
            ),
            if (keyboardVisible)
              KeyedSubtree(
                key: _stripMeasureKey,
                child: _KeyboardActionStrip(
                  hideButton: hideKeyboardButton,
                  checkButton: checkInStrip ? checkButton : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Keeps the hero's position in the scroll body stable whether or not it is
/// shown, so the editors after it are never rebuilt as new elements.
class _HeroSlot extends StatelessWidget {
  const _HeroSlot({required this.visible, required this.tagline});

  final bool visible;
  final String tagline;

  @override
  Widget build(BuildContext context) {
    if (!visible) {
      // The decorative hero yields while the keyboard is open; the
      // instruction stays in the scroll body.
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SigouraTaglineHero(tagline: tagline),
    );
  }
}

/// Compact caution callout for the safe-copy warning: the Caution tokens and
/// warning icon with the standard 1.5 dp caution border, an icon and title
/// row and the body at full width; text wraps and is never truncated or
/// scaled down. Merged into one
/// non-interactive node so screen readers read title then body.
class _SafeCopyWarning extends StatelessWidget {
  const _SafeCopyWarning({
    required this.style,
    required this.title,
    required this.body,
    super.key,
  });

  final RiskTierStyle style;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: style.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: style.border, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ExcludeSemantics(
                  child: Icon(style.icon, color: style.foreground, size: 22),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                      color: style.foreground,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              body,
              style: TextStyle(
                fontSize: 15,
                height: 1.35,
                color: style.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Safe-area strip at the keyboard edge with Hide and, when there is room,
/// the single Check action. It sits below the scroll body,
/// so it never covers editor content.
class _KeyboardActionStrip extends StatelessWidget {
  const _KeyboardActionStrip({required this.hideButton, this.checkButton});

  final Widget hideButton;
  final Widget? checkButton;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Widget? check = checkButton;
    return Container(
      key: MainInputScreen.keyboardActionStripKey,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: check == null
          ? hideButton
          : Row(
              children: <Widget>[
                hideButton,
                const SizedBox(width: 8),
                Expanded(child: check),
              ],
            ),
    );
  }
}

/// An explicit paste request awaiting its clipboard result.
/// Places the native paste [control] at the bottom-right (trailing) corner
/// inside the message field's border. Without a control the editor is
/// returned unchanged, so the Flutter path keeps its exact tree.
class _EmbeddedPasteControl extends StatelessWidget {
  const _EmbeddedPasteControl({required this.control, required this.child});

  /// Width the editor reserves on its trailing side for the control.
  static const double reservedWidth = kNativePasteControlSize + 8;

  final Widget? control;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Widget? control = this.control;
    if (control == null) {
      return child;
    }
    return Stack(
      children: <Widget>[
        child,
        PositionedDirectional(end: 4, bottom: 4, child: control),
      ],
    );
  }
}

class _PendingPaste {
  _PendingPaste({
    required this.destination,
    required this.epoch,
    required this.textAtRequest,
    this.nativeRequestId,
  });

  final PasteDestination destination;
  final int epoch;

  /// Identifier the native paste control assigned to this request; `null`
  /// for the Flutter paste buttons, which await their own read.
  final int? nativeRequestId;

  /// Destination text when the paste started. The first text change away from
  /// it invalidates the request; the completion check is a second guard.
  final String textAtRequest;
}
