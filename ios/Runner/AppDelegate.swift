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

  /// SideStore menandatangani ulang aplikasi dan menambahkan ID tim ke
  /// bundle ID serta App Group. flutter_webrtc membaca nama App Group dan
  /// ekstensi siaran dari Info.plist, jadi nilainya diganti dengan nama yang
  /// benar-benar terpasang di iPhone ini.
  static func fixSideloadedIdentifiers() {
    let bundleId = Bundle.main.bundleIdentifier ?? "id.couzee.couzee"

    // ID ekstensi siaran: dibaca langsung dari ekstensi yang terpasang.
    var extensionId = bundleId + ".broadcast"
    if let plugins = Bundle.main.builtInPlugInsURL,
       let items = try? FileManager.default.contentsOfDirectory(
         at: plugins, includingPropertiesForKeys: nil) {
      for url in items where url.pathExtension == "appex" {
        if let id = Bundle(url: url)?.bundleIdentifier, id.hasSuffix("broadcast") || id.contains("broadcast") {
          extensionId = id
        }
      }
    }

    // App Group: pakai yang benar-benar bisa dibuka.
    let base = "group.id.couzee.couzee"
    var candidates: [String] = []
    if let fromPlist = Bundle.main.object(forInfoDictionaryKey: "RTCAppGroupIdentifier") as? String {
      candidates.append(fromPlist)
    }
    if bundleId.hasPrefix("id.couzee.couzee.") {
      candidates.append(base + "." + String(bundleId.dropFirst("id.couzee.couzee.".count)))
    }
    candidates.append("group." + bundleId)
    candidates.append(base)
    let group = candidates.first {
      FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
    }
    NSLog("Couzee: bundle=\(bundleId) ekstensi=\(extensionId) appGroup=\(group ?? "TIDAK ADA")")

    var patch: [String: Any] = ["RTCScreenSharingExtension": extensionId]
    if let group = group { patch["RTCAppGroupIdentifier"] = group }
    InfoPatch.install(patch)
  }
}

/// Mengganti beberapa nilai Info.plist aplikasi saat berjalan, dengan menukar
/// metode `infoDictionary` milik NSBundle (hanya untuk bundle utama).
enum InfoPatch {
  static var values: [String: Any] = [:]
  private static var installed = false
  private static var patched: NSDictionary?

  static func install(_ newValues: [String: Any]) {
    values = newValues
    patched = nil
    guard !installed else { return }
    installed = true
    let cls: AnyClass = Bundle.self
    guard let original = class_getInstanceMethod(cls, #selector(getter: Bundle.infoDictionary)),
          let replacement = class_getInstanceMethod(cls, #selector(Bundle.couzeeInfoDictionary))
    else { return }
    method_exchangeImplementations(original, replacement)
  }

  static func dictionary(from original: [String: Any]?) -> [String: Any]? {
    if let p = patched { return p as? [String: Any] }
    var d = original ?? [:]
    for (k, v) in values { d[k] = v }
    patched = d as NSDictionary
    return d
  }
}

extension Bundle {
  @objc func couzeeInfoDictionary() -> [String: Any]? {
    // Setelah ditukar, memanggil metode ini menjalankan aslinya.
    let original = couzeeInfoDictionary()
    guard self == Bundle.main else { return original }
    return InfoPatch.dictionary(from: original)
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
