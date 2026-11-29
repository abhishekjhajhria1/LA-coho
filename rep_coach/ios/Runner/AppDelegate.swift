import AVFoundation
import CoreBluetooth
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let permissions = RepUpPermissions()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "RepUpPermissions") {
      let channel = FlutterMethodChannel(
        name: "repup/permissions", binaryMessenger: registrar.messenger())
      let permissions = self.permissions
      channel.setMethodCallHandler { call, result in
        permissions.handle(call, result: result)
      }
    }
  }
}

/// Camera and Bluetooth permission status and prompts for the Dart side.
final class RepUpPermissions: NSObject, CBCentralManagerDelegate {
  private var central: CBCentralManager?
  private var pendingBluetooth: FlutterResult?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let permission = args?["permission"] as? String ?? ""
    switch call.method {
    case "status":
      result(status(permission))
    case "request":
      request(permission, result: result)
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func status(_ permission: String) -> String {
    switch permission {
    case "camera":
      switch AVCaptureDevice.authorizationStatus(for: .video) {
      case .authorized: return "granted"
      case .notDetermined: return "unknown"
      case .denied, .restricted: return "blocked"
      @unknown default: return "unknown"
      }
    case "bluetooth":
      switch CBManager.authorization {
      case .allowedAlways: return "granted"
      case .notDetermined: return "unknown"
      case .denied, .restricted: return "blocked"
      @unknown default: return "unknown"
      }
    default:
      return "granted"
    }
  }

  private func request(_ permission: String, result: @escaping FlutterResult) {
    switch permission {
    case "camera":
      AVCaptureDevice.requestAccess(for: .video) { _ in
        DispatchQueue.main.async { result(self.status("camera")) }
      }
    case "bluetooth":
      if CBManager.authorization != .notDetermined {
        result(status("bluetooth"))
        return
      }
      // Creating a central manager shows the system prompt.
      pendingBluetooth = result
      central = CBCentralManager(
        delegate: self, queue: nil,
        options: [CBCentralManagerOptionShowPowerAlertKey: false])
    default:
      result("granted")
    }
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard let pending = pendingBluetooth, CBManager.authorization != .notDetermined else {
      return
    }
    pendingBluetooth = nil
    self.central = nil
    pending(status("bluetooth"))
  }
}
