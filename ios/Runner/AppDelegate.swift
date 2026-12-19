import AVFoundation
import Flutter
import UIKit
import UserNotifications
import GoogleMaps

#if canImport(Stripe)
import Stripe
#endif

#if canImport(FirebaseMessaging)
import FirebaseMessaging
#endif

#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Flutter passes the Maps key through --dart-define-from-file or --dart-define.
    if let mapsKey = googleMapsAPIKeyFromDartDefines() {
      GMSServices.provideAPIKey(mapsKey)
    }

    // Must run BEFORE plugin registration. firebase_messaging installs
    // itself as the UNUserNotificationCenter delegate only when it finds the
    // slot empty, and then forwards to whatever it displaced. With the slot
    // nil it captures nothing, becomes the sole delegate, and drops every
    // notification callback flutter_local_notifications needs — taps on the
    // notifications this app posts itself silently do nothing.
    //
    // FlutterAppDelegate conforms to FlutterAppLifeCycleProvider, which
    // firebase_messaging explicitly declines to replace, so claiming the slot
    // here leaves both plugins working: the app delegate fans callbacks out to
    // every registered plugin.
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }

    application.registerForRemoteNotifications()

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerLaunchChannel(engineBridge.pluginRegistry)
    registerAudioChannel(engineBridge.pluginRegistry)
  }

  // MARK: Launch link / notification (UIScene cold start)

  /// The link (`loci://…` or `https://lociapp.io/…`) that started the app, if any.
  static var launchLink: String?

  /// The data of the notification whose tap started the app, if any.
  static var launchNotification: [String: Any]?

  /// With the UIScene lifecycle, iOS hands the link or notification that
  /// started the app to `scene(_:willConnectTo:options:)`, before plugins are
  /// registered, so app_links and firebase_messaging never see it: a join
  /// link opened the app without the join dialog, and a notification tap
  /// opened Home (getInitialMessage() never completed). SceneDelegate stores
  /// both here; Dart takes each once over `loci/launch`.
  private func registerLaunchChannel(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "LociLaunchChannel") else { return }
    let channel = FlutterMethodChannel(name: "loci/launch", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "takeLaunchLink":
        result(AppDelegate.launchLink)
        AppDelegate.launchLink = nil
      case "takeLaunchNotification":
        result(AppDelegate.launchNotification)
        AppDelegate.launchNotification = nil
      case "pasteboardHasWebURL":
        // Asks without reading, so iOS shows no "Allow Paste" prompt. Dart
        // reads the clipboard (and iOS asks) only when a link is there: the
        // invite the join page copied before sending the user to the store.
        if #available(iOS 14.0, *) {
          UIPasteboard.general.detectPatterns(for: [.probableWebURL]) { found in
            let hasURL = (try? found.get())?.contains(.probableWebURL) ?? false
            DispatchQueue.main.async { result(hasURL) }
          }
        } else {
          result(UIPasteboard.general.hasStrings)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
    print("[FCM Native] ✅ APNs token received: \(token)")
    #if canImport(FirebaseMessaging)
    Messaging.messaging().apnsToken = deviceToken
    #endif
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    print("[FCM Native] ❌ APNs registration failed: \(error.localizedDescription)")
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }

  /// Custom URL scheme returns from Stripe (3DS / Link / bank apps).
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    #if canImport(GoogleSignIn)
    if GIDSignIn.sharedInstance.handle(url) {
      return true
    }
    #endif
    #if canImport(Stripe)
    if StripeAPI.handleURLCallback(with: url) {
      return true
    }
    #endif
    return super.application(app, open: url, options: options)
  }

  /// Universal-link style returns (Safari View Controller / ASWebAuthentication).
  override func application(
    _ application: UIApplication,
    continue userActivity: NSUserActivity,
    restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
  ) -> Bool {
    #if canImport(Stripe)
    if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
       let url = userActivity.webpageURL,
       StripeAPI.handleURLCallback(with: url) {
      return true
    }
    #endif
    return super.application(
      application,
      continue: userActivity,
      restorationHandler: restorationHandler
    )
  }

  private func googleMapsAPIKeyFromDartDefines() -> String? {
    guard let encodedDefines = Bundle.main.object(
      forInfoDictionaryKey: "FlutterDartDefines"
    ) as? String else {
      return nil
    }

    let prefix = "GOOGLE_MAPS_API_KEY="
    for encoded in encodedDefines.split(separator: ",") {
      guard let data = Data(base64Encoded: String(encoded)),
            let definition = String(data: data, encoding: .utf8),
            definition.hasPrefix(prefix) else {
        continue
      }

      let key = String(definition.dropFirst(prefix.count))
      return key.isEmpty ? nil : key
    }
    return nil
  }

}

