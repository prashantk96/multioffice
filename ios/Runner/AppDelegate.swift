import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, FlutterStreamHandler {
  static let methodChannelName = "com.office360/open_with"
  static let eventChannelName = "com.office360/open_with_events"
  static var shared: AppDelegate?

  private var eventSink: FlutterEventSink?
  private var pendingFile: [String: String]?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    AppDelegate.shared = self
    if let url = launchOptions?[.url] as? URL {
      handleIncomingURL(url)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let methodChannel = FlutterMethodChannel(name: AppDelegate.methodChannelName, binaryMessenger: messenger)
    methodChannel.setMethodCallHandler { [weak self] call, result in
      if call.method == "getInitialFile" {
        let file = self?.pendingFile
        self?.pendingFile = nil
        result(file)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let eventChannel = FlutterEventChannel(name: AppDelegate.eventChannelName, binaryMessenger: messenger)
    eventChannel.setStreamHandler(self)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    handleIncomingURL(url)
    return true
  }

  func handleIncomingURL(_ url: URL) {
    guard url.isFileURL else { return }
    let payload: [String: String] = [
      "path": url.path,
      "name": url.lastPathComponent,
      "mimeType": ""
    ]
    if let sink = eventSink {
      sink(payload)
    } else {
      pendingFile = payload
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    if let file = pendingFile {
      pendingFile = nil
      events(file)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }
}
