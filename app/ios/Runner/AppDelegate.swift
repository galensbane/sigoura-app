import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SigouraPreferencesBridge") {
      SigouraPreferencesBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SigouraPasteControl") {
      registrar.register(
        SigouraPasteControlFactory(messenger: registrar.messenger()),
        withId: SigouraPasteControlFactory.viewType
      )
    }
  }
}

/// Minimal non-content preference bridge restricted strictly to the three
/// approved preference keys.
final class SigouraPreferencesBridge: NSObject, FlutterPlugin {
  private static let channelName = "org.sigoura.app/preferences"
  private static let keyDisclaimerAccepted = "disclaimer_accepted"
  private static let keyDisclaimerVersion = "disclaimer_accepted_version"
  private static let keySelectedLocale = "selected_locale"
  private static let supportedLocales: Set<String> = ["el", "en"]

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = SigouraPreferencesBridge()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let defaults = UserDefaults.standard

    switch call.method {
    case "readPreferences":
      let accepted = (defaults.object(forKey: Self.keyDisclaimerAccepted) as? Bool) ?? false
      let rawVersion = (defaults.object(forKey: Self.keyDisclaimerVersion) as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let validVersion = (rawVersion?.isEmpty == false) ? rawVersion : nil
      let rawLocale = defaults.object(forKey: Self.keySelectedLocale) as? String
      let locale = (rawLocale != nil && Self.supportedLocales.contains(rawLocale!))
        ? rawLocale!
        : "el"

      let payload: [String: Any?] = [
        Self.keyDisclaimerAccepted: accepted && validVersion != nil,
        Self.keyDisclaimerVersion: accepted ? validVersion : nil,
        Self.keySelectedLocale: locale,
      ]
      result(payload)

    case "writeDisclaimerAcceptance":
      guard
        let args = call.arguments as? [String: Any],
        let rawVersion = args["version"] as? String
      else {
        result(
          FlutterError(
            code: "INVALID_VERSION",
            message: "Non-empty disclaimer version is required.",
            details: nil
          )
        )
        return
      }
      let version = rawVersion.trimmingCharacters(in: .whitespacesAndNewlines)
      if version.isEmpty {
        result(
          FlutterError(
            code: "INVALID_VERSION",
            message: "Non-empty disclaimer version is required.",
            details: nil
          )
        )
        return
      }
      defaults.set(true, forKey: Self.keyDisclaimerAccepted)
      defaults.set(version, forKey: Self.keyDisclaimerVersion)
      result(nil)

    case "clearDisclaimerAcceptance":
      defaults.set(false, forKey: Self.keyDisclaimerAccepted)
      defaults.removeObject(forKey: Self.keyDisclaimerVersion)
      result(nil)

    case "writeSelectedLocale":
      guard
        let args = call.arguments as? [String: Any],
        let locale = args["locale"] as? String,
        Self.supportedLocales.contains(locale)
      else {
        result(
          FlutterError(
            code: "INVALID_LOCALE",
            message: "Only 'el' and 'en' locale codes are permitted.",
            details: nil
          )
        )
        return
      }
      defaults.set(locale, forKey: Self.keySelectedLocale)
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// Apple's public `UIPasteControl` (icon only) as a Flutter platform view, one
/// per destination field on `S2`. iOS hands
/// the clipboard to the app only when the user taps the system control, so no
/// "Allow Paste" prompt appears. This code never reads the pasteboard itself,
/// accepts plain text only, and neither stores nor logs the text: it reports
/// the start of the paste and then the text, over this view's own channel,
/// both tagged with the same per-request identifier so that Dart can bind
/// each asynchronous completion to the request that started it.
final class SigouraPasteControlFactory: NSObject, FlutterPlatformViewFactory {
  static let viewType = "org.sigoura.app/paste_control"
  static let channelPrefix = "org.sigoura.app/paste_control/"

  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    let channel = FlutterMethodChannel(
      name: Self.channelPrefix + String(viewId),
      binaryMessenger: messenger
    )
    return SigouraPasteControlPlatformView(
      view: SigouraPasteTargetView(
        frame: frame,
        channel: channel,
        params: args as? [String: Any] ?? [:]
      )
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

final class SigouraPasteControlPlatformView: NSObject, FlutterPlatformView {
  private let targetView: SigouraPasteTargetView

  init(view: SigouraPasteTargetView) {
    targetView = view
    super.init()
  }

  func view() -> UIView { targetView }
}

/// Paste target for one control. The control is enabled only when the
/// pasteboard offers plain text (availability metadata only; the content is
/// delivered only after the user's tap).
final class SigouraPasteTargetView: UIView {
  private let channel: FlutterMethodChannel
  private let control: UIPasteControl
  private let destinationLabel: String
  private let destinationHint: String

  /// Source of per-request identifiers, unique across all paste controls in
  /// this process (views are recreated on language or appearance changes).
  /// Accessed only on the main thread.
  private static var lastRequestId = 0

  init(frame: CGRect, channel: FlutterMethodChannel, params: [String: Any]) {
    self.channel = channel
    destinationLabel = params["accessibilityLabel"] as? String ?? ""
    destinationHint = params["accessibilityHint"] as? String ?? ""

    let configuration = UIPasteControl.Configuration()
    configuration.displayMode = .iconOnly
    configuration.cornerStyle = .capsule
    if let argb = params["foreground"] as? Int {
      configuration.baseForegroundColor = Self.color(argb: argb)
    }
    if let argb = params["background"] as? Int {
      configuration.baseBackgroundColor = Self.color(argb: argb)
    }
    control = UIPasteControl(configuration: configuration)
    super.init(frame: frame)

    backgroundColor = .clear
    pasteConfiguration = UIPasteConfiguration(
      acceptableTypeIdentifiers: [UTType.plainText.identifier]
    )
    control.target = self
    control.frame = bounds
    control.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(control)
    applyAccessibility()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    applyAccessibility()
  }

  /// Destination-specific name and hint in the in-app language.
  private func applyAccessibility() {
    if !destinationLabel.isEmpty { control.accessibilityLabel = destinationLabel }
    if !destinationHint.isEmpty { control.accessibilityHint = destinationHint }
  }

  override func paste(itemProviders: [NSItemProvider]) {
    Self.lastRequestId += 1
    let requestId = Self.lastRequestId
    channel.invokeMethod("pasteStarted", arguments: ["requestId": requestId])
    guard
      let provider = itemProviders.first(where: {
        $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
          && $0.canLoadObject(ofClass: NSString.self)
      })
    else {
      channel.invokeMethod("pasted", arguments: ["requestId": requestId])
      return
    }
    _ = provider.loadObject(ofClass: NSString.self) { [weak self] object, _ in
      let text = (object as? NSString).map { String($0) }
      DispatchQueue.main.async {
        var arguments: [String: Any] = ["requestId": requestId]
        if let text { arguments["text"] = text }
        self?.channel.invokeMethod("pasted", arguments: arguments)
      }
    }
  }

  private static func color(argb: Int) -> UIColor {
    UIColor(
      red: CGFloat((argb >> 16) & 0xFF) / 255,
      green: CGFloat((argb >> 8) & 0xFF) / 255,
      blue: CGFloat(argb & 0xFF) / 255,
      alpha: CGFloat((argb >> 24) & 0xFF) / 255
    )
  }
}