// MARK: Voice note conversion (`loci/audio`)

extension AppDelegate {
  /// `m4aToWav {input, output}`: decodes an m4a voice note to 16 kHz mono
  /// 16-bit WAV, for a server that refuses m4a. Runs off the main thread.
  func registerAudioChannel(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "LociAudioChannel") else { return }
    let channel = FlutterMethodChannel(name: "loci/audio", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      guard call.method == "m4aToWav" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any],
        let input = args["input"] as? String,
        let output = args["output"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "input and output are required", details: nil))
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          try VoiceNoteConverter.m4aToWav(
            input: URL(fileURLWithPath: input),
            output: URL(fileURLWithPath: output)
          )
          DispatchQueue.main.async { result(output) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "convert_failed", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }
}

enum VoiceNoteConverter {
  struct Failure: LocalizedError {
    let errorDescription: String?
  }

  static let sampleRate = 16000
  static let channels = 1

  static func m4aToWav(input: URL, output: URL) throws {
    let asset = AVURLAsset(url: input)
    guard let track = asset.tracks(withMediaType: .audio).first else {
      throw Failure(errorDescription: "No audio track")
    }
    let reader = try AVAssetReader(asset: asset)
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVSampleRateKey: sampleRate,
      AVNumberOfChannelsKey: channels,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false,
    ]
    let trackOutput = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
    reader.add(trackOutput)
    guard reader.startReading() else {
      throw reader.error ?? Failure(errorDescription: "Couldn't read the recording")
    }
    var pcm = Data()
    while let buffer = trackOutput.copyNextSampleBuffer() {
      guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
      let length = CMBlockBufferGetDataLength(block)
      var chunk = Data(count: length)
      let status = chunk.withUnsafeMutableBytes { raw -> OSStatus in
        guard let base = raw.baseAddress else { return -1 }
        return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
      }
      if status == kCMBlockBufferNoErr { pcm.append(chunk) }
    }
    if reader.status == .failed {
      throw reader.error ?? Failure(errorDescription: "Couldn't decode the recording")
    }
    guard !pcm.isEmpty else { throw Failure(errorDescription: "The recording is empty") }
    try wav(pcm: pcm).write(to: output, options: .atomic)
  }

  /// A canonical 44-byte RIFF/WAVE header followed by the samples.
  static func wav(pcm: Data) -> Data {
    let bitsPerSample = 16
    let byteRate = sampleRate * channels * bitsPerSample / 8
    let blockAlign = channels * bitsPerSample / 8
    var data = Data()
    func append32(_ v: Int) { var x = UInt32(v).littleEndian; data.append(Data(bytes: &x, count: 4)) }
    func append16(_ v: Int) { var x = UInt16(v).littleEndian; data.append(Data(bytes: &x, count: 2)) }
    data.append("RIFF".data(using: .ascii)!)
    append32(36 + pcm.count)
    data.append("WAVE".data(using: .ascii)!)
    data.append("fmt ".data(using: .ascii)!)
    append32(16)
    append16(1)
    append16(channels)
    append32(sampleRate)
    append32(byteRate)
    append16(blockAlign)
    append16(bitsPerSample)
    data.append("data".data(using: .ascii)!)
    append32(pcm.count)
    data.append(pcm)
    return data
  }
}
