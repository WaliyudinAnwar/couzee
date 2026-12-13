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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CouzeeTones") {
      Tones.shared.attach(registrar)
    }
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

/// Dering panggilan masuk dan nada tunggu saat menelepon (diulang sampai
/// dihentikan). AVAudioPlayer dipakai langsung supaya sesi suara WebRTC
/// tidak pernah dimatikan saat nada berhenti.
final class Tones {
  static let shared = Tones()
  private var player: AVAudioPlayer?
  private var registrar: FlutterPluginRegistrar?

  func attach(_ registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    let channel = FlutterMethodChannel(name: "couzee/tones", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "play":
        self?.play(kind: call.arguments as? String ?? "incoming")
        result(nil)
      case "stop":
        self?.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func play(kind: String) {
    stop()
    guard let registrar = registrar else { return }
    let incoming = kind == "incoming"
    let asset = incoming ? "assets/sounds/dering_masuk.wav" : "assets/sounds/nada_tunggu.wav"
    let key = registrar.lookupKey(forAsset: asset)
    guard let path = Bundle.main.path(forResource: key, ofType: nil) else { return }
    let session = AVAudioSession.sharedInstance()
    if session.category != .playAndRecord {
      // Belum ada panggilan: bunyikan lewat speaker walau tombol senyap aktif.
      try? session.setCategory(.playback, options: [.mixWithOthers])
      try? session.setActive(true)
    }
    guard let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) else { return }
    p.numberOfLoops = -1
    p.volume = incoming ? 1.0 : 0.6
    p.prepareToPlay()
    p.play()
    player = p
  }

  private func stop() {
    player?.stop()
    player = nil
  }
}
