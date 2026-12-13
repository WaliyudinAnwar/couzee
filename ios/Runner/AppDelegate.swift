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
  private var channel: FlutterMethodChannel?

  func attach(_ registrar: FlutterPluginRegistrar) {
    NSLog("Couzee Tones: siap")
    self.registrar = registrar
    let channel = FlutterMethodChannel(name: "couzee/tones", binaryMessenger: registrar.messenger())
    self.channel = channel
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
    let incoming = kind == "incoming"
    guard let url = soundURL(incoming ? "dering_masuk.wav" : "nada_tunggu.wav") else {
      NSLog("Couzee Tones: file suara tidak ditemukan")
      return
    }
    // Sesi suara diatur jelas setiap kali, karena setelah panggilan pertama
    // iPhone masih memakai mode telepon yang mengarahkan suara ke speaker
    // telinga (sangat pelan), dan sesinya bisa belum aktif.
    let session = AVAudioSession.sharedInstance()
    do {
      if incoming {
        // Belum ada panggilan: speaker biasa, tetap bunyi walau mode senyap.
        try session.setCategory(.playback, mode: .default, options: [])
      } else {
        // Sedang menelepon: tetap mode panggilan, tapi lewat speaker utama.
        try session.setCategory(
          .playAndRecord, mode: .videoChat,
          options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP])
      }
      try session.setActive(true)
      if !incoming && !Tones.bluetoothConnected(session) {
        try? session.overrideOutputAudioPort(.speaker)
      }
    } catch {
      NSLog("Couzee Tones: sesi suara gagal: \(error)")
    }
    do {
      let p = try AVAudioPlayer(contentsOf: url)
      p.numberOfLoops = -1
      p.volume = incoming ? 1.0 : 0.7
      p.prepareToPlay()
      if !p.play() { NSLog("Couzee Tones: gagal memutar") }
      player = p
    } catch {
      NSLog("Couzee Tones: \(error)")
    }
  }

  /// Lokasi file suara di dalam aplikasi (aset Flutter).
  private func soundURL(_ name: String) -> URL? {
    let asset = "assets/sounds/" + name
    var keys: [String] = []
    if let registrar = registrar { keys.append(registrar.lookupKey(forAsset: asset)) }
    keys.append("Frameworks/App.framework/flutter_assets/" + asset)
    for key in keys {
      if let path = Bundle.main.path(forResource: key, ofType: nil) {
        return URL(fileURLWithPath: path)
      }
      let url = Bundle.main.bundleURL.appendingPathComponent(key)
      if FileManager.default.fileExists(atPath: url.path) { return url }
    }
    return nil
  }

  private static func bluetoothConnected(_ session: AVAudioSession) -> Bool {
    session.currentRoute.outputs.contains {
      [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .headphones].contains($0.portType)
    }
  }

  private func stop() {
    player?.stop()
    player = nil
  }
}
