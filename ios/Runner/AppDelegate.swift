import Flutter
import UIKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    AppDelegate.fixSideloadedIdentifiers()
    AppDelegate.keepCameraWhileGaming()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  /// iOS 18: kamera tetap menyala saat anak pindah ke game (mode latar voip).
  static func keepCameraWhileGaming() {
    NotificationCenter.default.addObserver(
      forName: AVCaptureSession.didStartRunningNotification, object: nil, queue: nil
    ) { note in
      guard #available(iOS 16.0, *) else { return }
      guard let session = note.object as? AVCaptureSession,
            session.isMultitaskingCameraAccessSupported,
            !session.isMultitaskingCameraAccessEnabled else { return }
      session.beginConfiguration()
      session.isMultitaskingCameraAccessEnabled = true
      session.commitConfiguration()
    }
  }

  /// SideStore menandatangani ulang aplikasi dan bisa menambahkan ID tim ke
  /// bundle ID serta App Group. flutter_webrtc membaca nama App Group dan
  /// ekstensi dari Info.plist, jadi nilainya disesuaikan saat aplikasi mulai.
  static func fixSideloadedIdentifiers() {
    let base = "group.id.couzee.couzee"
    var candidates: [String] = []
    if let fromPlist = Bundle.main.object(forInfoDictionaryKey: "RTCAppGroupIdentifier") as? String {
      candidates.append(fromPlist)
    }
    let bundleId = Bundle.main.bundleIdentifier ?? "id.couzee.couzee"
    candidates.append("group." + bundleId)
    if bundleId.hasPrefix("id.couzee.couzee.") {
      candidates.append(base + "." + String(bundleId.dropFirst("id.couzee.couzee.".count)))
    }
    candidates.append(base)
    let group = candidates.first {
      FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
    }
    let raw = Bundle.main.perform(NSSelectorFromString("infoDictionary"))?.takeUnretainedValue()
    guard let info = raw as? NSMutableDictionary else { return }
    if let group = group { info["RTCAppGroupIdentifier"] = group }
    info["RTCScreenSharingExtension"] = bundleId + ".broadcast"
  }
}
